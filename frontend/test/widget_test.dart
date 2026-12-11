import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:madabank_frontend/core/config/initial_reset_uri.dart';
import 'package:madabank_frontend/features/authentication/login_page.dart';
import 'package:madabank_frontend/features/authentication/password_recovery_page.dart';
import 'package:madabank_frontend/features/authentication/password_reset_page.dart';
import 'package:madabank_frontend/main.dart';
import 'package:madabank_frontend/services/api_client.dart';

void main() {
  test(
    'Parses direct and fragment reset routes without losing query values',
    () {
      final fromFragment = passwordResetUriFromRoute(
        '#/password-reset?uid=YWJj&token=token-value',
      );
      final fromPath = passwordResetUriFromRoute(
        '/password-reset?uid=YWJj&token=token-value',
      );
      final fromAppLink = passwordResetUriFromRoute(
        'madabank://password-reset?uid=YWJj&token=token-value',
      );

      expect(fromFragment?.path, '/password-reset');
      expect(fromFragment?.queryParameters['uid'], 'YWJj');
      expect(fromFragment?.queryParameters['token'], 'token-value');
      expect(fromPath?.queryParameters, fromFragment?.queryParameters);
      expect(fromAppLink?.path, '/password-reset');
      expect(fromAppLink?.queryParameters, fromFragment?.queryParameters);
    },
  );

  test(
    'Accepts reset routes with absent query values for explicit handling',
    () {
      final uri = passwordResetUriFromRoute('#/password-reset');

      expect(uri?.path, '/password-reset');
      expect(uri?.queryParameters['uid'], isNull);
      expect(uri?.queryParameters['token'], isNull);
      expect(passwordResetUriFromRoute('#/login'), isNull);
    },
  );

  testWidgets('Direct reset route opens the reset page in the app', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_NoSessionApiClient())],
        child: MadaBankApp(
          initialResetUri: Uri.parse(
            '/password-reset?uid=YWJj&token=token-value',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Choisissez un nouveau mot de passe'), findsOneWidget);
    expect(find.text('Bienvenue sur MadaBank'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Business admin login opens the admin dashboard', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(_BusinessAdminLoginApiClient()),
        ],
        child: const MadaBankApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(0), 'mada-admin');
    await tester.enterText(find.byType(TextFormField).at(1), 'password');
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();

    expect(find.text('ESPACE ADMINISTRATEUR · DONNÉES DEMO'), findsOneWidget);
    expect(find.text('Clients'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Direct reset route without parameters offers a fresh link', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_NoSessionApiClient())],
        child: MadaBankApp(initialResetUri: Uri.parse('/password-reset')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Lien invalide ou expiré'), findsOneWidget);
    expect(find.text('Demander un nouveau lien'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Login recovery link navigates to the recovery page', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: LoginPage(onAuthenticated: (_) {})),
      ),
    );
    await tester.tap(find.text('Mot de passe oublié ?'));
    await tester.pumpAndSettle();

    expect(find.text('Récupération du mot de passe'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Login card is transparent and does not apply blur', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: LoginPage(onAuthenticated: (_) {})),
      ),
    );

    final card = tester.widget<Card>(find.byType(Card).first);
    expect(card.color!.a, lessThan(1));
    expect(find.byType(BackdropFilter), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Signup login failure hides Django HTML and prevents duplicate registration',
    (tester) async {
      final apiClient = _HtmlTokenFailureApiClient();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(apiClient)],
          child: MaterialApp(home: LoginPage(onAuthenticated: (_) {})),
        ),
      );
      await tester.tap(find.text('Créer un compte'));
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Mada');
      await tester.enterText(fields.at(1), 'Bank');
      await tester.enterText(fields.at(2), 'mada-account');
      await tester.enterText(fields.at(3), 'mada@example.test');
      await tester.enterText(fields.at(4), '+261340000000');
      await tester.enterText(fields.at(5), 'RiverStone!82Pass');
      await tester.enterText(fields.at(6), 'RiverStone!82Pass');
      await tester.ensureVisible(find.text('Créer et se connecter'));
      await tester.tap(find.text('Créer et se connecter'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          'Votre compte a été créé, mais la connexion a échoué.',
        ),
        findsOneWidget,
      );
      expect(find.text('Se connecter'), findsOneWidget);
      expect(find.textContaining('<!DOCTYPE html>'), findsNothing);
      expect(find.textContaining('ProgrammingError'), findsNothing);
      expect(apiClient.registerCalls, 1);
      expect(apiClient.loginCalls, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Sign-up exposes all seven fields in the required order', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: LoginPage(onAuthenticated: (_) {})),
      ),
    );

    expect(find.text('Bienvenue sur MadaBank'), findsOneWidget);
    expect(find.text('Se connecter'), findsOneWidget);
    await tester.tap(find.text('Créer un compte'));
    await tester.pumpAndSettle();
    expect(find.text('Adresse e-mail'), findsOneWidget);
    expect(find.text('Prénom'), findsOneWidget);
    expect(find.text('Nom'), findsOneWidget);
    expect(find.text('Numéro de téléphone'), findsOneWidget);
    expect(find.text('Confirmer le mot de passe'), findsOneWidget);
    expect(find.text('Créer et se connecter'), findsOneWidget);
    expect(
      tester
          .widgetList<InputDecorator>(find.byType(InputDecorator))
          .map((field) => field.decoration.labelText)
          .toList(),
      [
        'Prénom',
        'Nom',
        'Nom d’utilisateur',
        'Adresse e-mail',
        'Numéro de téléphone',
        'Mot de passe',
        'Confirmer le mot de passe',
      ],
    );
  });

  testWidgets('Password visibility controls are independent', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: LoginPage(onAuthenticated: (_) {})),
      ),
    );
    await tester.tap(find.text('Créer un compte'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byTooltip('Afficher le mot de passe'));
    await tester.tap(find.byTooltip('Afficher le mot de passe'));
    await tester.pump();

    bool isPasswordObscured(int index) {
      final field = find.byType(TextFormField).at(index);
      final editable = find.descendant(
        of: field,
        matching: find.byType(EditableText),
      );
      return tester.widget<EditableText>(editable).obscureText;
    }

    expect(isPasswordObscured(5), isFalse);
    expect(isPasswordObscured(6), isTrue);

    await tester.ensureVisible(find.byTooltip('Afficher la confirmation'));
    await tester.tap(find.byTooltip('Afficher la confirmation'));
    await tester.pump();
    expect(isPasswordObscured(5), isFalse);
    expect(isPasswordObscured(6), isFalse);
  });

  testWidgets('Sign-up validates every required field before submission', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: LoginPage(onAuthenticated: (_) {})),
      ),
    );
    await tester.tap(find.text('Créer un compte'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Créer et se connecter'));
    await tester.tap(find.text('Créer et se connecter'));
    await tester.pumpAndSettle();

    expect(find.text('Saisissez votre nom d’utilisateur.'), findsOneWidget);
    expect(find.text('Saisissez une adresse e-mail valide.'), findsOneWidget);
    expect(find.text('Saisissez votre prénom.'), findsOneWidget);
    expect(find.text('Saisissez votre nom.'), findsOneWidget);
    expect(find.text('Saisissez votre numéro de téléphone.'), findsOneWidget);
    expect(find.text('Saisissez votre mot de passe.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sign-up rejects malformed phone numbers', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: LoginPage(onAuthenticated: (_) {})),
      ),
    );
    await tester.tap(find.text('Créer un compte'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Mada');
    await tester.enterText(fields.at(1), 'Bank');
    await tester.enterText(fields.at(2), 'mada-user');
    await tester.enterText(fields.at(3), 'mada@example.test');
    await tester.enterText(fields.at(4), 'phone invalid');
    await tester.enterText(fields.at(5), 'RiverStone!82Pass');
    await tester.enterText(fields.at(6), 'RiverStone!82Pass');
    await tester.ensureVisible(find.text('Créer et se connecter'));
    await tester.tap(find.text('Créer et se connecter'));
    await tester.pumpAndSettle();

    expect(
      find.text('Saisissez un numéro valide (7 à 15 chiffres).'),
      findsOneWidget,
    );
  });

  testWidgets('Sign-up requires matching password confirmation', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: LoginPage(onAuthenticated: (_) {})),
      ),
    );
    await tester.tap(find.text('Créer un compte'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Mada');
    await tester.enterText(fields.at(1), 'Bank');
    await tester.enterText(fields.at(2), 'mada-user');
    await tester.enterText(fields.at(3), 'mada@example.test');
    await tester.enterText(fields.at(4), '+261340000000');
    await tester.enterText(fields.at(5), 'RiverStone!82Pass');
    await tester.enterText(fields.at(6), 'Another!Pass82');
    await tester.ensureVisible(find.text('Créer et se connecter'));
    await tester.tap(find.text('Créer et se connecter'));
    await tester.pumpAndSettle();

    expect(
      find.text('Les mots de passe ne correspondent pas.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Sign-up scrolls within a mobile viewport with the keyboard open',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(home: LoginPage(onAuthenticated: (_) {})),
        ),
      );
      await tester.tap(find.text('Créer un compte'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Créer et se connecter'));
      await tester.pumpAndSettle();

      expect(find.text('Numéro de téléphone'), findsOneWidget);
      expect(find.text('Créer et se connecter'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Sign-up fits all supported viewport widths', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final width in [320, 375, 393, 768, 1024, 1440]) {
      tester.view.physicalSize = Size(width.toDouble(), 800);
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(width),
          child: MaterialApp(home: LoginPage(onAuthenticated: (_) {})),
        ),
      );
      await tester.ensureVisible(find.text('Créer un compte'));
      await tester.tap(find.text('Créer un compte'));
      await tester.pumpAndSettle();

      expect(find.text('Numéro de téléphone'), findsOneWidget);
      expect(find.text('Confirmer le mot de passe'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'Viewport width: $width');
    }
  });

  testWidgets('Forgot password keeps SMS recovery unavailable', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: PasswordRecoveryPage())),
    );

    expect(find.text('Récupération du mot de passe'), findsOneWidget);
    expect(find.text('E-mail'), findsOneWidget);
    expect(find.text('Téléphone'), findsOneWidget);
    final methods = tester.widget<SegmentedButton<String>>(
      find.byType(SegmentedButton<String>),
    );
    expect(methods.segments[0].enabled, isTrue);
    expect(methods.segments[1].enabled, isFalse);
    expect(find.textContaining('aucun fournisseur SMS'), findsOneWidget);
    expect(find.text('Envoyer les instructions'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Recovery and reset forms fit required viewport widths', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    for (final width in [320, 375, 393, 768, 1024, 1440]) {
      tester.view.physicalSize = Size(width.toDouble(), 800);
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('recovery-$width'),
          child: const MaterialApp(home: PasswordRecoveryPage()),
        ),
      );
      expect(tester.takeException(), isNull, reason: 'Recovery width: $width');

      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('reset-$width'),
          child: MaterialApp(
            home: PasswordResetPage(
              uid: 'dXNlcg',
              token: 'token',
              loginPageBuilder: (_) => const Scaffold(body: Text('Connexion')),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: 'Reset width: $width');
    }
  });

  testWidgets('Invalid reset link offers a fresh request', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: PasswordResetPage(
            uid: '',
            token: '',
            loginPageBuilder: (_) => const Scaffold(body: Text('Connexion')),
          ),
        ),
      ),
    );

    expect(find.text('Lien invalide ou expiré'), findsOneWidget);
    await tester.tap(find.text('Demander un nouveau lien'));
    await tester.pumpAndSettle();
    expect(find.text('Récupération du mot de passe'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Reset page validates matching password confirmation', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: PasswordResetPage(
            uid: 'dXNlcg',
            token: 'token',
            loginPageBuilder: (_) => const Scaffold(body: Text('Connexion')),
          ),
        ),
      ),
    );

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'OceanCedar!783Pass');
    await tester.enterText(fields.at(1), 'Different!Pass82');
    await tester.ensureVisible(find.text('Réinitialiser mon mot de passe'));
    await tester.tap(find.text('Réinitialiser mon mot de passe'));
    await tester.pumpAndSettle();

    expect(
      find.text('Les mots de passe ne correspondent pas.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Invalid reset token offers a new request', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(_InvalidResetApiClient()),
        ],
        child: MaterialApp(
          home: PasswordResetPage(
            uid: 'YWJj',
            token: 'invalid-token',
            loginPageBuilder: (_) => const Scaffold(body: Text('Connexion')),
          ),
        ),
      ),
    );

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'OceanCedar!783Pass');
    await tester.enterText(fields.at(1), 'OceanCedar!783Pass');
    await tester.tap(find.text('Réinitialiser mon mot de passe'));
    await tester.pumpAndSettle();

    expect(find.text('Lien invalide ou expiré'), findsOneWidget);
    expect(find.text('Demander un nouveau lien'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _NoSessionApiClient extends ApiClient {
  @override
  Future<bool> hasSession() async => false;
}

class _BusinessAdminLoginApiClient extends _NoSessionApiClient {
  @override
  Future<String> login(String username, String password) async => 'admin';

  @override
  Future<Response> get(String path, {Map<String, dynamic>? query}) async {
    final data = path == '/api/admin/dashboard/'
        ? {
            'clients': 3,
            'merchants': 1,
            'institutions': 22,
            'demo_accounts': 2,
            'transactions': 4,
            'simulated_volume': '500000.00',
            'currency': 'MGA',
            'recent_activity': [],
          }
        : <String, dynamic>{};
    return Response(
      requestOptions: RequestOptions(path: path),
      data: data,
    );
  }
}

class _InvalidResetApiClient extends _NoSessionApiClient {
  @override
  Future<Response> confirmPasswordReset({
    required String uid,
    required String token,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final request = RequestOptions(path: '/api/auth/password-reset/confirm/');
    throw DioException(
      requestOptions: request,
      response: Response(
        requestOptions: request,
        statusCode: 400,
        data: {
          'detail': 'Ce lien est invalide ou a expiré. Demandez-en un nouveau.',
        },
      ),
    );
  }
}

class _HtmlTokenFailureApiClient extends ApiClient {
  int registerCalls = 0;
  int loginCalls = 0;

  @override
  Future<Response> register(Map<String, dynamic> data) async {
    registerCalls++;
    final request = RequestOptions(path: '/api/auth/register/');
    return Response(requestOptions: request, statusCode: 201, data: const {});
  }

  @override
  Future<String> login(String username, String password) async {
    loginCalls++;
    final request = RequestOptions(path: '/api/auth/token/', method: 'POST');
    throw DioException(
      requestOptions: request,
      response: Response(
        requestOptions: request,
        statusCode: 500,
        headers: Headers.fromMap({
          Headers.contentTypeHeader: ['text/html; charset=utf-8'],
        }),
        data:
            '<!DOCTYPE html><html><head><title>ProgrammingError at '
            '/api/auth/token/</title></head><body>internal details</body></html>',
      ),
    );
  }
}
