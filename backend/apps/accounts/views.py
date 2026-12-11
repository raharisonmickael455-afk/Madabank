import binascii
import logging
import os
import uuid
from io import BytesIO

from django.contrib.auth import get_user_model
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError
from django.db import transaction
from django.db.models import F, Value
from django.db.models.functions import Replace
from rest_framework import serializers, status
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView
from django.contrib.auth.tokens import default_token_generator
from django.utils.encoding import force_str
from django.utils.http import urlsafe_base64_decode
from rest_framework_simplejwt.token_blacklist.models import (
    BlacklistedToken,
    OutstandingToken,
)
from rest_framework_simplejwt.exceptions import TokenError
from rest_framework_simplejwt.tokens import RefreshToken
from PIL import Image
from django.core.files.base import ContentFile

from apps.banking.services import ensure_demo_wallet
from .models import Profile
from .permissions import IsApplicationUser
from .password_reset import (
    PasswordResetDeliveryError,
    PasswordResetDeliveryUnavailable,
    canonicalize_phone,
    email_delivery_configuration_problem,
    is_delivery_configured,
    phone_lookup_values,
    send_password_reset_email,
    send_password_reset_sms,
)
from .throttles import (
    PasswordResetConfirmThrottle,
    PasswordResetIdentifierThrottle,
    PasswordResetIpThrottle,
)

logger = logging.getLogger(__name__)


class UserSerializer(serializers.ModelSerializer):
    role = serializers.CharField(source="profile.role", read_only=True)
    phone = serializers.CharField(source="profile.phone", required=False)
    first_name = serializers.CharField(required=False, allow_blank=True, max_length=100)
    last_name = serializers.CharField(required=False, allow_blank=True, max_length=100)
    address = serializers.CharField(source="profile.address", required=False, allow_blank=True, max_length=255)
    avatar = serializers.SerializerMethodField()

    class Meta:
        model = get_user_model()
        fields = ["id", "username", "email", "first_name", "last_name", "phone", "address", "avatar", "role"]
        read_only_fields = ["id", "username", "role"]

    def validate_email(self, value):
        if value:
            queryset = get_user_model().objects.filter(email__iexact=value)
            if self.instance:
                queryset = queryset.exclude(pk=self.instance.pk)
            if queryset.exists():
                raise serializers.ValidationError("Cette adresse e-mail est deja utilisee.")
        return value

    def get_avatar(self, obj):
        avatar = getattr(getattr(obj, "profile", None), "avatar", None)
        if not avatar:
            return None
        request = self.context.get("request")
        url = avatar.url
        return request.build_absolute_uri(url) if request else url

    def update(self, instance, validated_data):
        profile_data = validated_data.pop("profile", {})
        instance.email = validated_data.get("email", instance.email)
        instance.first_name = validated_data.get("first_name", instance.first_name)
        instance.last_name = validated_data.get("last_name", instance.last_name)
        instance.save()
        profile = instance.profile
        profile.first_name = instance.first_name
        profile.last_name = instance.last_name
        if "phone" in profile_data:
            profile.phone = profile_data["phone"]
        if "address" in profile_data:
            profile.address = profile_data["address"]
        profile.save()
        return instance


class RegisterSerializer(serializers.Serializer):
    username = serializers.CharField(max_length=150)
    email = serializers.EmailField()
    password = serializers.CharField(write_only=True)
    first_name = serializers.CharField(max_length=100)
    last_name = serializers.CharField(max_length=100)
    phone = serializers.CharField(max_length=20)

    def to_internal_value(self, data):
        if "role" in data:
            raise serializers.ValidationError(
                {"role": "Le rôle est attribué uniquement par l’administration."}
            )
        return super().to_internal_value(data)

    def validate_username(self, value):
        if get_user_model().objects.filter(username__iexact=value).exists():
            raise serializers.ValidationError("Ce nom d'utilisateur existe deja.")
        return value

    def validate_password(self, value):
        try:
            validate_password(value)
        except ValidationError as exc:
            raise serializers.ValidationError(list(exc))
        return value


class PasswordResetRequestSerializer(serializers.Serializer):
    method = serializers.ChoiceField(choices=("email", "phone"))
    email = serializers.EmailField(required=False)
    phone = serializers.CharField(required=False, max_length=20)

    def validate_phone(self, value):
        try:
            return canonicalize_phone(value)
        except ValueError as exc:
            raise serializers.ValidationError(
                "Saisissez un numéro international ou un numéro local malgache valide."
            ) from exc

    def validate(self, attrs):
        method = attrs["method"]
        if method == "email" and not attrs.get("email"):
            raise serializers.ValidationError(
                {"email": "Ce champ est obligatoire pour une récupération par e-mail."}
            )
        if method == "phone" and not attrs.get("phone"):
            raise serializers.ValidationError(
                {"phone": "Ce champ est obligatoire pour une récupération par téléphone."}
            )
        return attrs


