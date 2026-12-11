from decimal import Decimal

from django.contrib.auth import get_user_model
from django.test import TestCase
from rest_framework.test import APIClient

from apps.accounts.models import Profile
from apps.banking.models import LinkedAccount
from apps.institutions.models import Institution
from apps.transactions.models import LedgerEntry, Transaction
from .models import Merchant


class MerchantApiTests(TestCase):
    def setUp(self):
        User = get_user_model()
        self.owner = User.objects.create_user("merchant_owner", password="StrongPass!2026")
        self.other = User.objects.create_user("merchant_other", password="StrongPass!2026")
        self.admin = User.objects.create_user("merchant_admin", password="StrongPass!2026")
        self.admin.profile.role = Profile.Role.ADMIN
        self.admin.profile.save()
        self.institution = Institution.objects.create(
            name="Merchant Bank",
            short_name="MB",
            category=Institution.Category.BANK,
        )
        self.account = LinkedAccount.objects.create(
            owner=self.owner,
            institution=self.institution,
            holder_name="Owner",
            account_number="11112222",
            account_type=LinkedAccount.AccountType.CHECKING,
            balance=Decimal("1000.00"),
        )
        self.merchant = Merchant.objects.create(
            owner=self.owner,
            business_name="Mada Shop",
            phone="+261 34 00 000 00",
            qr_code="MB-MERCHANT-001",
        )
        self.client = APIClient()
        self.client.force_authenticate(self.owner)

    def test_owner_can_read_and_update_profile_without_changing_system_status(self):
        response = self.client.get("/api/merchants/")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data["qr_code"], self.merchant.qr_code)
        self.assertTrue(response.data["is_active"])

        updated = self.client.patch(
            "/api/merchants/",
            {
                "business_name": "  Mada Shop Updated  ",
                "is_active": False,
                "qr_code": "FORGED-CODE",
            },
            format="json",
        )
        self.assertEqual(updated.status_code, 200)
        self.assertEqual(updated.data["business_name"], "Mada Shop Updated")
        self.assertTrue(updated.data["is_active"])
        self.assertEqual(updated.data["qr_code"], self.merchant.qr_code)

    def test_profile_creation_validates_required_fields_and_generates_qr_code(self):
        self.client.force_authenticate(self.other)
        response = self.client.post(
            "/api/merchants/",
            {
                "business_name": "  New Merchant ",
                "phone": "  +261 34 00 000 01 ",
                "address": "  Antananarivo ",
            },
            format="json",
        )
        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.data["business_name"], "New Merchant")
        self.assertEqual(response.data["address"], "Antananarivo")
        self.assertTrue(response.data["is_active"])
        self.assertTrue(response.data["qr_code"].startswith("MB-"))

        invalid_user = get_user_model().objects.create_user(
            "merchant_invalid",
            password="StrongPass!2026",
        )
        self.client.force_authenticate(invalid_user)
        invalid = self.client.post(
            "/api/merchants/",
            {"business_name": " ", "phone": " "},
            format="json",
        )
        self.assertEqual(invalid.status_code, 400)

    def test_dashboard_counts_only_payments_for_this_merchant(self):
        other_merchant = Merchant.objects.create(
            owner=self.other,
            business_name=self.merchant.business_name,
            phone="+261 34 00 000 02",
            qr_code="MB-MERCHANT-002",
        )
        other_account = LinkedAccount.objects.create(
            owner=self.other,
            institution=self.institution,
            holder_name="Other",
            account_number="33334444",
            account_type=LinkedAccount.AccountType.CHECKING,
            balance=Decimal("1000.00"),
        )
        own_payment = Transaction.objects.create(
            owner=self.other,
            source_account=other_account,
            kind=Transaction.Kind.QR_PAYMENT,
            amount=Decimal("125.00"),
            currency="MGA",
            reference="MERCHANT-OWN-QR",
            recipient_name=self.merchant.business_name,
        )
        LedgerEntry.objects.create(
            transaction=own_payment,
            source_account=other_account,
            destination_code=f"SIMULATED_MERCHANT:{self.merchant.pk}",
            amount=own_payment.amount,
            currency=own_payment.currency,
        )
        other_payment = Transaction.objects.create(
            owner=self.owner,
            source_account=self.account,
            kind=Transaction.Kind.QR_PAYMENT,
            amount=Decimal("999.00"),
            currency="MGA",
            reference="MERCHANT-OTHER-QR",
            recipient_name=self.merchant.business_name,
        )
        LedgerEntry.objects.create(
            transaction=other_payment,
            source_account=self.account,
            destination_code=f"SIMULATED_MERCHANT:{other_merchant.pk}",
            amount=other_payment.amount,
            currency=other_payment.currency,
        )

        response = self.client.get("/api/merchants/dashboard/")

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data["payment_count"], 1)
        self.assertEqual(Decimal(response.data["total_received"]), Decimal("125.00"))
        self.assertEqual(response.data["recent_payments"][0]["reference"], "MERCHANT-OWN-QR")

    def test_profile_is_scoped_to_authenticated_client(self):
        other_client = APIClient()
        other_client.force_authenticate(self.other)
        self.assertEqual(other_client.get("/api/merchants/").status_code, 404)

        admin_client = APIClient()
        admin_client.force_authenticate(self.admin)
        self.assertEqual(admin_client.get("/api/merchants/").status_code, 403)

        anonymous = APIClient()
        self.assertEqual(anonymous.get("/api/merchants/").status_code, 401)
