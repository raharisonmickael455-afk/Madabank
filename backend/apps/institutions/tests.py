import json
import io
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from decimal import Decimal

from django.contrib.auth import get_user_model
from django.core.management import call_command, CommandError
from django.core.cache import cache
from django.db import transaction
from django.test import TestCase
from rest_framework.test import APIClient

from apps.banking.models import LinkedAccount
from apps.beneficiaries.models import Beneficiary
from apps.loyalty.models import LoyaltyRule
from apps.transactions.models import LedgerEntry, Transaction
from .management.commands.setup_demo import (
    BRED_LOGO,
    BRED_NAME,
    BRED_WEBSITE,
    Command,
)
from .management.commands.migrate_bfv_to_bred import Command as MigrateBfvToBredCommand
from .models import Institution


class SetupDemoCommandTests(TestCase):
    def test_official_logo_flags_remain_unverified_for_generated_fallbacks(self):
        institution = Institution.objects.create(
            name="BNI Madagascar",
            short_name="BNI",
            category=Institution.Category.BANK,
            logo="assets/images/institutions/banks/bni_madagascar.png",
            is_official_logo_verified=False,
        )
        self.assertFalse(institution.is_official_logo_verified)
        self.assertTrue(institution.logo.startswith("assets/images/institutions/"))

    def test_catalog_only_dry_run_reports_seed_without_writing(self):
        rule = LoyaltyRule.objects.create(
            code="link_account",
            name="Règle préexistante",
            points=77,
            is_active=False,
        )
        output = io.StringIO()

        call_command(
            "setup_demo",
            "--catalog-only",
            "--dry-run",
            stdout=output,
        )

        self.assertIn("bank: create=12, preserve=0", output.getvalue())
        self.assertIn("microfinance: create=7, preserve=0", output.getvalue())
        self.assertIn("mobile_money: create=3, preserve=0", output.getvalue())
        self.assertIn("LoyaltyRule link_account: untouched", output.getvalue())
        self.assertNotIn("BFV", output.getvalue())
        self.assertEqual(Institution.objects.count(), 0)
        rule.refresh_from_db()
        self.assertEqual((rule.name, rule.points, rule.is_active), ("Règle préexistante", 77, False))

    def test_bfv_dry_run_reports_migration_without_changing_existing_record(self):
        legacy = Institution.objects.create(
            name="BFV - Societe Generale Madagasikara",
            short_name="BFV",
            category=Institution.Category.BANK,
        )
        output = io.StringIO()

        call_command(
            "setup_demo",
            "--catalog-only",
            "--dry-run",
            stdout=output,
        )

        self.assertIn("bank: create=11, preserve=1", output.getvalue())
        self.assertIn("BFV -> BRED: alias=1", output.getvalue())
        legacy.refresh_from_db()
        self.assertEqual(legacy.name, "BFV - Societe Generale Madagasikara")
        self.assertFalse(Institution.objects.filter(name=BRED_NAME).exists())
        self.assertIn("relations={}", output.getvalue())

    def test_bfv_migration_preserves_institution_id_accounts_and_transactions(self):
        user = get_user_model().objects.create_user(
            username="bred_migration_test",
            password="StrongPass!2026",
        )
        legacy = Institution.objects.create(
            name="BFV - Societe Generale Madagasikara",
            short_name="BFV",
            category=Institution.Category.BANK,
        )
        existing_bred = Institution.objects.create(
            name=BRED_NAME,
            short_name="BRED",
            category=Institution.Category.BANK,
        )
        legacy_account = LinkedAccount.objects.create(
            owner=user,
            institution=legacy,
            holder_name="Mada Demo",
            account_number="LEGACY-001",
            account_type=LinkedAccount.AccountType.CHECKING,
            balance=Decimal("1000"),
        )
        bred_account = LinkedAccount.objects.create(
            owner=user,
            institution=existing_bred,
            holder_name="Mada Demo",
            account_number="BRED-001",
            account_type=LinkedAccount.AccountType.CHECKING,
            balance=Decimal("2000"),
        )
        bred_beneficiary = Beneficiary.objects.create(
            owner=user,
            name="Bénéficiaire BRED",
            institution=existing_bred,
            account_number="DEST-BRED-001",
        )
        transaction_record = Transaction.objects.create(
            owner=user,
            destination_account=bred_account,
            kind=Transaction.Kind.INITIAL,
            amount=Decimal("2000"),
            reference="BRED-MIGRATION-001",
        )

        with transaction.atomic():
            result = Command()._migrate_bfv_aliases(dry_run=False)

        legacy.refresh_from_db()
        legacy_account.refresh_from_db()
        bred_account.refresh_from_db()
        bred_beneficiary.refresh_from_db()
        transaction_record.refresh_from_db()
        self.assertEqual(result["legacy_count"], 1)
        self.assertEqual(result["merged_count"], 1)
        self.assertEqual(
            result["related_counts"],
            {"LinkedAccount": 2, "Beneficiary": 1},
        )
        self.assertEqual(
            result["moved_counts"],
            {"LinkedAccount": 1, "Beneficiary": 1},
        )
        self.assertEqual(legacy.pk, legacy_account.institution_id)
        self.assertEqual(legacy.pk, bred_account.institution_id)
        self.assertEqual(legacy.pk, bred_beneficiary.institution_id)
        self.assertEqual(transaction_record.destination_account_id, bred_account.pk)
        self.assertEqual(legacy.name, BRED_NAME)
        self.assertEqual(legacy.logo, BRED_LOGO)
        self.assertEqual(legacy.website, BRED_WEBSITE)
        self.assertFalse(legacy.is_official_logo_verified)
        self.assertEqual(Institution.objects.filter(name=BRED_NAME).count(), 1)

    def test_bfv_merge_refuses_unique_beneficiary_conflicts_without_writes(self):
        user = get_user_model().objects.create_user(
            username="bred_conflict_test",
            password="StrongPass!2026",
        )
        legacy = Institution.objects.create(
            name="BFV - Societe Generale Madagasikara",
            short_name="BFV",
            category=Institution.Category.BANK,
        )
        existing_bred = Institution.objects.create(
            name=BRED_NAME,
            short_name="BRED",
            category=Institution.Category.BANK,
        )
        Beneficiary.objects.create(
            owner=user,
            name="Ancien bénéficiaire",
            institution=legacy,
            account_number="DUPLICATE-001",
        )
        Beneficiary.objects.create(
            owner=user,
            name="Bénéficiaire BRED",
            institution=existing_bred,
            account_number="DUPLICATE-001",
        )

        preview = Command()._migrate_bfv_aliases(dry_run=True)
        self.assertIn(
            "Beneficiary (owner, institution, account_number)",
            preview["conflicts"],
        )
        self.assertEqual(preview["moved_counts"]["Beneficiary"], 1)
        with self.assertRaisesMessage(CommandError, "conflits de contraintes uniques"):
            Command()._migrate_bfv_aliases(dry_run=False)

        legacy.refresh_from_db()
        existing_bred.refresh_from_db()
        self.assertEqual(legacy.name, "BFV - Societe Generale Madagasikara")
        self.assertEqual(existing_bred.name, BRED_NAME)
        self.assertEqual(Beneficiary.objects.count(), 2)

    def test_real_catalog_seed_refuses_sqlite(self):
        with self.assertRaisesMessage(CommandError, "outside MariaDB database madabank"):
            call_command("setup_demo", "--catalog-only", stdout=io.StringIO())
        self.assertEqual(Institution.objects.count(), 0)


