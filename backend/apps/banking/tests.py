from decimal import Decimal

from django.contrib.auth import get_user_model
from django.test import TestCase
from rest_framework.test import APIClient

from apps.institutions.models import Institution
from apps.transactions.models import LedgerEntry, Transaction
from .models import DemoWallet, LinkedAccount


class BankingPermissionTests(TestCase):
    def setUp(self):
        User = get_user_model()
        self.owner = User.objects.create_user("owner", password="StrongPass!2026")
        self.other = User.objects.create_user("other", password="StrongPass!2026")
        self.institution = Institution.objects.create(name="Test Bank", short_name="TB", category="bank", is_active=True)
        self.account = LinkedAccount.objects.create(
            owner=self.owner,
            institution=self.institution,
            holder_name="Owner",
            account_number="12345678",
            account_type="checking",
            balance=Decimal("500000"),
        )
        self.client = APIClient()

    def test_other_user_cannot_read_account(self):
        self.client.force_authenticate(self.other)
        response = self.client.get(f"/api/accounts/{self.account.id}/")
        self.assertEqual(response.status_code, 404)

    def test_account_list_exposes_transfer_selection_fields(self):
        self.client.force_authenticate(self.owner)

        response = self.client.get("/api/accounts/")

        self.assertEqual(response.status_code, 200)
        account = response.data[0]
        self.assertEqual(account["id"], self.account.pk)
        self.assertEqual(account["currency"], "MGA")
        self.assertEqual(account["balance"], "500000.00")
        self.assertEqual(account["masked_account_number"], "****5678")
        self.assertEqual(account["institution_detail"]["id"], self.institution.pk)
        self.assertEqual(account["institution_detail"]["name"], "Test Bank")

    def test_internal_transfer_updates_balances_atomically(self):
        destination = LinkedAccount.objects.create(
            owner=self.owner,
            institution=self.institution,
            holder_name="Owner",
            account_number="87654321",
            account_type="savings",
            balance=Decimal("100000"),
        )
        self.client.force_authenticate(self.owner)
        response = self.client.post("/api/accounts/transfer/internal/", {
            "source_account": self.account.id,
            "destination_account": destination.id,
            "amount": "50000",
            "idempotency_key": "test-key-1",
        }, format="json")
        self.assertEqual(response.status_code, 201)
        self.account.refresh_from_db()
        destination.refresh_from_db()
        self.assertEqual(self.account.balance, Decimal("450000"))
        self.assertEqual(destination.balance, Decimal("150000"))
        self.assertEqual(
            LedgerEntry.objects.get(transaction__reference=response.data["reference"]).amount,
            Decimal("50000"),
        )
        repeated = self.client.post("/api/accounts/transfer/internal/", {
            "source_account": self.account.id,
            "destination_account": destination.id,
            "amount": "50000",
            "idempotency_key": "test-key-1",
        }, format="json")
        self.assertEqual(repeated.status_code, 200)
        self.assertEqual(repeated.data["reference"], response.data["reference"])
        self.account.refresh_from_db()
        destination.refresh_from_db()
        self.assertEqual(self.account.balance, Decimal("450000"))
        self.assertEqual(destination.balance, Decimal("150000"))

    def test_cross_client_transfer_updates_both_histories_and_notifications(self):
        destination_owner = get_user_model().objects.create_user(
            "recipient",
            password="StrongPass!2026",
        )
        destination_institution = Institution.objects.create(
            name="Test Mobile Money",
            short_name="TMM",
            category="mobile_money",
            is_active=True,
        )
        destination = LinkedAccount.objects.create(
            owner=destination_owner,
            institution=destination_institution,
            holder_name="Recipient",
            account_number="99998888",
            account_type="wallet",
            balance=Decimal("100000"),
        )
        self.client.force_authenticate(self.owner)
        response = self.client.post(
            "/api/accounts/transfer/internal/",
            {
                "source_account": self.account.id,
                "destination_account": destination.id,
                "amount": "25000",
                "idempotency_key": "cross-client-key",
            },
            format="json",
        )
        self.assertEqual(response.status_code, 201)
        self.account.refresh_from_db()
        destination.refresh_from_db()
        self.assertEqual(self.account.balance, Decimal("475000"))
        self.assertEqual(destination.balance, Decimal("125000"))
        self.assertTrue(Transaction.objects.filter(owner=self.owner, reference=response.data["reference"]).exists())
        self.assertTrue(Transaction.objects.filter(owner=destination_owner, kind=Transaction.Kind.INTERNAL).exists())
        from apps.notifications.models import Notification
        self.assertTrue(Notification.objects.filter(recipient=self.owner, title="Virement effectué avec succès").exists())
        self.assertTrue(Notification.objects.filter(recipient=destination_owner, title="Virement reçu").exists())
        sender_notification = Notification.objects.get(recipient=self.owner, title="Virement effectué avec succès")
        received_notification = Notification.objects.get(recipient=destination_owner, title="Virement reçu")
        self.assertEqual(sender_notification.details["remaining_balance"], "475000.00")
        self.assertEqual(sender_notification.details["source_account"], "****5678")
        self.assertEqual(received_notification.details["new_balance"], "125000.00")
        self.assertNotIn("remaining_balance", received_notification.details)
        repeated = self.client.post(
            "/api/accounts/transfer/internal/",
            {
                "source_account": self.account.id,
                "destination_account": destination.id,
                "amount": "25000",
                "idempotency_key": "cross-client-key",
            },
            format="json",
        )
        self.assertEqual(repeated.status_code, 200)

    def test_destination_lookup_does_not_return_own_account(self):
        self.client.force_authenticate(self.owner)
        response = self.client.get(
            "/api/accounts/destinations/",
            {"search": self.account.account_number},
        )
        self.assertEqual(response.status_code, 404)

    def test_destination_lookup_requires_institution_and_matching_name(self):
        recipient = get_user_model().objects.create_user(
            "verified_recipient",
            password="StrongPass!2026",
        )
        institution = Institution.objects.create(
            name="Verified Microfinance",
            short_name="VMF",
            category="microfinance",
            is_active=True,
        )
        account = LinkedAccount.objects.create(
            owner=recipient,
            institution=institution,
            holder_name="Rakoto Aina",
            account_number="205",
            account_type="savings",
            balance=Decimal("10000"),
        )
        self.client.force_authenticate(self.owner)

        verified = self.client.get(
            "/api/accounts/destinations/",
            {
                "institution": institution.id,
                "account_number": account.account_number,
                "recipient_name": "Rakoto Aina",
            },
        )
        wrong_name = self.client.get(
            "/api/accounts/destinations/",
            {
                "institution": institution.id,
                "account_number": account.account_number,
                "recipient_name": "Autre Personne",
            },
        )

        self.assertEqual(verified.status_code, 200)
        self.assertEqual(verified.data["confirmed_name"], "Rakoto Aina")
        self.assertIn("masked_account_number", verified.data)
        self.assertEqual(wrong_name.status_code, 400)

    def test_internal_transfer_rejects_insufficient_balance(self):
        destination = LinkedAccount.objects.create(
            owner=self.owner,
            institution=self.institution,
            holder_name="Owner",
            account_number="87654321",
            account_type="savings",
            balance=Decimal("100000"),
        )
        self.client.force_authenticate(self.owner)
        response = self.client.post("/api/accounts/transfer/internal/", {
            "source_account": self.account.id,
            "destination_account": destination.id,
            "amount": "600000",
        }, format="json")
        self.assertEqual(response.status_code, 400)

    def test_dashboard_summarizes_ledger_for_selected_period(self):
        wallet = DemoWallet.objects.create(
            owner=self.owner,
            currency="MGA",
            balance=Decimal("500000.00"),
        )
        credit = Transaction.objects.create(
            owner=self.owner,
            kind=Transaction.Kind.DEMO_CREDIT,
            amount=Decimal("500000.00"),
            currency="MGA",
            reference="DASHBOARD-CREDIT",
        )
        LedgerEntry.objects.create(
            transaction=credit,
            source_code="DEMO_BONUS_POOL",
            destination_wallet=wallet,
            amount=credit.amount,
            currency=credit.currency,
        )
        payment = Transaction.objects.create(
            owner=self.owner,
            source_account=self.account,
            kind=Transaction.Kind.EXTERNAL,
            amount=Decimal("25000.00"),
            currency="MGA",
            reference="DASHBOARD-PAYMENT",
            recipient_name="Demo recipient",
        )
        LedgerEntry.objects.create(
            transaction=payment,
            source_account=self.account,
            destination_code="SIMULATED_EXTERNAL",
            amount=payment.amount,
            currency=payment.currency,
        )
        self.client.force_authenticate(self.owner)

        response = self.client.get("/api/accounts/dashboard/?period=7d")

        self.assertEqual(response.status_code, 200)
        self.assertEqual(Decimal(response.data["demo_total_mga"]), Decimal("1000000"))
        self.assertEqual(
            Decimal(response.data["statistics"]["incoming_total"]),
            Decimal("500000"),
        )
        self.assertEqual(
            Decimal(response.data["statistics"]["outgoing_total"]),
            Decimal("25000"),
        )
        self.assertEqual(response.data["statistics"]["transaction_count"], 2)
        self.assertEqual(len(response.data["activity"]), 7)
        self.assertEqual(
            Decimal(response.data["activity"][-1]["incoming"]),
            Decimal("500000"),
        )
        self.assertEqual(
            Decimal(response.data["activity"][-1]["outgoing"]),
            Decimal("25000"),
        )
        self.assertEqual(response.data["recent_transactions"][0]["direction"], "sortant")

    def test_dashboard_rejects_unknown_period(self):
        self.client.force_authenticate(self.owner)

        response = self.client.get("/api/accounts/dashboard/?period=all")

        self.assertEqual(response.status_code, 400)
