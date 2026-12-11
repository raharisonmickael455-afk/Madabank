from django.urls import path

from .views import MerchantDashboardView, MerchantView

urlpatterns = [
    path("", MerchantView.as_view()),
    path("dashboard/", MerchantDashboardView.as_view()),
]
