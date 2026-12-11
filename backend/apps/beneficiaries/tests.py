from django.contrib.auth import get_user_model
from django.test import TestCase
from rest_framework.test import APIClient

from apps.accounts.models import Profile
from apps.beneficiaries.models import Beneficiary
from apps.institutions.models import Institution


class BeneficiaryApiTests(TestCase):
    def setUp(self):
        User = get_user_model()
        self.owner = User.objects.create_user("beneficiary_owner", password="StrongPass!2026")
        self.other = User.objects.create_user("beneficiary_other", password="StrongPass!2026")
        self.admin = User.objects.create_user("beneficiary_admin", password="StrongPass!2026")
        self.admin.profile.role = Profile.Role.ADMIN
        self.admin.profile.save()
        self.institution = Institution.objects.create(
            name="Beneficiary Bank",
            short_name="BB",
            category=Institution.Category.BANK,
            is_active=True,
        )
        self.inactive_institution = Institution.objects.create(
            name="Inactive Bank",
            short_name="IB",
            category=Institution.Category.BANK,
            is_active=False,
        )
        self.client = APIClient()
        self.client.force_authenticate(self.owner)

    def _payload(self, **overrides):
        return {
            "name": "Aina Rakoto",
            "institution": self.institution.id,
            "account_number": "  12345678  ",
            **overrides,
        }

    def test_owner_can_create_search_update_and_delete_beneficiary(self):
        created = self.client.post(
            "/api/beneficiaries/",
            self._payload(),
            format="json",
        )

        self.assertEqual(created.status_code, 201)
        beneficiary_id = created.data["id"]
        beneficiary = Beneficiary.objects.get(pk=beneficiary_id)
        self.assertEqual(beneficiary.owner, self.owner)
        self.assertEqual(beneficiary.account_number, "12345678")

        listed = self.client.get(
            "/api/beneficiaries/",
            {"search": "12345678"},
        )
        self.assertEqual(len(listed.data), 1)

        updated = self.client.patch(
            f"/api/beneficiaries/{beneficiary_id}/",
            {"name": "  Mialy Andria  "},
            format="json",
        )
        self.assertEqual(updated.status_code, 200)
        self.assertEqual(updated.data["name"], "Mialy Andria")

        deleted = self.client.delete(f"/api/beneficiaries/{beneficiary_id}/")
        self.assertEqual(deleted.status_code, 200)
        self.assertFalse(Beneficiary.objects.filter(pk=beneficiary_id).exists())

    def test_beneficiary_validation_prevents_blank_duplicate_and_inactive_data(self):
        for invalid in (
            self._payload(name="   "),
            self._payload(account_number="  "),
            self._payload(institution=self.inactive_institution.id),
        ):
            with self.subTest(payload=invalid):
                response = self.client.post(
                    "/api/beneficiaries/",
                    invalid,
                    format="json",
                )
                self.assertEqual(response.status_code, 400)

        self.client.post("/api/beneficiaries/", self._payload(), format="json")
        duplicate = self.client.post(
            "/api/beneficiaries/",
            self._payload(),
            format="json",
        )
        self.assertEqual(duplicate.status_code, 400)

    def test_beneficiaries_are_private_and_client_only(self):
        beneficiary = Beneficiary.objects.create(
            owner=self.owner,
            name="Private",
            institution=self.institution,
            account_number="555123",
        )
        other_client = APIClient()
        other_client.force_authenticate(self.other)
        self.assertEqual(other_client.get("/api/beneficiaries/").data, [])
        self.assertEqual(
            other_client.get(f"/api/beneficiaries/{beneficiary.id}/").status_code,
            404,
        )

        admin_client = APIClient()
        admin_client.force_authenticate(self.admin)
        self.assertEqual(admin_client.get("/api/beneficiaries/").status_code, 403)

        anonymous = APIClient()
        self.assertEqual(anonymous.get("/api/beneficiaries/").status_code, 401)
