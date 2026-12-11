import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../main.dart';

class PasswordRecoveryPage extends ConsumerStatefulWidget {
  const PasswordRecoveryPage({super.key, this.loginPageBuilder});

  final WidgetBuilder? loginPageBuilder;

  @override
  ConsumerState<PasswordRecoveryPage> createState() =>
      _PasswordRecoveryPageState();
}

class _PasswordRecoveryPageState extends ConsumerState<PasswordRecoveryPage> {
  final _formKey = GlobalKey<FormState>();
  final _contact = TextEditingController();
  String _method = 'email';
  bool _loading = false;
  String? _notice;
  String? _error;

  @override
  void dispose() {
    _contact.dispose();
    super.dispose();
  }

  String? _validateContact(String? value) {
    final contact = value?.trim() ?? '';
    if (_method == 'email') {
      if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(contact)) {
        return 'Saisissez une adresse e-mail valide.';
      }
    } else {
      final compact = contact.replaceAll(RegExp(r'[\s().-]'), '');
      if (!RegExp(r'^\+?[0-9]{7,15}$').hasMatch(compact)) {
        return 'Saisissez un numéro valide.';
      }
    }
    return null;
  }

  Future<void> _submit() async {
    if (_loading || !_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _notice = null;
      _error = null;
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .requestPasswordReset(
            method: _method,
            email: _method == 'email' ? _contact.text.trim() : null,
            phone: _method == 'phone' ? _contact.text.trim() : null,
          );
      if (!mounted) return;
      final body = response.data;
      setState(() {
        _notice = body is Map
            ? body['detail']?.toString()
            : 'Demande traitée. Vérifiez votre moyen de contact.';
      });
    } on DioException catch (error) {
      if (!mounted) return;
      setState(() => _error = _messageFor(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _messageFor(DioException error) {
    if (error.response?.statusCode == 429) {
      return 'Trop de demandes ont été effectuées. Réessayez plus tard.';
    }
    final body = error.response?.data;
    if (body is Map && body['detail'] != null) {
      return body['detail'].toString();
    }
    if (error.response == null) {
      return 'Le serveur MadaBank est injoignable. Vérifiez votre connexion.';
    }
    return 'La demande a échoué (HTTP ${error.response?.statusCode}). Réessayez plus tard.';
  }

  void _backToLogin() {
    final loginPageBuilder = widget.loginPageBuilder;
    if (loginPageBuilder == null) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: loginPageBuilder),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Récupération du mot de passe'),
        leading: IconButton(
          tooltip: 'Retour à la connexion',
          onPressed: _backToLogin,
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPadding = constraints.maxWidth < 480 ? 16.0 : 24.0;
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
                      padding: EdgeInsets.all(
                        constraints.maxWidth < 480 ? 20 : 28,
                      ),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Icon(
                              Icons.lock_reset,
                              size: 40,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Retrouver l’accès à votre compte',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Recevez par e-mail un lien temporaire de réinitialisation.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(height: 20),
                            SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(
                                  value: 'email',
                                  icon: Icon(Icons.email_outlined),
                                  label: Text('E-mail'),
                                ),
                                ButtonSegment(
                                  value: 'phone',
                                  icon: Icon(Icons.phone_outlined),
                                  label: Text('Téléphone'),
                                  enabled: false,
                                ),
                              ],
                              selected: {_method},
                              onSelectionChanged: _loading
                                  ? null
                                  : (value) {
                                      setState(() {
                                        _method = value.first;
                                        _error = null;
                                        _notice = null;
                                        _formKey.currentState?.reset();
                                      });
                                    },
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'La récupération par téléphone est indisponible : aucun fournisseur SMS n’est configuré.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(height: 16),
                            if (_error != null)
                              _RecoveryNotice(message: _error!, isError: true),
                            if (_notice != null)
                              _RecoveryNotice(
                                message: _notice!,
                                isError: false,
                              ),
                            TextFormField(
                              controller: _contact,
                              enabled: !_loading,
                              keyboardType: _method == 'email'
                                  ? TextInputType.emailAddress
                                  : TextInputType.phone,
                              autofillHints: [
                                _method == 'email'
                                    ? AutofillHints.email
                                    : AutofillHints.telephoneNumber,
                              ],
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) => _submit(),
                              decoration: InputDecoration(
                                labelText: _method == 'email'
                                    ? 'Adresse e-mail'
                                    : 'Numéro de téléphone',
                                hintText: _method == 'phone'
                                    ? '+261 34 00 000 00'
                                    : null,
                                prefixIcon: Icon(
                                  _method == 'email'
                                      ? Icons.email_outlined
                                      : Icons.phone_outlined,
                                ),
                              ),
                              validator: _validateContact,
                            ),
                            const SizedBox(height: 18),
                            FilledButton(
                              onPressed: _loading ? null : _submit,
                              child: _loading
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text('Envoyer les instructions'),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'La réponse ne confirme pas si un compte existe pour ces coordonnées.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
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
}

class _RecoveryNotice extends StatelessWidget {
  const _RecoveryNotice({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final background = isError
        ? colors.errorContainer
        : colors.secondaryContainer;
    final foreground = isError
        ? colors.onErrorContainer
        : colors.onSecondaryContainer;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Semantics(
        liveRegion: true,
        child: Text(message, style: TextStyle(color: foreground)),
      ),
    );
  }
}
