from decimal import Decimal
from uuid import uuid4

from django.db import transaction

from apps.audit.models import AuditLog
from apps.notifications.models import Notification
from apps.notifications.services import create_transaction_notification, transaction_details
from apps.transactions.models import LedgerEntry, Transaction
from .models import DemoWallet


INITIAL_DEMO_BONUS = Decimal("500000.00")


@transaction.atomic
def ensure_demo_wallet(user):
    if user.profile.role != "client":
        raise ValueError("Le portefeuille de démonstration est réservé aux clients.")

    wallet, created = DemoWallet.objects.get_or_create(
        owner=user,
        defaults={"currency": "MGA", "balance": Decimal("0.00")},
    )
    if not created:
        return wallet

    bonus = Transaction.objects.create(
        owner=user,
        kind=Transaction.Kind.DEMO_CREDIT,
        amount=INITIAL_DEMO_BONUS,
        currency=wallet.currency,
        reference=f"DEMO-{uuid4().hex[:16].upper()}",
        note="BONUS INITIAL DE DÉMONSTRATION",
    )
    LedgerEntry.objects.create(
        transaction=bonus,
        source_code="DEMO_BONUS_POOL",
        destination_wallet=wallet,
        amount=INITIAL_DEMO_BONUS,
        currency=wallet.currency,
    )
    wallet.balance = INITIAL_DEMO_BONUS
    wallet.save(update_fields=["balance"])
    AuditLog.objects.create(
        actor=user,
        action="demo_bonus_credited",
        object_type="DemoWallet",
        object_id=str(wallet.pk),
        detail={
            "amount": str(INITIAL_DEMO_BONUS),
            "currency": wallet.currency,
            "reference": bonus.reference,
            "demo_only": True,
        },
    )
    create_transaction_notification(
        recipient=user,
        transaction=bonus,
        category="demo_credit",
        title="Crédit initial de démonstration",
        message=(
            "500 000 MGA fictifs ont été ajoutés à votre portefeuille de démonstration. "
            f"Nouveau solde : {wallet.balance} MGA. "
            f"Référence : {bonus.reference}. Statut : Réussi."
        ),
        details=transaction_details(
            bonus,
            {"new_balance": str(wallet.balance), "demo_only": True},
        ),
    )
    return wallet
