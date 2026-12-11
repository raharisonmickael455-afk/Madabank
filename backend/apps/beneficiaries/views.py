from rest_framework import serializers, status
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.institutions.models import Institution
from apps.accounts.permissions import IsClientRole
from .models import Beneficiary
from django.db.models import Q


class BeneficiarySerializer(serializers.ModelSerializer):
    institution_name = serializers.CharField(source="institution.name", read_only=True)

    class Meta:
        model = Beneficiary
        fields = ["id", "name", "institution", "institution_name", "account_number", "created_at", "updated_at"]
        read_only_fields = ["id", "created_at", "updated_at"]

    def validate_name(self, value):
        value = value.strip()
        if not value:
            raise serializers.ValidationError("Le nom du bénéficiaire est requis.")
        return value

    def validate_institution(self, value):
        if not value.is_active:
            raise serializers.ValidationError(
                "Cette institution n’accepte pas de nouveaux bénéficiaires."
            )
        return value

    def validate_account_number(self, value):
        value = value.strip()
        if not value:
            raise serializers.ValidationError(
                "Le numéro de compte du bénéficiaire est requis."
            )
        return value

    def validate(self, attrs):
        request = self.context.get("request")
        if request is None:
            return attrs
        institution = attrs.get(
            "institution",
            self.instance.institution if self.instance else None,
        )
        account_number = attrs.get(
            "account_number",
            self.instance.account_number if self.instance else None,
        )
        if institution and account_number:
            existing = Beneficiary.objects.filter(
                owner=request.user,
                institution=institution,
                account_number=account_number,
            )
            if self.instance:
                existing = existing.exclude(pk=self.instance.pk)
            if existing.exists():
                raise serializers.ValidationError(
                    {"account_number": "Ce bénéficiaire existe déjà."}
                )
        return attrs


class BeneficiaryListView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request):
        queryset = Beneficiary.objects.filter(owner=request.user)
        search = request.query_params.get("search", "").strip()
        if search:
            queryset = queryset.filter(
                Q(name__icontains=search) | Q(account_number__icontains=search)
            )
        return Response(BeneficiarySerializer(queryset, many=True).data)

    def post(self, request):
        serializer = BeneficiarySerializer(
            data=request.data,
            context={"request": request},
        )
        serializer.is_valid(raise_exception=True)
        beneficiary = Beneficiary.objects.create(owner=request.user, **serializer.validated_data)
        return Response(BeneficiarySerializer(beneficiary).data, status=status.HTTP_201_CREATED)


class BeneficiaryDetailView(APIView):
    permission_classes = [IsClientRole]

    def get_object(self, request, pk):
        return Beneficiary.objects.filter(pk=pk, owner=request.user).first()

    def get(self, request, pk):
        beneficiary = self.get_object(request, pk)
        if not beneficiary:
            return Response({"detail": "Beneficiaire introuvable."}, status=status.HTTP_404_NOT_FOUND)
        return Response(BeneficiarySerializer(beneficiary).data)

    def patch(self, request, pk):
        beneficiary = self.get_object(request, pk)
        if not beneficiary:
            return Response({"detail": "Beneficiaire introuvable."}, status=status.HTTP_404_NOT_FOUND)
        serializer = BeneficiarySerializer(
            beneficiary,
            data=request.data,
            partial=True,
            context={"request": request},
        )
        serializer.is_valid(raise_exception=True)
        serializer.save()
        return Response(BeneficiarySerializer(beneficiary).data)

    def delete(self, request, pk):
        beneficiary = self.get_object(request, pk)
        if not beneficiary:
            return Response({"detail": "Beneficiaire introuvable."}, status=status.HTTP_404_NOT_FOUND)
        beneficiary.delete()
        return Response({"detail": "Beneficiaire supprime."})
