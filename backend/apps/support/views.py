from rest_framework import serializers, status
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.permissions import IsClientRole
from .models import SupportRequest


class SupportRequestSerializer(serializers.ModelSerializer):
    class Meta:
        model = SupportRequest
        fields = ["id", "subject", "message", "status", "created_at"]
        read_only_fields = ["id", "status", "created_at"]


class SupportListView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request):
        requests = SupportRequest.objects.filter(requester=request.user)
        return Response(SupportRequestSerializer(requests, many=True).data)

    def post(self, request):
        serializer = SupportRequestSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        item = SupportRequest.objects.create(requester=request.user, **serializer.validated_data)
        return Response(SupportRequestSerializer(item).data, status=status.HTTP_201_CREATED)
