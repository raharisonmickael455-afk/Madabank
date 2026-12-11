import uuid

from django.conf import settings
from django.db import models


class LoyaltyRule(models.Model):
    code = models.CharField(max_length=50, unique=True)
    name = models.CharField(max_length=150)
    points = models.PositiveIntegerField(default=0)
    is_active = models.BooleanField(default=True)


class LoyaltyProfile(models.Model):
    user = models.OneToOneField(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="loyalty")
    points = models.PositiveIntegerField(default=0)
    level = models.PositiveSmallIntegerField(default=1)

    def add_points(self, amount):
        self.points = min(self.points + amount, 10000)
        self.level = min(100, 1 + (self.points // 100))
        self.save(update_fields=["points", "level"])


class PointHistory(models.Model):
    profile = models.ForeignKey(LoyaltyProfile, on_delete=models.CASCADE, related_name="history")
    rule = models.ForeignKey(LoyaltyRule, null=True, blank=True, on_delete=models.SET_NULL)
    points = models.IntegerField()
    reason = models.CharField(max_length=255)
    created_at = models.DateTimeField(auto_now_add=True)


class LoyaltyReward(models.Model):
    profile = models.ForeignKey(LoyaltyProfile, on_delete=models.CASCADE, related_name="rewards")
    code = models.CharField(max_length=100, unique=True, default=uuid.uuid4)
    amount_ariary = models.DecimalField(max_digits=12, decimal_places=2, default=10000)
    status = models.CharField(max_length=20, choices=[("simulated", "Simulee"), ("claimed", "Clamee")], default="simulated")
    created_at = models.DateTimeField(auto_now_add=True)

# Create your models here.
