import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../main.dart';

class BeneficiariesPage extends ConsumerStatefulWidget {
  const BeneficiariesPage({super.key, this.selectionEnabled = false});

  final bool selectionEnabled;

  @override
  ConsumerState<BeneficiariesPage> createState() => _BeneficiariesPageState();
}

class _BeneficiariesPageState extends ConsumerState<BeneficiariesPage> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _beneficiaries = [];
  List<Map<String, dynamic>> _institutions = [];
  bool _loading = true;
  String? _error;
  int? _savingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final responses = await Future.wait([
        api.get(
          '/api/beneficiaries/',
          query: {
            if (_search.text.trim().isNotEmpty) 'search': _search.text.trim(),
          },
        ),
        api.get('/api/institutions/'),
      ]);
      if (responses[0].data is! List || responses[1].data is! List) {
        throw const FormatException('Réponse serveur invalide.');
      }
      if (!mounted) return;
      setState(() {
        _beneficiaries = _asMaps(responses[0].data);
        _institutions = _asMaps(responses[1].data);
        _loading = false;
      });
    } on DioException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _errorMessage(error);
      });
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.message;
      });
    }
  }

  List<Map<String, dynamic>> _asMaps(Object? value) => (value as List)
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();

  String _errorMessage(DioException error) {
    final data = error.response?.data;
    if (data is Map && data['detail'] is String) {
      return data['detail'] as String;
    }
    if (data is Map) return data.values.join(' ');
    return 'Impossible de charger les bénéficiaires et les institutions.';
  }

  Future<void> _edit([Map<String, dynamic>? beneficiary]) async {
    final activeInstitutions = _institutions
        .where((institution) => institution['is_active'] != false)
        .toList();
    if (activeInstitutions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Aucune institution disponible.')),
      );
      return;
    }
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _BeneficiaryFormDialog(
        beneficiary: beneficiary,
        institutions: activeInstitutions,
      ),
    );
    if (payload == null || !mounted) return;
    setState(() => _savingId = beneficiary?['id'] as int? ?? -1);
    try {
      final api = ref.read(apiClientProvider);
      if (beneficiary == null) {
        await api.post('/api/beneficiaries/', payload);
      } else {
        await api.patch('/api/beneficiaries/${beneficiary['id']}/', payload);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            beneficiary == null
                ? 'Bénéficiaire ajouté.'
                : 'Bénéficiaire modifié.',
          ),
        ),
      );
      await _load();
    } on DioException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_errorMessage(error))));
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  Future<void> _delete(Map<String, dynamic> beneficiary) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer ce bénéficiaire ?'),
        content: Text(
          'Le bénéficiaire ${beneficiary['name']} sera retiré de votre liste.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final id = beneficiary['id'];
    if (id is! int) return;
    setState(() => _savingId = id);
    try {
      await ref.read(apiClientProvider).delete('/api/beneficiaries/$id/');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Bénéficiaire supprimé.')));
      await _load();
    } on DioException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_errorMessage(error))));
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.selectionEnabled ? 'Choisir un bénéficiaire' : 'Bénéficiaires',
      ),
      actions: [
        if (!widget.selectionEnabled)
          IconButton(
            tooltip: 'Ajouter un bénéficiaire',
            onPressed: _loading ? null : () => _edit(),
            icon: const Icon(Icons.person_add_alt_1),
          ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _load(),
            decoration: InputDecoration(
              labelText: 'Rechercher par nom ou numéro',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                tooltip: 'Rechercher',
                onPressed: _load,
                icon: const Icon(Icons.arrow_forward),
              ),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          if (_loading && _beneficiaries.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            Card(
              child: ListTile(
                title: Text(_error!),
                trailing: IconButton(
                  tooltip: 'Réessayer',
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                ),
              ),
            )
          else if (_beneficiaries.isEmpty)
            const Card(
              child: ListTile(
                leading: Icon(Icons.people_outline),
                title: Text('Aucun bénéficiaire enregistré.'),
                subtitle: Text(
                  'Ajoutez un contact pour le retrouver rapidement.',
                ),
              ),
            )
          else
            ..._beneficiaries.map((beneficiary) {
              return Card(
                child: ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.person_outline),
                  ),
                  title: Text(beneficiary['name']?.toString() ?? ''),
                  subtitle: Text(
                    '${beneficiary['institution_name'] ?? 'Institution'} · '
                    '${_maskAccount(beneficiary['account_number']?.toString() ?? '')}',
                  ),
                  trailing: widget.selectionEnabled
                      ? const Icon(Icons.chevron_right)
                      : PopupMenuButton<String>(
                          enabled: _savingId == null,
                          onSelected: (action) {
                            if (action == 'edit') _edit(beneficiary);
                            if (action == 'delete') _delete(beneficiary);
                          },
                          itemBuilder: (context) => const [
                            PopupMenuItem(
                              value: 'edit',
                              child: Text('Modifier'),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text('Supprimer'),
                            ),
                          ],
                        ),
                  onTap: widget.selectionEnabled
                      ? () => Navigator.of(context).pop(beneficiary)
                      : null,
                ),
              );
            }),
          if (_loading && _beneficiaries.isNotEmpty)
            const LinearProgressIndicator(),
        ],
      ),
    ),
    floatingActionButton: widget.selectionEnabled
        ? null
        : FloatingActionButton.extended(
            onPressed: _loading ? null : () => _edit(),
            icon: const Icon(Icons.add),
            label: const Text('Ajouter'),
          ),
  );
}

