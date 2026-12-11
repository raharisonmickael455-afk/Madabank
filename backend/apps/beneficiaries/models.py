from django.conf import settings
from django.db import models

from apps.institutions.models import Institution


class Beneficiary(models.Model):
    owner = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="beneficiaries")
    name = models.CharField(max_length=150)
    institution = models.ForeignKey(Institution, on_delete=models.PROTECT)
    account_number = models.CharField(max_length=100)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["name"]
        constraints = [
            models.UniqueConstraint(fields=["owner", "institution", "account_number"], name="unique_owner_beneficiary")
        ]

# Create your models here.
