from decimal import Decimal, InvalidOperation
from datetime import datetime, time, timedelta
from uuid import uuid4

from django.conf import settings
from django.db import IntegrityError, transaction
from django.db.models import Q
from django.shortcuts import get_object_or_404
from django.utils import timezone
from django.utils.dateparse import parse_date
from rest_framework import status
from rest_framework.pagination import PageNumberPagination
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.audit.models import AuditLog
from apps.accounts.permissions import IsClientRole
from apps.banking.models import LinkedAccount
from apps.beneficiaries.models import Beneficiary
from apps.notifications.models import Notification
from apps.notifications.services import (
    create_transaction_notification,
    mask_account_number,
    transaction_details,
)
from .models import IdempotencyRecord, LedgerEntry, Transaction


class TransactionPagination(PageNumberPagination):
    page_size = 20
    page_size_query_param = "page_size"
    max_page_size = 100


def _transaction_data(item, owner):
    received = bool(
        item.destination_account_id
        and item.destination_account.owner_id == owner.pk
        and item.source_account_id
        and item.source_account.owner_id != owner.pk
    )
    destination_number = (
        item.destination_account.account_number
        if item.destination_account_id
        else item.recipient_account_number
    )
    return {
        "id": item.id,
        "kind": item.kind,
        "status": item.status,
        "amount": str(item.amount),
        "fee": str(item.fee),
        "currency": item.currency,
        "reference": item.reference,
        "recipient_name": item.recipient_name,
        "note": item.note,
        "created_at": item.created_at,
        "direction": "received" if received else "sent",
        "source_institution": (
            item.source_account.institution.name if item.source_account_id else None
        ),
        "source_account": (
            mask_account_number(item.source_account.account_number)
            if item.source_account_id
            else None
        ),
        "destination_institution": (
            item.destination_account.institution.name
            if item.destination_account_id
            else item.recipient_institution_name or None
        ),
        "destination_account": (
            mask_account_number(destination_number) if destination_number else None
        ),
        "simulation_only": True,
    }


