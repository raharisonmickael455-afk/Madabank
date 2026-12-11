import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:madabank_frontend/features/admin/admin_dashboard_shell.dart';
import 'package:madabank_frontend/main.dart';
import 'package:madabank_frontend/shared/madagascar_image_carousel.dart';
import 'package:madabank_frontend/services/api_client.dart';

void main() {
  testWidgets('Admin dashboard loads DEMO metrics and client controls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_AdminApiClient())],
        child: const MaterialApp(
          home: AdminDashboardShell(onLogout: _ignoreLogout),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ESPACE ADMINISTRATEUR · DONNÉES DEMO'), findsOneWidget);
    expect(find.text('Clients'), findsNWidgets(2));
    expect(find.text('3'), findsOneWidget);
    expect(find.byType(MadagascarImageCarousel), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Clients'));
    await tester.pumpAndSettle();

    expect(find.text('Rechercher un client'), findsOneWidget);
    expect(find.text('Tous les statuts'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Admin navigation adapts to desktop widths', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_AdminApiClient())],
        child: const MaterialApp(
          home: AdminDashboardShell(onLogout: _ignoreLogout),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('Activité récente'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Admin settings persist the selected theme', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_AdminApiClient())],
        child: const MaterialApp(
          home: AdminDashboardShell(onLogout: _ignoreLogout),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paramètres'));
    await tester.pumpAndSettle();

    expect(find.text('Préférences d’affichage'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<ThemeMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mode sombre').last);
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('theme_mode'), 'dark');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Admin sections fit mobile, tablet, and desktop layouts', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final width in [320, 375, 600, 768, 1024, 1440]) {
      tester.view.physicalSize = Size(width.toDouble(), 900);
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(width),
          overrides: [apiClientProvider.overrideWithValue(_AdminApiClient())],
          child: const MaterialApp(
            home: AdminDashboardShell(onLogout: _ignoreLogout),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ESPACE ADMINISTRATEUR · DONNÉES DEMO'), findsOneWidget);
      expect(
        find.byType(NavigationRail),
        width >= 900 ? findsOneWidget : findsNothing,
        reason: 'Viewport width: $width',
      );
      if (width < 900) {
        await tester.tap(find.widgetWithText(ChoiceChip, 'Clients'));
        await tester.pumpAndSettle();
        expect(find.text('Rechercher un client'), findsOneWidget);
      }
      expect(tester.takeException(), isNull, reason: 'Viewport width: $width');
    }
  });
}

void _ignoreLogout() {}

class _AdminApiClient extends ApiClient {
  @override
  Future<Response> get(String path, {Map<String, dynamic>? query}) async {
    final data = switch (path) {
      '/api/admin/dashboard/' => {
        'clients': 3,
        'merchants': 1,
        'institutions': 22,
        'demo_accounts': 2,
        'transactions': 4,
        'simulated_volume': '500000.00',
        'currency': 'MGA',
        'recent_activity': [],
      },
      '/api/admin/clients/' => [],
      _ => <String, dynamic>{},
    };
    return Response(
      requestOptions: RequestOptions(path: path),
      data: data,
    );
  }
}
