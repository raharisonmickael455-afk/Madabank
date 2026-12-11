from decimal import Decimal, InvalidOperation
from datetime import timedelta
from uuid import uuid4

from django.db import IntegrityError, transaction
from django.db.models import Q, Sum
from django.db.models.functions import TruncDate
from django.utils import timezone
from rest_framework import serializers, status
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.audit.models import AuditLog
from apps.accounts.permissions import IsClientRole
from apps.notifications.models import Notification
from apps.notifications.services import (
    create_transaction_notification,
    mask_account_number,
    transaction_details,
)
from apps.transactions.models import IdempotencyRecord, LedgerEntry, Transaction
from apps.institutions.views import InstitutionSerializer
from .models import DemoWallet, LinkedAccount


class LinkedAccountSerializer(serializers.ModelSerializer):
    institution_detail = InstitutionSerializer(source="institution", read_only=True)
    masked_account_number = serializers.SerializerMethodField()

    class Meta:
        model = LinkedAccount
        fields = ["id", "institution_detail", "holder_name", "masked_account_number", "account_type", "currency", "balance", "is_active", "created_at"]

    def get_masked_account_number(self, obj):
        return "*" * max(0, len(obj.account_number) - 4) + obj.account_number[-4:]


class AccountListView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request):
        accounts = LinkedAccount.objects.select_related("institution").filter(
            owner=request.user,
            is_active=True,
        )
        search = request.query_params.get("search")
        category = request.query_params.get("category")
        if search:
            accounts = accounts.filter(account_number__icontains=search) | accounts.filter(institution__name__icontains=search)
        if category:
            accounts = accounts.filter(institution__category=category)
        return Response(LinkedAccountSerializer(accounts, many=True).data)


class AccountDetailView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request, pk):
        account = LinkedAccount.objects.filter(pk=pk, owner=request.user).first()
        if not account:
            return Response({"detail": "Compte introuvable."}, status=status.HTTP_404_NOT_FOUND)
        return Response(LinkedAccountSerializer(account).data)

    def delete(self, request, pk):
        account = LinkedAccount.objects.filter(pk=pk, owner=request.user).first()
        if not account:
            return Response({"detail": "Compte introuvable."}, status=status.HTTP_404_NOT_FOUND)
        account.is_active = False
        account.save(update_fields=["is_active"])
        AuditLog.objects.create(actor=request.user, action="account_unlinked", object_type="LinkedAccount", object_id=str(account.id))
        return Response({"detail": "Association dissociee."})


