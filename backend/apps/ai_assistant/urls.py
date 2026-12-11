from django.urls import path

from .views import (
    AIChatView,
    AIConversationDetailView,
    AIConversationListView,
    AIConversationResetView,
    AIMessageContinueView,
    AIMessageDeleteView,
    AIMessageEditView,
    AIMessageRegenerateView,
    AIMessageReportView,
)


urlpatterns = [
    path("chat/", AIChatView.as_view()),
    path("reset/", AIConversationResetView.as_view()),
    path("conversations/", AIConversationListView.as_view()),
    path("conversations/<int:pk>/", AIConversationDetailView.as_view()),
    path(
        "conversations/<int:conversation_id>/messages/<int:message_id>/",
        AIMessageDeleteView.as_view(),
    ),
    path(
        "conversations/<int:conversation_id>/messages/<int:message_id>/edit/",
        AIMessageEditView.as_view(),
    ),
    path(
        "conversations/<int:conversation_id>/messages/<int:message_id>/regenerate/",
        AIMessageRegenerateView.as_view(),
    ),
    path(
        "conversations/<int:conversation_id>/messages/<int:message_id>/continue/",
        AIMessageContinueView.as_view(),
    ),
    path(
        "conversations/<int:conversation_id>/messages/<int:message_id>/report/",
        AIMessageReportView.as_view(),
    ),
]
