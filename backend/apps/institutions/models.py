from django.db import models


class Institution(models.Model):
    class Category(models.TextChoices):
        BANK = "bank", "Banque"
        MICROFINANCE = "microfinance", "Microfinance"
        MOBILE_MONEY = "mobile_money", "Mobile Money"

    name = models.CharField(max_length=150)
    short_name = models.CharField(max_length=50)
    category = models.CharField(max_length=20, choices=Category.choices)
    description = models.TextField(blank=True)
    website = models.URLField(blank=True)
    logo = models.CharField(max_length=255, blank=True)
    is_active = models.BooleanField(default=True)
    is_official_logo_verified = models.BooleanField(default=False)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["category", "name"]
        indexes = [models.Index(fields=["category", "is_active"])]

    def __str__(self):
        return self.name

# Create your models here.
