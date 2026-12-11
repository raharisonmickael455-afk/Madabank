
from django.db import transaction
from rest_framework import status
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.permissions import IsClientRole
from apps.audit.models import AuditLog
from apps.notifications.models import Notification
from .models import LoyaltyProfile, LoyaltyReward


class LoyaltyView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request):
        profile, _ = LoyaltyProfile.objects.get_or_create(user=request.user)
        reward = LoyaltyReward.objects.filter(profile=profile).first()
        return Response({
            "points": profile.points,
            "level": profile.level,
            "progress_percent": min(100, (profile.points % 100)),
            "reward": {
                "status": reward.status,
                "amount_ariary": str(reward.amount_ariary),
                "code": reward.code,
            } if reward else None,
            "history": [{
                "points": item.points,
                "reason": item.reason,
                "created_at": item.created_at,
            } for item in profile.history.select_related("rule").order_by("-created_at")[:50]],
        })


class LoyaltyRewardView(APIView):
    permission_classes = [IsClientRole]

    @transaction.atomic
    def post(self, request):
        profile = LoyaltyProfile.objects.select_for_update().get(user=request.user)

        if profile.level < 100:
            return Response(
                {"detail": "Le niveau 100 est necessaire."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        reward = LoyaltyReward.objects.filter(profile=profile).first()
        if reward:
            return Response({
                "detail": "Cette recompense a deja ete attribuee.",
                "code": reward.code,
            })

        reward = LoyaltyReward.objects.create(
            profile=profile,
            amount_ariary=request.data.get("amount_ariary", 10000),
        )

        Notification.objects.create(
            recipient=request.user,
            title="Recompense de niveau 100",
            message="Votre recompense de fidelite est simulee. Aucun paiement reel n'a ete effectue.",
        )

        AuditLog.objects.create(
            actor=request.user,
            action="loyalty_reward_simulated",
            object_type="LoyaltyReward",
            object_id=str(reward.id),
        )

        return Response(
            {
                "detail": "Recompense simulee attribuee.",
                "code": reward.code,
            },
            status=status.HTTP_201_CREATED,
        )
