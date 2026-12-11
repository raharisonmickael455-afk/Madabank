from decimal import Decimal

from django.contrib.auth import get_user_model
from django.test import TestCase
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.models import Profile
from apps.banking.models import LinkedAccount
from apps.institutions.models import Institution
from .models import Transaction


class TransactionHistoryTests(TestCase):
    def setUp(self):
        User = get_user_model()
        self.owner = User.objects.create_user("history_owner", password="StrongPass!2026")
        self.other = User.objects.create_user("history_other", password="StrongPass!2026")
        self.admin = User.objects.create_user("history_admin", password="StrongPass!2026")
        self.admin.profile.role = Profile.Role.ADMIN
        self.admin.profile.save()
        self.institution = Institution.objects.create(
            name="History Bank",
            short_name="HB",
            category=Institution.Category.BANK,
        )
        self.account = LinkedAccount.objects.create(
            owner=self.owner,
            institution=self.institution,
            holder_name="History Owner",
            account_number="1234567890",
            account_type=LinkedAccount.AccountType.CHECKING,
            balance=Decimal("1000.00"),
        )
        self.client = APIClient()
        self.client.force_authenticate(self.owner)

    def _create_transaction(self, **overrides):
        values = {
            "owner": self.owner,
            "source_account": self.account,
            "kind": Transaction.Kind.EXTERNAL,
            "status": Transaction.Status.COMPLETED,
            "amount": Decimal("25.50"),
            "fee": Decimal("1.00"),
            "currency": "MGA",
            "reference": f"HISTORY-{Transaction.objects.count():04d}",
            "recipient_name": "Aina Rakoto",
            "recipient_account_number": "9876543210",
            "recipient_institution_name": "Destination Bank",
            "note": "Démo",
        }
        values.update(overrides)
        return Transaction.objects.create(**values)

    def test_list_filters_and_paginates_only_the_owner_transactions(self):
        for _ in range(23):
            self._create_transaction()
        Transaction.objects.create(
            owner=self.other,
            kind=Transaction.Kind.EXTERNAL,
            amount=Decimal("500.00"),
            reference="PRIVATE-REFERENCE",
        )

        response = self.client.get(
            "/api/transactions/",
            {"page": 2, "page_size": 5},
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data["count"], 23)
        self.assertEqual(len(response.data["results"]), 5)
        self.assertIsNotNone(response.data["previous"])
        self.assertNotIn(
            "PRIVATE-REFERENCE",
            [item["reference"] for item in response.data["results"]],
        )

    def test_search_kind_status_and_date_filters(self):
        match = self._create_transaction(
            reference="SEARCH-ME-001",
            kind=Transaction.Kind.QR_PAYMENT,
            status=Transaction.Status.COMPLETED,
        )
        self._create_transaction(
            reference="SEARCH-ME-002",
            kind=Transaction.Kind.EXTERNAL,
            status=Transaction.Status.FAILED,
        )

        response = self.client.get(
            "/api/transactions/",
            {
                "search": "SEARCH-ME",
                "kind": Transaction.Kind.QR_PAYMENT,
                "status": Transaction.Status.COMPLETED,
                "date_from": timezone.localdate().isoformat(),
                "date_to": timezone.localdate().isoformat(),
            },
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data["count"], 1)
        self.assertEqual(response.data["results"][0]["id"], match.id)

    def test_invalid_filters_return_validation_errors(self):
        for query in (
            {"kind": "not-a-kind"},
            {"status": "not-a-status"},
            {"date_from": "not-a-date"},
        ):
            with self.subTest(query=query):
                response = self.client.get("/api/transactions/", query)
                self.assertEqual(response.status_code, 400)

    def test_detail_is_owner_scoped_and_masks_account_numbers(self):
        item = self._create_transaction()

        response = self.client.get(f"/api/transactions/{item.id}/")

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data["reference"], item.reference)
        self.assertEqual(response.data["status"], Transaction.Status.COMPLETED)
        self.assertTrue(response.data["destination_account"].endswith("3210"))
        self.assertNotEqual(response.data["destination_account"], "9876543210")
        self.assertNotIn("9876543210", str(response.data))
        self.assertTrue(response.data["simulation_only"])

        other_client = APIClient()
        other_client.force_authenticate(self.other)
        self.assertEqual(
            other_client.get(f"/api/transactions/{item.id}/").status_code,
            404,
        )

    def test_history_requires_a_client_role(self):
        anonymous = APIClient()
        self.assertEqual(anonymous.get("/api/transactions/").status_code, 401)

        admin_client = APIClient()
        admin_client.force_authenticate(self.admin)
        self.assertEqual(admin_client.get("/api/transactions/").status_code, 403)
