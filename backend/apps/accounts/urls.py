from django.urls import path

from . import views

urlpatterns = [
    path("register/", views.RegisterView.as_view()),
    path("logout/", views.LogoutView.as_view()),
    path(
        "password-reset/request/",
        views.PasswordResetRequestView.as_view(),
        name="password_reset_request",
    ),
    path(
        "password-reset/confirm/",
        views.PasswordResetConfirmView.as_view(),
        name="password_reset_confirm",
    ),
    path("me/", views.MeView.as_view()),
    path("me/photo/", views.ProfilePhotoView.as_view()),
    path("password/", views.PasswordView.as_view()),
]
