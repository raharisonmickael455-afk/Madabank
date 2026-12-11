from django.urls import path

from apps.accounts.admin_views import (
    AdminAdjustmentView,
    AdminAuditView,
    AdminClientDetailView,
    AdminClientListView,
    AdminDashboardView,
    AdminFinanceView,
    AdminInstitutionDetailView,
    AdminInstitutionListView,
    AdminMerchantDetailView,
    AdminMerchantListView,
    AdminNotificationView,
    AdminSupportView,
    AdminSettingsView,
)

urlpatterns = [
    path("dashboard/", AdminDashboardView.as_view()),
    path("clients/", AdminClientListView.as_view()),
    path("clients/<int:pk>/", AdminClientDetailView.as_view()),
    path("merchants/", AdminMerchantListView.as_view()),
    path("merchants/<int:pk>/", AdminMerchantDetailView.as_view()),
    path("finance/", AdminFinanceView.as_view()),
    path("adjustments/", AdminAdjustmentView.as_view()),
    path("institutions/", AdminInstitutionListView.as_view()),
    path("institutions/<int:pk>/", AdminInstitutionDetailView.as_view()),
    path("support/", AdminSupportView.as_view()),
    path("notifications/", AdminNotificationView.as_view()),
    path("audit/", AdminAuditView.as_view()),
    path("settings/", AdminSettingsView.as_view()),
]
