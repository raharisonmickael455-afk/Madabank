from django.urls import path

from .views import LoyaltyRewardView, LoyaltyView

urlpatterns = [
    path("", LoyaltyView.as_view()),
    path("reward/", LoyaltyRewardView.as_view()),
]
