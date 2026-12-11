import base64
import json
import re
import smtplib
from typing import Callable, Protocol
from urllib.error import URLError
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit
from urllib.request import Request, urlopen

from django.conf import settings
from django.contrib.auth.tokens import default_token_generator
from django.core.mail import BadHeaderError, EmailMultiAlternatives
from django.template.loader import render_to_string
from django.utils.encoding import force_bytes
from django.utils.http import urlsafe_base64_encode

class PasswordResetDeliveryUnavailable(Exception):
    pass


class PasswordResetDeliveryError(Exception):
    pass


class SmsProvider(Protocol):
    def send(self, destination: str, message: str) -> None: ...


_SMS_PROVIDER_FACTORIES: dict[str, Callable[[str, str], SmsProvider]] = {}


def canonicalize_phone(value):
    compact = re.sub(r"[\s().-]", "", value.strip())
    digits = re.sub(r"\D", "", compact)

    if compact.startswith("+") and 7 <= len(digits) <= 15:
        return f"+{digits}"
    if digits.startswith("00") and 7 <= len(digits[2:]) <= 15:
        return f"+{digits[2:]}"
    if len(digits) == 10 and digits.startswith("0"):
        return f"+261{digits[1:]}"
    if len(digits) == 9:
        return f"+261{digits}"
    if digits.startswith("261") and 7 <= len(digits) <= 15:
        return f"+{digits}"
    raise ValueError("Numéro non pris en charge.")


def phone_lookup_values(phone):
    digits = re.sub(r"\D", "", canonicalize_phone(phone))
    values = {digits}
    if digits.startswith("261"):
        national = digits[3:]
        values.add(national)
        values.add(f"0{national}")
    return values


def _frontend_reset_url_is_configured():
    reset_url = getattr(settings, "FRONTEND_PASSWORD_RESET_URL", "") or getattr(
        settings, "FRONTEND_RESET_URL", ""
    )
    if not reset_url:
        return False
    try:
        parsed = urlsplit(reset_url)
    except ValueError:
        return False
    if parsed.scheme == "https" and parsed.netloc:
        return True
    return (
        settings.DEBUG
        and parsed.scheme == "http"
        and parsed.hostname in {"localhost", "127.0.0.1"}
        and parsed.port is not None
    )


def email_delivery_configuration_problem():
    required = {
        "EMAIL_HOST": settings.EMAIL_HOST,
        "DEFAULT_FROM_EMAIL": settings.DEFAULT_FROM_EMAIL,
    }
    missing = [name for name, value in required.items() if not str(value).strip()]
    if not _frontend_reset_url_is_configured():
        missing.append("FRONTEND_PASSWORD_RESET_URL")
    if settings.EMAIL_USE_TLS and settings.EMAIL_USE_SSL:
        return "EMAIL_USE_TLS et EMAIL_USE_SSL ne peuvent pas être activés simultanément."
    if settings.EMAIL_PORT < 1 or settings.EMAIL_PORT > 65535:
        return "EMAIL_PORT doit être compris entre 1 et 65535."
    if bool(settings.EMAIL_HOST_USER) != bool(settings.EMAIL_HOST_PASSWORD):
        missing.append("EMAIL_HOST_USER et EMAIL_HOST_PASSWORD doivent être renseignés ensemble")
    backend = settings.EMAIL_BACKEND
    test_backend = (
        settings.DEBUG
        and backend == "django.core.mail.backends.locmem.EmailBackend"
    )
    smtp_backend = backend == "django.core.mail.backends.smtp.EmailBackend"
    if not smtp_backend and not test_backend:
        return "EMAIL_BACKEND doit utiliser le backend SMTP Django."
    if missing:
        return "Configuration SMTP incomplète : " + ", ".join(missing) + "."
    return None


def is_delivery_configured(method):
    if method == "email":
        return email_delivery_configuration_problem() is None
    if method != "phone" or not settings.SMS_ENABLED:
        return False
    return bool(
        settings.SMS_PROVIDER in _SMS_PROVIDER_FACTORIES
        and settings.SMS_API_KEY
        and settings.SMS_SENDER
        and _frontend_reset_url_is_configured()
    )


