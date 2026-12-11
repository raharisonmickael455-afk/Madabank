from django.urls import path

from .views import (
    ExternalTransferView,
    TransactionDetailView,
    TransactionListView,
)

urlpatterns = [
    path("", TransactionListView.as_view()),
    path("transfer/external/", ExternalTransferView.as_view()),
    path("<int:pk>/", TransactionDetailView.as_view()),
]
