from decimal import Decimal, InvalidOperation
from uuid import uuid4

from django.contrib.auth import get_user_model
from django.db import transaction
from rest_framework import serializers, status
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.audit.models import AuditLog
from apps.accounts.permissions import IsAdminRole, IsApplicationUser, IsClientRole
from apps.banking.models import LinkedAccount
from apps.loyalty.models import LoyaltyProfile, LoyaltyRule, PointHistory
from apps.notifications.models import Notification
from apps.notifications.services import (
    create_transaction_notification,
    mask_account_number,
    transaction_details,
)
from apps.transactions.models import LedgerEntry, Transaction
from .models import Institution


class InstitutionSerializer(serializers.ModelSerializer):
    class Meta:
        model = Institution
        fields = ["id", "name", "short_name", "category", "description", "website", "logo", "is_active", "is_official_logo_verified"]


class InstitutionListView(APIView):
    permission_classes = [IsApplicationUser]

    def get_permissions(self):
        permission = IsAdminRole if self.request.method == "POST" else IsApplicationUser
        return [permission()]

    def get(self, request):
        category = request.query_params.get("category", "")
        search = request.query_params.get("search", "").strip()
        queryset = Institution.objects.filter(is_active=True)
        if category:
            queryset = queryset.filter(category=category)
        if search:
            queryset = queryset.filter(name__icontains=search)
        data = InstitutionSerializer(queryset, many=True).data
        return Response(data)

    def post(self, request):
        serializer = InstitutionSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        institution = serializer.save()
        AuditLog.objects.create(actor=request.user, action="institution_created", object_type="Institution", object_id=str(institution.id))
        return Response(InstitutionSerializer(institution).data, status=status.HTTP_201_CREATED)


class InstitutionDetailView(APIView):
    permission_classes = [IsApplicationUser]

    def get(self, request, pk):
        institution = Institution.objects.filter(pk=pk, is_active=True).first()
        if not institution:
            return Response({"detail": "Institution inexistante."}, status=status.HTTP_404_NOT_FOUND)
        return Response(InstitutionSerializer(institution).data)


class LinkAccountView(APIView):
    permission_classes = [IsClientRole]

    def post(self, request):
        institution = Institution.objects.filter(pk=request.data.get("institution"), is_active=True).first()
        if not institution:
            return Response({"detail": "Institution inexistante."}, status=status.HTTP_400_BAD_REQUEST)
        account_number = str(request.data.get("account_number", "")).strip()
        holder_name = str(request.data.get("holder_name", "")).strip()
        if not account_number or not holder_name:
            return Response({"detail": "Nom du titulaire et identifiant requis."}, status=status.HTTP_400_BAD_REQUEST)
        try:
            balance = Decimal(str(request.data.get("initial_balance", "0")))
        except (InvalidOperation, ValueError):
            return Response({"detail": "Solde initial invalide."}, status=status.HTTP_400_BAD_REQUEST)
        if not balance.is_finite() or balance < 0:
            return Response({"detail": "Le solde initial ne peut pas etre negatif."}, status=status.HTTP_400_BAD_REQUEST)

        with transaction.atomic():
            get_user_model().objects.select_for_update().get(pk=request.user.pk)
            existing_accounts = LinkedAccount.objects.filter(
                owner=request.user,
                is_active=True,
                institution__category=institution.category,
            )
            if existing_accounts.exists() and request.data.get("replace_existing") is not True:
                existing = existing_accounts.order_by("created_at").first()
                return Response(
                    {
                        "detail": (
                            "Une institution de cette catégorie est déjà associée. "
                            "Confirmez son remplacement pour continuer."
                        ),
                        "existing_institution": existing.institution.name,
                    },
                    status=status.HTTP_409_CONFLICT,
                )
            if request.data.get("replace_existing") is True:
                for existing in existing_accounts.select_related("institution"):
                    existing.is_active = False
                    existing.save(update_fields=["is_active"])
                    AuditLog.objects.create(
                        actor=request.user,
                        action="account_replaced",
                        object_type="LinkedAccount",
                        object_id=str(existing.id),
                        detail={
                            "old_institution": existing.institution.name,
                            "new_institution": institution.name,
                        },
                    )
            account = LinkedAccount.objects.create(
                owner=request.user,
                institution=institution,
                holder_name=holder_name,
                account_number=account_number,
                account_type=request.data.get("account_type", "wallet" if institution.category == "mobile_money" else "checking"),
                currency=request.data.get("currency", "MGA"),
                balance=balance,
            )
            if balance > 0:
                initial_transaction = Transaction.objects.create(
                    owner=request.user,
                    destination_account=account,
                    kind=Transaction.Kind.INITIAL,
                    amount=balance,
                    currency=account.currency,
                    reference=f"OPEN-{uuid4().hex[:12].upper()}",
                    note="Solde initial fictif de démonstration",
                )
                LedgerEntry.objects.create(
                    transaction=initial_transaction,
                    source_code="DEMO_OPENING_BALANCE",
                    destination_account=account,
                    amount=balance,
                    currency=account.currency,
                )
                create_transaction_notification(
                    recipient=request.user,
                    transaction=initial_transaction,
                    category="initial_credit",
                    title="Crédit initial de démonstration",
                    message=(
                        f"Crédit initial de {balance} {account.currency} effectué sur "
                        f"{account.institution.name}. Nouveau solde : {account.balance} {account.currency}. "
                        f"Référence : {initial_transaction.reference}. Statut : Réussi."
                    ),
                    details=transaction_details(
                        initial_transaction,
                        {
                            "account_holder": account.holder_name,
                            "institution": account.institution.name,
                            "account": mask_account_number(account.account_number),
                            "new_balance": str(account.balance),
                            "demo_only": True,
                        },
                    ),
                )
            loyalty = LoyaltyProfile.objects.select_for_update().get(user=request.user)
            rule = LoyaltyRule.objects.filter(code="link_account", is_active=True).first()
            points = rule.points if rule else 50
            loyalty.add_points(points)
            PointHistory.objects.create(profile=loyalty, rule=rule, points=points, reason="Association d'un compte simule")
            Notification.objects.create(
                recipient=request.user,
                title="Compte associe",
                message=f"{institution.name} a ete associe avec succes a votre environnement de demonstration.",
            )
            AuditLog.objects.create(
                actor=request.user, action="account_linked", object_type="LinkedAccount",
                object_id=str(account.id), detail={"institution_id": institution.id, "simulated": True},
            )
        masked = "*" * max(0, len(account.account_number) - 4) + account.account_number[-4:]
        return Response({
            "id": account.id,
            "institution": InstitutionSerializer(institution).data,
            "holder_name": account.holder_name,
            "masked_account_number": masked,
            "account_type": account.account_type,
            "currency": account.currency,
            "balance": str(account.balance),
        }, status=status.HTTP_201_CREATED)
