
from django.contrib.auth import get_user_model
from django.test import TestCase
from rest_framework.test import APIClient

from apps.accounts.models import Profile
from .models import LoyaltyProfile


class LoyaltyApiTests(TestCase):
    def setUp(self):
        User = get_user_model()
        self.user = User.objects.create_user(
            "loyalty_user",
            password="StrongPass!2026",
        )
        self.admin = User.objects.create_user(
            "loyalty_admin",
            password="StrongPass!2026",
        )
        self.admin.profile.role = Profile.Role.ADMIN
        self.admin.profile.save()
        self.client = APIClient()

    def test_loyalty_level_is_demo_points_and_not_a_credit_score(self):
        profile, _ = LoyaltyProfile.objects.get_or_create(user=self.user)
        profile.points = 250
        profile.level = 3
        profile.save(update_fields=["points", "level"])

        self.client.force_authenticate(self.user)
        response = self.client.get("/api/loyalty/")

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data["points"], 250)
        self.assertEqual(response.data["level"], 3)
        self.assertEqual(response.data["progress_percent"], 50)
        self.assertNotIn("credit_score", response.data)
        self.assertNotIn("solvency_score", response.data)

        profile.add_points(100)
        profile.refresh_from_db()
        self.assertEqual(profile.points, 350)
        self.assertEqual(profile.level, 4)

    def test_loyalty_is_client_only(self):
        admin_client = APIClient()
        admin_client.force_authenticate(self.admin)
        self.assertEqual(admin_client.get("/api/loyalty/").status_code, 403)

        anonymous = APIClient()
        self.assertEqual(anonymous.get("/api/loyalty/").status_code, 401)
