from django.urls import path

from .views import (
    AccountDetailView,
    AccountListView,
    DashboardView,
    DestinationLookupView,
    InternalTransferView,
)

urlpatterns = [
    path("", AccountListView.as_view()),
    path("dashboard/", DashboardView.as_view()),
    path("transfer/internal/", InternalTransferView.as_view()),
    path("destinations/", DestinationLookupView.as_view()),
    path("<int:pk>/", AccountDetailView.as_view()),
]
