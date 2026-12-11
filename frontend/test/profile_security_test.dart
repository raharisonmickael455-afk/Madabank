import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:madabank_frontend/features/profile/profile_page.dart';
import 'package:madabank_frontend/main.dart';
import 'package:madabank_frontend/services/api_client.dart';

void main() {
  testWidgets('Profile distinguishes DEMO loyalty from credit scoring', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_ProfileApiClient())],
        child: const MaterialApp(home: Scaffold(body: ProfilePage())),
      ),
    );
    await tester.pumpAndSettle();

    final title = find.text('Score de fidélité DEMO');
    await tester.ensureVisible(title);
    expect(title, findsOneWidget);
    expect(
      find.textContaining('MadaBank ne calcule aucun score de crédit'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Password change validates confirmation and submits fields', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final apiClient = _ProfileApiClient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(apiClient)],
        child: const MaterialApp(home: Scaffold(body: ProfilePage())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mot de passe actuel'),
      'CurrentPassword!81',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nouveau mot de passe'),
      'NewPassword!82',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirmer le nouveau mot de passe'),
      'DifferentPassword!82',
    );
    final submitButton = find.widgetWithText(
      FilledButton,
      'Modifier le mot de passe',
    );
    await tester.ensureVisible(submitButton);
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(apiClient.passwordChanges, isEmpty);
    expect(
      find.text('Les mots de passe ne correspondent pas.'),
      findsOneWidget,
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirmer le nouveau mot de passe'),
      'NewPassword!82',
    );
    await tester.ensureVisible(submitButton);
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(apiClient.passwordChanges, hasLength(1));
    expect(apiClient.passwordChanges.single, {
      'old_password': 'CurrentPassword!81',
      'new_password': 'NewPassword!82',
      'confirm_password': 'NewPassword!82',
    });
    expect(find.text('Mot de passe modifié avec succès.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Password visibility controls are independent', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_ProfileApiClient())],
        child: const MaterialApp(home: Scaffold(body: ProfilePage())),
      ),
    );
    await tester.pumpAndSettle();

    final fields = tester.widgetList<EditableText>(find.byType(EditableText));
    expect(fields.map((field) => field.obscureText), [true, true, true]);
    final visibilityButton = find.byTooltip('Afficher Mot de passe actuel');
    await tester.ensureVisible(visibilityButton);
    await tester.tap(visibilityButton);
    await tester.pumpAndSettle();
    final updatedFields = tester
        .widgetList<EditableText>(find.byType(EditableText))
        .toList();
    expect(updatedFields[0].obscureText, isFalse);
    expect(updatedFields[1].obscureText, isTrue);
    expect(updatedFields[2].obscureText, isTrue);
    expect(tester.takeException(), isNull);
  });
}

class _ProfileApiClient extends ApiClient {
  final List<Map<String, String>> passwordChanges = [];

  @override
  Future<Response> get(String path, {Map<String, dynamic>? query}) async {
    final data = switch (path) {
      '/api/auth/me/' => {
        'first_name': 'Aina',
        'last_name': 'Rabe',
        'email': 'aina@example.test',
        'role': 'client',
      },
      '/api/loyalty/' => {'points': 0, 'level': 0},
      _ => <String, dynamic>{},
    };
    return Response(
      requestOptions: RequestOptions(path: path),
      data: data,
    );
  }

  @override
  Future<Response> changePassword({
    required String oldPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    passwordChanges.add({
      'old_password': oldPassword,
      'new_password': newPassword,
      'confirm_password': confirmPassword,
    });
    return Response(
      requestOptions: RequestOptions(path: '/api/auth/password/'),
      data: {'detail': 'Mot de passe modifié avec succès.'},
    );
  }
}