def build_reset_url(user, token):
    if not _frontend_reset_url_is_configured():
        raise PasswordResetDeliveryUnavailable

    uid = urlsafe_base64_encode(force_bytes(user.pk))
    reset_url = getattr(settings, "FRONTEND_PASSWORD_RESET_URL", "") or getattr(
        settings, "FRONTEND_RESET_URL", ""
    )
    parsed = urlsplit(reset_url)
    parameters = [("uid", uid), ("token", token)]
    if parsed.fragment:
        fragment_path, _, fragment_query = parsed.fragment.partition("?")
        query = urlencode(
            [*parse_qsl(fragment_query, keep_blank_values=True), *parameters]
        )
        fragment = f"{fragment_path}?{query}"
        return urlunsplit(parsed._replace(fragment=fragment))

    query = urlencode([*parse_qsl(parsed.query, keep_blank_values=True), *parameters])
    return urlunsplit(parsed._replace(query=query))


def build_reset_app_url(user, token):
    app_url = settings.FRONTEND_PASSWORD_RESET_APP_URL
    try:
        parsed = urlsplit(app_url)
    except ValueError:
        return ""
    if parsed.scheme != "madabank" or parsed.netloc != "password-reset":
        return ""
    uid = urlsafe_base64_encode(force_bytes(user.pk))
    query = urlencode(
        [*parse_qsl(parsed.query, keep_blank_values=True), ("uid", uid), ("token", token)]
    )
    return urlunsplit(parsed._replace(query=query))


def _expires_in_minutes():
    return max(1, settings.PASSWORD_RESET_TIMEOUT // 60)


def _reset_link(user):
    return build_reset_url(
        user,
        default_token_generator.make_token(user),
    )


def send_password_reset_email(user):
    token = default_token_generator.make_token(user)
    reset_link = build_reset_url(user, token)
    context = {
        "name": user.get_full_name() or user.get_username(),
        "reset_url": reset_link,
        "app_reset_url": build_reset_app_url(user, token),
        "expires_in_minutes": _expires_in_minutes(),
    }
    message = render_to_string(
        "accounts/password_reset_email.txt",
        context,
    )
    try:
        email = EmailMultiAlternatives(
            "Réinitialisation du mot de passe MadaBank",
            message,
            settings.DEFAULT_FROM_EMAIL,
            [user.email],
        )
        email.attach_alternative(
            render_to_string("accounts/password_reset_email.html", context),
            "text/html",
        )
        sent = email.send(fail_silently=False)
    except (OSError, smtplib.SMTPException, BadHeaderError, ValueError) as exc:
        raise PasswordResetDeliveryError from exc
    if sent != 1:
        raise PasswordResetDeliveryError


class TwilioSmsProvider:
    def send(self, destination, message):
        account_sid = settings.TWILIO_ACCOUNT_SID
        credentials = base64.b64encode(
            f"{account_sid}:{settings.TWILIO_AUTH_TOKEN}".encode("utf-8")
        ).decode("ascii")
        request = Request(
            f"https://api.twilio.com/2010-04-01/Accounts/{account_sid}/Messages.json",
            data=urlencode(
                {
                    "To": destination,
                    "From": settings.TWILIO_FROM_NUMBER,
                    "Body": message,
                }
            ).encode("utf-8"),
            headers={
                "Authorization": f"Basic {credentials}",
                "Content-Type": "application/x-www-form-urlencoded",
            },
            method="POST",
        )
        try:
            with urlopen(request, timeout=settings.SMS_PROVIDER_TIMEOUT) as response:
                if response.status != 201:
                    raise PasswordResetDeliveryError
                json.load(response)
        except (URLError, OSError, TimeoutError, json.JSONDecodeError) as exc:
            raise PasswordResetDeliveryError from exc


def get_sms_provider() -> SmsProvider:
    if is_delivery_configured("phone"):
        factory = _SMS_PROVIDER_FACTORIES[settings.SMS_PROVIDER]
        return factory(settings.SMS_API_KEY, settings.SMS_SENDER)
    raise PasswordResetDeliveryUnavailable


def send_password_reset_sms(user, destination):
    reset_link = _reset_link(user)
    message = (
        "MadaBank : choisissez un nouveau mot de passe via ce lien : "
        f"{reset_link} (expiration : {_expires_in_minutes()} min)."
    )
    get_sms_provider().send(destination, message)
