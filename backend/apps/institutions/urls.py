from django.urls import path

from .views import InstitutionDetailView, InstitutionListView, LinkAccountView

urlpatterns = [
    path("", InstitutionListView.as_view()),
    path("<int:pk>/", InstitutionDetailView.as_view()),
    path("link/", LinkAccountView.as_view()),
]