class DashboardView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request):
        accounts = LinkedAccount.objects.filter(owner=request.user, is_active=True)
        balances = list(accounts.values("currency").annotate(total=Sum("balance")).order_by("currency"))
        period_days = {"7d": 7, "30d": 30, "3m": 90, "year": 365}
        period = request.query_params.get("period", "7d")
        if period not in period_days:
            return Response(
                {"detail": "Période invalide. Choisissez 7d, 30d, 3m ou year."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        today = timezone.localdate()
        start = today - timedelta(days=period_days[period] - 1)
        ledger_for_period = LedgerEntry.objects.filter(
            transaction__created_at__gte=timezone.now() - timedelta(days=period_days[period]),
        )
        incoming_filter = Q(destination_account__owner=request.user) | Q(
            destination_wallet__owner=request.user
        )
        outgoing_filter = Q(source_account__owner=request.user) | Q(
            source_wallet__owner=request.user
        )
        incoming_total = LedgerEntry.objects.filter(
            transaction__created_at__gte=timezone.now() - timedelta(days=period_days[period]),
        ).filter(incoming_filter).aggregate(
            total=Sum("amount")
        )["total"] or Decimal("0.00")
        outgoing_total = LedgerEntry.objects.filter(
            transaction__created_at__gte=timezone.now() - timedelta(days=period_days[period]),
        ).filter(outgoing_filter).aggregate(
            total=Sum("amount")
        )["total"] or Decimal("0.00")
        totals = {"incoming": incoming_total, "outgoing": outgoing_total}
        daily_totals = {}
        for entry in ledger_for_period.select_related(
            "transaction",
            "destination_account",
            "destination_wallet",
            "source_account",
            "source_wallet",
        ):
            day = timezone.localtime(entry.transaction.created_at).date()
            row = daily_totals.setdefault(
                day,
                {"incoming": Decimal("0.00"), "outgoing": Decimal("0.00")},
            )
            if (
                entry.destination_account_id
                and entry.destination_account.owner_id == request.user.pk
            ) or (
                entry.destination_wallet_id
                and entry.destination_wallet.owner_id == request.user.pk
            ):
                row["incoming"] += entry.amount
            if (
                entry.source_account_id
                and entry.source_account.owner_id == request.user.pk
            ) or (
                entry.source_wallet_id
                and entry.source_wallet.owner_id == request.user.pk
            ):
                row["outgoing"] += entry.amount
        activity = [
            {
                "date": (start + timedelta(days=offset)).isoformat(),
                "incoming": str(
                    (daily_totals.get(start + timedelta(days=offset)) or {}).get(
                        "incoming"
                    )
                    or Decimal("0.00")
                ),
                "outgoing": str(
                    (daily_totals.get(start + timedelta(days=offset)) or {}).get(
                        "outgoing"
                    )
                    or Decimal("0.00")
                ),
            }
            for offset in range(period_days[period])
        ]
        transaction_count = Transaction.objects.filter(
            owner=request.user,
            created_at__gte=timezone.now() - timedelta(days=period_days[period]),
        ).count()

        recent_transactions = list(
            Transaction.objects.filter(owner=request.user)
            .select_related(
                "source_account__institution",
                "destination_account__institution",
            )
            .order_by("-created_at")[:8]
        )
        ledger_by_transaction = {
            item.transaction_id: item
            for item in LedgerEntry.objects.filter(
                transaction_id__in=[item.id for item in recent_transactions]
            ).select_related(
                "source_account__institution",
                "destination_account__institution",
            )
        }
        recent = []
        for item in recent_transactions:
            entry = ledger_by_transaction.get(item.id)
            has_source = bool(
                entry
                and (
                    entry.source_account_id is not None
                    or entry.source_wallet_id is not None
                )
            )
            has_destination = bool(
                entry
                and (
                    entry.destination_account_id is not None
                    or entry.destination_wallet_id is not None
                )
            )
            if has_source and has_destination:
                direction = "entrant et sortant"
            elif has_source:
                direction = "sortant"
            elif has_destination:
                direction = "entrant"
            else:
                direction = "opération"
            institution = (
                item.source_account.institution.name
                if item.source_account_id
                else item.destination_account.institution.name
                if item.destination_account_id
                else item.recipient_institution_name or "MadaBank"
            )
            recent.append(
                {
                    "id": item.id,
                    "kind": item.kind,
                    "status": item.status,
                    "direction": direction,
                    "amount": str(item.amount),
                    "fee": str(item.fee),
                    "currency": item.currency,
                    "reference": item.reference,
                    "institution": institution,
                    "created_at": item.created_at,
                }
            )
        wallet = DemoWallet.objects.filter(owner=request.user).first()
        wallet_balance = wallet.balance if wallet else Decimal("0.00")
        account_total_mga = accounts.filter(currency="MGA").aggregate(
            total=Sum("balance")
        )["total"] or Decimal("0.00")
        return Response({
            "account_count": accounts.count(),
            "first_name": request.user.first_name,
            "demo_wallet": {
                "balance": str(wallet_balance),
                "currency": wallet.currency if wallet else "MGA",
            },
            "demo_total_mga": str(wallet_balance + account_total_mga),
            "balances_by_currency": [{"currency": row["currency"], "total": str(row["total"])} for row in balances],
            "category_counts": {
                category: accounts.filter(institution__category=category).count()
                for category in ("bank", "microfinance", "mobile_money")
            },
            "statistics": {
                "incoming_total": str(totals["incoming"] or Decimal("0.00")),
                "outgoing_total": str(totals["outgoing"] or Decimal("0.00")),
                "transaction_count": transaction_count,
                "institution_count": accounts.values("institution_id")
                .distinct()
                .count(),
            },
            "period": period,
            "activity": activity,
            "last_updated": timezone.now(),
            "recent_transactions": recent,
        })


class DestinationLookupView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request):
        search = str(request.query_params.get("search", "")).strip()
        institution_id = str(request.query_params.get("institution", "")).strip()
        account_number = str(request.query_params.get("account_number", search)).strip()
        recipient_name = str(request.query_params.get("recipient_name", "")).strip()
        if not account_number:
            return Response({"detail": "Saisissez l'identifiant du compte destinataire."}, status=status.HTTP_400_BAD_REQUEST)
        account = (
            LinkedAccount.objects.select_related("owner", "institution")
            .filter(is_active=True, account_number=account_number)
            .exclude(owner=request.user)
            .first()
        )
        if not account:
            return Response({"detail": "Compte destinataire introuvable."}, status=status.HTTP_404_NOT_FOUND)
        if institution_id:
            try:
                institution_matches = int(institution_id) == account.institution_id
            except (TypeError, ValueError):
                institution_matches = False
            if not institution_matches:
                return Response({"detail": "L'institution ne correspond pas au compte."}, status=status.HTTP_400_BAD_REQUEST)
        if recipient_name:
            normalized_recipient = " ".join(recipient_name.casefold().split())
            normalized_holder = " ".join(account.holder_name.casefold().split())
            if normalized_recipient != normalized_holder:
                return Response({"detail": "Le nom du titulaire ne correspond pas au compte."}, status=status.HTTP_400_BAD_REQUEST)
        avatar = getattr(getattr(account.owner, "profile", None), "avatar", None)
        avatar_url = request.build_absolute_uri(avatar.url) if avatar else None
        return Response({
            "id": account.id,
            "holder_name": account.holder_name,
            "confirmed_name": account.holder_name,
            "recipient_avatar": avatar_url,
            "masked_account_number": "*" * max(0, len(account.account_number) - 4) + account.account_number[-4:],
            "account_type": account.account_type,
            "currency": account.currency,
            "institution": InstitutionSerializer(account.institution).data,
        })


class InternalTransferView(APIView):
    permission_classes = [IsClientRole]

    def post(self, request):
        idem = str(request.data.get("idempotency_key", "")).strip()
        if not idem or len(idem) > 100:
            return Response({"detail": "Une clé d’idempotence valide est requise."}, status=status.HTTP_400_BAD_REQUEST)
        existing = IdempotencyRecord.objects.select_related("transaction").filter(owner=request.user, key=idem).first()
        if existing and existing.transaction_id:
            return Response({"detail": "Cette soumission a deja ete traitee.", "reference": existing.transaction.reference}, status=status.HTTP_200_OK)
        source_id = request.data.get("source_account")
        destination_id = request.data.get("destination_account")
        try:
            amount = Decimal(str(request.data.get("amount", "")))
        except (InvalidOperation, ValueError):
            return Response({"detail": "Montant invalide."}, status=status.HTTP_400_BAD_REQUEST)
        if not amount.is_finite() or amount <= 0:
            return Response({"detail": "Le montant doit etre superieur a zero."}, status=status.HTTP_400_BAD_REQUEST)

        try:
            with transaction.atomic():
                source = LinkedAccount.objects.select_for_update().get(pk=source_id, owner=request.user, is_active=True)
                destination = LinkedAccount.objects.select_for_update().get(pk=destination_id, is_active=True)
                recipient_name = str(request.data.get("recipient_name", "")).strip()
                institution_id = request.data.get("institution")
                if institution_id:
                    if str(destination.institution_id) != str(institution_id):
                        return Response({"detail": "L'institution destinaire est incorrecte."}, status=status.HTTP_400_BAD_REQUEST)
                if recipient_name:
                    normalized_recipient = " ".join(recipient_name.casefold().split())
                    normalized_holder = " ".join(destination.holder_name.casefold().split())
                    if normalized_recipient != normalized_holder:
                        return Response({"detail": "Le nom du titulaire ne correspond pas au compte."}, status=status.HTTP_400_BAD_REQUEST)
                if source.currency != destination.currency:
                    return Response({"detail": "Les deux comptes doivent utiliser la meme devise."}, status=status.HTTP_400_BAD_REQUEST)
                if source.balance < amount:
                    return Response({"detail": "Solde insuffisant."}, status=status.HTTP_400_BAD_REQUEST)
                idempotency_record = IdempotencyRecord.objects.create(owner=request.user, key=idem)
                source.balance -= amount
                destination.balance += amount
                source.save(update_fields=["balance"])
                destination.save(update_fields=["balance"])
                sender_transfer = Transaction.objects.create(
                    owner=request.user, source_account=source, destination_account=destination,
                    kind=Transaction.Kind.INTERNAL, amount=amount, currency=source.currency,
                    reference=f"SIM-{uuid4().hex[:12].upper()}",
                    recipient_name=destination.holder_name,
                    recipient_account_number=destination.account_number,
                    recipient_institution_name=destination.institution.name,
                    note=str(request.data.get("note", ""))[:255],
                    idempotency_key=idem,
                )
                recipient_transfer = Transaction.objects.create(
                    owner=destination.owner, source_account=source, destination_account=destination,
                    kind=Transaction.Kind.INTERNAL, amount=amount, currency=destination.currency,
                    reference=f"SIM-R-{uuid4().hex[:12].upper()}",
                    recipient_name=destination.holder_name,
                    recipient_account_number=destination.account_number,
                    recipient_institution_name=destination.institution.name,
                    note=str(request.data.get("note", ""))[:255],
                )
                idempotency_record.transaction = sender_transfer
                idempotency_record.save(update_fields=["transaction"])
                LedgerEntry.objects.create(
                    transaction=sender_transfer,
                    source_account=source,
                    destination_account=destination,
                    amount=amount,
                    currency=source.currency,
                )
                LedgerEntry.objects.create(
                    transaction=recipient_transfer,
                    source_account=source,
                    destination_account=destination,
                    amount=amount,
                    currency=destination.currency,
                )
                sender_details = transaction_details(
                    sender_transfer,
                    {
                        "amount_received": str(amount),
                        "source_account_holder": source.holder_name,
                        "source_institution": source.institution.name,
                        "source_account": mask_account_number(source.account_number),
                        "recipient_name": destination.holder_name,
                        "destination_institution": destination.institution.name,
                        "destination_account": mask_account_number(destination.account_number),
                        "note": sender_transfer.note,
                        "remaining_balance": str(source.balance),
                    },
                )
                create_transaction_notification(
                    recipient=request.user,
                    transaction=sender_transfer,
                    category="transfer_sent",
                    title="Virement effectué avec succès",
                    message=(
                        f"Virement de {amount} {source.currency} vers {destination.holder_name}. "
                        f"Compte destination : {destination.institution.name}. "
                        f"Frais : 0 {source.currency}. "
                        f"Solde restant : {source.balance} {source.currency}. "
                        f"Référence : {sender_transfer.reference}. Statut : Réussi."
                    ),
                    details=sender_details,
                )
                received_details = transaction_details(
                    recipient_transfer,
                    {
                        "sender_name": request.user.get_full_name() or request.user.username,
                        "source_institution": source.institution.name,
                        "credited_account": mask_account_number(destination.account_number),
                        "credited_institution": destination.institution.name,
                        "new_balance": str(destination.balance),
                        "note": recipient_transfer.note,
                    },
                )
                create_transaction_notification(
                    recipient=destination.owner,
                    transaction=recipient_transfer,
                    category="transfer_received",
                    title="Virement reçu",
                    message=(
                        f"Vous avez reçu {amount} {destination.currency} de "
                        f"{request.user.get_full_name() or request.user.username}. "
                        f"Compte crédité : {mask_account_number(destination.account_number)}. "
                        f"Nouveau solde : {destination.balance} {destination.currency}. "
                        f"Référence : {recipient_transfer.reference}. Statut : Réussi."
                    ),
                    details=received_details,
                )
                AuditLog.objects.create(
                    actor=request.user, action="internal_transfer", object_type="Transaction",
                    object_id=str(sender_transfer.id), detail={"simulated": True, "amount": str(amount), "recipient_owner_id": destination.owner_id},
                )
        except LinkedAccount.DoesNotExist:
            return Response({"detail": "Compte source ou destination invalide."}, status=status.HTTP_400_BAD_REQUEST)
        except IntegrityError:
            existing = IdempotencyRecord.objects.select_related("transaction").filter(owner=request.user, key=idem).first()
            if existing and existing.transaction_id:
                return Response({"detail": "Cette soumission a deja ete traitee.", "reference": existing.transaction.reference}, status=status.HTTP_200_OK)
            raise
        return Response({
            "detail": "Virement simule termine.",
            "reference": sender_transfer.reference,
            "recipient_reference": recipient_transfer.reference,
            "amount": str(amount),
            "source_account": LinkedAccountSerializer(source).data,
            "destination_account": LinkedAccountSerializer(destination).data,
        }, status=status.HTTP_201_CREATED)
