from django.conf import settings
from django.db import models

from apps.institutions.models import Institution


class LinkedAccount(models.Model):
    class AccountType(models.TextChoices):
        CHECKING = "checking", "Compte courant"
        SAVINGS = "savings", "Compte epargne"
        BUSINESS = "business", "Compte professionnel"
        WALLET = "wallet", "Portefeuille"

    owner = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="linked_accounts")
    institution = models.ForeignKey(Institution, on_delete=models.PROTECT, related_name="linked_accounts")
    holder_name = models.CharField(max_length=150)
    account_number = models.CharField(max_length=100)
    account_type = models.CharField(max_length=20, choices=AccountType.choices)
    currency = models.CharField(max_length=10, default="MGA")
    balance = models.DecimalField(max_digits=18, decimal_places=2, default=0)
    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-created_at"]
        indexes = [
            models.Index(fields=["owner", "is_active"]),
            models.Index(fields=["institution", "owner"]),
            models.Index(
                fields=["account_number", "is_active"],
                name="bank_account_lookup_idx",
            ),
        ]

    def __str__(self):
        return f"{self.holder_name} - {self.institution.name}"


class DemoWallet(models.Model):
    owner = models.OneToOneField(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="demo_wallet",
    )
    currency = models.CharField(max_length=10, default="MGA")
    balance = models.DecimalField(max_digits=18, decimal_places=2, default=0)
    created_at = models.DateTimeField(auto_now_add=True)

    def __str__(self):
        return f"Portefeuille de démonstration de {self.owner.username}"

# Create your models here.
