import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_theme.dart';
import '../../main.dart';
import 'password_recovery_page.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, required this.onAuthenticated});
  final ValueChanged<String> onAuthenticated;

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  bool _loading = false;
  bool _register = false;
  bool _passwordVisible = false;
  bool _confirmationVisible = false;
  String? _formError;

  Future<void> _submit() async {
    if (_loading) return;
    if (!_formKey.currentState!.validate()) return;
    var registrationSucceeded = false;
    setState(() {
      _loading = true;
      _formError = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      if (_register) {
        await api.register({
          'username': _username.text.trim(),
          'email': _email.text.trim(),
          'password': _password.text,
          'first_name': _firstName.text.trim(),
          'last_name': _lastName.text.trim(),
          'phone': _phone.text.trim(),
        });
        registrationSucceeded = true;
      }
      final role = await api.login(_username.text.trim(), _password.text);
      if (!mounted) return;
      widget.onAuthenticated(role);
    } on DioException catch (error) {
      if (!mounted) return;
      final message = _messageFor(error);
      setState(() {
        _register = registrationSucceeded ? false : _register;
        _formError = registrationSucceeded
            ? 'Votre compte a été créé, mais la connexion a échoué. Ne recommencez pas l’inscription ; réessayez depuis la connexion après correction du serveur.\n$message'
            : message;
      });
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() => _formError = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _clearFormError() {
    if (_formError != null) setState(() => _formError = null);
  }

  String? _requiredValue(String? value, String label) {
    if (value == null || value.trim().isEmpty) {
      return 'Saisissez $label.';
    }
    return null;
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty ||
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return 'Saisissez une adresse e-mail valide.';
    }
    return null;
  }

  String? _validatePhone(String? value) {
    final phone = value?.trim() ?? '';
    if (phone.isEmpty) return 'Saisissez votre numéro de téléphone.';
    final compact = phone.replaceAll(RegExp(r'[\s().-]'), '');
    if (!RegExp(r'^\+?[0-9]{7,15}$').hasMatch(compact)) {
      return 'Saisissez un numéro valide (7 à 15 chiffres).';
    }
    return null;
  }

  String? _validatePasswordConfirmation(String? value) {
    if (value == null || value.isEmpty) {
      return 'Confirmez votre mot de passe.';
    }
    if (value != _password.text) {
      return 'Les mots de passe ne correspondent pas.';
    }
    return null;
  }

  String _messageFor(DioException error) {
    final status = error.response?.statusCode;
    if (error.response == null &&
        (error.type == DioExceptionType.connectionError ||
            error.type == DioExceptionType.connectionTimeout ||
            error.type == DioExceptionType.receiveTimeout)) {
      _logApiError(error);
      return 'Le serveur MadaBank est injoignable. Vérifiez l’adresse de l’API et que le backend est démarré.';
    }

    if (status == 401) {
      _logApiError(error);
      return 'Identifiants incorrects. Vérifiez votre nom d’utilisateur et votre mot de passe.';
    }

    final body = error.response?.data;
    if (_isHtmlResponse(error, body)) {
      _logApiError(error);
      return 'Le serveur a renvoyé une réponse inattendue (HTTP ${status ?? 'inconnu'}). Consultez les journaux du serveur.';
    }

    if (status != null && status >= 500) {
      _logApiError(error);
      return status == 503
          ? 'Le service est temporairement indisponible (HTTP 503). Réessayez plus tard.'
          : 'Le serveur a rencontré une erreur (HTTP $status). Réessayez plus tard.';
    }

    if (body is Map) {
      for (final key in ['detail', 'non_field_errors']) {
        final value = body[key];
        if (value != null) {
          _logApiError(error);
          return _friendlyMessage(value);
        }
      }
      final fields = body.entries
          .map((entry) {
            final name = _fieldName(entry.key.toString());
            return '$name : ${_friendlyMessage(entry.value)}';
          })
          .where((line) => line.trim().isNotEmpty)
          .join('\n');
      if (fields.isNotEmpty) {
        _logApiError(error);
        return fields;
      }
    } else if (body != null && body.toString().trim().isNotEmpty) {
      _logApiError(error);
      return _friendlyMessage(body);
    }

    _logApiError(error);
    return 'La requête a échoué${status == null ? '.' : ' (HTTP $status).'}';
  }

  bool _isHtmlResponse(DioException error, Object? body) {
    final contentType = error.response?.headers
        .value(Headers.contentTypeHeader)
        ?.toLowerCase();
    if (contentType?.contains('text/html') == true) return true;
    if (body is! String) return false;
    return RegExp(
      r'^\s*<(?:!doctype\s+html|html\b)',
      caseSensitive: false,
    ).hasMatch(body);
  }

  String _friendlyMessage(Object? value) {
    if (value is Iterable) {
      return value
          .map(_friendlyMessage)
          .where((item) => item.isNotEmpty)
          .join('\n');
    }
    if (value is Map) {
      return value.entries
          .map(
            (entry) =>
                '${_fieldName(entry.key.toString())} : ${_friendlyMessage(entry.value)}',
          )
          .join('\n');
    }
    final message = value?.toString().trim() ?? '';
    if (message == 'No active account found with the given credentials') {
      return 'Identifiants incorrects. Vérifiez votre nom d’utilisateur et votre mot de passe.';
    }
    return message;
  }

  String _fieldName(String field) => switch (field) {
    'username' => 'Nom d’utilisateur',
    'email' => 'Adresse e-mail',
    'password' => 'Mot de passe',
    'first_name' => 'Prénom',
    'last_name' => 'Nom',
    'phone' => 'Téléphone',
    _ => field,
  };

  void _logApiError(DioException error) {
    assert(() {
      final contentType = error.response?.headers.value(
        Headers.contentTypeHeader,
      );
      final responseTitle = _htmlResponseTitle(error.response?.data);
      debugPrint(
        'MadaBank API ${error.requestOptions.method} '
        '${error.requestOptions.path}: HTTP ${error.response?.statusCode ?? 'aucun'}; '
        'content-type=${contentType ?? 'inconnu'}; '
        'server-title=${responseTitle ?? 'indisponible'}; '
        '${error.message ?? error.type.name}',
      );
      return true;
    }());
  }

  String? _htmlResponseTitle(Object? body) {
    if (body is! String) return null;
    final match = RegExp(
      r'<title[^>]*>(.*?)</title>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(body);
    return match?.group(1)?.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  @override
  void dispose() {
    _username.dispose();
    _email.dispose();
    _firstName.dispose();
    _lastName.dispose();
    _phone.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final compactWidth = constraints.maxWidth < 480;
          final horizontalPadding = compactWidth ? 16.0 : 24.0;
          final cardPadding = compactWidth ? 20.0 : 24.0;
          final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
          final bottomPadding = keyboardInset > 0
              ? 24.0
              : 24.0 + MediaQuery.paddingOf(context).bottom;
          final baseTheme = Theme.of(context);
          final darkAuth = baseTheme.brightness == Brightness.dark;
          final authForeground = darkAuth ? Colors.white : AppTheme.blueNight;
          final authSecondary = darkAuth
              ? Colors.white.withValues(alpha: 0.76)
              : AppTheme.blueNight.withValues(alpha: 0.76);
          final authFill = darkAuth
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.white.withValues(alpha: 0.34);
          final authColors = baseTheme.colorScheme.copyWith(
            brightness: darkAuth ? Brightness.dark : Brightness.light,
            primary: AppTheme.turquoise,
            onPrimary: AppTheme.blueNight,
            surface: darkAuth ? AppTheme.darkSurface : const Color(0xFFF4F7F9),
            onSurface: authForeground,
            onSurfaceVariant: authSecondary,
          );
          final authBorder = OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
            borderSide: BorderSide(
              color: authForeground.withValues(alpha: 0.27),
            ),
          );
          final authTheme = baseTheme.copyWith(
            colorScheme: authColors,
            textTheme: baseTheme.textTheme.apply(
              bodyColor: authForeground,
              displayColor: authForeground,
            ),
            iconTheme: IconThemeData(color: authSecondary),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: authFill,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 13,
              ),
              labelStyle: TextStyle(color: authSecondary, fontSize: 14),
              hintStyle: TextStyle(
                color: authForeground.withValues(alpha: 0.62),
                fontSize: 14,
              ),
              prefixIconColor: authSecondary,
              suffixIconColor: authSecondary,
              enabledBorder: authBorder,
              focusedBorder: authBorder.copyWith(
                borderSide: const BorderSide(
                  color: AppTheme.turquoise,
                  width: 1.5,
                ),
              ),
              errorBorder: authBorder.copyWith(
                borderSide: BorderSide(color: authColors.error),
              ),
              focusedErrorBorder: authBorder.copyWith(
                borderSide: BorderSide(color: authColors.error, width: 1.5),
              ),
            ),
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.turquoise,
                foregroundColor: AppTheme.blueNight,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                ),
              ),
            ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(foregroundColor: authForeground),
            ),
          );
          final cardColor = darkAuth
              ? const Color(0xCC0B1C30)
              : const Color(0xD9F4F7F9);
          return Stack(
            fit: StackFit.expand,
            children: [
              const _MadagascarImageCarousel(),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x66071629),
                      Color(0x44071B30),
                      Color(0x88071629),
                    ],
                  ),
                ),
              ),
              SafeArea(
                child: Align(
                  alignment: Alignment.topRight,
                  child: IconButton(
                    tooltip: Theme.of(context).brightness == Brightness.dark
                        ? 'Activer le mode clair'
                        : 'Activer le mode sombre',
                    onPressed: () {
                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;
                      ref
                          .read(themeModeProvider.notifier)
                          .setMode(isDark ? ThemeMode.light : ThemeMode.dark);
                    },
                    color: Colors.white,
                    icon: Icon(
                      Theme.of(context).brightness == Brightness.dark
                          ? Icons.light_mode_outlined
                          : Icons.dark_mode_outlined,
                    ),
                  ),
                ),
              ),
              Center(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    76,
                    horizontalPadding,
                    bottomPadding,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Theme(
                      data: authTheme,
                      child: Card(
                        color: cardColor,
                        margin: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusLarge,
                          ),
                          side: BorderSide(
                            color: authForeground.withValues(alpha: 0.20),
                          ),
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(cardPadding),
                          child: Form(
                            key: _formKey,
                            child: AnimatedSwitcher(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 260),
                              child: Column(
                                key: ValueKey(_register),
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Icon(
                                    Icons.account_balance_rounded,
                                    size: 46,
                                    color: AppTheme.turquoise,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _register
                                        ? 'Créer mon compte'
                                        : 'Bienvenue sur MadaBank',
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(color: authForeground),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Vos finances, réunies en un seul endroit.',
                                    style: authTheme.textTheme.bodyMedium
                                        ?.copyWith(color: authSecondary),
                                    textAlign: TextAlign.center,
                                  ),
                                  if (_formError != null) ...[
                                    const SizedBox(height: 16),
                                    _FormErrorBanner(message: _formError!),
                                  ],
                                  const SizedBox(height: 20),
                                  if (_register) ...[
                                    TextFormField(
                                      controller: _firstName,
                                      enabled: !_loading,
                                      maxLength: 100,
                                      textCapitalization:
                                          TextCapitalization.words,
                                      textInputAction: TextInputAction.next,
                                      autofillHints: const [
                                        AutofillHints.givenName,
                                      ],
                                      onChanged: (_) => _clearFormError(),
                                      decoration: const InputDecoration(
                                        labelText: 'Prénom',
                                        prefixIcon: Icon(Icons.badge_outlined),
                                        counterText: '',
                                      ),
                                      validator: (value) =>
                                          _requiredValue(value, 'votre prénom'),
                                    ),
                                    const SizedBox(height: 10),
                                    TextFormField(
                                      controller: _lastName,
                                      enabled: !_loading,
                                      maxLength: 100,
                                      textCapitalization:
                                          TextCapitalization.words,
                                      textInputAction: TextInputAction.next,
                                      autofillHints: const [
                                        AutofillHints.familyName,
                                      ],
                                      onChanged: (_) => _clearFormError(),
                                      decoration: const InputDecoration(
                                        labelText: 'Nom',
                                        prefixIcon: Icon(Icons.badge_outlined),
                                        counterText: '',
                                      ),
                                      validator: (value) =>
                                          _requiredValue(value, 'votre nom'),
                                    ),
                                    const SizedBox(height: 10),
                                  ],
                                  TextFormField(
                                    controller: _username,
                                    enabled: !_loading,
                                    maxLength: 150,
                                    textInputAction: TextInputAction.next,
                                    autofillHints: const [
                                      AutofillHints.username,
                                    ],
                                    onChanged: (_) => _clearFormError(),
                                    decoration: const InputDecoration(
                                      labelText: 'Nom d’utilisateur',
                                      prefixIcon: Icon(Icons.person_outline),
                                      counterText: '',
                                    ),
                                    validator: (value) => _requiredValue(
                                      value,
                                      'votre nom d’utilisateur',
                                    ),
                                  ),
                                  if (_register) ...[
                                    const SizedBox(height: 10),
                                    TextFormField(
                                      controller: _email,
                                      enabled: !_loading,
                                      maxLength: 254,
                                      keyboardType: TextInputType.emailAddress,
                                      textInputAction: TextInputAction.next,
                                      autofillHints: const [
                                        AutofillHints.email,
                                      ],
                                      onChanged: (_) => _clearFormError(),
                                      decoration: const InputDecoration(
                                        labelText: 'Adresse e-mail',
                                        prefixIcon: Icon(Icons.email_outlined),
                                        counterText: '',
                                      ),
                                      validator: _validateEmail,
                                    ),
                                    const SizedBox(height: 10),
                                    TextFormField(
                                      controller: _phone,
                                      enabled: !_loading,
                                      maxLength: 20,
                                      keyboardType: TextInputType.phone,
                                      textInputAction: TextInputAction.next,
                                      autofillHints: const [
                                        AutofillHints.telephoneNumber,
                                      ],
                                      onChanged: (_) => _clearFormError(),
                                      decoration: const InputDecoration(
                                        labelText: 'Numéro de téléphone',
                                        hintText: '+261 34 00 000 00',
                                        prefixIcon: Icon(Icons.phone_outlined),
                                        counterText: '',
                                      ),
                                      validator: _validatePhone,
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  TextFormField(
                                    controller: _password,
                                    enabled: !_loading,
                                    obscureText: !_passwordVisible,
                                    textInputAction: TextInputAction.done,
                                    autofillHints: [
                                      _register
                                          ? AutofillHints.newPassword
                                          : AutofillHints.password,
                                    ],
                                    onChanged: (_) => _clearFormError(),
                                    onFieldSubmitted: (_) => _submit(),
                                    decoration: InputDecoration(
                                      labelText: 'Mot de passe',
                                      prefixIcon: const Icon(
                                        Icons.lock_outline,
                                      ),
                                      suffixIcon: IconButton(
                                        tooltip: _passwordVisible
                                            ? 'Masquer le mot de passe'
                                            : 'Afficher le mot de passe',
                                        onPressed: () => setState(
                                          () => _passwordVisible =
                                              !_passwordVisible,
                                        ),
                                        icon: Icon(
                                          _passwordVisible
                                              ? Icons.visibility_off
                                              : Icons.visibility,
                                        ),
                                      ),
                                    ),
                                    validator: (value) => _requiredValue(
                                      value,
                                      'votre mot de passe',
                                    ),
                                  ),
                                  if (_register) ...[
                                    const SizedBox(height: 10),
                                    TextFormField(
                                      controller: _confirmPassword,
                                      enabled: !_loading,
                                      obscureText: !_confirmationVisible,
                                      textInputAction: TextInputAction.done,
                                      autofillHints: const [
                                        AutofillHints.newPassword,
                                      ],
                                      onChanged: (_) => _clearFormError(),
                                      onFieldSubmitted: (_) => _submit(),
                                      decoration: InputDecoration(
                                        labelText: 'Confirmer le mot de passe',
                                        prefixIcon: const Icon(
                                          Icons.lock_reset,
                                        ),
                                        suffixIcon: IconButton(
                                          tooltip: _confirmationVisible
                                              ? 'Masquer la confirmation'
                                              : 'Afficher la confirmation',
                                          onPressed: () => setState(
                                            () => _confirmationVisible =
                                                !_confirmationVisible,
                                          ),
                                          icon: Icon(
                                            _confirmationVisible
                                                ? Icons.visibility_off
                                                : Icons.visibility,
                                          ),
                                        ),
                                      ),
                                      validator: _validatePasswordConfirmation,
                                    ),
                                  ] else
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton(
                                        onPressed: _loading
                                            ? null
                                            : () => Navigator.of(context).push(
                                                MaterialPageRoute<void>(
                                                  builder: (_) =>
                                                      const PasswordRecoveryPage(),
                                                ),
                                              ),
                                        child: const Text(
                                          'Mot de passe oublié ?',
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 14),
                                  FilledButton(
                                    onPressed: _loading ? null : _submit,
                                    child: _loading
                                        ? const SizedBox(
                                            height: 18,
                                            width: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : Text(
                                            _register
                                                ? 'Créer et se connecter'
                                                : 'Se connecter',
                                          ),
                                  ),
                                  TextButton(
                                    onPressed: _loading
                                        ? null
                                        : () {
                                            setState(() {
                                              _formError = null;
                                              _register = !_register;
                                            });
                                            _confirmPassword.clear();
                                            _formKey.currentState?.reset();
                                          },
                                    child: Text(
                                      _register
                                          ? 'J’ai déjà un compte'
                                          : 'Créer un compte',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FormErrorBanner extends StatelessWidget {
  const _FormErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, color: colors.onErrorContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(color: colors.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MadagascarImageCarousel extends StatefulWidget {
  const _MadagascarImageCarousel();

  @override
  State<_MadagascarImageCarousel> createState() =>
      _MadagascarImageCarouselState();
}

class _MadagascarImageCarouselState extends State<_MadagascarImageCarousel> {
  static const _images = [
    'assets/images/763722905_1359308686406382_2249357161193145817_n.png',
    'assets/images/572379794_18048508757688843_1829595979592370993_n.jpg',
    'assets/images/572124400_18048508739688843_8722530472265246754_n.jpg',
    'assets/images/571932153_18048508811688843_9169971961514451329_n.jpg',
    'assets/images/555522699_10229646987025361_6256287484913649596_n.jpg',
  ];

  Timer? _timer;
  int _index = 0;
  bool? _reducedMotion;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (_reducedMotion == reducedMotion) return;
    _reducedMotion = reducedMotion;
    _timer?.cancel();
    if (!reducedMotion) {
      _timer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (mounted) setState(() => _index = (_index + 1) % _images.length);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = _reducedMotion ?? false;
    return AnimatedSwitcher(
      duration: reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 1200),
      switchInCurve: Curves.easeInOut,
      switchOutCurve: Curves.easeInOut,
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      child: Image.asset(
        _images[_index],
        key: ValueKey(_images[_index]),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        filterQuality: FilterQuality.medium,
      ),
    );
  }
}
