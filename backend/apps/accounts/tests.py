from datetime import datetime, timedelta
import io
import os
import re
import tempfile
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit

from django.contrib.auth import get_user_model
from django.contrib.auth.tokens import default_token_generator
from django.core.management import call_command, CommandError
from django.core import mail
from django.core.cache import cache
from corsheaders.middleware import CorsMiddleware
from django.db import IntegrityError, connection, transaction
from django.http import HttpResponse
from django.test import RequestFactory, SimpleTestCase, TestCase, override_settings
from django.utils import timezone
from django.utils.encoding import force_bytes
from django.utils.http import urlsafe_base64_encode
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken
from django.core.files.uploadedfile import SimpleUploadedFile
from PIL import Image as PILImage
from apps.banking.models import DemoWallet
from apps.banking.services import ensure_demo_wallet
from apps.audit.models import AuditLog
from apps.transactions.models import LedgerEntry, Transaction
from apps.accounts.models import Profile
from apps.accounts.password_reset import PasswordResetDeliveryError
from apps.accounts.password_reset import build_reset_url
from apps.accounts.password_reset import send_password_reset_email
from apps.institutions.models import Institution
from apps.support.models import SupportMessage, SupportRequest
from rest_framework_simplejwt.token_blacklist.models import (
    BlacklistedToken,
    OutstandingToken,
)


class LocalWebCORSTests(SimpleTestCase):
    def setUp(self):
        self.client = APIClient()
        self.origin = "http://localhost:53635"

    def test_preflight_allows_local_origin_post_and_authorization_header(self):
        response = self.client.options(
            "/api/auth/register/",
            HTTP_ORIGIN=self.origin,
            HTTP_ACCESS_CONTROL_REQUEST_METHOD="POST",
            HTTP_ACCESS_CONTROL_REQUEST_HEADERS="authorization,content-type",
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response["Access-Control-Allow-Origin"], self.origin)
        self.assertIn("POST", response["Access-Control-Allow-Methods"])
        allowed_headers = response["Access-Control-Allow-Headers"].lower()
        self.assertIn("authorization", allowed_headers)
        self.assertIn("content-type", allowed_headers)

    def test_preflight_allows_loopback_ip_with_dynamic_port(self):
        origin = "http://127.0.0.1:53635"
        response = self.client.options(
            "/api/auth/register/",
            HTTP_ORIGIN=origin,
            HTTP_ACCESS_CONTROL_REQUEST_METHOD="POST",
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response["Access-Control-Allow-Origin"], origin)

    def test_json_post_preserves_authorization_and_cors_headers(self):
        request = RequestFactory().post(
            "/api/auth/register/",
            data="{}",
            content_type="application/json",
            HTTP_ORIGIN=self.origin,
            HTTP_AUTHORIZATION="Bearer cors-test-token",
        )

        def downstream(request):
            self.assertEqual(request.body, b"{}")
            self.assertEqual(
                request.headers.get("Authorization"),
                "Bearer cors-test-token",
            )
            return HttpResponse(status=400)

        response = CorsMiddleware(downstream)(request)

        self.assertEqual(response.status_code, 400)
        self.assertEqual(response["Access-Control-Allow-Origin"], self.origin)

    def test_non_local_origin_is_not_allowed(self):
        response = self.client.options(
            "/api/auth/register/",
            HTTP_ORIGIN="http://example.invalid:53635",
            HTTP_ACCESS_CONTROL_REQUEST_METHOD="POST",
        )

        self.assertNotIn("Access-Control-Allow-Origin", response)


class AuthenticationFlowTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.credentials = {
            "username": "mada_test_user",
            "email": "mada-test@example.test",
            "password": "RiverStone!82Pass",
            "first_name": "Mada",
            "last_name": "Test",
            "phone": "+261340000000",
        }

    def test_registration_creates_hashed_user_and_related_profiles(self):
        response = self.client.post(
            "/api/auth/register/", self.credentials, format="json"
        )

        self.assertEqual(response.status_code, 201, response.data)
        user = get_user_model().objects.get(username=self.credentials["username"])
        self.assertTrue(user.check_password(self.credentials["password"]))
        self.assertNotEqual(user.password, self.credentials["password"])
        self.assertEqual(user.first_name, self.credentials["first_name"])
        self.assertEqual(user.last_name, self.credentials["last_name"])
        self.assertEqual(user.profile.first_name, self.credentials["first_name"])
        self.assertEqual(user.profile.last_name, self.credentials["last_name"])
        self.assertEqual(user.profile.phone, self.credentials["phone"])
        self.assertTrue(hasattr(user, "loyalty"))
        wallet = DemoWallet.objects.get(owner=user)
        self.assertEqual(wallet.balance, 500000)
        bonus = Transaction.objects.get(owner=user, kind=Transaction.Kind.DEMO_CREDIT)
        self.assertEqual(bonus.amount, 500000)
        self.assertEqual(bonus.note, "BONUS INITIAL DE DÉMONSTRATION")
        self.assertEqual(bonus.ledger_entry.destination_wallet, wallet)

    def test_initial_bonus_is_only_issued_once(self):
        user = get_user_model().objects.create_user(
            username="bonus_once",
            password=self.credentials["password"],
        )

        first_wallet = ensure_demo_wallet(user)
        second_wallet = ensure_demo_wallet(user)

        self.assertEqual(first_wallet.pk, second_wallet.pk)
        self.assertEqual(DemoWallet.objects.filter(owner=user).count(), 1)
        self.assertEqual(
            Transaction.objects.filter(
                owner=user,
                kind=Transaction.Kind.DEMO_CREDIT,
            ).count(),
            1,
        )
        self.assertEqual(LedgerEntry.objects.filter(transaction__owner=user).count(), 1)

    def test_logout_blacklists_the_refresh_token(self):
        user = get_user_model().objects.create_user(
            username="logout_test",
            password=self.credentials["password"],
        )
        token_pair = self.client.post(
            "/api/auth/token/",
            {"username": user.username, "password": self.credentials["password"]},
            format="json",
        )
        self.client.credentials(
            HTTP_AUTHORIZATION=f"Bearer {token_pair.data['access']}"
        )

        response = self.client.post(
            "/api/auth/logout/",
            {"refresh": token_pair.data["refresh"]},
            format="json",
        )
        refresh_response = self.client.post(
            "/api/auth/token/refresh/",
            {"refresh": token_pair.data["refresh"]},
            format="json",
        )

        self.assertEqual(response.status_code, 205)
        self.assertEqual(refresh_response.status_code, 401)

    def test_registration_requires_profile_fields(self):
        response = self.client.post(
            "/api/auth/register/",
            {
                "username": "mada_missing_profile",
                "email": "mada-missing@example.test",
                "password": "RiverStone!82Pass",
            },
            format="json",
        )

        self.assertEqual(response.status_code, 400)
        self.assertEqual(
            set(response.data),
            {"first_name", "last_name", "phone"},
        )

    def test_login_profile_and_protected_dashboard(self):
        registration = self.client.post(
            "/api/auth/register/", self.credentials, format="json"
        )
        self.assertEqual(registration.status_code, 201, registration.data)

        response = self.client.post(
            "/api/auth/token/",
            {
                "username": self.credentials["username"],
                "password": self.credentials["password"],
            },
            format="json",
        )
        self.assertEqual(response.status_code, 200, response.data)
        self.assertIn("access", response.data)
        self.assertIn("refresh", response.data)

        self.client.credentials(
            HTTP_AUTHORIZATION=f"Bearer {response.data['access']}"
        )
        profile = self.client.get("/api/auth/me/")
        dashboard = self.client.get("/api/accounts/dashboard/")

        self.assertEqual(profile.status_code, 200, profile.data)
        self.assertEqual(profile.data["username"], self.credentials["username"])
        self.assertEqual(dashboard.status_code, 200, dashboard.data)

    def test_invalid_password_is_rejected(self):
        get_user_model().objects.create_user(
            username=self.credentials["username"],
            email=self.credentials["email"],
            password=self.credentials["password"],
        )

        response = self.client.post(
            "/api/auth/token/",
            {
                "username": self.credentials["username"],
                "password": "incorrect-password",
            },
            format="json",
        )

        self.assertEqual(response.status_code, 401)
        self.assertNotIn("access", response.data)

    def test_protected_profile_requires_authentication(self):
        response = self.client.get("/api/auth/me/")

        self.assertEqual(response.status_code, 401)

    def test_registration_rejects_admin_role_input(self):
        response = self.client.post(
            "/api/auth/register/",
            {**self.credentials, "role": "admin"},
            format="json",
        )

        self.assertEqual(response.status_code, 400)
        self.assertIn("role", response.data)
        self.assertFalse(
            get_user_model().objects.filter(username=self.credentials["username"]).exists()
        )


