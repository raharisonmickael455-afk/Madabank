import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';

import 'dart:typed_data';

import '../support/support_page.dart';
import '../../main.dart';
import '../../shared/profile_avatar.dart';

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  Map<String, dynamic>? profile;
  Map<String, dynamic>? loyalty;
  bool saving = false;
  bool photoLoading = false;
  Uint8List? previewBytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final api = ref.read(apiClientProvider);
      final profileResponse = await api.get('/api/auth/me/');
      final loyaltyResponse = await api.get('/api/loyalty/');
      if (!mounted) return;
      setState(() {
        profile = Map<String, dynamic>.from(profileResponse.data);
        loyalty = Map<String, dynamic>.from(loyaltyResponse.data);
      });
      ref.read(currentProfileProvider.notifier).setProfile(profile);
    } on DioException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.response?.data['detail']?.toString() ??
                'Impossible de charger le profil',
          ),
        ),
      );
    }
  }

  Future<void> _editProfile() async {
    final firstName = TextEditingController(
      text: profile?['first_name']?.toString() ?? '',
    );
    final lastName = TextEditingController(
      text: profile?['last_name']?.toString() ?? '',
    );
    final phone = TextEditingController(
      text: profile?['phone']?.toString() ?? '',
    );
    final email = TextEditingController(
      text: profile?['email']?.toString() ?? '',
    );
    final address = TextEditingController(
      text: profile?['address']?.toString() ?? '',
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Modifier mon profil'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: firstName,
                decoration: const InputDecoration(labelText: 'Prénom'),
              ),
              TextField(
                controller: lastName,
                decoration: const InputDecoration(labelText: 'Nom'),
              ),
              TextField(
                controller: phone,
                decoration: const InputDecoration(labelText: 'Téléphone'),
              ),
              TextField(
                controller: email,
                decoration: const InputDecoration(labelText: 'Adresse e-mail'),
                keyboardType: TextInputType.emailAddress,
              ),
              TextField(
                controller: address,
                decoration: const InputDecoration(labelText: 'Adresse'),
                maxLines: 2,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => saving = true);
    try {
      final response = await ref.read(apiClientProvider).patch(
        '/api/auth/me/',
        {
          'first_name': firstName.text.trim(),
          'last_name': lastName.text.trim(),
          'phone': phone.text.trim(),
          'email': email.text.trim(),
          'address': address.text.trim(),
        },
      );
      if (!mounted) return;
      setState(() => profile = Map<String, dynamic>.from(response.data));
      previewBytes = null;
      ref.read(currentProfileProvider.notifier).setProfile(profile);
    } on DioException catch (error) {
      if (!mounted) return;
      final data = error.response?.data;
      final message = data is Map
          ? data.values.first.toString()
          : 'Modification impossible';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _pickPhoto() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 1024,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    setState(() => previewBytes = bytes);
    setState(() => photoLoading = true);
    try {
      final form = FormData.fromMap({
        'photo': MultipartFile.fromBytes(bytes, filename: picked.name),
      });
      final response = await ref
          .read(apiClientProvider)
          .dio
          .post('/api/auth/me/photo/', data: form);
      if (!mounted) return;
      setState(() => profile = Map<String, dynamic>.from(response.data));
      previewBytes = null;
      ref.read(currentProfileProvider.notifier).setProfile(profile);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Photo de profil mise à jour')),
        );
      }
    } on DioException catch (error) {
      if (!mounted) return;
      final data = error.response?.data;
      final message = data is Map
          ? data['detail']?.toString() ?? data.values.first.toString()
          : 'Upload impossible';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => photoLoading = false);
    }
  }

  Future<void> _deletePhoto() async {
    setState(() => photoLoading = true);
    try {
      final response = await ref
          .read(apiClientProvider)
          .delete('/api/auth/me/photo/');
      if (!mounted) return;
      setState(() => profile = Map<String, dynamic>.from(response.data));
      previewBytes = null;
      ref.read(currentProfileProvider.notifier).setProfile(profile);
    } on DioException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Suppression de la photo impossible')),
      );
    } finally {
      if (mounted) setState(() => photoLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (profile == null || loyalty == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final points = loyalty!['points'] as int;
    final level = loyalty!['level'] as int;
    final progressPercent = loyalty!['progress_percent'] as int? ?? 0;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Stack(
                  alignment: Alignment.center,
                  children: [
                    ProfileAvatar(
                      radius: 68,
                      avatarUrl: profile!['avatar']?.toString(),
                      previewBytes: previewBytes,
                      name:
                          '${profile!['first_name'] ?? ''} ${profile!['last_name'] ?? ''}',
                    ),
                    if (photoLoading)
                      Positioned(
                        child: Container(
                          width: 136,
                          height: 136,
                          decoration: BoxDecoration(
                            color: Colors.black38,
                            shape: BoxShape.circle,
                          ),
                          child: const Center(
                            child: CircularProgressIndicator(
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '${profile!['first_name'] ?? ''} ${profile!['last_name'] ?? ''}'
                      .trim(),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(profile!['email']?.toString() ?? ''),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: photoLoading ? null : _pickPhoto,
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Changer la photo'),
                    ),
                    if (profile!['avatar'] is String &&
                        (profile!['avatar'] as String).isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: photoLoading ? null : _deletePhoto,
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Supprimer'),
                      ),
                    FilledButton.icon(
                      onPressed: saving ? null : _editProfile,
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Modifier'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const _DisplayPreferencesCard(),
        const SizedBox(height: 12),
        const _PasswordSecuritySection(),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Score de fidélité DEMO',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(value: progressPercent / 100),
                const SizedBox(height: 8),
                Text(
                  'Niveau $level • $points points • '
                  '$progressPercent/100 vers le niveau suivant',
                ),
                const SizedBox(height: 12),
                Text(
                  'Les points DEMO suivent les règles de fidélité actives, '
                  'notamment les actions simulées comme l’association d’un compte. '
                  'Chaque tranche de 100 points augmente le niveau d’une unité '
                  '(niveau maximal : 100). Ce n’est pas un score bancaire : '
                  'MadaBank ne calcule aucun score de crédit ou de solvabilité.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.support_agent),
            title: const Text('Assistance'),
            subtitle: const Text('Créer ou suivre une demande'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SupportPage()),
            ),
          ),
        ),
      ],
    );
  }
}

class _DisplayPreferencesCard extends ConsumerWidget {
  const _DisplayPreferencesCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Préférences d’affichage',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<ThemeMode>(
            initialValue: ref.watch(themeModeProvider),
            decoration: const InputDecoration(labelText: 'Thème'),
            items: const [
              DropdownMenuItem(
                value: ThemeMode.system,
                child: Text('Selon le système'),
              ),
              DropdownMenuItem(
                value: ThemeMode.light,
                child: Text('Mode clair'),
              ),
              DropdownMenuItem(
                value: ThemeMode.dark,
                child: Text('Mode sombre'),
              ),
            ],
            onChanged: (mode) {
              if (mode != null) {
                ref.read(themeModeProvider.notifier).setMode(mode);
              }
            },
          ),
        ],
      ),
    ),
  );
}

