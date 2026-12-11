from decimal import Decimal
from uuid import uuid4

from django.conf import settings
from django.contrib.auth import get_user_model
from django.db import transaction
from django.db.models import Count, F, Q, Sum
from rest_framework import serializers, status
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.models import Profile
from apps.accounts.permissions import IsAdminRole
from apps.audit.models import AuditLog
from apps.banking.models import DemoWallet, LinkedAccount
from apps.institutions.models import Institution
from apps.institutions.views import InstitutionSerializer
from apps.merchants.models import Merchant
from apps.notifications.models import Notification
from apps.notifications.services import create_transaction_notification, transaction_details
from apps.support.models import SupportMessage, SupportRequest
from apps.transactions.models import LedgerEntry, Transaction


class AdminDashboardView(APIView):
    permission_classes = [IsAuthenticated, IsAdminRole]

    def get(self, request):
        User = get_user_model()
        clients = User.objects.filter(
            profile__role=Profile.Role.CLIENT,
            is_staff=False,
            is_superuser=False,
        )
        merchants = Merchant.objects.select_related("owner")
        transactions = Transaction.objects.all()
        recent_activity = AuditLog.objects.select_related("actor").order_by(
            "-created_at"
        )[:10]
        volume = transactions.aggregate(total=Sum("amount"))["total"] or Decimal("0")
        return Response(
            {
                "clients": clients.count(),
                "merchants": merchants.count(),
                "institutions": Institution.objects.count(),
                "demo_accounts": DemoWallet.objects.count()
                + LinkedAccount.objects.count(),
                "transactions": transactions.count(),
                "simulated_volume": str(volume),
                "currency": "MGA",
                "recent_activity": [
                    {
                        "action": item.action,
                        "object_type": item.object_type,
                        "object_id": item.object_id,
                        "actor": item.actor.username if item.actor else None,
                        "created_at": item.created_at,
                    }
                    for item in recent_activity
                ],
            }
        )


class AdminClientListView(APIView):
    permission_classes = [IsAuthenticated, IsAdminRole]

    def get(self, request):
        queryset = get_user_model().objects.filter(
            profile__role=Profile.Role.CLIENT,
            is_staff=False,
            is_superuser=False,
        ).select_related("profile", "demo_wallet").annotate(
            transaction_count=Count("transactions"),
            wallet_balance=F("demo_wallet__balance"),
        )
        search = request.query_params.get("search", "").strip()
        if search:
            queryset = queryset.filter(
                Q(username__icontains=search)
                | Q(email__icontains=search)
                | Q(first_name__icontains=search)
                | Q(last_name__icontains=search)
                | Q(profile__phone__icontains=search)
            )
        active = request.query_params.get("active")
        if active in {"true", "false"}:
            queryset = queryset.filter(is_active=(active == "true"))
        return Response(
            [
                {
                    "id": user.pk,
                    "username": user.username,
                    "first_name": user.first_name,
                    "last_name": user.last_name,
                    "email": user.email,
                    "phone": user.profile.phone,
                    "is_active": user.is_active,
                    "created_at": user.date_joined,
                    "transaction_count": user.transaction_count,
                    "wallet_balance": str(user.wallet_balance or Decimal("0")),
                }
                for user in queryset.order_by("username")[:200]
            ]
        )