class TransactionListView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request):
        queryset = Transaction.objects.select_related(
            "source_account__institution",
            "destination_account__institution",
        ).filter(owner=request.user)
        kind = request.query_params.get("kind")
        if kind:
            if kind not in Transaction.Kind.values:
                return Response(
                    {"detail": "Type de transaction invalide."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            queryset = queryset.filter(kind=kind)
        transaction_status = request.query_params.get("status")
        if transaction_status:
            if transaction_status not in Transaction.Status.values:
                return Response(
                    {"detail": "Statut de transaction invalide."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            queryset = queryset.filter(status=transaction_status)
        search = request.query_params.get("search", "").strip()
        if search:
            queryset = queryset.filter(
                Q(reference__icontains=search)
                | Q(recipient_name__icontains=search)
                | Q(recipient_account_number__icontains=search)
                | Q(recipient_institution_name__icontains=search)
                | Q(note__icontains=search)
            )
        for parameter in ("date_from", "date_to"):
            value = request.query_params.get(parameter)
            if value:
                parsed = parse_date(value)
                if parsed is None:
                    return Response(
                        {"detail": f"Date invalide pour le filtre {parameter}."},
                        status=status.HTTP_400_BAD_REQUEST,
                    )
                if parameter == "date_from":
                    start = timezone.make_aware(datetime.combine(parsed, time.min))
                    queryset = queryset.filter(created_at__gte=start)
                else:
                    end = timezone.make_aware(
                        datetime.combine(parsed + timedelta(days=1), time.min)
                    )
                    queryset = queryset.filter(created_at__lt=end)
        queryset = queryset.order_by("-created_at", "-id")
        paginator = TransactionPagination()
        page = paginator.paginate_queryset(queryset, request, view=self)
        return paginator.get_paginated_response(
            [_transaction_data(item, request.user) for item in page]
        )


class TransactionDetailView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request, pk):
        queryset = Transaction.objects.select_related(
            "source_account__institution",
            "source_account__owner",
            "destination_account__institution",
            "destination_account__owner",
        ).filter(owner=request.user)
        item = get_object_or_404(queryset, pk=pk)
        return Response(_transaction_data(item, request.user))


class ExternalTransferView(APIView):
    permission_classes = [IsClientRole]

    def post(self, request):
        idem = str(request.data.get("idempotency_key", "")).strip()
        if not idem or len(idem) > 100:
            return Response({"detail": "Une clé d’idempotence valide est requise."}, status=status.HTTP_400_BAD_REQUEST)
        existing = IdempotencyRecord.objects.select_related("transaction").filter(owner=request.user, key=idem).first()
        if existing and existing.transaction_id:
            return Response({"detail": "Cette soumission a deja ete traitee.", "reference": existing.transaction.reference})
        try:
            amount = Decimal(str(request.data.get("amount", "")))
        except (InvalidOperation, ValueError):
            return Response({"detail": "Montant invalide."}, status=status.HTTP_400_BAD_REQUEST)
        fee = settings.DEMO_EXTERNAL_TRANSFER_FEE
        if not amount.is_finite() or not fee.is_finite() or amount <= 0 or fee < 0:
            return Response({"detail": "Montant ou frais de démonstration invalide."}, status=status.HTTP_400_BAD_REQUEST)

        source_id = request.data.get("source_account")
        recipient_name = str(request.data.get("recipient_name", "")).strip()
        recipient_account = str(request.data.get("recipient_account_number", "")).strip()
        recipient_institution = str(request.data.get("recipient_institution_name", "")).strip()
        if not recipient_name or not recipient_account or not recipient_institution:
            return Response({"detail": "Informations du beneficiaire incompletes."}, status=status.HTTP_400_BAD_REQUEST)

        try:
            with transaction.atomic():
                source = LinkedAccount.objects.select_for_update().get(pk=source_id, owner=request.user, is_active=True)
                total = amount + fee
                if source.balance < total:
                    return Response({"detail": "Solde insuffisant pour le montant et les frais."}, status=status.HTTP_400_BAD_REQUEST)
                idempotency_record = IdempotencyRecord.objects.create(owner=request.user, key=idem)
                source.balance -= total
                source.save(update_fields=["balance"])
                transfer = Transaction.objects.create(
                    owner=request.user, source_account=source, kind=Transaction.Kind.EXTERNAL,
                    amount=amount, fee=fee, currency=source.currency,
                    reference=f"EXT-{uuid4().hex[:12].upper()}",
                    recipient_name=recipient_name, recipient_account_number=recipient_account,
                    recipient_institution_name=recipient_institution,
                    note=str(request.data.get("note", ""))[:255], idempotency_key=idem,
                )
                idempotency_record.transaction = transfer
                idempotency_record.save(update_fields=["transaction"])
                LedgerEntry.objects.create(
                    transaction=transfer,
                    source_account=source,
                    destination_code="SIMULATED_EXTERNAL",
                    amount=total,
                    currency=source.currency,
                )
                if request.data.get("save_beneficiary"):
                    institution_id = request.data.get("beneficiary_institution")
                    if institution_id:
                        Beneficiary.objects.get_or_create(
                            owner=request.user, institution_id=institution_id,
                            account_number=recipient_account, defaults={"name": recipient_name},
                        )
                details = transaction_details(
                    transfer,
                    {
                        "source_account_holder": source.holder_name,
                        "source_institution": source.institution.name,
                        "source_account": mask_account_number(source.account_number),
                        "recipient_name": recipient_name,
                        "destination_institution": recipient_institution,
                        "destination_account": mask_account_number(recipient_account),
                        "note": transfer.note,
                        "remaining_balance": str(source.balance),
                    },
                )
                create_transaction_notification(
                    recipient=request.user,
                    transaction=transfer,
                    category="transfer_sent",
                    title="Virement effectué avec succès",
                    message=(
                        f"Virement simulé de {amount} {source.currency} vers {recipient_name}. "
                        f"Frais : {fee} {source.currency}. "
                        f"Solde restant : {source.balance} {source.currency}. "
                        f"Référence : {transfer.reference}. Statut : Réussi."
                    ),
                    details=details,
                )
                AuditLog.objects.create(
                    actor=request.user, action="external_transfer_simulated", object_type="Transaction",
                    object_id=str(transfer.id), detail={"simulated": True, "amount": str(amount), "fee": str(fee)},
                )
        except LinkedAccount.DoesNotExist:
            return Response({"detail": "Compte source invalide."}, status=status.HTTP_400_BAD_REQUEST)
        except IntegrityError:
            existing = IdempotencyRecord.objects.select_related("transaction").filter(owner=request.user, key=idem).first()
            if existing and existing.transaction_id:
                return Response({"detail": "Cette soumission a deja ete traitee.", "reference": existing.transaction.reference})
            raise
        return Response({"detail": "Virement externe simule termine.", "reference": transfer.reference}, status=status.HTTP_201_CREATED)
