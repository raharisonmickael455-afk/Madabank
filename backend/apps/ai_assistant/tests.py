import json
import logging
from datetime import datetime, timedelta, timezone
from email.utils import format_datetime
from io import BytesIO
from urllib.error import HTTPError, URLError
from unittest.mock import patch

from django.contrib.auth import get_user_model
from django.test import TestCase, override_settings
from rest_framework.test import APIClient

from .models import AIConversation, AIMessage
from .services import (
    GeminiResult,
    _retry_after_seconds,
    call_gemini,
    load_knowledge,
)


class AIAssistantPermissionTests(TestCase):
    def setUp(self):
        user_model = get_user_model()
        self.user = user_model.objects.create_user(
            "ai-user",
            password="StrongPass!2026",
        )
        self.other = user_model.objects.create_user(
            "ai-other",
            password="StrongPass!2026",
        )
        self.client = APIClient()

    def test_service_logger_has_an_explicit_console_handler(self):
        logger = logging.getLogger("apps.ai_assistant.services")

        self.assertTrue(
            any(isinstance(handler, logging.StreamHandler) for handler in logger.handlers)
        )
        self.assertFalse(logger.propagate)

    def test_chat_requires_authentication(self):
        response = self.client.post("/api/ai/chat/", {"message": "Bonjour"})
        self.assertIn(response.status_code, {401, 403})

    def test_staff_user_cannot_use_client_ai_endpoints(self):
        staff = get_user_model().objects.create_superuser(
            "ai-staff",
            password="StrongPass!2026",
        )
        self.client.force_authenticate(staff)

        response = self.client.get("/api/ai/conversations/")

        self.assertEqual(response.status_code, 403)

    @patch(
        "rest_framework.throttling.ScopedRateThrottle.THROTTLE_RATES",
        {"ai_chat": "1/hour"},
    )
    @patch("apps.ai_assistant.views.call_gemini")
    def test_chat_generation_has_no_application_rate_limit(self, mocked):
        mocked.return_value = ("Réponse.", None, False)
        self.client.force_authenticate(self.user)

        first = self.client.post(
            "/api/ai/chat/",
            {"message": "Première question"},
            format="json",
        )
        second = self.client.post(
            "/api/ai/chat/",
            {
                "conversation_id": first.data["conversation_id"],
                "message": "Question suivante",
            },
            format="json",
        )

        self.assertEqual(first.status_code, 200)
        self.assertEqual(second.status_code, 200)
        self.assertEqual(mocked.call_count, 2)

    @override_settings(GEMINI_API_KEY="")
    def test_missing_key_returns_safe_unavailability(self):
        self.client.force_authenticate(self.user)
        response = self.client.post(
            "/api/ai/chat/",
            {"message": "Comment associer un compte ?"},
            format="json",
        )
        self.assertEqual(response.status_code, 503)
        self.assertIn("configuration serveur", response.data["answer"])
        self.assertNotIn("test-key", response.data["answer"])

    def test_message_size_limit(self):
        self.client.force_authenticate(self.user)
        response = self.client.post(
            "/api/ai/chat/",
            {"message": "x" * 2001},
            format="json",
        )
        self.assertEqual(response.status_code, 400)

    def test_conversations_are_isolated_by_owner(self):
        own = AIConversation.objects.create(owner=self.user)
        AIConversation.objects.create(owner=self.other)
        self.client.force_authenticate(self.user)
        response = self.client.get("/api/ai/chat/")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data["conversation_id"], own.id)

    def test_conversation_history_is_owner_scoped(self):
        own = AIConversation.objects.create(owner=self.user, title="Mon historique")
        AIConversation.objects.create(owner=self.other, title="Secret")
        self.client.force_authenticate(self.user)
        response = self.client.get("/api/ai/conversations/")

        self.assertEqual(response.status_code, 200)
        self.assertEqual([item["id"] for item in response.data], [own.id])
        self.assertEqual(response.data[0]["title"], "Mon historique")

    def test_conversation_and_message_lists_do_not_apply_count_caps(self):
        conversations = [
            AIConversation(owner=self.user, title=f"Conversation {index}")
            for index in range(101)
        ]
        AIConversation.objects.bulk_create(conversations)
        conversation = conversations[0]
        AIMessage.objects.bulk_create([
            AIMessage(
                conversation=conversation,
                role=AIMessage.Role.USER,
                content=f"Message {index}",
            )
            for index in range(101)
        ])
        self.client.force_authenticate(self.user)

        conversation_list = self.client.get("/api/ai/conversations/")
        detail = self.client.get(f"/api/ai/conversations/{conversation.id}/")

        self.assertEqual(conversation_list.status_code, 200)
        self.assertEqual(len(conversation_list.data), 101)
        self.assertEqual(detail.status_code, 200)
        self.assertEqual(len(detail.data["messages"]), 101)

    def test_conversation_detail_and_delete_cannot_access_another_user(self):
        conversation = AIConversation.objects.create(owner=self.other)
        self.client.force_authenticate(self.user)

        detail = self.client.get(f"/api/ai/conversations/{conversation.id}/")
        deletion = self.client.delete(
            f"/api/ai/conversations/{conversation.id}/"
        )

        self.assertEqual(detail.status_code, 404)
        self.assertEqual(deletion.status_code, 404)
        self.assertTrue(AIConversation.objects.filter(id=conversation.id).exists())

    def test_reset_only_deletes_authenticated_owner_conversation(self):
        own = AIConversation.objects.create(owner=self.user)
        other = AIConversation.objects.create(owner=self.other)
        self.client.force_authenticate(self.user)
        response = self.client.post(
            "/api/ai/reset/",
            {"conversation_id": own.id},
            format="json",
        )
        self.assertEqual(response.status_code, 200)
        self.assertFalse(AIConversation.objects.filter(id=own.id).exists())
        self.assertTrue(AIConversation.objects.filter(id=other.id).exists())

    @patch("apps.ai_assistant.views.call_gemini")
    def test_assistant_never_uses_financial_data_tools(self, mocked_gemini):
        mocked_gemini.return_value = (
            "Associez un compte depuis la page Comptes.",
            None,
            False,
        )
        self.client.force_authenticate(self.user)
        response = self.client.post(
            "/api/ai/chat/",
            {"message": "Comment associer un compte ?"},
            format="json",
        )
        self.assertEqual(response.status_code, 200)
        self.assertIn("Comptes", response.data["answer"])

    @patch("apps.ai_assistant.views.call_gemini")
    def test_chat_keeps_conversation_context_and_enforces_owner(self, mocked):
        mocked.return_value = ("Voici comment.", None, False)
        conversation = AIConversation.objects.create(owner=self.user)
        first = AIMessage.objects.create(
            conversation=conversation,
            role=AIMessage.Role.USER,
            content="Comment associer ma banque ?",
        )
        AIMessage.objects.create(
            conversation=conversation,
            role=AIMessage.Role.ASSISTANT,
            content="Ouvrez Institutions.",
        )
        self.client.force_authenticate(self.user)

        response = self.client.post(
            "/api/ai/chat/",
            {
                "conversation_id": conversation.id,
                "message": "Et ensuite ?",
            },
            format="json",
        )

        self.assertEqual(response.status_code, 200)
        history = mocked.call_args.args[0]
        self.assertEqual(response.data["user_message"]["id"], history[-1].id)
        self.assertEqual([item.content for item in history], [
            "Comment associer ma banque ?",
            "Ouvrez Institutions.",
            "Et ensuite ?",
        ])
        self.assertEqual(first.id, history[0].id)
        other_conversation = AIConversation.objects.create(owner=self.other)
        denied = self.client.post(
            "/api/ai/chat/",
            {
                "conversation_id": other_conversation.id,
                "message": "Question privée",
            },
            format="json",
        )
        self.assertEqual(denied.status_code, 404)

    @patch("apps.ai_assistant.views.call_gemini")
    def test_chat_sends_history_beyond_thirteen_messages(self, mocked):
        mocked.return_value = ("Réponse finale.", None, False)
        conversation = AIConversation.objects.create(owner=self.user)
        expected_history = []
        for index in range(7):
            user_content = f"Question {index + 1}"
            assistant_content = f"Réponse {index + 1}"
            AIMessage.objects.create(
                conversation=conversation,
                role=AIMessage.Role.USER,
                content=user_content,
            )
            AIMessage.objects.create(
                conversation=conversation,
                role=AIMessage.Role.ASSISTANT,
                content=assistant_content,
            )
            expected_history.extend([
                (AIMessage.Role.USER, user_content),
                (AIMessage.Role.ASSISTANT, assistant_content),
            ])

        self.client.force_authenticate(self.user)
        response = self.client.post(
            "/api/ai/chat/",
            {
                "conversation_id": conversation.id,
                "message": "Question 8",
            },
            format="json",
        )
        expected_history.append((AIMessage.Role.USER, "Question 8"))

        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            [
                (message.role, message.content)
                for message in mocked.call_args.args[0]
            ],
            expected_history,
        )

    @override_settings(
        GEMINI_API_KEY="test-key",
        GEMINI_MODEL="gemini-4-hydrogen",
    )
    def test_successive_chat_turns_preserve_history_and_skip_error_messages(self):
        def success_response(content):
            return BytesIO(json.dumps({
                "choices": [{
                    "message": {"content": content},
                    "finish_reason": "stop",
                }],
            }).encode("utf-8"))

        failed_response = HTTPError(
            "https://generativelanguage.googleapis.com/",
            400,
            "Google error",
            {},
            BytesIO(json.dumps({
                "error": {"message": "Invalid request format"},
            }).encode("utf-8")),
        )
        self.client.force_authenticate(self.user)
        with patch(
            "apps.ai_assistant.services.urllib.request.urlopen",
            side_effect=[
                success_response("Réponse 1"),
                success_response("Réponse 2"),
                failed_response,
                success_response("Réponse 3"),
            ],
        ) as mocked_urlopen:
            first = self.client.post(
                "/api/ai/chat/",
                {"message": "Question 1"},
                format="json",
            )
            conversation_id = first.data["conversation_id"]
            second = self.client.post(
                "/api/ai/chat/",
                {
                    "conversation_id": conversation_id,
                    "message": "Question 2",
                },
                format="json",
            )
            with self.assertLogs(
                "apps.ai_assistant.services",
                level="ERROR",
            ):
                failed = self.client.post(
                    "/api/ai/chat/",
                    {
                        "conversation_id": conversation_id,
                        "message": "Question en erreur",
                    },
                    format="json",
                )
            fourth = self.client.post(
                "/api/ai/chat/",
                {
                    "conversation_id": conversation_id,
                    "message": "Question suivante",
                },
                format="json",
            )

        self.assertEqual(
            [first.status_code, second.status_code, failed.status_code, fourth.status_code],
            [200, 200, 503, 200],
        )
        self.assertTrue(failed.data["message"]["is_error"])
        expected_histories = [
            [("user", "Question 1")],
            [
                ("user", "Question 1"),
                ("assistant", "Réponse 1"),
                ("user", "Question 2"),
            ],
            [
                ("user", "Question 1"),
                ("assistant", "Réponse 1"),
                ("user", "Question 2"),
                ("assistant", "Réponse 2"),
                ("user", "Question en erreur"),
            ],
            [
                ("user", "Question 1"),
                ("assistant", "Réponse 1"),
                ("user", "Question 2"),
                ("assistant", "Réponse 2"),
                ("user", "Question en erreur"),
                ("user", "Question suivante"),
            ],
        ]
        self.assertEqual(mocked_urlopen.call_count, len(expected_histories))
        for request_call, expected_history in zip(
            mocked_urlopen.call_args_list,
            expected_histories,
        ):
            payload = json.loads(request_call.args[0].data)
            self.assertEqual(payload["model"], "gemini-4-hydrogen")
            self.assertEqual(
                [
                    (item["role"], item["content"])
                    for item in payload["messages"][1:]
                ],
                expected_history,
            )

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("apps.ai_assistant.services._request_completion")
    def test_long_conversation_is_summarized_without_deleting_messages(
        self,
        mocked_completion,
    ):
        mocked_completion.side_effect = [
            GeminiResult("Résumé durable des échanges antérieurs.", None, False),
            GeminiResult("Réponse au nouveau message.", None, False),
            GeminiResult("Réponse au tour suivant.", None, False),
        ]
        conversation = AIConversation.objects.create(owner=self.user)
        original_messages = []
        for index in range(18):
            original_messages.append(AIMessage.objects.create(
                conversation=conversation,
                role=(
                    AIMessage.Role.USER
                    if index % 2 == 0
                    else AIMessage.Role.ASSISTANT
                ),
                content=f"ARCHIVE_TURN_{index + 1:02} " + "x" * 12000,
            ))
        self.client.force_authenticate(self.user)

        response = self.client.post(
            "/api/ai/chat/",
            {
                "conversation_id": conversation.id,
                "message": "Question après un long historique",
            },
            format="json",
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(mocked_completion.call_count, 2)
        summary_request = mocked_completion.call_args_list[0].args[0]
        answer_request = mocked_completion.call_args_list[1].args[0]
        self.assertIn("ARCHIVE_TURN_01", summary_request[1]["content"])
        self.assertIn(
            "Résumé durable des échanges antérieurs.",
            answer_request[0]["content"],
        )
        self.assertEqual(len(answer_request) - 1, 12)
        self.assertNotIn(
            "ARCHIVE_TURN_01",
            "\n".join(item["content"] for item in answer_request[1:]),
        )
        conversation.refresh_from_db()
        self.assertEqual(
            conversation.memory_summary,
            "Résumé durable des échanges antérieurs.",
        )
        self.assertEqual(
            conversation.memory_summary_through_id,
            original_messages[6].id,
        )
        self.assertEqual(
            conversation.messages.count(),
            len(original_messages) + 2,
        )

        next_response = self.client.post(
            "/api/ai/chat/",
            {
                "conversation_id": conversation.id,
                "message": "Question suivante",
            },
            format="json",
        )

        self.assertEqual(next_response.status_code, 200)
        self.assertEqual(mocked_completion.call_count, 3)
        following_request = mocked_completion.call_args_list[2].args[0]
        self.assertEqual(len(following_request) - 1, 14)
        self.assertNotIn(
            "ARCHIVE_TURN_01",
            "\n".join(item["content"] for item in following_request[1:]),
        )
        self.assertEqual(
            conversation.messages.count(),
            len(original_messages) + 4,
        )

    @patch("apps.ai_assistant.views.call_gemini")
    def test_editing_user_message_removes_stale_branch_and_regenerates(self, mocked):
        mocked.return_value = ("Réponse recalculée.", None, False)
        conversation = AIConversation.objects.create(owner=self.user)
        prompt = AIMessage.objects.create(
            conversation=conversation,
            role=AIMessage.Role.USER,
            content="Ancienne question",
        )
        stale = AIMessage.objects.create(
            conversation=conversation,
            role=AIMessage.Role.ASSISTANT,
            content="Réponse devenue obsolète",
        )
        conversation.memory_summary = "Résumé devenu obsolète"
        conversation.memory_summary_through = stale
        conversation.save(update_fields=["memory_summary", "memory_summary_through"])
        AIMessage.objects.create(
            conversation=conversation,
            role=AIMessage.Role.USER,
            content="Ancien suivi",
        )
        self.client.force_authenticate(self.user)

        response = self.client.patch(
            f"/api/ai/conversations/{conversation.id}/messages/{prompt.id}/edit/",
            {"message": "Question corrigée"},
            format="json",
        )

        self.assertEqual(response.status_code, 200)
        self.assertFalse(AIMessage.objects.filter(id=stale.id).exists())
        conversation.refresh_from_db()
        self.assertEqual(conversation.memory_summary, "")
        self.assertIsNone(conversation.memory_summary_through_id)
        self.assertEqual(
            list(conversation.messages.values_list("content", flat=True)),
            ["Question corrigée", "Réponse recalculée."],
        )
        self.assertEqual(
            [item.content for item in mocked.call_args.args[0]],
            ["Question corrigée"],
        )

    def test_message_delete_removes_only_that_users_branch(self):
        conversation = AIConversation.objects.create(owner=self.user)
        first = AIMessage.objects.create(
            conversation=conversation,
            role=AIMessage.Role.USER,
            content="Question",
        )
        later = AIMessage.objects.create(
            conversation=conversation,
            role=AIMessage.Role.ASSISTANT,
            content="Réponse",
        )
        other = AIConversation.objects.create(owner=self.other)
        other_message = AIMessage.objects.create(
            conversation=other,
            role=AIMessage.Role.USER,
            content="À conserver",
        )
        self.client.force_authenticate(self.user)

        response = self.client.delete(
            f"/api/ai/conversations/{conversation.id}/messages/{first.id}/"
        )

        self.assertEqual(response.status_code, 204)
        self.assertFalse(AIMessage.objects.filter(id=first.id).exists())
        self.assertFalse(AIMessage.objects.filter(id=later.id).exists())
        self.assertTrue(AIMessage.objects.filter(id=other_message.id).exists())

    @patch("apps.ai_assistant.views.call_gemini")
    def test_regeneration_reuses_owned_conversation_context(self, mocked):
        mocked.return_value = ("Nouvelle réponse.", None, False)
        conversation = AIConversation.objects.create(owner=self.user)
        prompt = AIMessage.objects.create(
            conversation=conversation,
            role=AIMessage.Role.USER,
            content="Comment payer par QR ?",
        )
        answer = AIMessage.objects.create(
            conversation=conversation,
            role=AIMessage.Role.ASSISTANT,
            content="Ancienne réponse.",
        )
        stale = AIMessage.objects.create(
            conversation=conversation,
            role=AIMessage.Role.USER,
            content="Question de suivi obsolète",
        )
        self.client.force_authenticate(self.user)

        response = self.client.post(
            f"/api/ai/conversations/{conversation.id}/messages/{answer.id}/regenerate/",
            {},
            format="json",
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data["answer"], "Nouvelle réponse.")
        self.assertFalse(AIMessage.objects.filter(id=stale.id).exists())
        self.assertEqual([item.id for item in mocked.call_args.args[0]], [prompt.id])

    @patch("apps.ai_assistant.views.call_gemini")
    def test_continue_appends_text_only_for_an_owned_truncated_answer(self, mocked):
        mocked.return_value = ("suite complète.", None, False)
        conversation = AIConversation.objects.create(owner=self.user)
        AIMessage.objects.create(
            conversation=conversation,
            role=AIMessage.Role.USER,
            content="Explique les étapes.",
        )
        answer = AIMessage.objects.create(
            conversation=conversation,
            role=AIMessage.Role.ASSISTANT,
            content="Étape 1",
            is_truncated=True,
        )
        self.client.force_authenticate(self.user)

        response = self.client.post(
            f"/api/ai/conversations/{conversation.id}/messages/{answer.id}/continue/",
            {},
            format="json",
        )

        answer.refresh_from_db()
        self.assertEqual(response.status_code, 200)
        self.assertEqual(answer.content, "Étape 1\n\nsuite complète.")
        self.assertFalse(answer.is_truncated)
        self.assertTrue(mocked.call_args.kwargs["continue_answer"])
        self.assertEqual(response.data["message"]["id"], answer.id)

    def test_reporting_marks_only_the_owned_assistant_message(self):
        conversation = AIConversation.objects.create(owner=self.user)
        answer = AIMessage.objects.create(
            conversation=conversation,
            role=AIMessage.Role.ASSISTANT,
            content="Réponse à signaler.",
        )
        self.client.force_authenticate(self.user)

        response = self.client.post(
            f"/api/ai/conversations/{conversation.id}/messages/{answer.id}/report/",
            {},
            format="json",
        )

        answer.refresh_from_db()
        self.assertEqual(response.status_code, 200)
        self.assertTrue(answer.is_reported)

    @patch("apps.ai_assistant.services.urllib.request.urlopen")
    @override_settings(
        GEMINI_API_KEY="test-key",
        GEMINI_MODEL="gemini-test",
        GEMINI_MAX_OUTPUT_TOKENS=2000,
    )
    def test_finish_reason_length_is_reported_as_truncated(self, urlopen):
        response_data = {
            "choices": [{
                "message": {"content": "Première étape incomplète"},
                "finish_reason": "length",
            }]
        }
        urlopen.return_value = BytesIO(json.dumps(response_data).encode("utf-8"))
        user_message = AIMessage(
            role=AIMessage.Role.USER,
            content="Comment associer un compte ?",
        )

        answer, error, truncated = call_gemini([user_message])

        self.assertEqual(answer, "Première étape incomplète")
        self.assertIsNone(error)
        self.assertTrue(truncated)
        request = urlopen.call_args.args[0]
        self.assertEqual(
            json.loads(request.data)["max_tokens"],
            2000,
        )

    def test_knowledge_contains_exact_catalogue_and_safety_rules(self):
        knowledge = load_knowledge()
        for institution in (
            "BNI Madagascar",
            "BRED Madagasikara Banque Populaire",
            "MVola - Yas Madagascar",
            "Orange Money - Orange Madagascar",
            "Airtel Money - Airtel Madagascar",
        ):
            self.assertIn(institution, knowledge)
        self.assertIn("ne peut ni consulter", knowledge.lower())
        self.assertIn("fictif", knowledge.lower())

    @patch("apps.ai_assistant.services.urllib.request.urlopen")
    @override_settings(GEMINI_API_KEY="")
    def test_missing_key_does_not_make_a_gemini_request(self, urlopen):
        with self.assertLogs("apps.ai_assistant.services", level="ERROR") as captured:
            answer, error, truncated = call_gemini([])

        self.assertIsNone(answer)
        self.assertIn("configuration serveur", error)
        self.assertFalse(truncated)
        urlopen.assert_not_called()
        self.assertIn(
            "origin=configuration reason=missing_api_key",
            "\n".join(captured.output),
        )

    @patch(
        "apps.ai_assistant.services.urllib.request.urlopen",
        side_effect=URLError("connection unavailable"),
    )
    @override_settings(GEMINI_API_KEY="test-key")
    def test_connection_error_is_reported_without_exposing_credentials(
        self,
        urlopen,
    ):
        user_message = AIMessage(
            role=AIMessage.Role.USER,
            content="Comment associer un compte ?",
        )

        with self.assertLogs("apps.ai_assistant.services", level="ERROR") as captured:
            answer, error, truncated = call_gemini([user_message])

        self.assertIsNone(answer)
        self.assertIn("Impossible de joindre Gemini", error)
        self.assertNotIn("test-key", error)
        self.assertFalse(truncated)
        urlopen.assert_called_once()
        log_output = "\n".join(captured.output)
        self.assertIn("origin=transport", log_output)
        self.assertIn("exception_type=URLError", log_output)
        self.assertNotIn("connection unavailable", log_output)
        self.assertNotIn(user_message.content, log_output)

    def test_retry_after_http_date_is_parsed(self):
        retry_at = datetime.now(timezone.utc) + timedelta(minutes=5)
        http_error = HTTPError(
            "https://generativelanguage.googleapis.com/",
            429,
            "Google quota",
            {"Retry-After": format_datetime(retry_at, usegmt=True)},
            BytesIO(b""),
        )

        retry_after = _retry_after_seconds(http_error)

        self.assertIsNotNone(retry_after)
        self.assertGreaterEqual(retry_after, 299)
        self.assertLessEqual(retry_after, 300)

    @patch(
        "apps.ai_assistant.services.urllib.request.urlopen",
        side_effect=TimeoutError("request timed out"),
    )
    @override_settings(GEMINI_API_KEY="test-key")
    @override_settings(GEMINI_TIMEOUT_SECONDS=45)
    def test_timeout_is_not_retried(self, urlopen):
        with self.assertLogs("apps.ai_assistant.services", level="ERROR") as captured:
            answer, error, truncated = call_gemini([])

        self.assertIsNone(answer)
        self.assertIn("Impossible de joindre Gemini", error)
        self.assertFalse(truncated)
        self.assertIn("exception_type=TimeoutError", "\n".join(captured.output))
        urlopen.assert_called_once()
        self.assertEqual(urlopen.call_args.kwargs["timeout"], 45)

    @patch("apps.ai_assistant.services.urllib.request.urlopen")
    @override_settings(GEMINI_API_KEY="test-key")
    def test_invalid_gemini_response_logs_exception_origin(self, urlopen):
        urlopen.return_value = BytesIO(b"invalid private response")

        with self.assertLogs("apps.ai_assistant.services", level="ERROR") as captured:
            answer, error, truncated = call_gemini([])

        self.assertIsNone(answer)
        self.assertIn("réponse illisible", error)
        self.assertFalse(truncated)
        self.assertIn(
            "origin=response_decode exception_type=JSONDecodeError",
            "\n".join(captured.output),
        )
        self.assertNotIn("invalid private response", "\n".join(captured.output))
        urlopen.assert_called_once()

    @patch(
        "apps.ai_assistant.services.urllib.request.urlopen",
        side_effect=URLError("connection unavailable"),
    )
    @override_settings(GEMINI_API_KEY="test-key")
    def test_view_returns_503_with_safe_transport_diagnostic(self, urlopen):
        self.client.force_authenticate(self.user)

        with self.assertLogs(
            "apps.ai_assistant.services",
            level="ERROR",
        ) as captured:
            response = self.client.post(
                "/api/ai/chat/",
                {"message": "Donnée privée de test"},
                format="json",
            )

        self.assertEqual(response.status_code, 503)
        log_output = "\n".join(captured.output)
        self.assertIn("origin=transport", log_output)
        self.assertIn("exception_type=URLError", log_output)
        self.assertNotIn("test-key", log_output)
        self.assertNotIn("Donnée privée de test", log_output)
        self.assertEqual(response.data["error_code"], "gemini_unavailable")
        urlopen.assert_called_once()

    @patch("apps.ai_assistant.services.urllib.request.urlopen")
    @override_settings(GEMINI_API_KEY="test-key")
    def test_google_429_returns_distinct_status_and_retry_after(self, urlopen):
        response_body = json.dumps({
            "error": {
                "code": 429,
                "status": "RESOURCE_EXHAUSTED",
                "message": "Free-tier daily request quota exceeded",
                "details": [{
                    "@type": "type.googleapis.com/google.rpc.QuotaFailure",
                    "violations": [{
                        "quotaMetric": "generate_content_free_tier_requests",
                        "quotaId": "GenerateRequestsPerDayPerProjectPerModel-FreeTier",
                    }],
                }],
            },
        }).encode("utf-8")
        urlopen.side_effect = HTTPError(
            "https://generativelanguage.googleapis.com/",
            429,
            "Google quota",
            {"Retry-After": "23"},
            BytesIO(response_body),
        )
        self.client.force_authenticate(self.user)

        with self.assertLogs(
            "apps.ai_assistant.services",
            level="ERROR",
        ) as captured:
            response = self.client.post(
                "/api/ai/chat/",
                {"message": "Question privée"},
                format="json",
            )

        self.assertEqual(response.status_code, 429)
        self.assertEqual(response["Retry-After"], "23")
        self.assertEqual(response.data["retry_after_seconds"], 23)
        self.assertEqual(response.data["error_code"], "gemini_rate_limited")
        self.assertIn("Gemini limite temporairement", response.data["answer"])
        self.assertTrue(response.data["message"]["is_error"])
        log_output = "\n".join(captured.output)
        self.assertIn("quota_category=requests_per_day", log_output)
        self.assertIn("retry_after_seconds=23", log_output)
        self.assertNotIn("Question privée", log_output)
        urlopen.assert_called_once()

    @patch("apps.ai_assistant.services.urllib.request.urlopen")
    @patch(
        "apps.ai_assistant.services.load_knowledge",
        side_effect=OSError("private file path"),
    )
    @override_settings(GEMINI_API_KEY="test-key")
    def test_knowledge_failure_is_logged_before_any_gemini_request(
        self,
        load_knowledge,
        urlopen,
    ):
        with self.assertLogs("apps.ai_assistant.services", level="ERROR") as captured:
            answer, error, truncated = call_gemini([])

        self.assertIsNone(answer)
        self.assertIn("documentation est inaccessible", error)
        self.assertFalse(truncated)
        self.assertIn(
            "origin=knowledge_load exception_type=OSError",
            "\n".join(captured.output),
        )
        self.assertNotIn("private file path", "\n".join(captured.output))
        urlopen.assert_not_called()
        load_knowledge.assert_called_once()

    @override_settings(GEMINI_API_KEY="test-key")
    def test_http_errors_log_google_details_without_exposing_secrets(self):
        user_message = AIMessage(
            role=AIMessage.Role.USER,
            content="Comment associer un compte ?",
        )
        expected_user_errors = {
            400: "temporairement indisponible auprès de Gemini",
            401: "ne peut pas s'authentifier",
            403: "ne peut pas s'authentifier",
            404: "temporairement indisponible auprès de Gemini",
            429: "Gemini limite temporairement les requêtes",
            500: "temporairement indisponible auprès de Gemini",
        }
        response_body = json.dumps({
            "error": {
                "message": (
                    "Google diagnostic for test-key; Authorization: Bearer "
                    "bearer-secret; JWT "
                    "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.signature; "
                    "echoed request: Comment associer un compte ?; "
                    "email user@example.com; phone 0341234567"
                ),
            },
        }).encode("utf-8")

        for status_code, expected_user_error in expected_user_errors.items():
            with self.subTest(status_code=status_code):
                http_error = HTTPError(
                    "https://generativelanguage.googleapis.com/",
                    status_code,
                    "Google error",
                    {},
                    BytesIO(response_body),
                )
                with patch(
                    "apps.ai_assistant.services.urllib.request.urlopen",
                    side_effect=http_error,
                ):
                    with self.assertLogs(
                        "apps.ai_assistant.services",
                        level="ERROR",
                    ) as captured:
                        answer, error, truncated = call_gemini([user_message])

                self.assertIsNone(answer)
                self.assertIn(expected_user_error, error)
                self.assertNotIn("Google diagnostic", error)
                self.assertFalse(truncated)
                log_output = "\n".join(captured.output)
                self.assertIn(f"HTTP {status_code}", log_output)
                self.assertIn("origin=google_http", log_output)
                self.assertIn("exception_type=HTTPError", log_output)
                self.assertIn("Google diagnostic", log_output)
                for secret in (
                    "test-key",
                    "bearer-secret",
                    "eyJhbGciOiJIUzI1NiJ9",
                    "Authorization: Bearer bearer-secret",
                    user_message.content,
                    "user@example.com",
                    "0341234567",
                ):
                    self.assertNotIn(secret, log_output)

    @override_settings(GEMINI_API_KEY="test-key")
    def test_transient_google_http_errors_retry_once_then_succeed(self):
        response_data = {
            "choices": [{
                "message": {"content": "Réponse après une relance."},
                "finish_reason": "stop",
            }]
        }
        successful_response = json.dumps(response_data).encode("utf-8")

        for status_code in (502, 503, 504):
            with self.subTest(status_code=status_code):
                http_error = HTTPError(
                    "https://generativelanguage.googleapis.com/",
                    status_code,
                    "Temporary Google failure",
                    {},
                    BytesIO(json.dumps({
                        "error": {"message": "Service temporairement indisponible"},
                    }).encode("utf-8")),
                )
                with (
                    patch(
                        "apps.ai_assistant.services.urllib.request.urlopen",
                        side_effect=[http_error, BytesIO(successful_response)],
                    ) as urlopen,
                    patch("apps.ai_assistant.services.time.sleep") as sleep,
                ):
                    with self.assertLogs(
                        "apps.ai_assistant.services",
                        level="ERROR",
                    ) as captured:
                        answer, error, truncated = call_gemini([])

                self.assertEqual(answer, "Réponse après une relance.")
                self.assertIsNone(error)
                self.assertFalse(truncated)
                self.assertEqual(urlopen.call_count, 2)
                sleep.assert_called_once_with(0.5)
                log_output = "\n".join(captured.output)
                self.assertIn(f"HTTP {status_code}", log_output)
                self.assertIn("retry=1/2", log_output)
                self.assertIn("Service temporairement indisponible", log_output)

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("apps.ai_assistant.services.urllib.request.urlopen")
    def test_google_503_does_not_retry_before_retry_after(self, urlopen):
        urlopen.side_effect = HTTPError(
            "https://generativelanguage.googleapis.com/",
            503,
            "Temporary Google failure",
            {"Retry-After": "45"},
            BytesIO(json.dumps({
                "error": {
                    "status": "UNAVAILABLE",
                    "message": "Service temporairement indisponible",
                },
            }).encode("utf-8")),
        )

        with self.assertLogs(
            "apps.ai_assistant.services",
            level="ERROR",
        ) as captured:
            result = call_gemini([])

        self.assertEqual(result.http_status, 503)
        self.assertEqual(result.retry_after_seconds, 45)
        self.assertEqual(urlopen.call_count, 1)
        self.assertIn("retry_after_seconds=45", "\n".join(captured.output))

    @override_settings(GEMINI_API_KEY="test-key")
    def test_persistent_google_503_is_retried_at_most_twice(self):
        def make_http_error():
            return HTTPError(
                "https://generativelanguage.googleapis.com/",
                503,
                "Temporary Google failure",
                {},
                BytesIO(json.dumps({
                    "error": {"message": "Service temporairement indisponible"},
                }).encode("utf-8")),
            )

        with (
            patch(
                "apps.ai_assistant.services.urllib.request.urlopen",
                side_effect=[
                    make_http_error(),
                    make_http_error(),
                    make_http_error(),
                ],
            ) as urlopen,
            patch("apps.ai_assistant.services.time.sleep") as sleep,
        ):
            with self.assertLogs(
                "apps.ai_assistant.services",
                level="ERROR",
            ) as captured:
                answer, error, truncated = call_gemini([])

        self.assertIsNone(answer)
        self.assertIn("temporairement indisponible auprès de Gemini", error)
        self.assertFalse(truncated)
        self.assertEqual(urlopen.call_count, 3)
        self.assertEqual(
            [call.args[0] for call in sleep.call_args_list],
            [0.5, 1.0],
        )
        log_output = "\n".join(captured.output)
        self.assertEqual(log_output.count("HTTP 503"), 3)
        self.assertIn("retry=1/2", log_output)
        self.assertIn("retry=2/2", log_output)
