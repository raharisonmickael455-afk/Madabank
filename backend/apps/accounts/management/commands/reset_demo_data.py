from pathlib import Path

from django.contrib.auth import get_user_model
from django.contrib.admin.models import LogEntry
from django.contrib.sessions.models import Session
from django.core.management import call_command
from django.core.management.base import BaseCommand, CommandError
from django.db import connection, transaction
from django.db.models import Q
from django.utils import timezone

from apps.accounts.models import Profile
from apps.audit.models import AuditLog
from apps.banking.models import DemoWallet, LinkedAccount
from apps.beneficiaries.models import Beneficiary
from apps.loyalty.models import LoyaltyProfile, LoyaltyReward, PointHistory
from apps.merchants.models import Merchant
from apps.notifications.models import Notification
from apps.support.models import SupportMessage, SupportRequest
from apps.transactions.models import IdempotencyRecord, LedgerEntry, Transaction
from rest_framework_simplejwt.token_blacklist.models import (
    BlacklistedToken,
    OutstandingToken,
)


class Command(BaseCommand):
    help = "Sauvegarde puis supprime les comptes de démonstration explicitement sélectionnés."

    def add_arguments(self, parser):
        parser.add_argument(
            "--user-id",
            action="append",
            type=int,
            dest="user_ids",
            help="ID de compte explicitement sélectionné (option répétable).",
        )
        parser.add_argument(
            "--confirm-database",
            help="Confirmation supplémentaire du nom de la base ciblée.",
        )
        parser.add_argument(
            "--backup-dir",
            help="Répertoire de sauvegarde (par défaut : backend/backups).",
        )

    def handle(self, *args, **options):
        database_name = str(connection.settings_dict["NAME"])
        database_label = Path(database_name).name
        self.stdout.write(f"Base cible : {connection.vendor} / {database_label}")
        expected_database = (
            connection.vendor == "mysql" and database_label.lower() == "madabank"
        )
        if not expected_database and (
            options["confirm_database"] != database_label
        ):
            raise CommandError(
                "Base inattendue. Relancez avec --confirm-database "
                f"{database_label} après vérification."
            )
        if options["confirm_database"] and options["confirm_database"] != database_label:
            raise CommandError("Le nom fourni ne correspond pas à la base cible.")

        candidates = self._eligible_users()
        selected_ids = options["user_ids"]
        if selected_ids is None:
            if not self.stdin.isatty():
                raise CommandError(
                    "En mode non interactif, fournissez un ou plusieurs --user-id."
                )
            self.stdout.write("Comptes non privilégiés disponibles :")
            for user in candidates:
                self.stdout.write(
                    f"  ID {user.pk} | {user.username} | {user.profile.role}"
                )
            selected = input(
                "IDs exacts à nettoyer (séparés par des virgules ; vide pour annuler) : "
            ).strip()
            if not selected:
                self.stdout.write("Nettoyage annulé.")
                return
            try:
                selected_ids = [int(value.strip()) for value in selected.split(",")]
            except ValueError as exc:
                raise CommandError("La liste d’IDs est invalide.") from exc

        users = self._validate_users(selected_ids)
        counts = self._related_counts(users)
        self.stdout.write("Lignes qui seront supprimées :")
        for label, count in counts.items():
            self.stdout.write(f"  {label}: {count}")
        self.stdout.write(
            "Institutions, permissions, configurations, migrations et autres "
            "données globales seront conservées."
        )

        backup_dir = Path(
            options["backup_dir"]
            or (Path(__file__).resolve().parents[4] / "backups")
        )
        backup_dir.mkdir(parents=True, exist_ok=True)
        backup_path = backup_dir / (
            f"madabank_before_demo_reset_{timezone.now():%Y%m%d_%H%M%S}.json"
        )
        call_command(
            "dumpdata",
            natural_foreign=True,
            natural_primary=True,
            indent=2,
            output=str(backup_path),
        )
        self.stdout.write(f"Sauvegarde créée : {backup_path}")

        expected = f"DELETE DEMO DATA FROM {database_label}"
        confirmation = input(f"Tapez exactement « {expected} » pour continuer : ")
        if confirmation != expected:
            self.stdout.write(
                "Confirmation incorrecte ; aucune donnée supprimée. "
                f"La sauvegarde est conservée : {backup_path}"
            )
            return

        deleted_counts = self._delete_users(users)
        self.stdout.write("Enregistrements supprimés :")
        for label, count in deleted_counts.items():
            self.stdout.write(f"  {label}: {count}")
        self.stdout.write("Institutions et structures conservées.")

    def _eligible_users(self):
        User = get_user_model()
        return list(
            User.objects.filter(profile__role__in=(
                Profile.Role.CLIENT,
                Profile.Role.ADMIN,
            ))
            .exclude(is_superuser=True)
            .exclude(Q(is_staff=True) & ~Q(profile__role=Profile.Role.ADMIN))
            .select_related("profile")
            .order_by("pk")
        )

    def _validate_users(self, user_ids):
        if not user_ids or len(set(user_ids)) != len(user_ids):
            raise CommandError("Sélectionnez un ou plusieurs IDs distincts.")
        users = {
            user.pk: user
            for user in self._eligible_users()
            if user.pk in user_ids
        }
        missing = sorted(set(user_ids) - users.keys())
        if missing:
            raise CommandError(
                "Compte absent ou protégé (superuser/compte technique) : "
                + ", ".join(map(str, missing))
            )
        return list(users.values())

    def _scope(self, users):
        user_ids = [user.pk for user in users]
        account_ids = list(
            LinkedAccount.objects.filter(owner_id__in=user_ids).values_list(
                "pk", flat=True
            )
        )
        wallet_ids = list(
            DemoWallet.objects.filter(owner_id__in=user_ids).values_list(
                "pk", flat=True
            )
        )
        related_entries = LedgerEntry.objects.filter(
            Q(source_account_id__in=account_ids)
            | Q(destination_account_id__in=account_ids)
            | Q(source_wallet_id__in=wallet_ids)
            | Q(destination_wallet_id__in=wallet_ids)
        )
        transaction_ids = set(
            Transaction.objects.filter(owner_id__in=user_ids).values_list(
                "pk", flat=True
            )
        )
        transaction_ids.update(
            related_entries.values_list("transaction_id", flat=True)
        )
        return user_ids, account_ids, wallet_ids, transaction_ids

    def _related_counts(self, users):
        user_ids, account_ids, wallet_ids, transaction_ids = self._scope(users)
        support_ids = list(
            SupportRequest.objects.filter(requester_id__in=user_ids).values_list(
                "pk", flat=True
            )
        )
        session_ids = self._session_ids(user_ids)
        User = get_user_model()
        return {
            "auth.User": len(user_ids),
            "auth.User.groups": User.groups.through.objects.filter(
                user_id__in=user_ids
            ).count(),
            "auth.User.user_permissions": User.user_permissions.through.objects.filter(
                user_id__in=user_ids
            ).count(),
            "admin.LogEntry": LogEntry.objects.filter(user_id__in=user_ids).count(),
            "accounts.Profile": Profile.objects.filter(user_id__in=user_ids).count(),
            "merchants.Merchant": Merchant.objects.filter(owner_id__in=user_ids).count(),
            "banking.LinkedAccount": len(account_ids),
            "banking.DemoWallet": len(wallet_ids),
            "transactions.Transaction": len(transaction_ids),
            "transactions.LedgerEntry": LedgerEntry.objects.filter(
                transaction_id__in=transaction_ids
            ).count(),
            "transactions.IdempotencyRecord": IdempotencyRecord.objects.filter(
                Q(owner_id__in=user_ids) | Q(transaction_id__in=transaction_ids)
            ).count(),
            "beneficiaries.Beneficiary": Beneficiary.objects.filter(
                owner_id__in=user_ids
            ).count(),
            "notifications.Notification": Notification.objects.filter(
                recipient_id__in=user_ids
            ).count(),
            "support.SupportRequest": len(support_ids),
            "support.SupportMessage": SupportMessage.objects.filter(
                Q(request_id__in=support_ids) | Q(author_id__in=user_ids)
            ).count(),
            "loyalty.LoyaltyProfile": LoyaltyProfile.objects.filter(
                user_id__in=user_ids
            ).count(),
            "loyalty.PointHistory": PointHistory.objects.filter(
                profile__user_id__in=user_ids
            ).count(),
            "loyalty.LoyaltyReward": LoyaltyReward.objects.filter(
                profile__user_id__in=user_ids
            ).count(),
            "audit.AuditLog": AuditLog.objects.filter(actor_id__in=user_ids).count(),
            "token_blacklist.OutstandingToken": OutstandingToken.objects.filter(
                user_id__in=user_ids
            ).count(),
            "token_blacklist.BlacklistedToken": BlacklistedToken.objects.filter(
                token__user_id__in=user_ids
            ).count(),
            "django_session": len(session_ids),
        }

    @staticmethod
    def _session_ids(user_ids):
        user_id_strings = {str(user_id) for user_id in user_ids}
        return [
            session.pk
            for session in Session.objects.all()
            if str(session.get_decoded().get("_auth_user_id", ""))
            in user_id_strings
        ]

    def _delete_users(self, users):
        user_ids, account_ids, wallet_ids, transaction_ids = self._scope(users)
        counts = self._related_counts(users)
        support_ids = list(
            SupportRequest.objects.filter(requester_id__in=user_ids).values_list(
                "pk", flat=True
            )
        )
        session_ids = self._session_ids(user_ids)
        with transaction.atomic():
            Session.objects.filter(pk__in=session_ids).delete()
            BlacklistedToken.objects.filter(
                token__user_id__in=user_ids
            ).delete()
            OutstandingToken.objects.filter(user_id__in=user_ids).delete()
            IdempotencyRecord.objects.filter(
                Q(owner_id__in=user_ids) | Q(transaction_id__in=transaction_ids)
            ).delete()
            LedgerEntry.objects.filter(transaction_id__in=transaction_ids).delete()
            Transaction.objects.filter(pk__in=transaction_ids).delete()
            SupportMessage.objects.filter(
                Q(request_id__in=support_ids) | Q(author_id__in=user_ids)
            ).delete()
            SupportRequest.objects.filter(pk__in=support_ids).delete()
            AuditLog.objects.filter(actor_id__in=user_ids).delete()
            Notification.objects.filter(recipient_id__in=user_ids).delete()
            Beneficiary.objects.filter(owner_id__in=user_ids).delete()
            LoyaltyProfile.objects.filter(user_id__in=user_ids).delete()
            LinkedAccount.objects.filter(pk__in=account_ids).delete()
            DemoWallet.objects.filter(pk__in=wallet_ids).delete()
            Merchant.objects.filter(owner_id__in=user_ids).delete()
            Profile.objects.filter(user_id__in=user_ids).delete()
            get_user_model().objects.filter(pk__in=user_ids).delete()
        return counts
