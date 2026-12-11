import os

from django.contrib.auth import get_user_model
from django.contrib.auth.password_validation import validate_password
from django.contrib.auth.models import Permission
from django.core.exceptions import ValidationError
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction

from apps.accounts.models import Profile
from apps.loyalty.models import LoyaltyProfile


PERMISSION_CODENAMES = (
    ("auth", "view_user"),
    ("auth", "change_user"),
    ("accounts", "view_profile"),
    ("accounts", "change_profile"),
    ("institutions", "view_institution"),
    ("institutions", "add_institution"),
    ("institutions", "change_institution"),
    ("banking", "view_linkedaccount"),
    ("banking", "change_linkedaccount"),
    ("banking", "view_demowallet"),
    ("transactions", "view_transaction"),
    ("transactions", "view_ledgerentry"),
    ("merchants", "view_merchant"),
    ("merchants", "change_merchant"),
    ("beneficiaries", "view_beneficiary"),
    ("notifications", "view_notification"),
    ("support", "view_supportrequest"),
    ("support", "change_supportrequest"),
    ("support", "view_supportmessage"),
    ("audit", "view_auditlog"),
)


class Command(BaseCommand):
    help = "Crée ou conserve l’unique administrateur métier MadaBank."

    def handle(self, *args, **options):
        User = get_user_model()
        username = os.environ.get("MADABANK_ADMIN_USERNAME", "").strip()
        email = os.environ.get("MADABANK_ADMIN_EMAIL", "").strip()
        password = os.environ.get("MADABANK_ADMIN_PASSWORD", "")
        permissions = []
        missing = []
        for app_label, codename in PERMISSION_CODENAMES:
            permission = Permission.objects.filter(
                content_type__app_label=app_label,
                codename=codename,
            ).first()
            if permission is None:
                missing.append(f"{app_label}.{codename}")
            else:
                permissions.append(permission)
        if missing:
            raise CommandError(
                "Permissions manquantes ; appliquez les migrations : "
                + ", ".join(missing)
            )

        admins = list(
            Profile.objects.filter(role=Profile.Role.ADMIN)
            .select_related("user")
            .order_by("pk")
        )
        if len(admins) > 1:
            raise CommandError("Plusieurs administrateurs métier existent déjà.")

        if admins and (not username or not email):
            raise CommandError(
                "Définissez MADABANK_ADMIN_USERNAME et MADABANK_ADMIN_EMAIL "
                "pour vérifier l’administrateur existant."
            )
        if not admins:
            if not username or not email or not password:
                raise CommandError(
                    "Définissez MADABANK_ADMIN_USERNAME, MADABANK_ADMIN_EMAIL et "
                    "MADABANK_ADMIN_PASSWORD avant de créer l’administrateur."
                )
            if User.objects.filter(username__iexact=username).exists():
                raise CommandError(
                    "MADABANK_ADMIN_USERNAME correspond déjà à un compte existant."
                )
            if User.objects.filter(email__iexact=email).exists():
                raise CommandError("Cette adresse e-mail est déjà utilisée.")
            try:
                validate_password(password, user=User(username=username, email=email))
            except ValidationError as exc:
                raise CommandError("; ".join(exc.messages)) from exc

        with transaction.atomic():
            if admins:
                profile = admins[0]
                user = profile.user
                if user.username != username or user.email.casefold() != email.casefold():
                    raise CommandError(
                        "L’administrateur métier existant ne correspond pas à "
                        "l’identifiant ou à l’adresse configurés."
                    )
                if not user.is_active:
                    raise CommandError(
                        "L’administrateur métier existant est inactif ; "
                        "vérifiez son état avant toute modification."
                    )
                if user.is_superuser:
                    raise CommandError(
                        "Le compte métier existant est un superutilisateur technique."
                    )
                created = False
            else:
                user = User.objects.create_user(
                    username=username,
                    email=email,
                    password=password,
                    is_staff=True,
                )
                profile = user.profile
                profile.role = Profile.Role.ADMIN
                profile.save(update_fields=["role", "business_admin_key"])
                LoyaltyProfile.objects.filter(user=user).delete()
                created = True
            user.is_staff = True
            user.save(update_fields=["is_staff"])
            user.user_permissions.set(permissions)
        action = "créé" if created else "conservé"
        self.stdout.write(
            self.style.SUCCESS(
                f"Administrateur métier {action} ; permissions explicites configurées."
            )
        )
