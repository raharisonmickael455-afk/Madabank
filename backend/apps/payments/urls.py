from django.urls import path
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.permissions import IsClientRole

class PaymentCapabilitiesView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request):
        return Response({
            "payment_types": ["external_transfer", "qr_payment"],
            "simulation_only": True,
        })


urlpatterns = [path("", PaymentCapabilitiesView.as_view())]