class _BeneficiaryFormDialog extends StatefulWidget {
  const _BeneficiaryFormDialog({
    required this.beneficiary,
    required this.institutions,
  });

  final Map<String, dynamic>? beneficiary;
  final List<Map<String, dynamic>> institutions;

  @override
  State<_BeneficiaryFormDialog> createState() => _BeneficiaryFormDialogState();
}

class _BeneficiaryFormDialogState extends State<_BeneficiaryFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _accountNumber;
  int? _institutionId;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(
      text: widget.beneficiary?['name']?.toString() ?? '',
    );
    _accountNumber = TextEditingController(
      text: widget.beneficiary?['account_number']?.toString() ?? '',
    );
    final existingInstitution = widget.beneficiary?['institution'] as int?;
    _institutionId =
        widget.institutions.any(
          (institution) => institution['id'] == existingInstitution,
        )
        ? existingInstitution
        : widget.institutions.first['id'] as int?;
  }

  @override
  void dispose() {
    _name.dispose();
    _accountNumber.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState?.validate() != true || _institutionId == null) {
      return;
    }
    Navigator.pop(context, {
      'name': _name.text.trim(),
      'institution': _institutionId,
      'account_number': _accountNumber.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.beneficiary == null
          ? 'Ajouter un bénéficiaire'
          : 'Modifier le bénéficiaire',
    ),
    content: Form(
      key: _formKey,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              maxLength: 150,
              decoration: const InputDecoration(labelText: 'Nom'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Saisissez le nom du bénéficiaire.'
                  : null,
            ),
            DropdownButtonFormField<int>(
              isExpanded: true,
              initialValue: _institutionId,
              decoration: const InputDecoration(labelText: 'Institution'),
              items: [
                for (final institution in widget.institutions)
                  DropdownMenuItem<int>(
                    value: institution['id'] as int,
                    child: Text(
                      institution['name']?.toString() ?? 'Institution',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              validator: (value) =>
                  value == null ? 'Sélectionnez une institution.' : null,
              onChanged: (value) => setState(() => _institutionId = value),
            ),
            TextFormField(
              controller: _accountNumber,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Numéro du compte'),
              validator: (value) {
                final account = value?.trim() ?? '';
                if (account.isEmpty) {
                  return 'Saisissez un numéro de compte.';
                }
                if (account.length > 100) {
                  return 'Le numéro dépasse 100 caractères.';
                }
                return null;
              },
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Enregistrer')),
    ],
  );
}

String _maskAccount(String value) {
  if (value.length <= 4) return value;
  return '${List.filled(value.length - 4, '*').join()}'
      '${value.substring(value.length - 4)}';
}