class PasswordResetConfirmSerializer(serializers.Serializer):
    uid = serializers.CharField()
    token = serializers.CharField()
    new_password = serializers.CharField(write_only=True)
    confirm_password = serializers.CharField(write_only=True)

    def validate(self, attrs):
        if attrs["new_password"] != attrs["confirm_password"]:
            raise serializers.ValidationError(
                {"confirm_password": "Les mots de passe ne correspondent pas."}
            )
        return attrs


class PasswordChangeSerializer(serializers.Serializer):
    old_password = serializers.CharField(write_only=True, trim_whitespace=False)
    new_password = serializers.CharField(write_only=True, trim_whitespace=False)
    confirm_password = serializers.CharField(
        write_only=True,
        trim_whitespace=False,
    )

    def validate(self, attrs):
        user = self.context["request"].user
        if not user.check_password(attrs["old_password"]):
            raise serializers.ValidationError(
                {"old_password": "Mot de passe actuel incorrect."}
            )
        if attrs["new_password"] == attrs["old_password"]:
            raise serializers.ValidationError(
                {"new_password": "Le nouveau mot de passe doit être différent."}
            )
        if attrs["new_password"] != attrs["confirm_password"]:
            raise serializers.ValidationError(
                {"confirm_password": "Les mots de passe ne correspondent pas."}
            )
        try:
            validate_password(attrs["new_password"], user)
        except ValidationError as exc:
            raise serializers.ValidationError(
                {"new_password": list(exc.messages)}
            ) from exc
        return attrs


