import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:madabank_frontend/features/ai_assistant/ai_assistant_page.dart';
import 'package:madabank_frontend/main.dart';
import 'package:madabank_frontend/services/api_client.dart';

void main() {
  testWidgets('Assistant layout stays usable on narrow screens', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    for (final width in [160, 320]) {
      tester.view.physicalSize = Size(width.toDouble(), 640);
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(width),
          overrides: [
            apiClientProvider.overrideWithValue(_AssistantApiClient()),
          ],
          child: const MaterialApp(home: AIAssistantPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: 'Viewport width: $width');
    }
  });

  testWidgets('Assistant renders Markdown and exposes saved conversations', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_AssistantApiClient())],
        child: const MaterialApp(home: AIAssistantPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MarkdownBody), findsOneWidget);
    expect(find.text('Question enregistrée'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.text('Historique MadaBank AI'), findsOneWidget);
    expect(find.text('Question enregistrée'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('429 honors Retry-After and disables sending until it expires', (
    tester,
  ) async {
    final apiClient = _AssistantApiClient(
      failureStatusCode: 429,
      retryAfterSeconds: 30,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(apiClient)],
        child: const MaterialApp(home: AIAssistantPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Nouvelle question');
    await tester.tap(find.byTooltip('Envoyer'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Gemini limite temporairement les requêtes. Réessayez dans 30 s.',
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byIcon(Icons.send),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('503 is shown as service unavailability, not a quota error', (
    tester,
  ) async {
    final apiClient = _AssistantApiClient(failureStatusCode: 503);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(apiClient)],
        child: const MaterialApp(home: AIAssistantPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Nouvelle question');
    await tester.tap(find.byTooltip('Envoyer'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'MadaBank AI est momentanément indisponible. Réessayez plus tard.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Gemini limite'), findsNothing);
  });

  testWidgets('AI request timeout displays a recoverable message', (
    tester,
  ) async {
    final apiClient = _AssistantApiClient(timeout: true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(apiClient)],
        child: const MaterialApp(home: AIAssistantPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Nouvelle question');
    await tester.tap(find.byTooltip('Envoyer'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'MadaBank AI met trop de temps à répondre. Votre conversation '
        'reste disponible; vérifiez la connexion puis réessayez.',
      ),
      findsOneWidget,
    );
  });
}

class _AssistantApiClient extends ApiClient {
  _AssistantApiClient({
    this.failureStatusCode,
    this.retryAfterSeconds,
    this.timeout = false,
  });

  final int? failureStatusCode;
  final int? retryAfterSeconds;
  final bool timeout;

  @override
  Future<Response> postLongRunning(String path, Map<String, dynamic> data) =>
      post(path, data);

  @override
  Future<Response> get(String path, {Map<String, dynamic>? query}) async {
    final data = path == '/api/ai/chat/'
        ? {
            'conversation_id': 7,
            'messages': [
              {'id': 14, 'role': 'user', 'content': 'Question enregistrée'},
              {
                'id': 15,
                'role': 'assistant',
                'content': '**Étape 1**\n\n- Ouvrez Institutions.',
                'is_truncated': false,
                'is_error': false,
                'is_reported': false,
              },
            ],
          }
        : [
            {'id': 7, 'title': 'Question enregistrée', 'message_count': 2},
          ];
    return Response(
      requestOptions: RequestOptions(path: path),
      data: data,
    );
  }

  @override
  Future<Response> post(String path, Map<String, dynamic> data) async {
    if (path == '/api/ai/chat/' && timeout) {
      throw DioException(
        requestOptions: RequestOptions(path: path),
        type: DioExceptionType.receiveTimeout,
      );
    }
    final statusCode = failureStatusCode;
    if (path == '/api/ai/chat/' && statusCode != null) {
      final requestOptions = RequestOptions(path: path);
      throw DioException(
        requestOptions: requestOptions,
        response: Response(
          requestOptions: requestOptions,
          statusCode: statusCode,
          headers: retryAfterSeconds == null
              ? Headers()
              : Headers.fromMap({
                  'retry-after': ['$retryAfterSeconds'],
                }),
          data: {
            'conversation_id': 7,
            'answer': 'Error detail from backend',
            'message': {
              'id': 16,
              'role': 'assistant',
              'content': 'Error detail from backend',
              'is_error': true,
            },
          },
        ),
        type: DioExceptionType.badResponse,
      );
    }
    return Response(
      requestOptions: RequestOptions(path: path),
      data: {
        'conversation_id': 7,
        'answer': 'Réponse de test',
        'error': false,
        'message': {
          'id': 16,
          'role': 'assistant',
          'content': 'Réponse de test',
          'is_error': false,
        },
        'user_message': {'id': 15, 'role': 'user', 'content': 'Question'},
      },
    );
  }
}
