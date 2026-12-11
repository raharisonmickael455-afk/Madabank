import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../main.dart';
import 'password_recovery_page.dart';

class PasswordResetPage extends ConsumerStatefulWidget {
  const PasswordResetPage({
    super.key,
    required this.uid,
    required this.token,
    required this.loginPageBuilder,
  });

  final String uid;
  final String token;
  final WidgetBuilder loginPageBuilder;

  @override
  ConsumerState<PasswordResetPage> createState() => _PasswordResetPageState();
}

class _PasswordResetPageState extends ConsumerState<PasswordResetPage> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _loading = false;
  bool _passwordVisible = false;
  bool _confirmationVisible = false;
  bool _completed = false;
  bool _invalidLink = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _invalidLink = widget.uid.isEmpty || widget.token.isEmpty;
    if (_invalidLink) {
      _error = 'Ce lien est absent ou invalide. Demandez-en un nouveau.';
    }
  }

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  int get _passwordStrength {
    final value = _password.text;
    if (value.isEmpty) return 0;
    return [
      value.length >= 8,
      RegExp(r'[a-z]').hasMatch(value) && RegExp(r'[A-Z]').hasMatch(value),
      RegExp(r'[0-9]').hasMatch(value),
      RegExp(r'[^A-Za-z0-9]').hasMatch(value),
    ].where((condition) => condition).length;
  }

  String? _validatePassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Saisissez un nouveau mot de passe.';
    }
    return null;
  }

  String? _validateConfirmation(String? value) {
    if (value == null || value.isEmpty) {
      return 'Confirmez votre nouveau mot de passe.';
    }
    if (value != _password.text) {
      return 'Les mots de passe ne correspondent pas.';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_loading ||
        _completed ||
        _invalidLink ||
        !_formKey.currentState!.validate()) {
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref
          .read(apiClientProvider)
          .confirmPasswordReset(
            uid: widget.uid,
            token: widget.token,
            newPassword: _password.text,
            confirmPassword: _confirmation.text,
          );
      if (!mounted) return;
      setState(() {
        _completed = true;
        _password.clear();
        _confirmation.clear();
      });
    } on DioException catch (error) {
      if (!mounted) return;
      final body = error.response?.data;
      final detail = body is Map ? body['detail']?.toString() : null;
      if (error.response?.statusCode == 400 &&
          detail?.contains('invalide ou a expiré') == true) {
        setState(() {
          _invalidLink = true;
          _error = detail;
        });
      } else {
        setState(() => _error = _messageFor(error));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _messageFor(DioException error) {
    if (error.response?.statusCode == 429) {
      return 'Trop de tentatives. Réessayez plus tard.';
    }
    final body = error.response?.data;
    if (body is Map) {
      final messages = body.entries
          .map((entry) {
            final value = entry.value;
            final detail = value is Iterable
                ? value.map((item) => item.toString()).join('\n')
                : value.toString();
            return entry.key == 'new_password'
                ? 'Mot de passe : $detail'
                : detail;
          })
          .join('\n');
      if (messages.isNotEmpty) return messages;
    }
    if (error.response == null) {
      return 'Le serveur MadaBank est injoignable. Vérifiez votre connexion.';
    }
    return 'La réinitialisation a échoué (HTTP ${error.response?.statusCode}).';
  }

  void _backToLogin() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: widget.loginPageBuilder),
      (_) => false,
    );
  }

  void _requestNewLink() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) =>
            PasswordRecoveryPage(loginPageBuilder: widget.loginPageBuilder),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final strength = _passwordStrength;
    final strengthLabel = switch (strength) {
      0 => 'À renforcer',
      1 => 'Faible',
      2 => 'Moyen',
      3 => 'Bon',
      _ => 'Solide',
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Nouveau mot de passe')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 480;
            final horizontalPadding = compact ? 16.0 : 24.0;
            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                24,
                horizontalPadding,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Card(
                    child: Padding(
                      padding: EdgeInsets.all(compact ? 20 : 28),
                      child: _completed
                          ? _successContent(context)
                          : _invalidLink
                          ? _invalidLinkContent(context)
                          : _resetForm(
                              context,
                              colors,
                              strength,
                              strengthLabel,
                            ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _resetForm(
    BuildContext context,
    ColorScheme colors,
    int strength,
    String strengthLabel,
  ) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Choisissez un nouveau mot de passe',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            'Le lien est temporaire et ne peut être utilisé qu’une seule fois.',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            _ResetNotice(message: _error!, isError: true),
          ],
          const SizedBox(height: 18),
          TextFormField(
            controller: _password,
            enabled: !_loading,
            obscureText: !_passwordVisible,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Nouveau mot de passe',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                tooltip: _passwordVisible
                    ? 'Masquer le mot de passe'
                    : 'Afficher le mot de passe',
                onPressed: () =>
                    setState(() => _passwordVisible = !_passwordVisible),
                icon: Icon(
                  _passwordVisible ? Icons.visibility_off : Icons.visibility,
                ),
              ),
            ),
            validator: _validatePassword,
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: strength / 4,
            color: strength >= 3 ? colors.primary : colors.tertiary,
            backgroundColor: colors.surfaceContainerHighest,
          ),
          const SizedBox(height: 4),
          Text(
            'Qualité indicative : $strengthLabel. Les règles Django seront vérifiées à l’envoi.',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _confirmation,
            enabled: !_loading,
            obscureText: !_confirmationVisible,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Confirmer le nouveau mot de passe',
              prefixIcon: const Icon(Icons.lock_reset),
              suffixIcon: IconButton(
                tooltip: _confirmationVisible
                    ? 'Masquer la confirmation'
                    : 'Afficher la confirmation',
                onPressed: () => setState(
                  () => _confirmationVisible = !_confirmationVisible,
                ),
                icon: Icon(
                  _confirmationVisible
                      ? Icons.visibility_off
                      : Icons.visibility,
                ),
              ),
            ),
            validator: _validateConfirmation,
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _loading ? null : _submit,
            child: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Réinitialiser mon mot de passe'),
          ),
          TextButton(
            onPressed: _loading ? null : _backToLogin,
            child: const Text('Retour à la connexion'),
          ),
        ],
      ),
    );
  }

  Widget _successContent(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(
          Icons.check_circle_outline,
          size: 44,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 14),
        Text(
          'Mot de passe mis à jour',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          'Vos anciens jetons de renouvellement ont été invalidés. Connectez-vous avec votre nouveau mot de passe.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _backToLogin,
          child: const Text('Retour à la connexion'),
        ),
      ],
    );
  }

  Widget _invalidLinkContent(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(
          Icons.link_off,
          size: 44,
          color: Theme.of(context).colorScheme.error,
        ),
        const SizedBox(height: 14),
        Text(
          'Lien invalide ou expiré',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          _error ?? 'Demandez un nouveau lien de réinitialisation.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _requestNewLink,
          child: const Text('Demander un nouveau lien'),
        ),
        TextButton(
          onPressed: _backToLogin,
          child: const Text('Retour à la connexion'),
        ),
      ],
    );
  }
}

class _ResetNotice extends StatelessWidget {
  const _ResetNotice({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isError ? colors.errorContainer : colors.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Semantics(
        liveRegion: true,
        child: Text(
          message,
          style: TextStyle(
            color: isError
                ? colors.onErrorContainer
                : colors.onSecondaryContainer,
          ),
        ),
      ),
    );
  }
}
