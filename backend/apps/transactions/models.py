from django.conf import settings
from django.db import models
from django.db.models import Q

from apps.banking.models import LinkedAccount


class Transaction(models.Model):
    class Kind(models.TextChoices):
        INTERNAL = "internal", "Virement interne"
        EXTERNAL = "external", "Virement externe simule"
        QR_PAYMENT = "qr_payment", "Paiement QR simule"
        REWARD = "reward", "Recompense fidelite"
        INITIAL = "initial", "Solde initial"
        DEMO_CREDIT = "demo_credit", "Bonus initial de démonstration"

    class Status(models.TextChoices):
        PENDING = "pending", "En attente"
        COMPLETED = "completed", "Terminee"
        FAILED = "failed", "Echouee"
        CANCELLED = "cancelled", "Annulee"

    owner = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="transactions")
    source_account = models.ForeignKey(LinkedAccount, null=True, blank=True, on_delete=models.SET_NULL, related_name="outgoing_transactions")
    destination_account = models.ForeignKey(LinkedAccount, null=True, blank=True, on_delete=models.SET_NULL, related_name="incoming_transactions")
    kind = models.CharField(max_length=20, choices=Kind.choices)
    status = models.CharField(max_length=20, choices=Status.choices, default=Status.COMPLETED)
    amount = models.DecimalField(max_digits=18, decimal_places=2)
    fee = models.DecimalField(max_digits=18, decimal_places=2, default=0)
    currency = models.CharField(max_length=10, default="MGA")
    reference = models.CharField(max_length=100, unique=True)
    recipient_name = models.CharField(max_length=150, blank=True)
    recipient_account_number = models.CharField(max_length=100, blank=True)
    recipient_institution_name = models.CharField(max_length=150, blank=True)
    note = models.CharField(max_length=255, blank=True)
    idempotency_key = models.CharField(max_length=100, blank=True, db_index=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-created_at"]
        indexes = [
            models.Index(fields=["owner", "-created_at"]),
            models.Index(fields=["kind", "status"]),
        ]


class LedgerEntry(models.Model):
    transaction = models.OneToOneField(
        Transaction,
        on_delete=models.PROTECT,
        related_name="ledger_entry",
    )
    source_account = models.ForeignKey(
        "banking.LinkedAccount",
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="ledger_outgoing",
    )
    destination_account = models.ForeignKey(
        "banking.LinkedAccount",
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="ledger_incoming",
    )
    source_wallet = models.ForeignKey(
        "banking.DemoWallet",
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="ledger_outgoing",
    )
    destination_wallet = models.ForeignKey(
        "banking.DemoWallet",
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="ledger_incoming",
    )
    source_code = models.CharField(max_length=64, blank=True)
    destination_code = models.CharField(max_length=64, blank=True)
    amount = models.DecimalField(max_digits=18, decimal_places=2)
    currency = models.CharField(max_length=10, default="MGA")
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-created_at"]
        constraints = [
            models.CheckConstraint(
                condition=Q(amount__gt=0),
                name="ledger_entry_amount_positive",
            ),
            models.CheckConstraint(
                condition=(
                    Q(source_account__isnull=False, source_wallet__isnull=True, source_code="")
                    | Q(source_account__isnull=True, source_wallet__isnull=False, source_code="")
                    | Q(source_account__isnull=True, source_wallet__isnull=True) & ~Q(source_code="")
                ),
                name="ledger_entry_one_source",
            ),
            models.CheckConstraint(
                condition=(
                    Q(destination_account__isnull=False, destination_wallet__isnull=True, destination_code="")
                    | Q(destination_account__isnull=True, destination_wallet__isnull=False, destination_code="")
                    | Q(destination_account__isnull=True, destination_wallet__isnull=True) & ~Q(destination_code="")
                ),
                name="ledger_entry_one_destination",
            ),
        ]

    def save(self, *args, **kwargs):
        if self.pk:
            raise ValueError("Les écritures du ledger sont immuables.")
        source_count = sum(bool(value) for value in (self.source_account_id, self.source_wallet_id, self.source_code))
        destination_count = sum(bool(value) for value in (self.destination_account_id, self.destination_wallet_id, self.destination_code))
        if source_count != 1 or destination_count != 1 or self.amount <= 0:
            raise ValueError("Une écriture doit avoir une source, une destination et un montant positif.")
        return super().save(*args, **kwargs)

    def delete(self, *args, **kwargs):
        raise ValueError("Les écritures du ledger sont immuables.")


class IdempotencyRecord(models.Model):
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="idempotency_records",
    )
    key = models.CharField(max_length=100)
    transaction = models.OneToOneField(
        Transaction,
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="idempotency_record",
    )
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["owner", "key"],
                name="unique_owner_idempotency_key",
            ),
        ]

# Create your models here.
