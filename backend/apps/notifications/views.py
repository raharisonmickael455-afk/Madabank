from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.permissions import IsClientRole
from .models import Notification


class NotificationListView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request):
        notifications = Notification.objects.filter(recipient=request.user)
        return Response({
            "unread": notifications.filter(is_read=False).count(),
            "items": [{
                "id": item.id,
                "title": item.title,
                "message": item.message,
                "category": item.category,
                "reference": item.reference,
                "details": item.details,
                "is_read": item.is_read,
                "created_at": item.created_at,
            } for item in notifications[:100]],
        })


class NotificationReadView(APIView):
    permission_classes = [IsClientRole]

    def post(self, request, pk):
        notification = Notification.objects.filter(pk=pk, recipient=request.user).first()
        if not notification:
            return Response({"detail": "Notification introuvable."}, status=404)
        notification.is_read = True
        notification.save(update_fields=["is_read"])
        return Response({"detail": "Notification marquee comme lue."})
