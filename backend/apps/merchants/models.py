from django.conf import settings
from django.db import models


class Merchant(models.Model):
    owner = models.OneToOneField(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="merchant_profile")
    business_name = models.CharField(max_length=150)
    registration_number = models.CharField(max_length=100, blank=True)
    phone = models.CharField(max_length=20)
    address = models.CharField(max_length=255, blank=True)
    is_active = models.BooleanField(default=True)
    qr_code = models.CharField(max_length=100, unique=True)
    created_at = models.DateTimeField(auto_now_add=True)

# Create your models here.
