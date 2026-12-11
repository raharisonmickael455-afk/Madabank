import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:madabank_frontend/core/config/app_theme.dart';
import 'package:madabank_frontend/features/dashboard/dashboard_shell.dart';
import 'package:madabank_frontend/main.dart';
import 'package:madabank_frontend/shared/madagascar_image_carousel.dart';
import 'package:madabank_frontend/services/api_client.dart';

class _FakeApiClient extends ApiClient {
  @override
  Future<Response> get(String path, {Map<String, dynamic>? query}) async {
    final data = switch (path) {
      '/api/accounts/dashboard/' => {
        'first_name': 'Mada',
        'demo_wallet': {'balance': '500000.00', 'currency': 'MGA'},
        'demo_total_mga': '1234567.00',
        'account_count': 2,
        'last_updated': DateTime.now().toIso8601String(),
        'balances_by_currency': <dynamic>[],
        'category_counts': {'bank': 0, 'microfinance': 0, 'mobile_money': 0},
        'statistics': {
          'incoming_total': '4500000.00',
          'outgoing_total': '123000.00',
          'transaction_count': 12,
          'institution_count': 2,
        },
        'activity': [
          {
            'date': DateTime.now().toIso8601String().substring(0, 10),
            'incoming': '100000',
            'outgoing': '50000',
          },
        ],
        'recent_transactions': [
          {
            'id': 1,
            'kind': 'demo_credit',
            'status': 'completed',
            'direction': 'entrant',
            'amount': '500000.00',
            'currency': 'MGA',
            'reference': 'DEMO-TEST',
            'institution': 'MadaBank',
            'created_at': DateTime.now().toIso8601String(),
          },
        ],
      },
      '/api/auth/me/' => {
        'username': 'client',
        'email': 'client@example.test',
        'role': 'client',
      },
      '/api/loyalty/' => {'points': 0, 'level': 0},
      _ => <dynamic>[],
    };
    return Response(
      requestOptions: RequestOptions(path: path),
      data: data,
      statusCode: 200,
    );
  }
}

void main() {
  testWidgets('Theme preference is restored when the app starts', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'theme_mode': 'dark'});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApiClient())],
        child: const MadaBankApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Client dashboard uses the shared Madagascar image carousel', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApiClient())],
        child: MaterialApp(home: DashboardShell(onLogout: () {})),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MadagascarImageCarousel), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dark dashboard background contains no photographs', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.dark,
        home: const MadagascarImageBackground(child: SizedBox.expand()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MadagascarImageCarousel), findsNothing);
    expect(find.byType(MadagascarNightBackdrop), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dashboard navigation fits mobile, tablet, and desktop widths', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    for (final width in [
      320,
      360,
      375,
      393,
      412,
      600,
      768,
      1024,
      1280,
      1440,
      1920,
    ]) {
      tester.view.physicalSize = Size(width.toDouble(), 800);
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(width),
          overrides: [apiClientProvider.overrideWithValue(_FakeApiClient())],
          child: MaterialApp(home: DashboardShell(onLogout: () {})),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MadaBank'), findsOneWidget);
      expect(
        find.byType(NavigationRail),
        width >= 768 ? findsOneWidget : findsNothing,
        reason: 'Viewport width: $width',
      );
      expect(
        find.byType(NavigationBar),
        width >= 768 ? findsNothing : findsOneWidget,
        reason: 'Viewport width: $width',
      );
      expect(tester.takeException(), isNull, reason: 'Viewport width: $width');
    }
  });

  testWidgets('Dashboard uses API totals and hides sensitive amounts', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    for (final width in [
      320,
      360,
      375,
      393,
      412,
      600,
      768,
      1024,
      1280,
      1440,
      1920,
    ]) {
      tester.view.physicalSize = Size(width.toDouble(), 900);
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('dashboard-$width'),
          overrides: [apiClientProvider.overrideWithValue(_FakeApiClient())],
          child: MaterialApp(home: DashboardShell(onLogout: () {})),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bonjour, Mada'), findsOneWidget);
      expect(find.textContaining('1 234 567 Ar'), findsOneWidget);
      for (
        var attempt = 0;
        attempt < 3 && find.text('Entrées').evaluate().isEmpty;
        attempt++
      ) {
        await tester.drag(find.byType(ListView).last, const Offset(0, -450));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('4 500 000 Ar'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'Viewport width: $width');
    }

    await tester.drag(find.byType(ListView).last, const Offset(0, 2000));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Masquer les soldes'));
    await tester.pumpAndSettle();
    expect(find.text('•••••••• Ar'), findsOneWidget);
    expect(find.textContaining('4 500 000 Ar'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Theme selection is saved and supports system mode', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApiClient())],
        child: Consumer(
          builder: (context, ref, _) => MaterialApp(
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: ref.watch(themeModeProvider),
            home: DashboardShell(onLogout: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Choisir le thème'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mode sombre'));
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('theme_mode'), 'dark');

    await tester.tap(find.byTooltip('Choisir le thème'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Selon le système'));
    await tester.pumpAndSettle();
    expect(preferences.getString('theme_mode'), 'system');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Dashboard sections remain reachable in compact and wide layouts',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final width in [375, 1440]) {
        tester.view.physicalSize = Size(width.toDouble(), 800);
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey(width),
            overrides: [apiClientProvider.overrideWithValue(_FakeApiClient())],
            child: MaterialApp(home: DashboardShell(onLogout: () {})),
          ),
        );
        await tester.pumpAndSettle();

        if (width >= 1000) {
          await tester.tap(find.text('Virements'));
        } else {
          await tester.tap(find.byIcon(Icons.swap_horiz));
        }
        await tester.pumpAndSettle();
        if (width < 1000) {
          expect(
            tester
                .widget<NavigationBar>(find.byType(NavigationBar))
                .selectedIndex,
            3,
          );
        }
        expect(
          find.text('Virement vers un client MadaBank'),
          findsOneWidget,
          reason: 'Transfer page should be visible at $width px',
        );
        expect(
          tester.takeException(),
          isNull,
          reason: 'Viewport width: $width',
        );
      }
    },
  );
}
