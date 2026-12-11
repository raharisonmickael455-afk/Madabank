import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/config/app_theme.dart';
import 'core/config/initial_reset_uri.dart';
import 'services/api_client.dart';
import 'features/authentication/login_page.dart';
import 'features/authentication/password_reset_page.dart';
import 'features/admin/admin_dashboard_shell.dart';
import 'features/dashboard/dashboard_shell.dart';

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());
final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);
final currentProfileProvider =
    NotifierProvider<CurrentProfileNotifier, Map<String, dynamic>?>(
      CurrentProfileNotifier.new,
    );

class CurrentProfileNotifier extends Notifier<Map<String, dynamic>?> {
  @override
  Map<String, dynamic>? build() => null;

  void setProfile(Map<String, dynamic>? value) {
    state = value == null ? null : Map<String, dynamic>.from(value);
  }
}

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system;

  Future<void> setMode(ThemeMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme_mode', mode.name);
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString('theme_mode');
    state = switch (value) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
  }
}

Future<void> main() async {
  final initialResetUri = initialPasswordResetUri();
  WidgetsFlutterBinding.ensureInitialized();
  final resolvedResetUri =
      initialResetUri ??
      passwordResetUriFromRoute(
        WidgetsBinding.instance.platformDispatcher.defaultRouteName,
      );
  runApp(ProviderScope(child: MadaBankApp(initialResetUri: resolvedResetUri)));
}

class MadaBankApp extends ConsumerStatefulWidget {
  const MadaBankApp({super.key, this.initialResetUri});

  final Uri? initialResetUri;

  @override
  ConsumerState<MadaBankApp> createState() => _MadaBankAppState();
}

class _MadaBankAppState extends ConsumerState<MadaBankApp> {
  bool _ready = false;
  bool _loggedIn = false;
  String? _role;
  String? _sessionError;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    await ref.read(themeModeProvider.notifier).load();
    final api = ref.read(apiClientProvider);
    final hasSession = await api.hasSession();
    String? role;
    String? sessionError;
    if (hasSession) {
      try {
        role = await api.currentRole();
      } on DioException catch (error) {
        if (error.response?.statusCode == 401 ||
            error.response?.statusCode == 403) {
          await api.clearLocalSession();
        } else {
          sessionError =
              'Impossible de vérifier la session auprès du serveur. Vérifiez la connexion puis réessayez.';
        }
      } on FormatException catch (error) {
        await api.clearLocalSession();
        sessionError = error.message;
      }
    }
    setState(() {
      _role = role;
      _loggedIn = role != null;
      _sessionError = sessionError;
      _ready = true;
    });
  }

  void _onAuthenticated(String role) {
    setState(() {
      _role = role;
      _loggedIn = true;
      _sessionError = null;
    });
  }

  Widget _loginPageBuilder(BuildContext context) =>
      LoginPage(onAuthenticated: _onAuthenticated);

  @override
  Widget build(BuildContext context) {
    final Widget home;
    if (!_ready) {
      home = const Scaffold(body: Center(child: CircularProgressIndicator()));
    } else if (_sessionError != null) {
      home = Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_sessionError!, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () {
                    setState(() {
                      _ready = false;
                      _sessionError = null;
                    });
                    _restoreSession();
                  },
                  child: const Text('Réessayer'),
                ),
              ],
            ),
          ),
        ),
      );
    } else if (_loggedIn) {
      home = _role == 'admin'
          ? AdminDashboardShell(
              onLogout: () => setState(() {
                _loggedIn = false;
                _role = null;
              }),
            )
          : DashboardShell(
              onLogout: () => setState(() {
                _loggedIn = false;
                _role = null;
              }),
            );
    } else {
      home = LoginPage(onAuthenticated: _onAuthenticated);
    }
    final resetUri = widget.initialResetUri;
    Widget resetPage(Uri uri) => PasswordResetPage(
      uid: uri.queryParameters['uid'] ?? '',
      token: uri.queryParameters['token'] ?? '',
      loginPageBuilder: _loginPageBuilder,
    );
    return MaterialApp(
      title: 'MadaBank',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      themeAnimationDuration: const Duration(milliseconds: 240),
      themeAnimationCurve: Curves.easeInOut,
      home: resetUri == null ? home : null,
      routes: const {},
      initialRoute: resetUri == null ? null : _routeName(resetUri),
      onGenerateRoute: resetUri == null
          ? null
          : (settings) {
              final requestedUri = passwordResetUriFromRoute(
                settings.name ?? '',
              );
              return MaterialPageRoute<void>(
                settings: settings,
                builder: (_) =>
                    requestedUri == null ? home : resetPage(requestedUri),
              );
            },
      onGenerateInitialRoutes: resetUri == null
          ? null
          : (initialRoute) => [
              MaterialPageRoute<void>(
                settings: RouteSettings(name: initialRoute),
                builder: (_) => resetPage(resetUri),
              ),
            ],
    );
  }
}

String _routeName(Uri uri) {
  if (!uri.hasQuery) return uri.path;
  return '${uri.path}?${uri.query}';
}
