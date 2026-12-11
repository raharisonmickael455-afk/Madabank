from django.contrib.auth import get_user_model
from django.db.models.signals import post_save
from django.dispatch import receiver

from apps.loyalty.models import LoyaltyProfile
from .models import Profile


@receiver(post_save, sender=get_user_model())
def create_profiles(sender, instance, created, **kwargs):
    if created:
        Profile.objects.create(
            user=instance,
            first_name=instance.first_name,
            last_name=instance.last_name,
        )
        LoyaltyProfile.objects.create(user=instance)
