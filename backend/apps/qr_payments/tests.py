from decimal import Decimal

from django.contrib.auth import get_user_model
from django.test import TestCase
from rest_framework.test import APIClient

from apps.accounts.models import Profile
from apps.banking.models import LinkedAccount
from apps.institutions.models import Institution
from apps.merchants.models import Merchant
from apps.transactions.models import LedgerEntry, Transaction


class QRPaymentApiTests(TestCase):
    def setUp(self):
        User = get_user_model()
        self.owner = User.objects.create_user("qr_owner", password="StrongPass!2026")
        self.other = User.objects.create_user("qr_other", password="StrongPass!2026")
        self.admin = User.objects.create_user("qr_admin", password="StrongPass!2026")
        self.admin.profile.role = Profile.Role.ADMIN
        self.admin.profile.save()
        institution = Institution.objects.create(
            name="QR Bank",
            short_name="QRB",
            category=Institution.Category.BANK,
        )
        self.account = LinkedAccount.objects.create(
            owner=self.owner,
            institution=institution,
            holder_name="QR Owner",
            account_number="11112222",
            account_type=LinkedAccount.AccountType.CHECKING,
            balance=Decimal("1000.00"),
        )
        self.merchant = Merchant.objects.create(
            owner=self.other,
            business_name="QR Shop",
            phone="+261 34 00 000 00",
            qr_code="MB-QR-SHOP-001",
        )
        self.client = APIClient()
        self.client.force_authenticate(self.owner)

    def test_resolve_and_pay_creates_demo_ledger_and_history_once(self):
        resolved = self.client.get(
            f"/api/qr/resolve/{self.merchant.qr_code}/",
        )
        self.assertEqual(resolved.status_code, 200)
        self.assertEqual(resolved.data["merchant_name"], self.merchant.business_name)

        payload = {
            "qr_code": self.merchant.qr_code,
            "source_account": self.account.id,
            "amount": "125.50",
            "idempotency_key": "qr-payment-once",
        }
        response = self.client.post("/api/qr/pay/", payload, format="json")

        self.assertEqual(response.status_code, 201)
        payment = Transaction.objects.get(reference=response.data["reference"])
        self.account.refresh_from_db()
        self.assertEqual(self.account.balance, Decimal("874.50"))
        self.assertEqual(payment.kind, Transaction.Kind.QR_PAYMENT)
        self.assertEqual(payment.owner, self.owner)
        self.assertEqual(
            LedgerEntry.objects.get(transaction=payment).destination_code,
            f"SIMULATED_MERCHANT:{self.merchant.id}",
        )

        repeated = self.client.post("/api/qr/pay/", payload, format="json")
        self.assertEqual(repeated.status_code, 200)
        self.assertEqual(repeated.data["reference"], payment.reference)
        self.assertEqual(Transaction.objects.filter(kind=Transaction.Kind.QR_PAYMENT).count(), 1)

        history = self.client.get(
            "/api/transactions/",
            {"search": payment.reference},
        )
        self.assertEqual(history.status_code, 200)
        self.assertEqual(history.data["count"], 1)
        self.assertEqual(history.data["results"][0]["reference"], payment.reference)
        self.assertTrue(history.data["results"][0]["simulation_only"])

    def test_payment_rejects_unknown_merchant_invalid_amount_and_foreign_account(self):
        unknown = self.client.post(
            "/api/qr/pay/",
            {
                "qr_code": "UNKNOWN",
                "source_account": self.account.id,
                "amount": "10",
                "idempotency_key": "qr-unknown-merchant",
            },
            format="json",
        )
        self.assertEqual(unknown.status_code, 400)

        invalid_amount = self.client.post(
            "/api/qr/pay/",
            {
                "qr_code": self.merchant.qr_code,
                "source_account": self.account.id,
                "amount": "-1",
                "idempotency_key": "qr-invalid-amount",
            },
            format="json",
        )
        self.assertEqual(invalid_amount.status_code, 400)

        foreign_account = LinkedAccount.objects.create(
            owner=self.other,
            institution=self.account.institution,
            holder_name="Other",
            account_number="33334444",
            account_type=LinkedAccount.AccountType.CHECKING,
            balance=Decimal("1000.00"),
        )
        foreign = self.client.post(
            "/api/qr/pay/",
            {
                "qr_code": self.merchant.qr_code,
                "source_account": foreign_account.id,
                "amount": "10",
                "idempotency_key": "qr-foreign-account",
            },
            format="json",
        )
        self.assertEqual(foreign.status_code, 400)

    def test_qr_endpoints_are_client_only(self):
        admin_client = APIClient()
        admin_client.force_authenticate(self.admin)
        self.assertEqual(
            admin_client.get(f"/api/qr/resolve/{self.merchant.qr_code}/").status_code,
            403,
        )

        anonymous = APIClient()
        self.assertEqual(
            anonymous.get(f"/api/qr/resolve/{self.merchant.qr_code}/").status_code,
            401,
        )