class PasswordResetRequestView(APIView):
    permission_classes = [AllowAny]
    throttle_classes = [
        PasswordResetIpThrottle,
        PasswordResetIdentifierThrottle,
    ]

    def post(self, request):
        serializer = PasswordResetRequestSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        method = data["method"]

        if not is_delivery_configured(method):
            if method == "email":
                detail = email_delivery_configuration_problem() or (
                    "La récupération par e-mail est temporairement indisponible."
                )
            else:
                detail = (
                    "La récupération par SMS n’est pas disponible tant qu’un "
                    "fournisseur n’a pas été intégré et testé."
                )
            return Response(
                {"detail": detail},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

        if method == "email":
            user = (
                get_user_model()
                .objects.filter(is_active=True, email__iexact=data["email"])
                .order_by("pk")
                .first()
            )
            contact = data["email"]
        else:
            digits = phone_lookup_values(data["phone"])
            phone_expression = F("phone")
            for character in ("+", " ", "-", "(", ")", "."):
                phone_expression = Replace(
                    phone_expression,
                    Value(character),
                    Value(""),
                )
            user_id = (
                Profile.objects.annotate(normalized_phone=phone_expression)
                .filter(normalized_phone__in=digits)
                .order_by("user_id")
                .values_list("user_id", flat=True)
                .first()
            )
            user = (
                get_user_model().objects.filter(pk=user_id, is_active=True).first()
                if user_id is not None
                else None
            )
            contact = data["phone"]

        if user is not None:
            try:
                if method == "email":
                    send_password_reset_email(user)
                else:
                    send_password_reset_sms(user, contact)
            except (
                PasswordResetDeliveryError,
                PasswordResetDeliveryUnavailable,
            ) as exc:
                logger.error(
                    "Password-reset delivery failed (channel=%s error_type=%s)",
                    method,
                    type(exc).__name__,
                )

        return Response(
            {
                "detail": (
                    "Demande reçue. Si un compte correspond et que le service peut "
                    "traiter la demande, les instructions seront envoyées par le "
                    "canal choisi. Si aucun e-mail n’arrive, vérifiez les coordonnées "
                    "ou contactez l’assistance. Cette réponse ne confirme pas "
                    "l’existence d’un compte ni la livraison d’un message."
                )
            },
            status=status.HTTP_202_ACCEPTED,
        )


class PasswordResetConfirmView(APIView):
    permission_classes = [AllowAny]
    throttle_classes = [PasswordResetConfirmThrottle]

    def post(self, request):
        serializer = PasswordResetConfirmSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data

        try:
            user_id = force_str(urlsafe_base64_decode(data["uid"]))
            user = get_user_model().objects.filter(pk=user_id).first()
        except (binascii.Error, OverflowError, TypeError, ValueError, UnicodeDecodeError):
            user = None

        if (
            user is None
            or not user.is_active
            or not default_token_generator.check_token(user, data["token"])
        ):
            return Response(
                {"detail": "Ce lien est invalide ou a expiré. Demandez-en un nouveau."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        try:
            validate_password(data["new_password"], user)
        except ValidationError as exc:
            return Response(
                {"new_password": list(exc.messages)},
                status=status.HTTP_400_BAD_REQUEST,
            )

        with transaction.atomic():
            user.set_password(data["new_password"])
            user.save(update_fields=["password"])
            _revoke_user_refresh_tokens(user)

        return Response(
            {"detail": "Votre mot de passe a été réinitialisé. Connectez-vous à nouveau."},
            status=status.HTTP_200_OK,
        )


class RegisterView(APIView):
    permission_classes = [AllowAny]

    @transaction.atomic
    def post(self, request):
        serializer = RegisterSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        user = get_user_model().objects.create_user(
            username=data["username"], email=data["email"], password=data["password"],
            first_name=data["first_name"], last_name=data["last_name"],
        )
        user.profile.phone = data["phone"]
        user.profile.save(update_fields=["phone"])
        ensure_demo_wallet(user)
        return Response(UserSerializer(user, context={"request": request}).data, status=status.HTTP_201_CREATED)


class MeView(APIView):
    permission_classes = [IsApplicationUser]

    def get(self, request):
        return Response(UserSerializer(request.user, context={"request": request}).data)

    def patch(self, request):
        serializer = UserSerializer(request.user, data=request.data, partial=True, context={"request": request})
        serializer.is_valid(raise_exception=True)
        serializer.save()
        return Response(UserSerializer(request.user, context={"request": request}).data)


class ProfilePhotoView(APIView):
    permission_classes = [IsApplicationUser]

    def post(self, request):
        upload = request.FILES.get("photo")
        if upload is None:
            return Response(
                {"detail": "Aucune photo n'a ete fournie."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        allowed_types = {
            "image/jpeg": ".jpg",
            "image/png": ".png",
            "image/webp": ".webp",
        }
        if upload.content_type not in allowed_types:
            return Response(
                {"detail": "Format de photo refuse."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if upload.size > 2 * 1024 * 1024:
            return Response(
                {"detail": "La photo ne doit pas depasser 2 Mo."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        try:
            upload.seek(0)
            image = Image.open(upload)
            image.verify()
            upload.seek(0)
            image = Image.open(upload)
            image_format = (image.format or "").upper()
            if image_format not in {"JPEG", "PNG", "WEBP"}:
                raise ValueError("Format image invalide")
            image = image.convert("RGB" if image_format == "JPEG" else "RGBA")
            image.thumbnail((1024, 1024))
            buffer = BytesIO()
            save_format = "JPEG" if image_format == "JPEG" else ("PNG" if image_format == "PNG" else "WEBP")
            image.save(buffer, format=save_format, quality=88)
        except (OSError, SyntaxError, ValueError, Image.DecompressionBombError):
            return Response(
                {"detail": "Le fichier n'est pas une image valide."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        profile = request.user.profile
        if profile.avatar:
            profile.avatar.delete(save=False)
        extension = allowed_types[upload.content_type]
        filename = f"{uuid.uuid4().hex}{extension}"
        profile.avatar.save(filename, ContentFile(buffer.getvalue()), save=True)
        return Response(UserSerializer(request.user, context={"request": request}).data)

    def delete(self, request):
        profile = request.user.profile
        if profile.avatar:
            profile.avatar.delete(save=True)
        return Response(UserSerializer(request.user, context={"request": request}).data)


class PasswordView(APIView):
    permission_classes = [IsApplicationUser]

    def post(self, request):
        serializer = PasswordChangeSerializer(
            data=request.data,
            context={"request": request},
        )
        serializer.is_valid(raise_exception=True)
        with transaction.atomic():
            request.user.set_password(serializer.validated_data["new_password"])
            request.user.save(update_fields=["password"])
            _revoke_user_refresh_tokens(request.user)
        return Response({"detail": "Mot de passe modifié."})


class LogoutView(APIView):
    permission_classes = [IsApplicationUser]

    def post(self, request):
        raw_refresh = request.data.get("refresh")
        if not isinstance(raw_refresh, str) or not raw_refresh.strip():
            return Response(
                {"detail": "Un jeton de renouvellement est requis."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        try:
            refresh = RefreshToken(raw_refresh)
            if str(refresh.get("user_id")) != str(request.user.pk):
                return Response(
                    {"detail": "Ce jeton n'appartient pas à cette session."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            refresh.blacklist()
        except TokenError:
            return Response(
                {"detail": "Le jeton de renouvellement est invalide ou expiré."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        return Response(status=status.HTTP_205_RESET_CONTENT)


def _revoke_user_refresh_tokens(user):
    for outstanding_token in OutstandingToken.objects.filter(user=user):
        BlacklistedToken.objects.get_or_create(token=outstanding_token)
