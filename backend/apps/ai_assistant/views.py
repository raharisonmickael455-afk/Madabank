from django.db import transaction
from django.db.models import Count, Prefetch
from django.shortcuts import get_object_or_404
from rest_framework import serializers
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.permissions import IsClientRole
from .models import AIConversation, AIMessage
from .services import call_gemini


class ChatInputSerializer(serializers.Serializer):
    message = serializers.CharField(max_length=2000, trim_whitespace=True)
    conversation_id = serializers.IntegerField(required=False, allow_null=True)


class MessageInputSerializer(serializers.Serializer):
    message = serializers.CharField(max_length=2000, trim_whitespace=True)


class ConversationIdSerializer(serializers.Serializer):
    conversation_id = serializers.IntegerField()


def _serialize_message(message):
    return {
        "id": message.id,
        "role": message.role,
        "content": message.content,
        "is_truncated": message.is_truncated,
        "is_error": message.is_error,
        "is_reported": message.is_reported,
        "created_at": message.created_at,
    }


def _serialize_conversation(conversation):
    user_messages = getattr(conversation, "user_messages_for_title", None)
    if user_messages is None:
        first_message = conversation.messages.filter(
            role=AIMessage.Role.USER,
        ).first()
    else:
        first_message = user_messages[0] if user_messages else None
    message_count = getattr(conversation, "messages_total", None)
    if message_count is None:
        message_count = conversation.messages.count()
    title = conversation.title or (
        first_message.content[:117] + "..."
        if first_message and len(first_message.content) > 120
        else first_message.content if first_message else "Nouvelle conversation"
    )
    return {
        "id": conversation.id,
        "title": title,
        "created_at": conversation.created_at,
        "updated_at": conversation.updated_at,
        "message_count": message_count,
    }


def _conversation_messages(conversation):
    messages = list(conversation.messages.order_by("-created_at", "-id"))
    messages.reverse()
    return [_serialize_message(item) for item in messages]


def _store_error(conversation, error):
    message = AIMessage.objects.create(
        conversation=conversation,
        role=AIMessage.Role.ASSISTANT,
        content=error,
        is_error=True,
    )
    conversation.save(update_fields=["updated_at"])
    return {
        "conversation_id": conversation.id,
        "answer": error,
        "message": _serialize_message(message),
        "error": True,
        "is_truncated": False,
    }


def _gemini_error_response(conversation, result):
    _, error, _ = result
    status_code = getattr(result, "http_status", None)
    is_rate_limited = status_code == 429
    payload = _store_error(conversation, error)
    payload["error_code"] = (
        "gemini_rate_limited" if is_rate_limited else "gemini_unavailable"
    )
    response_status = 429 if is_rate_limited else 503
    headers = {}
    retry_after = getattr(result, "retry_after_seconds", None)
    if retry_after is not None:
        payload["retry_after_seconds"] = retry_after
        headers["Retry-After"] = str(retry_after)
    return Response(payload, status=response_status, headers=headers)


def _clear_conversation_memory(conversation):
    if not conversation.memory_summary and not conversation.memory_summary_through_id:
        return
    conversation.memory_summary = ""
    conversation.memory_summary_through = None
    conversation.save(
        update_fields=[
            "memory_summary",
            "memory_summary_through",
            "updated_at",
        ]
    )


def _invalidate_memory_from(conversation, message_id, affected_message_ids=()):
    memory_through_id = conversation.memory_summary_through_id
    if memory_through_id is None:
        return
    if memory_through_id in affected_message_ids:
        _clear_conversation_memory(conversation)
        return
    ordered_ids = list(
        conversation.messages.order_by("created_at", "id")
        .values_list("id", flat=True)
    )
    try:
        changed_index = ordered_ids.index(message_id)
        memory_index = ordered_ids.index(memory_through_id)
    except ValueError:
        _clear_conversation_memory(conversation)
        return
    if changed_index <= memory_index:
        _clear_conversation_memory(conversation)


def _generate_reply(conversation, history, *, continue_answer=False):
    result = call_gemini(
        history,
        continue_answer=continue_answer,
        conversation=conversation,
    )
    answer, error, truncated = result
    if error:
        return _gemini_error_response(conversation, result)
    message = AIMessage.objects.create(
        conversation=conversation,
        role=AIMessage.Role.ASSISTANT,
        content=answer,
        is_truncated=truncated,
    )
    conversation.save(update_fields=["updated_at"])
    return Response({
        "conversation_id": conversation.id,
        "answer": answer,
        "message": _serialize_message(message),
        "error": False,
        "is_truncated": truncated,
    }, status=200)


