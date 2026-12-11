from uuid import uuid4

from rest_framework import serializers, status
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.audit.models import AuditLog
from apps.accounts.permissions import IsClientRole
from apps.transactions.models import Transaction
from .models import Merchant


class MerchantSerializer(serializers.ModelSerializer):
    class Meta:
        model = Merchant
        fields = ["id", "business_name", "registration_number", "phone", "address", "is_active", "qr_code", "created_at"]
        read_only_fields = ["id", "is_active", "qr_code", "created_at"]

    def validate_business_name(self, value):
        value = value.strip()
        if not value:
            raise serializers.ValidationError(
                "Le nom commercial est obligatoire."
            )
        return value

    def validate_phone(self, value):
        value = value.strip()
        if not value:
            raise serializers.ValidationError(
                "Le numéro de téléphone est obligatoire."
            )
        return value

    def validate_registration_number(self, value):
        return value.strip()

    def validate_address(self, value):
        return value.strip()


class MerchantView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request):
        merchant = Merchant.objects.filter(owner=request.user).first()
        if not merchant:
            return Response({"detail": "Aucun profil marchand."}, status=status.HTTP_404_NOT_FOUND)
        return Response(MerchantSerializer(merchant).data)

    def post(self, request):
        if hasattr(request.user, "merchant_profile"):
            return Response(MerchantSerializer(request.user.merchant_profile).data)
        serializer = MerchantSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        merchant = Merchant.objects.create(owner=request.user, qr_code=f"MB-{uuid4().hex[:12].upper()}", **serializer.validated_data)
        AuditLog.objects.create(actor=request.user, action="merchant_activated", object_type="Merchant", object_id=str(merchant.id))
        return Response(MerchantSerializer(merchant).data, status=status.HTTP_201_CREATED)

    def patch(self, request):
        merchant = Merchant.objects.filter(owner=request.user).first()
        if not merchant:
            return Response({"detail": "Aucun profil marchand."}, status=status.HTTP_404_NOT_FOUND)
        serializer = MerchantSerializer(merchant, data=request.data, partial=True)
        serializer.is_valid(raise_exception=True)
        serializer.save()
        return Response(MerchantSerializer(merchant).data)


class MerchantDashboardView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request):
        merchant = Merchant.objects.filter(owner=request.user).first()
        if not merchant:
            return Response({"detail": "Aucun profil marchand."}, status=status.HTTP_404_NOT_FOUND)
        payments = Transaction.objects.filter(
            kind=Transaction.Kind.QR_PAYMENT,
            ledger_entry__destination_code=f"SIMULATED_MERCHANT:{merchant.pk}",
        )
        from django.db.models import Sum
        total = payments.aggregate(total=Sum("amount"))["total"] or 0
        return Response({
            "merchant": MerchantSerializer(merchant).data,
            "payment_count": payments.count(),
            "total_received": str(total),
            "recent_payments": [{
                "id": item.id,
                "amount": str(item.amount),
                "reference": item.reference,
                "status": item.status,
                "created_at": item.created_at,
            } for item in payments.order_by("-created_at")[:20]],
        })