class AdminClientDetailView(APIView):
    permission_classes = [IsAuthenticated, IsAdminRole]

    def get(self, request, pk):
        user = self._get_client(pk)
        if user is None:
            return Response({"detail": "Client introuvable."}, status=404)
        wallet = DemoWallet.objects.filter(owner=user).first()
        return Response(
            {
                "id": user.pk,
                "username": user.username,
                "first_name": user.first_name,
                "last_name": user.last_name,
                "email": user.email,
                "phone": user.profile.phone,
                "is_active": user.is_active,
                "wallet": (
                    {"balance": str(wallet.balance), "currency": wallet.currency}
                    if wallet
                    else None
                ),
                "transactions": list(
                    user.transactions.values(
                        "id", "kind", "status", "amount", "currency", "reference",
                        "note", "created_at",
                    )[:100]
                ),
                "linked_accounts": list(
                    LinkedAccount.objects.filter(owner=user).values(
                        "id", "institution__name", "account_type", "currency",
                        "balance", "is_active", "created_at",
                    )
                ),
            }
        )

    def patch(self, request, pk):
        user = self._get_client(pk)
        if user is None:
            return Response({"detail": "Client introuvable."}, status=404)
        active = request.data.get("is_active")
        if not isinstance(active, bool):
            return Response(
                {"is_active": "Une valeur booléenne est requise."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        return self._set_active(request, user, active)

    @transaction.atomic
    def _set_active(self, request, user, active):
        user.is_active = active
        user.save(update_fields=["is_active"])
        AuditLog.objects.create(
            actor=request.user,
            action="client_status_changed",
            object_type="User",
            object_id=str(user.pk),
            detail={"is_active": active},
        )
        return Response({"id": user.pk, "is_active": user.is_active})

    @staticmethod
    def _get_client(pk):
        return (
            get_user_model()
            .objects.filter(
                pk=pk,
                profile__role=Profile.Role.CLIENT,
                is_staff=False,
                is_superuser=False,
            )
            .select_related("profile")
            .first()
        )


class AdminMerchantListView(APIView):
    permission_classes = [IsAuthenticated, IsAdminRole]

    def get(self, request):
        queryset = Merchant.objects.select_related("owner").order_by("business_name")
        search = request.query_params.get("search", "").strip()
        if search:
            queryset = queryset.filter(
                Q(business_name__icontains=search)
                | Q(phone__icontains=search)
                | Q(owner__username__icontains=search)
            )
        return Response(
            [
                {
                    "id": merchant.pk,
                    "business_name": merchant.business_name,
                    "owner": merchant.owner.username,
                    "phone": merchant.phone,
                    "is_active": merchant.is_active,
                    "qr_code": merchant.qr_code,
                    "payment_count": Transaction.objects.filter(
                        kind=Transaction.Kind.QR_PAYMENT,
                        recipient_name=merchant.business_name,
                    ).count(),
                }
                for merchant in queryset[:200]
            ]
        )

    def post(self, request):
        try:
            owner_id = int(request.data.get("user_id"))
        except (TypeError, ValueError):
            return Response(
                {"user_id": "Un identifiant client valide est requis."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        user = (
            get_user_model()
            .objects.filter(
                pk=owner_id,
                profile__role=Profile.Role.CLIENT,
                is_staff=False,
                is_superuser=False,
            )
            .select_related("profile")
            .first()
        )
        if user is None:
            return Response({"detail": "Client introuvable."}, status=404)
        if hasattr(user, "merchant_profile"):
            return Response(
                {"detail": "Ce client possède déjà un profil marchand."},
                status=status.HTTP_409_CONFLICT,
            )
        name = request.data.get("business_name")
        phone = request.data.get("phone")
        if isinstance(name, str):
            name = name.strip()
        if isinstance(phone, str):
            phone = phone.strip()
        if (
            not isinstance(name, str)
            or not name
            or not isinstance(phone, str)
            or not phone
        ):
            return Response(
                {"detail": "Nom commercial et téléphone sont requis."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        registration_number = request.data.get("registration_number", "")
        address = request.data.get("address", "")
        if not isinstance(registration_number, str):
            registration_number = ""
        if not isinstance(address, str):
            address = ""
        return self._create_merchant(
            request, user, name, phone, registration_number, address
        )

    @transaction.atomic
    def _create_merchant(
        self, request, user, name, phone, registration_number, address
    ):
        merchant = Merchant.objects.create(
            owner=user,
            business_name=name[:150],
            phone=phone[:20],
            registration_number=registration_number[:100],
            address=address[:255],
            qr_code=f"MB-{uuid4().hex[:12].upper()}",
        )
        AuditLog.objects.create(
            actor=request.user,
            action="merchant_created",
            object_type="Merchant",
            object_id=str(merchant.pk),
            detail={"owner_id": user.pk},
        )
        return Response(
            {
                "id": merchant.pk,
                "business_name": merchant.business_name,
                "qr_code": merchant.qr_code,
                "is_active": merchant.is_active,
            },
            status=status.HTTP_201_CREATED,
        )


class AdminMerchantDetailView(APIView):
    permission_classes = [IsAuthenticated, IsAdminRole]

    def get(self, request, pk):
        merchant = Merchant.objects.select_related("owner").filter(pk=pk).first()
        if merchant is None:
            return Response({"detail": "Marchand introuvable."}, status=404)
        payments = Transaction.objects.filter(
            kind=Transaction.Kind.QR_PAYMENT,
            recipient_name=merchant.business_name,
        ).order_by("-created_at")
        return Response(
            {
                "id": merchant.pk,
                "business_name": merchant.business_name,
                "owner": merchant.owner.username,
                "registration_number": merchant.registration_number,
                "phone": merchant.phone,
                "address": merchant.address,
                "is_active": merchant.is_active,
                "qr_code": merchant.qr_code,
                "payments": list(
                    payments.values(
                        "id", "amount", "currency", "reference", "status",
                        "created_at",
                    )[:100]
                ),
            }
        )

    def patch(self, request, pk):
        merchant = Merchant.objects.filter(pk=pk).first()
        if merchant is None:
            return Response({"detail": "Marchand introuvable."}, status=404)
        active = request.data.get("is_active")
        if not isinstance(active, bool):
            return Response(
                {"is_active": "Une valeur booléenne est requise."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        return self._set_merchant_active(request, merchant, active)

    @transaction.atomic
    def _set_merchant_active(self, request, merchant, active):
        merchant.is_active = active
        merchant.save(update_fields=["is_active"])
        AuditLog.objects.create(
            actor=request.user,
            action="merchant_status_changed",
            object_type="Merchant",
            object_id=str(merchant.pk),
            detail={"is_active": active},
        )
        return Response({"id": merchant.pk, "is_active": merchant.is_active})


class AdminFinanceView(APIView):
    permission_classes = [IsAuthenticated, IsAdminRole]

    def get(self, request):
        wallets = DemoWallet.objects.select_related("owner").order_by("-created_at")
        accounts = LinkedAccount.objects.select_related(
            "owner", "institution"
        ).order_by("-created_at")
        transactions = Transaction.objects.select_related("owner").order_by(
            "-created_at"
        )
        return Response(
            {
                "wallets": [
                    {
                        "id": item.pk,
                        "owner": item.owner.username,
                        "balance": str(item.balance),
                        "currency": item.currency,
                        "created_at": item.created_at,
                    }
                    for item in wallets[:200]
                ],
                "accounts": [
                    {
                        "id": item.pk,
                        "owner": item.owner.username,
                        "institution": item.institution.name,
                        "masked_account_number": (
                            "*" * max(0, len(item.account_number) - 4)
                            + item.account_number[-4:]
                        ),
                        "account_type": item.account_type,
                        "balance": str(item.balance),
                        "currency": item.currency,
                        "is_active": item.is_active,
                    }
                    for item in accounts[:200]
                ],
                "transactions": [
                    {
                        "id": item.pk,
                        "owner": item.owner.username,
                        "kind": item.kind,
                        "status": item.status,
                        "amount": str(item.amount),
                        "fee": str(item.fee),
                        "currency": item.currency,
                        "reference": item.reference,
                        "note": item.note,
                        "created_at": item.created_at,
                    }
                    for item in transactions[:200]
                ],
            }
        )


class AdminAdjustmentSerializer(serializers.Serializer):
    wallet_id = serializers.IntegerField()
    amount = serializers.DecimalField(max_digits=18, decimal_places=2)
    note = serializers.CharField(max_length=255)

    def validate_amount(self, amount):
        if not amount.is_finite() or amount == 0:
            raise serializers.ValidationError(
                "Le montant doit être fini et non nul."
            )
        return amount


class AdminAdjustmentView(APIView):
    permission_classes = [IsAuthenticated, IsAdminRole]

    def post(self, request):
        serializer = AdminAdjustmentSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        values = serializer.validated_data
        with transaction.atomic():
            wallet = DemoWallet.objects.select_for_update().filter(
                pk=values["wallet_id"]
            ).first()
            if wallet is None:
                return Response({"detail": "Portefeuille introuvable."}, status=404)
            new_balance = wallet.balance + values["amount"]
            if new_balance < 0:
                return Response(
                    {"detail": "Le solde ne peut pas devenir négatif."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            amount = abs(values["amount"])
            item = Transaction.objects.create(
                owner=wallet.owner,
                kind=Transaction.Kind.REWARD,
                amount=amount,
                currency=wallet.currency,
                reference=f"ADJ-{uuid4().hex[:16].upper()}",
                note=values["note"],
            )
            ledger_values = {
                "transaction": item,
                "amount": amount,
                "currency": wallet.currency,
            }
            if values["amount"] > 0:
                ledger_values.update(
                    source_code="ADMIN_ADJUSTMENT",
                    destination_wallet=wallet,
                )
            else:
                ledger_values.update(
                    source_wallet=wallet,
                    destination_code="ADMIN_ADJUSTMENT",
                )
            LedgerEntry.objects.create(**ledger_values)
            wallet.balance = new_balance
            wallet.save(update_fields=["balance"])
            category = "demo_credit" if values["amount"] > 0 else "demo_debit"
            title = "Crédit fictif effectué" if values["amount"] > 0 else "Débit fictif effectué"
            create_transaction_notification(
                recipient=wallet.owner,
                transaction=item,
                category=category,
                title=title,
                message=(
                    f"{amount} {wallet.currency} ont été "
                    f"{'crédités sur' if values['amount'] > 0 else 'débités du'} portefeuille de démonstration. "
                    f"Nouveau solde : {wallet.balance} {wallet.currency}. "
                    f"Référence : {item.reference}. Statut : Réussi."
                ),
                details=transaction_details(
                    item,
                    {
                        "new_balance": str(wallet.balance),
                        "demo_only": True,
                        "note": values["note"],
                    },
                ),
            )
            AuditLog.objects.create(
                actor=request.user,
                action="demo_wallet_adjusted",
                object_type="DemoWallet",
                object_id=str(wallet.pk),
                detail={
                    "amount": str(values["amount"]),
                    "currency": wallet.currency,
                    "transaction_reference": item.reference,
                    "note": values["note"],
                },
            )
        return Response(
            {
                "detail": "Ajustement fictif audité.",
                "reference": item.reference,
                "balance": str(wallet.balance),
                "demo": True,
            },
            status=status.HTTP_201_CREATED,
        )


class AdminInstitutionListView(APIView):
    permission_classes = [IsAuthenticated, IsAdminRole]

    def get(self, request):
        return Response(
            InstitutionSerializer(Institution.objects.all(), many=True).data
        )

    def post(self, request):
        return self._create_institution(request)

    @transaction.atomic
    def _create_institution(self, request):
        serializer = InstitutionSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        institution = serializer.save()
        self._log(request, "institution_created", institution)
        return Response(
            InstitutionSerializer(institution).data,
            status=status.HTTP_201_CREATED,
        )

    @staticmethod
    def _log(request, action, institution):
        AuditLog.objects.create(
            actor=request.user,
            action=action,
            object_type="Institution",
            object_id=str(institution.pk),
        )


class AdminInstitutionDetailView(APIView):
    permission_classes = [IsAuthenticated, IsAdminRole]

    def patch(self, request, pk):
        institution = Institution.objects.filter(pk=pk).first()
        if institution is None:
            return Response({"detail": "Institution introuvable."}, status=404)
        return self._update_institution(request, institution)

    @transaction.atomic
    def _update_institution(self, request, institution):
        serializer = InstitutionSerializer(
            institution, data=request.data, partial=True
        )
        serializer.is_valid(raise_exception=True)
        institution = serializer.save()
        AuditLog.objects.create(
            actor=request.user,
            action="institution_updated",
            object_type="Institution",
            object_id=str(institution.pk),
        )
        return Response(InstitutionSerializer(institution).data)


class AdminSupportView(APIView):
    permission_classes = [IsAuthenticated, IsAdminRole]

    def get(self, request):
        items = SupportRequest.objects.select_related("requester").prefetch_related(
            "messages"
        )
        return Response(
            [
                {
                    "id": item.pk,
                    "requester": item.requester.username,
                    "subject": item.subject,
                    "message": item.message,
                    "status": item.status,
                    "created_at": item.created_at,
                    "replies": [
                        {
                            "author": reply.author.username,
                            "body": reply.body,
                            "created_at": reply.created_at,
                        }
                        for reply in item.messages.select_related("author").all()
                    ],
                }
                for item in items[:200]
            ]
        )

    def patch(self, request):
        try:
            request_id = int(request.data.get("id"))
        except (TypeError, ValueError):
            return Response({"id": "Identifiant de ticket invalide."}, status=400)
        state = request.data.get("status")
        if not isinstance(state, str) or state not in {
            "open",
            "in_progress",
            "closed",
        }:
            return Response({"status": "Statut invalide."}, status=400)
        item = SupportRequest.objects.filter(pk=request_id).first()
        if item is None:
            return Response({"detail": "Ticket introuvable."}, status=404)
        return self._update_ticket(request, item, state)

    @transaction.atomic
    def _update_ticket(self, request, item, state):
        item.status = state
        item.save(update_fields=["status"])
        body = str(request.data.get("reply", "")).strip()
        if body:
            SupportMessage.objects.create(
                request=item,
                author=request.user,
                body=body[:5000],
            )
        AuditLog.objects.create(
            actor=request.user,
            action="support_ticket_updated",
            object_type="SupportRequest",
            object_id=str(item.pk),
            detail={"status": state, "replied": bool(body)},
        )
        return Response({"id": item.pk, "status": item.status})


class AdminNotificationView(APIView):
    permission_classes = [IsAuthenticated, IsAdminRole]

    def get(self, request):
        items = Notification.objects.select_related("recipient").order_by(
            "-created_at"
        )[:200]
        return Response(
            [
                {
                    "id": item.pk,
                    "recipient": item.recipient.username,
                    "title": item.title,
                    "message": item.message,
                    "is_read": item.is_read,
                    "created_at": item.created_at,
                }
                for item in items
            ]
        )

    def post(self, request):
        try:
            user_id = int(request.data.get("user_id"))
        except (TypeError, ValueError):
            return Response(
                {"user_id": "Un identifiant utilisateur valide est requis."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        title = request.data.get("title")
        message = request.data.get("message")
        title = title.strip() if isinstance(title, str) else ""
        message = message.strip() if isinstance(message, str) else ""
        user = get_user_model().objects.filter(pk=user_id).first()
        if user is None or not title or not message:
            return Response(
                {"detail": "Destinataire, titre et message sont requis."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        return self._create_notification(request, user, title, message)

    @transaction.atomic
    def _create_notification(self, request, user, title, message):
        item = Notification.objects.create(
            recipient=user,
            title=title[:150],
            message=message,
        )
        AuditLog.objects.create(
            actor=request.user,
            action="notification_sent",
            object_type="Notification",
            object_id=str(item.pk),
            detail={"recipient_id": user.pk},
        )
        return Response({"id": item.pk}, status=status.HTTP_201_CREATED)


class AdminAuditView(APIView):
    permission_classes = [IsAuthenticated, IsAdminRole]

    def get(self, request):
        items = AuditLog.objects.select_related("actor").order_by("-created_at")[:200]
        return Response(
            [
                {
                    "id": item.pk,
                    "actor": item.actor.username if item.actor else None,
                    "action": item.action,
                    "object_type": item.object_type,
                    "object_id": item.object_id,
                    "detail": item.detail,
                    "created_at": item.created_at,
                }
                for item in items
            ]
        )


class AdminSettingsView(APIView):
    permission_classes = [IsAuthenticated, IsAdminRole]

    def get(self, request):
        return Response(
            {
                "mode": "DEMO",
                "currency": "MGA",
                "external_transfer_fee": str(settings.DEMO_EXTERNAL_TRANSFER_FEE),
                "management": (
                    "Les paramètres et secrets de déploiement sont gérés "
                    "par variables d’environnement."
                ),
            }
        )
