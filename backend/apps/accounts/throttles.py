import hashlib

from django.conf import settings
from rest_framework.throttling import AnonRateThrottle, SimpleRateThrottle

from .password_reset import canonicalize_phone


class PasswordResetIpThrottle(AnonRateThrottle):
    scope = "password_reset_ip"
    rate = settings.PASSWORD_RESET_IP_RATE


class PasswordResetConfirmThrottle(AnonRateThrottle):
    scope = "password_reset_confirm"
    rate = settings.PASSWORD_RESET_CONFIRM_RATE


class PasswordResetIdentifierThrottle(SimpleRateThrottle):
    scope = "password_reset_identifier"
    rate = settings.PASSWORD_RESET_IDENTIFIER_RATE

    def get_cache_key(self, request, view):
        method = str(request.data.get("method", "")).lower()
        identifier = str(
            request.data.get("email", "")
            if method == "email"
            else request.data.get("phone", "")
        ).strip()
        if not identifier:
            return None
        if method == "email":
            identifier = identifier.casefold()
        else:
            try:
                identifier = canonicalize_phone(identifier)
            except ValueError:
                identifier = "".join(character for character in identifier if character.isdigit())
        digest = hashlib.sha256(identifier.encode("utf-8")).hexdigest()
        return self.cache_format % {
            "scope": self.scope,
            "ident": digest,
        }
