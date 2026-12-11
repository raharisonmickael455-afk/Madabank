from django.conf import settings
from django.db import models
from django.db.models import Q


class Profile(models.Model):
    class Role(models.TextChoices):
        CLIENT = "client", "Client"
        ADMIN = "admin", "Administrateur"

    user = models.OneToOneField(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="profile")
    phone = models.CharField(max_length=20, blank=True)
    role = models.CharField(max_length=20, choices=Role.choices, default=Role.CLIENT)
    business_admin_key = models.PositiveSmallIntegerField(null=True, blank=True, unique=True)
    first_name = models.CharField(max_length=100, blank=True)
    last_name = models.CharField(max_length=100, blank=True)
    address = models.CharField(max_length=255, blank=True)
    avatar = models.ImageField(upload_to="avatars/", blank=True, null=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.CheckConstraint(
                condition=(
                    Q(role="admin", business_admin_key=1)
                    | (~Q(role="admin") & Q(business_admin_key__isnull=True))
                ),
                name="profile_business_admin_key_matches_role",
            ),
        ]

    def save(self, *args, **kwargs):
        self.business_admin_key = 1 if self.role == self.Role.ADMIN else None
        super().save(*args, **kwargs)

    def __str__(self):
        return f"Profil de {self.user.username}"

# Create your models here.
