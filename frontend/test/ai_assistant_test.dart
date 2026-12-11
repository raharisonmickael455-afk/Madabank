import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:madabank_frontend/features/ai_assistant/ai_assistant_page.dart';
import 'package:madabank_frontend/main.dart';
import 'package:madabank_frontend/services/api_client.dart';

void main() {
  testWidgets('MadaBank AI panel renders the chat controls', (tester) async {
    final api = ApiClient();
    api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'conversation_id': null, 'messages': []},
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: const MaterialApp(home: AIAssistantPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('MadaBank AI'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byTooltip('Nouvelle conversation'), findsOneWidget);
    expect(find.byTooltip('Envoyer'), findsOneWidget);
  });
}