class AIConversationListView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request):
        conversations = (
            AIConversation.objects.filter(owner=request.user)
            .annotate(messages_total=Count("messages"))
            .prefetch_related(
                Prefetch(
                    "messages",
                    queryset=AIMessage.objects.filter(
                        role=AIMessage.Role.USER,
                    ).order_by("created_at", "id"),
                    to_attr="user_messages_for_title",
                )
            )
        )
        return Response([_serialize_conversation(item) for item in conversations])

    def post(self, request):
        conversation = AIConversation.objects.create(owner=request.user)
        return Response(_serialize_conversation(conversation), status=201)


class AIConversationDetailView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request, pk):
        conversation = get_object_or_404(
            AIConversation,
            pk=pk,
            owner=request.user,
        )
        return Response({
            **_serialize_conversation(conversation),
            "messages": _conversation_messages(conversation),
        })

    def delete(self, request, pk):
        conversation = get_object_or_404(
            AIConversation,
            pk=pk,
            owner=request.user,
        )
        conversation.delete()
        return Response(status=204)


class AIChatView(APIView):
    permission_classes = [IsClientRole]

    def get(self, request):
        conversation_id = request.query_params.get("conversation_id")
        if conversation_id:
            conversation = get_object_or_404(
                AIConversation,
                pk=conversation_id,
                owner=request.user,
            )
        else:
            conversation = AIConversation.objects.filter(
                owner=request.user
            ).first()
        if not conversation:
            return Response({"conversation_id": None, "messages": []})
        return Response({
            "conversation_id": conversation.id,
            "messages": _conversation_messages(conversation),
        })

    def post(self, request):
        serializer = ChatInputSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        conversation_id = data.get("conversation_id")
        if conversation_id is None:
            conversation = AIConversation.objects.create(owner=request.user)
        else:
            conversation = get_object_or_404(
                AIConversation,
                id=conversation_id,
                owner=request.user,
            )

        content = data["message"]
        with transaction.atomic():
            user_message = AIMessage.objects.create(
                conversation=conversation,
                role=AIMessage.Role.USER,
                content=content,
            )
            if not conversation.title:
                conversation.title = content[:120]
                conversation.save(update_fields=["title", "updated_at"])
        history = list(
            conversation.messages.filter(is_error=False)
            .order_by("-created_at", "-id")
        )
        history.reverse()
        response = _generate_reply(conversation, history)
        response.data["user_message"] = _serialize_message(user_message)
        return response


class AIConversationResetView(APIView):
    permission_classes = [IsClientRole]

    def post(self, request):
        serializer = ConversationIdSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        conversation = get_object_or_404(
            AIConversation,
            id=serializer.validated_data["conversation_id"],
            owner=request.user,
        )
        conversation.delete()
        return Response({"detail": "Conversation supprimée."})


class AIMessageEditView(APIView):
    permission_classes = [IsClientRole]

    def patch(self, request, conversation_id, message_id):
        serializer = MessageInputSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        conversation = get_object_or_404(
            AIConversation,
            id=conversation_id,
            owner=request.user,
        )
        message = get_object_or_404(
            AIMessage,
            id=message_id,
            conversation=conversation,
            role=AIMessage.Role.USER,
        )
        content = serializer.validated_data["message"]
        with transaction.atomic():
            ordered_ids = list(
                conversation.messages.order_by("created_at", "id")
                .values_list("id", flat=True)
            )
            message_index = ordered_ids.index(message.id)
            future_ids = ordered_ids[message_index + 1 :]
            _invalidate_memory_from(conversation, message.id, future_ids)
            AIMessage.objects.filter(id__in=future_ids).delete()
            message.content = content
            message.save(update_fields=["content"])
            if conversation.messages.filter(id=message.id).exists():
                conversation.title = content[:120]
                conversation.save(update_fields=["title", "updated_at"])
        history = list(
            conversation.messages.filter(is_error=False)
            .order_by("-created_at", "-id")
        )
        history.reverse()
        response = _generate_reply(conversation, history)
        response.data["user_message"] = _serialize_message(message)
        return response