class TargetedBfvMigrationTests(TestCase):
    def setUp(self):
        self.user = get_user_model().objects.create_user(
            username="targeted_bred_migration_test",
            password="StrongPass!2026",
        )
        self.legacy = Institution.objects.create(
            pk=2,
            name="BFV - Societe Generale Madagasikara",
            short_name="BFV",
            category=Institution.Category.BANK,
            logo="assets/images/institutions/banks/bfv_madagascar.png",
        )

    def _call_command(self, backup_file, institution_id=None):
        with patch.object(MigrateBfvToBredCommand, "_verify_database"):
            call_command(
                "migrate_bfv_to_bred",
                institution_id=institution_id or self.legacy.pk,
                backup_file=str(backup_file),
                stdout=io.StringIO(),
            )

    def _write_backup(self, backup_file):
        backup_file.write_text(
            json.dumps(
                [
                    {
                        "model": Institution._meta.label_lower,
                        "pk": self.legacy.pk,
                        "fields": {"name": self.legacy.name},
                    }
                ]
            ),
            encoding="utf-8",
        )

    def test_in_place_update_preserves_account_and_beneficiary_relations(self):
        account = LinkedAccount.objects.create(
            owner=self.user,
            institution=self.legacy,
            holder_name="Mada Demo",
            account_number="LEGACY-002",
            account_type=LinkedAccount.AccountType.CHECKING,
            balance=Decimal("1250.00"),
        )
        beneficiary = Beneficiary.objects.create(
            owner=self.user,
            name="Bénéficiaire existant",
            institution=self.legacy,
            account_number="DEST-LEGACY-002",
        )

        with TemporaryDirectory() as directory:
            backup = Path(directory) / "database-backup.json"
            self._write_backup(backup)
            self._call_command(backup)

        self.legacy.refresh_from_db()
        account.refresh_from_db()
        beneficiary.refresh_from_db()
        self.assertEqual(self.legacy.pk, 2)
        self.assertEqual(self.legacy.name, BRED_NAME)
        self.assertEqual(self.legacy.short_name, "BRED")
        self.assertEqual(self.legacy.logo, BRED_LOGO)
        self.assertEqual(account.institution_id, self.legacy.pk)
        self.assertEqual(beneficiary.institution_id, self.legacy.pk)

    def test_missing_backup_refuses_to_change_the_institution(self):
        with self.assertRaisesMessage(
            CommandError,
            "A non-empty database backup must exist",
        ):
            self._call_command(Path("missing-database-backup.json"))
        self.legacy.refresh_from_db()
        self.assertEqual(
            self.legacy.name,
            "BFV - Societe Generale Madagasikara",
        )

    def test_backup_without_the_target_row_refuses_to_change_the_institution(self):
        with TemporaryDirectory() as directory:
            backup = Path(directory) / "database-backup.json"
            backup.write_text("[]", encoding="utf-8")
            with self.assertRaisesMessage(
                CommandError,
                "The backup does not contain the expected legacy institution row",
            ):
                self._call_command(backup)
        self.legacy.refresh_from_db()
        self.assertEqual(
            self.legacy.name,
            "BFV - Societe Generale Madagasikara",
        )

    def test_command_is_restricted_to_the_confirmed_institution_id(self):
        with TemporaryDirectory() as directory:
            backup = Path(directory) / "database-backup.json"
            self._write_backup(backup)
            with self.assertRaisesMessage(
                CommandError,
                "restricted to institution 2",
            ):
                self._call_command(backup, institution_id=3)
        self.legacy.refresh_from_db()
        self.assertEqual(
            self.legacy.name,
            "BFV - Societe Generale Madagasikara",
        )

    def test_existing_bred_name_collision_refuses_to_change_the_institution(self):
        Institution.objects.create(
            name=BRED_NAME,
            short_name="BRED",
            category=Institution.Category.BANK,
        )
        with TemporaryDirectory() as directory:
            backup = Path(directory) / "database-backup.json"
            self._write_backup(backup)
            with self.assertRaisesMessage(
                CommandError,
                "A BRED institution already exists",
            ):
                self._call_command(backup)
        self.legacy.refresh_from_db()
        self.assertEqual(
            self.legacy.name,
            "BFV - Societe Generale Madagasikara",
        )