@override_settings(
    DEBUG=True,
    EMAIL_BACKEND="django.core.mail.backends.locmem.EmailBackend",
    EMAIL_HOST="smtp.example.test",
    EMAIL_HOST_USER="",
    EMAIL_HOST_PASSWORD="",
    DEFAULT_FROM_EMAIL="noreply@example.test",
    FRONTEND_RESET_URL="http://localhost:53635/#/password-reset",
    PASSWORD_RESET_TIMEOUT=3600,
)
class PasswordResetTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.password = "RiverStone!82Pass"
        self.user = get_user_model().objects.create_user(
            username="reset_test_user",
            email="reset-test@example.test",
            password=self.password,
        )
        self.user.profile.phone = "+261340000000"
        self.user.profile.save(update_fields=["phone"])
        cache.clear()

    def _uid(self):
        return urlsafe_base64_encode(force_bytes(self.user.pk))

    def _confirm(self, token, password="OceanCedar!783Pass", confirmation=None):
        return self.client.post(
            "/api/auth/password-reset/confirm/",
            {
                "uid": self._uid(),
                "token": token,
                "new_password": password,
                "confirm_password": confirmation or password,
            },
            format="json",
        )

    @override_settings(
        DEBUG=True,
        FRONTEND_PASSWORD_RESET_URL="http://localhost:49887/#/password-reset",
    )
    def test_reset_link_uses_stable_port_and_keeps_tokens_in_fragment(self):
        reset_url = build_reset_url(self.user, "one-time-token")
        parsed = urlsplit(reset_url)
        route, _, query = parsed.fragment.partition("?")
        parameters = parse_qs(query)

        self.assertEqual(parsed.scheme, "http")
        self.assertEqual(parsed.netloc, "localhost:49887")
        self.assertEqual(route, "/password-reset")
        self.assertEqual(parameters["uid"], [self._uid()])
        self.assertEqual(parameters["token"], ["one-time-token"])

    def test_email_request_is_generic_and_emits_reset_link(self):
        response = self.client.post(
            "/api/auth/password-reset/request/",
            {"method": "email", "email": self.user.email},
            format="json",
        )
        missing_user = self.client.post(
            "/api/auth/password-reset/request/",
            {"method": "email", "email": "missing@example.test"},
            format="json",
        )

        self.assertEqual(response.status_code, 202)
        self.assertEqual(response.data, missing_user.data)
        self.assertEqual(missing_user.status_code, 202)
        self.assertEqual(len(mail.outbox), 1)
        link = re.search(r"https?://\S+", mail.outbox[0].body).group(0)
        route = urlsplit(link).fragment
        route_path, _, query = route.partition("?")
        self.assertEqual(route_path, "/password-reset")
        self.assertEqual(parse_qs(query)["uid"], [self._uid()])
        self.assertTrue(parse_qs(query)["token"][0])
        self.assertIn("text/html", mail.outbox[0].alternatives[0][1])
        self.assertIn("à usage unique", mail.outbox[0].body)
        self.assertIn("madabank://password-reset?uid=", mail.outbox[0].body)

    @override_settings(
        SMS_ENABLED=True,
        SMS_PROVIDER="twilio",
        SMS_API_KEY="test-api-key",
        SMS_SENDER="+261340000000",
    )
    @patch("apps.accounts.views.send_password_reset_sms")
    def test_phone_request_is_unavailable_without_a_tested_provider(self, send_sms):
        response = self.client.post(
            "/api/auth/password-reset/request/",
            {"method": "phone", "phone": "034 00 000 00"},
            format="json",
        )

        self.assertEqual(response.status_code, 503)
        self.assertIn("intégré et testé", response.data["detail"])
        send_sms.assert_not_called()

    def test_phone_request_reports_unconfigured_delivery(self):
        response = self.client.post(
            "/api/auth/password-reset/request/",
            {"method": "phone", "phone": "+261340000000"},
            format="json",
        )

        self.assertEqual(response.status_code, 503)
        self.assertNotIn("envoyé", response.data["detail"].lower())

    @override_settings(
        EMAIL_HOST="",
        DEFAULT_FROM_EMAIL="",
        FRONTEND_PASSWORD_RESET_URL="",
        FRONTEND_RESET_URL="",
    )
    def test_email_request_fails_clearly_when_smtp_is_unconfigured(self):
        response = self.client.post(
            "/api/auth/password-reset/request/",
            {"method": "email", "email": self.user.email},
            format="json",
        )

        self.assertEqual(response.status_code, 503)
        self.assertIn("EMAIL_HOST", response.data["detail"])
        self.assertNotIn("EMAIL_HOST_PASSWORD", response.data["detail"])

    @patch(
        "apps.accounts.views.send_password_reset_email",
        side_effect=PasswordResetDeliveryError("smtp-secret-must-not-leak"),
    )
    def test_smtp_failure_does_not_claim_delivery_or_leak_error(self, _send_email):
        with self.assertLogs("apps.accounts.views", level="ERROR") as captured:
            response = self.client.post(
                "/api/auth/password-reset/request/",
                {"method": "email", "email": self.user.email},
                format="json",
            )

        self.assertEqual(response.status_code, 202)
        self.assertNotIn("smtp-secret-must-not-leak", str(response.data))
        self.assertNotIn("smtp-secret-must-not-leak", "\n".join(captured.output))
        self.assertNotIn("e-mail envoyé", response.data["detail"].lower())

    @patch("apps.accounts.password_reset.EmailMultiAlternatives.send", return_value=0)
    def test_smtp_zero_delivery_is_not_reported_as_success(self, _send):
        with self.assertRaises(PasswordResetDeliveryError):
            send_password_reset_email(self.user)

    def test_invalid_token_is_rejected(self):
        response = self._confirm("invalid-token")

        self.assertEqual(response.status_code, 400)
        self.assertIn("invalide ou a expiré", response.data["detail"])
        self.assertTrue(self.user.check_password(self.password))

    def test_expired_token_is_rejected(self):
        with patch.object(
            default_token_generator,
            "_now",
            return_value=datetime.now() - timedelta(hours=2),
        ):
            token = default_token_generator.make_token(self.user)

        response = self._confirm(token)

        self.assertEqual(response.status_code, 400)
        self.assertIn("invalide ou a expiré", response.data["detail"])

    def test_confirmation_mismatch_is_rejected(self):
        token = default_token_generator.make_token(self.user)
        response = self._confirm(token, confirmation="different-password")

        self.assertEqual(response.status_code, 400)
        self.assertIn("confirm_password", response.data)
        self.assertTrue(self.user.check_password(self.password))

    def test_successful_reset_is_single_use_and_blacklists_refresh_token(self):
        token_pair = self.client.post(
            "/api/auth/token/",
            {"username": self.user.username, "password": self.password},
            format="json",
        )
        self.assertEqual(token_pair.status_code, 200)
        old_access = token_pair.data["access"]
        token = default_token_generator.make_token(self.user)

        response = self._confirm(token)
        repeated = self._confirm(token)
        refresh = self.client.post(
            "/api/auth/token/refresh/",
            {"refresh": token_pair.data["refresh"]},
            format="json",
        )
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {old_access}")
        protected = self.client.get("/api/auth/me/")

        self.assertEqual(response.status_code, 200)
        updated_user = get_user_model().objects.get(pk=self.user.pk)
        self.assertTrue(updated_user.check_password("OceanCedar!783Pass"))
        self.assertFalse(updated_user.check_password(self.password))
        self.assertEqual(
            self.client.post(
                "/api/auth/token/",
                {
                    "username": self.user.username,
                    "password": "OceanCedar!783Pass",
                },
                format="json",
            ).status_code,
            200,
        )
        self.assertEqual(
            self.client.post(
                "/api/auth/token/",
                {"username": self.user.username, "password": self.password},
                format="json",
            ).status_code,
            401,
        )
        self.assertEqual(repeated.status_code, 400)
        self.assertEqual(refresh.status_code, 401)
        self.assertEqual(protected.status_code, 401)

    def test_reset_request_is_rate_limited_by_identifier(self):
        payload = {
            "method": "email",
            "email": "not-registered@example.test",
        }
        responses = [
            self.client.post(
                "/api/auth/password-reset/request/",
                payload,
                format="json",
            )
            for _ in range(4)
        ]

        self.assertEqual([response.status_code for response in responses], [202, 202, 202, 429])


class BusinessAdminTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.password = "SecureAdmin!9234Pass"

    @patch.dict(
        os.environ,
        {
            "MADABANK_ADMIN_USERNAME": "mada_business_admin",
            "MADABANK_ADMIN_EMAIL": "admin@mada.test",
            "MADABANK_ADMIN_PASSWORD": "SecureAdmin!9234Pass",
        },
    )
    def test_admin_command_creates_one_staff_business_admin_without_demo_wallet(self):
        output = io.StringIO()
        call_command("create_business_admin", stdout=output)
        retained_output = io.StringIO()
        call_command("create_business_admin", stdout=retained_output)

        user = get_user_model().objects.get(username="mada_business_admin")
        self.assertEqual(Profile.objects.filter(role=Profile.Role.ADMIN).count(), 1)
        self.assertEqual(user.profile.role, Profile.Role.ADMIN)
        self.assertTrue(user.is_staff)
        self.assertFalse(user.is_superuser)
        self.assertTrue(user.user_permissions.exists())
        self.assertFalse(DemoWallet.objects.filter(owner=user).exists())
        self.assertFalse(
            Transaction.objects.filter(
                owner=user, kind=Transaction.Kind.DEMO_CREDIT
            ).exists()
        )
        self.assertTrue(user.check_password(self.password))
        self.assertIn("créé", output.getvalue())
        self.assertIn("conservé", retained_output.getvalue())
        self.assertNotIn(self.password, output.getvalue())
        self.assertNotIn(self.password, retained_output.getvalue())

    @patch.dict(
        os.environ,
        {
            "MADABANK_ADMIN_USERNAME": "mada_business_admin",
            "MADABANK_ADMIN_EMAIL": "admin@mada.test",
            "MADABANK_ADMIN_PASSWORD": "SecureAdmin!9234Pass",
        },
    )
    def test_existing_inactive_admin_is_not_silently_activated(self):
        call_command("create_business_admin", stdout=io.StringIO())
        user = get_user_model().objects.get(username="mada_business_admin")
        user.is_active = False
        user.save(update_fields=["is_active"])

        with self.assertRaises(CommandError):
            call_command("create_business_admin", stdout=io.StringIO())

        user.refresh_from_db()
        self.assertFalse(user.is_active)
        self.assertEqual(Profile.objects.filter(role=Profile.Role.ADMIN).count(), 1)

    @patch.dict(
        os.environ,
        {
            "MADABANK_ADMIN_USERNAME": "configured_admin",
            "MADABANK_ADMIN_EMAIL": "admin@mada.test",
            "MADABANK_ADMIN_PASSWORD": "SecureAdmin!9234Pass",
        },
    )
    def test_command_rejects_configured_username_even_if_probe_name_is_free(self):
        get_user_model().objects.create_user(
            username="configured_admin",
            password="ExistingUser!9234Pass",
        )

        self.assertFalse(
            get_user_model().objects.filter(username="admin_madabank").exists()
        )
        self.assertTrue(
            get_user_model().objects.filter(
                username__iexact="configured_admin"
            ).exists()
        )
        with self.assertRaisesMessage(
            CommandError, "MADABANK_ADMIN_USERNAME correspond déjà"
        ):
            call_command("create_business_admin", stdout=io.StringIO())
        self.assertEqual(get_user_model().objects.count(), 1)

    @patch.dict(
        os.environ,
        {
            "MADABANK_ADMIN_USERNAME": "mada_business_admin",
            "MADABANK_ADMIN_EMAIL": "admin@mada.test",
            "MADABANK_ADMIN_PASSWORD": "SecureAdmin!9234Pass",
        },
    )
    def test_role_routing_and_server_side_permissions(self):
        call_command("create_business_admin", stdout=io.StringIO())
        admin = get_user_model().objects.get(username="mada_business_admin")
        client_user = get_user_model().objects.create_user(
            username="regular_client",
            password="RegularClient!9234Pass",
        )

        admin_login = self.client.post(
            "/api/auth/token/",
            {"username": admin.username, "password": self.password},
            format="json",
        )
        self.assertEqual(admin_login.status_code, 200)
        self.client.credentials(
            HTTP_AUTHORIZATION=f"Bearer {admin_login.data['access']}"
        )
        self.assertEqual(self.client.get("/api/auth/me/").data["role"], "admin")
        self.assertEqual(self.client.get("/api/admin/dashboard/").status_code, 200)
        self.assertEqual(self.client.get("/api/accounts/dashboard/").status_code, 403)

        client_login = self.client.post(
            "/api/auth/token/",
            {"username": client_user.username, "password": "RegularClient!9234Pass"},
            format="json",
        )
        self.assertEqual(client_login.status_code, 200)
        self.client.credentials(
            HTTP_AUTHORIZATION=f"Bearer {client_login.data['access']}"
        )
        self.assertEqual(self.client.get("/api/auth/me/").data["role"], "client")
        self.assertEqual(self.client.get("/api/admin/dashboard/").status_code, 403)
        self.assertEqual(self.client.get("/api/accounts/dashboard/").status_code, 200)
        role_update = self.client.patch(
            "/api/auth/me/",
            {"role": "admin"},
            format="json",
        )
        self.assertEqual(role_update.status_code, 200)
        self.assertEqual(
            get_user_model().objects.get(pk=client_user.pk).profile.role,
            Profile.Role.CLIENT,
        )

        client_listing = self.client.post(
            "/api/auth/token/",
            {"username": admin.username, "password": self.password},
            format="json",
        )
        self.client.credentials(
            HTTP_AUTHORIZATION=f"Bearer {client_listing.data['access']}"
        )
        clients = self.client.get("/api/admin/clients/")
        self.assertEqual(clients.status_code, 200, clients.data)
        self.assertEqual(len(clients.data), 1)

    @patch.dict(
        os.environ,
        {
            "MADABANK_ADMIN_USERNAME": "mada_business_admin",
            "MADABANK_ADMIN_EMAIL": "admin@mada.test",
            "MADABANK_ADMIN_PASSWORD": "SecureAdmin!9234Pass",
        },
    )
    def test_admin_can_update_support_ticket_and_add_reply(self):
        call_command("create_business_admin", stdout=io.StringIO())
        admin = get_user_model().objects.get(username="mada_business_admin")
        requester = get_user_model().objects.create_user(
            username="support_requester",
            password="RegularClient!9234Pass",
        )
        support_request = SupportRequest.objects.create(
            requester=requester,
            subject="Compte",
            message="Je ne peux pas consulter mon compte.",
        )
        token = self.client.post(
            "/api/auth/token/",
            {"username": admin.username, "password": self.password},
            format="json",
        )
        self.client.credentials(
            HTTP_AUTHORIZATION=f"Bearer {token.data['access']}"
        )

        updated = self.client.patch(
            "/api/admin/support/",
            {
                "id": support_request.pk,
                "status": "in_progress",
                "reply": "Nous vérifions votre demande.",
            },
            format="json",
        )

        self.assertEqual(updated.status_code, 200, updated.data)
        support_request.refresh_from_db()
        self.assertEqual(support_request.status, "in_progress")
        reply = SupportMessage.objects.get(request=support_request)
        self.assertEqual(reply.author, admin)
        self.assertEqual(reply.body, "Nous vérifions votre demande.")
        self.assertTrue(
            AuditLog.objects.filter(
                actor=admin,
                action="support_ticket_updated",
                object_id=str(support_request.pk),
            ).exists()
        )

        client_token = self.client.post(
            "/api/auth/token/",
            {
                "username": requester.username,
                "password": "RegularClient!9234Pass",
            },
            format="json",
        )
        self.client.credentials(
            HTTP_AUTHORIZATION=f"Bearer {client_token.data['access']}"
        )
        denied = self.client.patch(
            "/api/admin/support/",
            {"id": support_request.pk, "status": "closed"},
            format="json",
        )
        self.assertEqual(denied.status_code, 403)

    @patch.dict(
        os.environ,
        {
            "MADABANK_ADMIN_USERNAME": "mada_business_admin",
            "MADABANK_ADMIN_EMAIL": "admin@mada.test",
            "MADABANK_ADMIN_PASSWORD": "SecureAdmin!9234Pass",
        },
    )
    def test_admin_adjustments_update_wallet_and_create_ledger_and_audit(self):
        call_command("create_business_admin", stdout=io.StringIO())
        admin = get_user_model().objects.get(username="mada_business_admin")
        client_user = get_user_model().objects.create_user(
            username="adjustment_client",
            password="RegularClient!9234Pass",
        )
        wallet = ensure_demo_wallet(client_user)
        token = self.client.post(
            "/api/auth/token/",
            {"username": admin.username, "password": self.password},
            format="json",
        )
        self.client.credentials(
            HTTP_AUTHORIZATION=f"Bearer {token.data['access']}"
        )

        response = self.client.post(
            "/api/admin/adjustments/",
            {"wallet_id": wallet.pk, "amount": "1250.00", "note": "Test audité"},
            format="json",
        )

        self.assertEqual(response.status_code, 201, response.data)
        wallet.refresh_from_db()
        self.assertEqual(wallet.balance, 501250)
        adjustment = Transaction.objects.get(reference=response.data["reference"])
        self.assertEqual(adjustment.owner, client_user)
        self.assertEqual(adjustment.ledger_entry.destination_wallet, wallet)
        self.assertTrue(
            AuditLog.objects.filter(
                actor=admin,
                action="demo_wallet_adjusted",
                object_id=str(wallet.pk),
            ).exists()
        )

        rejected = self.client.post(
            "/api/admin/adjustments/",
            {"wallet_id": wallet.pk, "amount": "-600000", "note": "Trop élevé"},
            format="json",
        )
        self.assertEqual(rejected.status_code, 400)
        wallet.refresh_from_db()
        self.assertEqual(wallet.balance, 501250)

    @patch.dict(
        os.environ,
        {
            "MADABANK_ADMIN_USERNAME": "mada_business_admin",
            "MADABANK_ADMIN_EMAIL": "admin@mada.test",
            "MADABANK_ADMIN_PASSWORD": "SecureAdmin!9234Pass",
        },
    )
    def test_second_business_admin_is_refused_by_unique_database_key(self):
        call_command("create_business_admin", stdout=io.StringIO())
        duplicate = get_user_model().objects.create_user(
            username="second_business_admin",
            password="AnotherSecure!9234Pass",
        )
        duplicate.profile.role = Profile.Role.ADMIN
        with transaction.atomic():
            with self.assertRaises(IntegrityError):
                duplicate.profile.save()


class ProfileTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.user = get_user_model().objects.create_user(
            username="profile_user",
            email="profile@example.test",
            password="ProfilePass!9234",
            first_name="Aina",
            last_name="Rabe",
        )
        self.client.force_authenticate(self.user)

    def test_profile_read_and_authorized_update(self):
        response = self.client.patch(
            "/api/auth/me/",
            {
                "first_name": "Hery",
                "last_name": "Rakoto",
                "phone": "+261340111222",
                "address": "Antananarivo",
                "role": "admin",
                "balance": "999999",
            },
            format="json",
        )
        self.assertEqual(response.status_code, 200)
        self.user.refresh_from_db()
        self.user.profile.refresh_from_db()
        self.assertEqual(self.user.first_name, "Hery")
        self.assertEqual(self.user.profile.phone, "+261340111222")
        self.assertEqual(self.user.profile.address, "Antananarivo")
        self.assertEqual(self.user.profile.role, Profile.Role.CLIENT)

    def test_password_change_validates_inputs_and_hashes_new_password(self):
        refresh_token = str(RefreshToken.for_user(self.user))
        same_password = self.client.post(
            "/api/auth/password/",
            {
                "old_password": "ProfilePass!9234",
                "new_password": "ProfilePass!9234",
                "confirm_password": "ProfilePass!9234",
            },
            format="json",
        )
        mismatch = self.client.post(
            "/api/auth/password/",
            {
                "old_password": "ProfilePass!9234",
                "new_password": "CedarOcean!783Pass",
                "confirm_password": "AnotherOcean!783Pass",
            },
            format="json",
        )
        invalid_current = self.client.post(
            "/api/auth/password/",
            {
                "old_password": "wrong-password",
                "new_password": "CedarOcean!783Pass",
                "confirm_password": "CedarOcean!783Pass",
            },
            format="json",
        )

        self.assertEqual(same_password.status_code, 400)
        self.assertIn("new_password", same_password.data)
        self.assertEqual(mismatch.status_code, 400)
        self.assertIn("confirm_password", mismatch.data)
        self.assertEqual(invalid_current.status_code, 400)
        self.assertIn("old_password", invalid_current.data)
        self.assertTrue(self.user.check_password("ProfilePass!9234"))

        changed = self.client.post(
            "/api/auth/password/",
            {
                "old_password": "ProfilePass!9234",
                "new_password": "CedarOcean!783Pass",
                "confirm_password": "CedarOcean!783Pass",
            },
            format="json",
        )

        self.assertEqual(changed.status_code, 200, changed.data)
        self.user.refresh_from_db()
        self.assertTrue(self.user.check_password("CedarOcean!783Pass"))
        self.assertFalse(self.user.check_password("ProfilePass!9234"))
        refresh = APIClient().post(
            "/api/auth/token/refresh/",
            {"refresh": refresh_token},
            format="json",
        )
        self.assertEqual(refresh.status_code, 401)

    def test_password_change_requires_application_user_and_accepts_admin_role(self):
        anonymous = APIClient().post(
            "/api/auth/password/",
            {
                "old_password": "ProfilePass!9234",
                "new_password": "CedarOcean!783Pass",
                "confirm_password": "CedarOcean!783Pass",
            },
            format="json",
        )
        self.assertEqual(anonymous.status_code, 401)

        admin = get_user_model().objects.create_user(
            username="password_admin",
            password="AdminCurrent!9234",
            is_staff=True,
        )
        admin.profile.role = Profile.Role.ADMIN
        admin.profile.save()
        admin_client = APIClient()
        admin_client.force_authenticate(admin)
        response = admin_client.post(
            "/api/auth/password/",
            {
                "old_password": "AdminCurrent!9234",
                "new_password": "AdminChanged!7234",
                "confirm_password": "AdminChanged!7234",
            },
            format="json",
        )

        self.assertEqual(response.status_code, 200, response.data)
        admin.refresh_from_db()
        self.assertTrue(admin.check_password("AdminChanged!7234"))

    def test_profile_rejects_duplicate_email(self):
        get_user_model().objects.create_user(
            username="other_profile",
            email="taken@example.test",
            password="ProfilePass!9234",
        )
        response = self.client.patch(
            "/api/auth/me/",
            {"email": "taken@example.test"},
            format="json",
        )
        self.assertEqual(response.status_code, 400)

    def test_profile_photo_upload_and_delete(self):
        png_buffer = io.BytesIO()
        PILImage.new("RGBA", (2, 2), (40, 120, 200, 255)).save(
            png_buffer,
            format="PNG",
        )
        png = png_buffer.getvalue()
        upload = SimpleUploadedFile(
            "avatar.png",
            png,
            content_type="image/png",
        )
        response = self.client.post(
            "/api/auth/me/photo/",
            {"photo": upload},
            format="multipart",
        )
        self.assertEqual(response.status_code, 200)
        self.user.profile.refresh_from_db()
        self.assertTrue(bool(self.user.profile.avatar))
        deleted = self.client.delete("/api/auth/me/photo/")
        self.assertEqual(deleted.status_code, 200)
        self.user.profile.refresh_from_db()
        self.assertFalse(bool(self.user.profile.avatar))

    def test_profile_rejects_invalid_photo(self):
        upload = SimpleUploadedFile(
            "danger.exe",
            b"MZ-not-an-image",
            content_type="application/octet-stream",
        )
        response = self.client.post(
            "/api/auth/me/photo/",
            {"photo": upload},
            format="multipart",
        )
        self.assertEqual(response.status_code, 400)