class AIMessageDeleteView(APIView):
    permission_classes = [IsClientRole]

    def delete(self, request, conversation_id, message_id):
        conversation = get_object_or_404(
            AIConversation,
            id=conversation_id,
            owner=request.user,
        )
        message = get_object_or_404(
            AIMessage,
            id=message_id,
            conversation=conversation,
        )
        ordered_ids = list(
            conversation.messages.order_by("created_at", "id")
            .values_list("id", flat=True)
        )
        message_index = ordered_ids.index(message.id)
        affected_ids = ordered_ids[message_index:]
        _invalidate_memory_from(conversation, message.id, affected_ids)
        AIMessage.objects.filter(id__in=affected_ids).delete()
        conversation.save(update_fields=["updated_at"])
        return Response(status=204)


class AIMessageRegenerateView(APIView):
    permission_classes = [IsClientRole]

    def post(self, request, conversation_id, message_id):
        conversation = get_object_or_404(
            AIConversation,
            id=conversation_id,
            owner=request.user,
        )
        message = get_object_or_404(
            AIMessage,
            id=message_id,
            conversation=conversation,
            role=AIMessage.Role.ASSISTANT,
            is_error=False,
        )
        ordered = list(conversation.messages.order_by("created_at", "id"))
        message_index = next(
            index for index, item in enumerate(ordered) if item.id == message.id
        )
        history = [item for item in ordered[:message_index] if not item.is_error]
        if not history or history[-1].role != AIMessage.Role.USER:
            return Response(
                {"detail": "Aucun message utilisateur à reprendre."},
                status=400,
            )
        stale_ids = [item.id for item in ordered[message_index + 1 :]]
        _invalidate_memory_from(conversation, message.id, stale_ids)
        if stale_ids:
            with transaction.atomic():
                AIMessage.objects.filter(id__in=stale_ids).delete()
        result = call_gemini(history, conversation=conversation)
        answer, error, truncated = result
        if error:
            return _gemini_error_response(conversation, result)
        message.content = answer
        message.is_truncated = truncated
        message.is_reported = False
        message.save(update_fields=["content", "is_truncated", "is_reported"])
        conversation.save(update_fields=["updated_at"])
        return Response({
            "conversation_id": conversation.id,
            "answer": answer,
            "message": _serialize_message(message),
            "user_message": _serialize_message(history[-1]),
            "error": False,
            "is_truncated": truncated,
        })


class AIMessageContinueView(APIView):
    permission_classes = [IsClientRole]

    def post(self, request, conversation_id, message_id):
        conversation = get_object_or_404(
            AIConversation,
            id=conversation_id,
            owner=request.user,
        )
        message = get_object_or_404(
            AIMessage,
            id=message_id,
            conversation=conversation,
            role=AIMessage.Role.ASSISTANT,
            is_truncated=True,
            is_error=False,
        )
        last_message_id = conversation.messages.order_by(
            "-created_at",
            "-id",
        ).values_list("id", flat=True).first()
        if last_message_id != message.id:
            return Response(
                {"detail": "Seule la dernière réponse tronquée peut être continuée."},
                status=400,
            )
        history = list(
            conversation.messages.filter(is_error=False)
            .order_by("-created_at", "-id")
        )
        history.reverse()
        _invalidate_memory_from(conversation, message.id)
        result = call_gemini(
            history,
            continue_answer=True,
            conversation=conversation,
        )
        answer, error, truncated = result
        if error:
            return _gemini_error_response(conversation, result)
        message.content = f"{message.content.rstrip()}\n\n{answer}"
        message.is_truncated = truncated
        message.save(update_fields=["content", "is_truncated"])
        conversation.save(update_fields=["updated_at"])
        return Response({
            "conversation_id": conversation.id,
            "answer": answer,
            "message": _serialize_message(message),
            "error": False,
            "is_truncated": truncated,
        }, status=200)


class AIMessageReportView(APIView):
    permission_classes = [IsClientRole]

    def post(self, request, conversation_id, message_id):
        message = get_object_or_404(
            AIMessage,
            id=message_id,
            conversation__id=conversation_id,
            conversation__owner=request.user,
            role=AIMessage.Role.ASSISTANT,
            is_error=False,
        )
        if not message.is_reported:
            message.is_reported = True
            message.save(update_fields=["is_reported"])
        return Response({"detail": "Merci pour votre signalement."})