class InstitutionAssociationTests(TestCase):
    def setUp(self):
        self.user = get_user_model().objects.create_user(
            username="institution_test",
            password="StrongPass!2026",
        )
        self.first_bank = Institution.objects.create(
            name="Bank One",
            short_name="B1",
            category=Institution.Category.BANK,
        )
        self.second_bank = Institution.objects.create(
            name="Bank Two",
            short_name="B2",
            category=Institution.Category.BANK,
        )
        self.client = APIClient()
        self.client.force_authenticate(self.user)

    def test_api_returns_the_current_canonical_logo_path(self):
        bred = Institution.objects.create(
            name=BRED_NAME,
            short_name="BRED",
            category=Institution.Category.BANK,
            website=BRED_WEBSITE,
            logo=BRED_LOGO,
            is_official_logo_verified=False,
        )

        response = self.client.get("/api/institutions/?category=bank")

        self.assertEqual(response.status_code, 200)
        record = next(item for item in response.data if item["id"] == bred.pk)
        self.assertEqual(record["name"], BRED_NAME)
        self.assertEqual(record["logo"], BRED_LOGO)
        self.assertEqual(record["website"], BRED_WEBSITE)
        self.assertFalse(record["is_official_logo_verified"])

    def test_institution_list_does_not_return_a_stale_local_cache_entry(self):
        bred = Institution.objects.create(
            name=BRED_NAME,
            short_name="BRED",
            category=Institution.Category.BANK,
            website=BRED_WEBSITE,
            logo=BRED_LOGO,
        )
        cache.set(
            "institution-list:all",
            [{"id": bred.pk, "name": "Ancienne réponse BFV"}],
            timeout=300,
        )
        self.addCleanup(cache.delete, "institution-list:all")

        response = self.client.get("/api/institutions/")

        self.assertEqual(response.status_code, 200)
        record = next(item for item in response.data if item["id"] == bred.pk)
        self.assertEqual(record["name"], BRED_NAME)

    def _associate(self, institution, **extra):
        return self.client.post(
            "/api/institutions/link/",
            {
                "institution": institution.pk,
                "holder_name": "Mada Demo",
                "account_number": f"DEMO-{institution.pk}",
                "initial_balance": "12000",
                **extra,
            },
            format="json",
        )

    def test_only_one_active_institution_per_category_and_replacement_keeps_history(self):
        first_response = self._associate(self.first_bank)
        refused = self._associate(self.second_bank)
        replaced = self._associate(self.second_bank, replace_existing=True)

        self.assertEqual(first_response.status_code, 201)
        self.assertEqual(refused.status_code, 409)
        self.assertEqual(replaced.status_code, 201)
        self.assertEqual(
            LinkedAccount.objects.filter(
                owner=self.user,
                institution__category=Institution.Category.BANK,
                is_active=True,
            ).count(),
            1,
        )
        self.assertEqual(
            LinkedAccount.objects.filter(
                owner=self.user,
                institution=self.first_bank,
                is_active=False,
            ).count(),
            1,
        )
        opening = Transaction.objects.get(
            owner=self.user,
            destination_account__institution=self.first_bank,
        )
        self.assertEqual(opening.kind, Transaction.Kind.INITIAL)
        self.assertEqual(opening.amount, Decimal("12000"))
        self.assertEqual(LedgerEntry.objects.get(transaction=opening).amount, Decimal("12000"))
