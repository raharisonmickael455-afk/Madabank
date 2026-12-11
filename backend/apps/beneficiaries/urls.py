from django.urls import path

from .views import BeneficiaryDetailView, BeneficiaryListView

urlpatterns = [
    path("", BeneficiaryListView.as_view()),
    path("<int:pk>/", BeneficiaryDetailView.as_view()),
]
