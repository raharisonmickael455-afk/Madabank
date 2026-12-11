from django.contrib import admin
from django.urls import include, path
from django.conf import settings
from django.conf.urls.static import static
from rest_framework_simplejwt.views import TokenObtainPairView, TokenRefreshView

urlpatterns = [
    path("admin/", admin.site.urls),
    path("api/auth/token/", TokenObtainPairView.as_view(), name="token_obtain"),
    path("api/auth/token/refresh/", TokenRefreshView.as_view(), name="token_refresh"),
    path("api/auth/", include("apps.accounts.urls")),
    path("api/admin/", include("apps.accounts.admin_urls")),
    path("api/institutions/", include("apps.institutions.urls")),
    path("api/accounts/", include("apps.banking.urls")),
    path("api/transactions/", include("apps.transactions.urls")),
    path("api/beneficiaries/", include("apps.beneficiaries.urls")),
    path("api/merchants/", include("apps.merchants.urls")),
    path("api/payments/", include("apps.payments.urls")),
    path("api/qr/", include("apps.qr_payments.urls")),
    path("api/loyalty/", include("apps.loyalty.urls")),
    path("api/notifications/", include("apps.notifications.urls")),
    path("api/support/", include("apps.support.urls")),
    path("api/ai/", include("apps.ai_assistant.urls")),
]

if settings.DEBUG:
    urlpatterns += static(settings.MEDIA_URL, document_root=settings.MEDIA_ROOT)