class ResetDemoDataTests(TestCase):
    def test_selected_clients_and_related_records_are_deleted_but_globals_survive(self):
        user = get_user_model().objects.create_user(
            username="demo_to_remove",
            password="DemoAccount!9234Pass",
        )
        ensure_demo_wallet(user)
        outstanding = OutstandingToken.objects.create(
            user=user,
            jti="reset-demo-token",
            token="fixture-token",
            created_at=timezone.now(),
            expires_at=timezone.now() + timedelta(days=1),
        )
        BlacklistedToken.objects.create(token=outstanding)
        institution = Institution.objects.create(
            name="Institution conservée",
            short_name="KEEP",
            category=Institution.Category.BANK,
        )
        database_label = os.path.basename(str(connection.settings_dict["NAME"]))
        confirmation = f"DELETE DEMO DATA FROM {database_label}"
        with tempfile.TemporaryDirectory() as backup_dir, patch(
            "builtins.input", return_value=confirmation
        ):
            call_command(
                "reset_demo_data",
                user_ids=[user.pk],
                confirm_database=database_label,
                backup_dir=backup_dir,
                stdout=io.StringIO(),
            )
            self.assertTrue(os.listdir(backup_dir))

        self.assertFalse(get_user_model().objects.filter(pk=user.pk).exists())
        self.assertTrue(Institution.objects.filter(pk=institution.pk).exists())
        self.assertFalse(DemoWallet.objects.filter(owner_id=user.pk).exists())
        self.assertFalse(Transaction.objects.filter(owner_id=user.pk).exists())
        self.assertFalse(OutstandingToken.objects.filter(pk=outstanding.pk).exists())
        self.assertFalse(BlacklistedToken.objects.filter(token=outstanding).exists())

    def test_reset_refuses_a_technical_superuser(self):
        technical = get_user_model().objects.create_superuser(
            username="maintenance",
            email="maintenance@mada.test",
            password="Maintenance!9234Pass",
        )
        with self.assertRaises(CommandError):
            call_command(
                "reset_demo_data",
                user_ids=[technical.pk],
                confirm_database=os.path.basename(
                    str(connection.settings_dict["NAME"])
                ),
                backup_dir=tempfile.gettempdir(),
                stdout=io.StringIO(),
            )
        self.assertTrue(get_user_model().objects.filter(pk=technical.pk).exists())
