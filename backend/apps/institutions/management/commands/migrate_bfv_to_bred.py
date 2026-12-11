import json
from pathlib import Path

from django.core.management.base import BaseCommand, CommandError
from django.db import connection, transaction

from apps.institutions.models import Institution
from .setup_demo import BRED_LOGO, BRED_NAME, BRED_WEBSITE, LEGACY_BFV_NAMES

EXPECTED_INSTITUTION_ID = 2


class Command(BaseCommand):
    help = "Safely rename one legacy BFV institution row to BRED in-place."

    def add_arguments(self, parser):
        parser.add_argument("--institution-id", type=int, required=True)
        parser.add_argument(
            "--backup-file",
            required=True,
            help="Path to a non-empty database backup created before this command.",
        )

    def _verify_database(self):
        if (
            connection.vendor != "mysql"
            or str(connection.settings_dict["NAME"]).casefold() != "madabank"
        ):
            raise CommandError(
                "Refusing institution update outside MariaDB database madabank."
            )
        connection.ensure_connection()
        with connection.cursor() as cursor:
            cursor.execute("SELECT DATABASE()")
            active_database = cursor.fetchone()[0]
        if str(active_database).casefold() != "madabank":
            raise CommandError(
                "Refusing institution update: active database is not madabank."
            )

    @staticmethod
    def _related_counts(institution):
        counts = {}
        for relation in Institution._meta.related_objects:
            if not (relation.one_to_many or relation.one_to_one):
                raise CommandError(
                    "Unsupported institution relation; refusing to update safely: "
                    f"{relation.related_model.__name__}.{relation.name}."
                )
            count = relation.related_model._default_manager.filter(
                **{relation.field.attname: institution.pk}
            ).count()
            if count:
                counts[relation.related_model.__name__] = count
        return counts

    def handle(self, *args, **options):
        self._verify_database()

        backup_file = Path(options["backup_file"]).expanduser()
        if not backup_file.is_file() or backup_file.stat().st_size == 0:
            raise CommandError(
                "A non-empty database backup must exist before this update."
            )

        institution_id = options["institution_id"]
        if institution_id != EXPECTED_INSTITUTION_ID:
            raise CommandError(
                f"This targeted correction is restricted to institution "
                f"{EXPECTED_INSTITUTION_ID}."
            )
        try:
            backup_data = json.loads(backup_file.read_text(encoding="utf-8-sig"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError) as error:
            raise CommandError(
                "The backup must be a readable Django JSON data fixture."
            ) from error
        if not isinstance(backup_data, list) or not any(
            isinstance(item, dict)
            and item.get("model") == Institution._meta.label_lower
            and str(item.get("pk")) == str(institution_id)
            and isinstance(item.get("fields"), dict)
            and item["fields"].get("name") in LEGACY_BFV_NAMES
            for item in backup_data
        ):
            raise CommandError(
                "The backup does not contain the expected legacy institution row."
            )

        with transaction.atomic():
            institution = (
                Institution.objects.select_for_update()
                .filter(pk=institution_id)
                .first()
            )
            if institution is None:
                raise CommandError(
                    f"Institution {institution_id} does not exist; no changes made."
                )
            if institution.name not in LEGACY_BFV_NAMES:
                raise CommandError(
                    f"Institution {institution_id} is not a known BFV record; "
                    "no changes made."
                )
            if not institution.is_active:
                raise CommandError(
                    f"Institution {institution_id} is inactive; no changes made."
                )
            if Institution.objects.filter(name__iexact=BRED_NAME).exclude(
                pk=institution_id
            ).exists():
                raise CommandError(
                    "A BRED institution already exists; no changes made."
                )
            if Institution.objects.filter(short_name__iexact="BRED").exclude(
                pk=institution_id
            ).exists():
                raise CommandError(
                    "The BRED short name is already in use; no changes made."
                )

            related_counts = self._related_counts(institution)
            institution.name = BRED_NAME
            institution.short_name = "BRED"
            institution.category = Institution.Category.BANK
            institution.website = BRED_WEBSITE
            institution.logo = BRED_LOGO
            institution.is_official_logo_verified = False
            institution.save(
                update_fields=[
                    "name",
                    "short_name",
                    "category",
                    "website",
                    "logo",
                    "is_official_logo_verified",
                ]
            )
            if self._related_counts(institution) != related_counts:
                raise CommandError(
                    "Institution relations changed during the update; rolling back."
                )

        self.stdout.write(
            self.style.SUCCESS(
                f"Institution {institution_id} renamed in place to {BRED_NAME}; "
                f"relations preserved: {related_counts}; "
                f"backup: {backup_file}."
            )
        )