class _PasswordSecuritySection extends ConsumerStatefulWidget {
  const _PasswordSecuritySection();

  @override
  ConsumerState<_PasswordSecuritySection> createState() =>
      _PasswordSecuritySectionState();
}

class _PasswordSecuritySectionState
    extends ConsumerState<_PasswordSecuritySection> {
  final _formKey = GlobalKey<FormState>();
  final _currentPassword = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmation = TextEditingController();
  bool _currentVisible = false;
  bool _newVisible = false;
  bool _confirmationVisible = false;
  bool _saving = false;

  @override
  void dispose() {
    _currentPassword.dispose();
    _newPassword.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  String? _validateCurrent(String? value) => value == null || value.isEmpty
      ? 'Saisissez votre mot de passe actuel.'
      : null;

  String? _validateNew(String? value) {
    if (value == null || value.isEmpty) {
      return 'Saisissez un nouveau mot de passe.';
    }
    if (value == _currentPassword.text) {
      return 'Le nouveau mot de passe doit être différent.';
    }
    if (value.length < 8) {
      return 'Utilisez au moins 8 caractères.';
    }
    return null;
  }

  String? _validateConfirmation(String? value) {
    if (value == null || value.isEmpty) {
      return 'Confirmez votre nouveau mot de passe.';
    }
    if (value != _newPassword.text) {
      return 'Les mots de passe ne correspondent pas.';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final response = await ref
          .read(apiClientProvider)
          .changePassword(
            oldPassword: _currentPassword.text,
            newPassword: _newPassword.text,
            confirmPassword: _confirmation.text,
          );
      if (!mounted) return;
      _currentPassword.clear();
      _newPassword.clear();
      _confirmation.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            response.data is Map
                ? response.data['detail']?.toString() ??
                      'Mot de passe modifié avec succès.'
                : 'Mot de passe modifié avec succès.',
          ),
        ),
      );
    } on DioException catch (error) {
      if (!mounted) return;
      final body = error.response?.data;
      final message = body is Map
          ? body.values
                .expand((value) => value is Iterable ? value : [value])
                .map((value) => value.toString())
                .join('\n')
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            message.isNotEmpty
                ? message
                : error.response == null
                ? 'Le serveur MadaBank est injoignable.'
                : 'La modification du mot de passe a échoué '
                      '(HTTP ${error.response?.statusCode}).',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _passwordField({
    required String label,
    required TextEditingController controller,
    required bool visible,
    required VoidCallback onToggle,
    required String? Function(String?) validator,
    required Iterable<String> autofillHints,
    TextInputAction textInputAction = TextInputAction.next,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      enabled: !_saving,
      obscureText: !visible,
      autofillHints: autofillHints,
      textInputAction: textInputAction,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: IconButton(
          tooltip: visible ? 'Masquer $label' : 'Afficher $label',
          onPressed: () => setState(onToggle),
          icon: Icon(visible ? Icons.visibility_off : Icons.visibility),
        ),
      ),
      validator: validator,
    ),
  );

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Sécurité et mot de passe',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              'Au moins 8 caractères. Évitez les mots de passe courants ou '
              'trop proches de vos informations personnelles. Les règles '
              'Django sont vérifiées avant l’enregistrement.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            _passwordField(
              label: 'Mot de passe actuel',
              controller: _currentPassword,
              visible: _currentVisible,
              onToggle: () => _currentVisible = !_currentVisible,
              validator: _validateCurrent,
              autofillHints: const [AutofillHints.password],
            ),
            _passwordField(
              label: 'Nouveau mot de passe',
              controller: _newPassword,
              visible: _newVisible,
              onToggle: () => _newVisible = !_newVisible,
              validator: _validateNew,
              autofillHints: const [AutofillHints.newPassword],
            ),
            _passwordField(
              label: 'Confirmer le nouveau mot de passe',
              controller: _confirmation,
              visible: _confirmationVisible,
              onToggle: () => _confirmationVisible = !_confirmationVisible,
              validator: _validateConfirmation,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.done,
            ),
            FilledButton(
              onPressed: _saving ? null : _submit,
              child: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Modifier le mot de passe'),
            ),
          ],
        ),
      ),
    ),
  );
}
