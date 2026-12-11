from decimal import Decimal, InvalidOperation
from uuid import uuid4

from django.db import IntegrityError, transaction
from rest_framework import status
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.banking.models import LinkedAccount
from apps.accounts.permissions import IsClientRole
from apps.merchants.models import Merchant
from apps.notifications.models import Notification
from apps.notifications.services import create_transaction_notification, mask_account_number, transaction_details
from apps.transactions.models import IdempotencyRecord, LedgerEntry, Transaction


class QRResolveView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request, code):
        merchant = Merchant.objects.filter(qr_code=code, is_active=True).first()
        if not merchant:
            return Response({"detail": "QR marchand introuvable."}, status=status.HTTP_404_NOT_FOUND)
        return Response({"qr_code": merchant.qr_code, "merchant_name": merchant.business_name})


class QRPaymentView(APIView):
    permission_classes = [IsClientRole]

    def post(self, request):
        merchant = Merchant.objects.filter(qr_code=request.data.get("qr_code"), is_active=True).first()
        if not merchant:
            return Response({"detail": "QR marchand introuvable."}, status=status.HTTP_400_BAD_REQUEST)
        try:
            amount = Decimal(str(request.data.get("amount", "")))
        except (InvalidOperation, ValueError):
            return Response({"detail": "Montant invalide."}, status=status.HTTP_400_BAD_REQUEST)
        if not amount.is_finite() or amount <= 0:
            return Response({"detail": "Le montant doit etre superieur a zero."}, status=status.HTTP_400_BAD_REQUEST)
        idem = str(request.data.get("idempotency_key", "")).strip()
        if not idem or len(idem) > 100:
            return Response({"detail": "Une clé d’idempotence valide est requise."}, status=status.HTTP_400_BAD_REQUEST)
        existing = IdempotencyRecord.objects.select_related("transaction").filter(owner=request.user, key=idem).first()
        if existing and existing.transaction_id:
            return Response({"detail": "Paiement deja traite.", "reference": existing.transaction.reference})
        try:
            with transaction.atomic():
                source = LinkedAccount.objects.select_for_update().get(pk=request.data.get("source_account"), owner=request.user, is_active=True)
                if source.balance < amount:
                    return Response({"detail": "Solde insuffisant."}, status=status.HTTP_400_BAD_REQUEST)
                idempotency_record = IdempotencyRecord.objects.create(owner=request.user, key=idem)
                source.balance -= amount
                source.save(update_fields=["balance"])
                payment = Transaction.objects.create(
                    owner=request.user, source_account=source, kind=Transaction.Kind.QR_PAYMENT,
                    amount=amount, currency=source.currency, recipient_name=merchant.business_name,
                    reference=f"QR-{uuid4().hex[:12].upper()}", idempotency_key=idem,
                )
                idempotency_record.transaction = payment
                idempotency_record.save(update_fields=["transaction"])
                LedgerEntry.objects.create(
                    transaction=payment,
                    source_account=source,
                    destination_code=f"SIMULATED_MERCHANT:{merchant.pk}",
                    amount=amount,
                    currency=source.currency,
                )
                details = transaction_details(
                    payment,
                    {
                        "merchant_name": merchant.business_name,
                        "source_institution": source.institution.name,
                        "source_account": mask_account_number(source.account_number),
                        "remaining_balance": str(source.balance),
                    },
                )
                create_transaction_notification(
                    recipient=request.user,
                    transaction=payment,
                    category="qr_payment",
                    title="Paiement QR confirmé",
                    message=(
                        f"Paiement QR simulé de {amount} {source.currency} à {merchant.business_name}. "
                        f"Solde restant : {source.balance} {source.currency}. "
                        f"Référence : {payment.reference}. Statut : Réussi."
                    ),
                    details=details,
                )
        except LinkedAccount.DoesNotExist:
            return Response({"detail": "Compte source invalide."}, status=status.HTTP_400_BAD_REQUEST)
        except IntegrityError:
            existing = IdempotencyRecord.objects.select_related("transaction").filter(owner=request.user, key=idem).first()
            if existing and existing.transaction_id:
                return Response({"detail": "Paiement deja traite.", "reference": existing.transaction.reference})
            raise
        return Response({"detail": "Paiement QR simule termine.", "reference": payment.reference}, status=status.HTTP_201_CREATED)
