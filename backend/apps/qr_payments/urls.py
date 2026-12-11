from django.urls import path

from .views import QRPaymentView, QRResolveView

urlpatterns = [
    path("resolve/<str:code>/", QRResolveView.as_view()),
    path("pay/", QRPaymentView.as_view()),
]
