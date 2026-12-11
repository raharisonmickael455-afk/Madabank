import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../main.dart';
import '../../shared/demo_notice.dart';
import '../../shared/institution_logo.dart';
import '../../shared/profile_avatar.dart';
import '../beneficiaries/beneficiaries_page.dart';

class TransfersPage extends ConsumerStatefulWidget {
  const TransfersPage({super.key});

  @override
  ConsumerState<TransfersPage> createState() => _TransfersPageState();
}

class _TransfersPageState extends ConsumerState<TransfersPage> {
  List<Map<String, dynamic>> accounts = [];
  List<Map<String, dynamic>> institutions = [];
  Map<String, dynamic>? destinationAccount;
  final recipientName = TextEditingController();
  final destinationNumber = TextEditingController();
  int? destinationInstitution;
  int? source;
  final amount = TextEditingController();
  final note = TextEditingController();
  bool loading = false;
  String? loadError;
  String destinationStatus =
      'Destinataire non vérifié. Vérifiez les informations avant le virement.';
  bool destinationLoading = false;
  bool destinationVerified = false;
  int _destinationLookupGeneration = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    recipientName.dispose();
    destinationNumber.dispose();
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> _selectBeneficiary() async {
    final beneficiary = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute<Map<String, dynamic>>(
        builder: (_) => const BeneficiariesPage(selectionEnabled: true),
      ),
    );
    if (beneficiary == null || !mounted) return;
    setState(() {
      _destinationLookupGeneration++;
      recipientName.text = beneficiary['name']?.toString() ?? '';
      destinationNumber.text = beneficiary['account_number']?.toString() ?? '';
      destinationInstitution = int.tryParse(
        beneficiary['institution']?.toString() ?? '',
      );
      _clearDestinationVerification();
    });
    await _lookupDestination();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      loading = true;
      loadError = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final responses = await Future.wait([
        api.get('/api/accounts/'),
        api.get('/api/institutions/'),
      ]);
      if (!mounted) return;
      final accountData = responses[0].data;
      final institutionData = responses[1].data;
      if (accountData is! List || institutionData is! List) {
        throw const FormatException('Réponse API invalide.');
      }
      final loadedAccounts = accountData.map((item) {
        if (item is! Map) {
          throw const FormatException('Compte invalide dans la réponse API.');
        }
        final account = Map<String, dynamic>.from(item);
        if (_accountId(account) == null) {
          throw const FormatException('Identifiant de compte invalide.');
        }
        return account;
      }).toList();
      final loadedInstitutions = institutionData.map((item) {
        if (item is! Map) {
          throw const FormatException(
            'Institution invalide dans la réponse API.',
          );
        }
        final institution = Map<String, dynamic>.from(item);
        if (_institutionId(institution) == null) {
          throw const FormatException('Identifiant d’institution invalide.');
        }
        return institution;
      }).toList();
      setState(() {
        accounts = loadedAccounts;
        institutions = loadedInstitutions;
        if (!accounts.any((account) => _accountId(account) == source)) {
          source = null;
        }
        if (destinationInstitution != null &&
            !institutions.any(
              (institution) =>
                  _institutionId(institution) == destinationInstitution,
            )) {
          destinationInstitution = null;
          _destinationLookupGeneration++;
          _clearDestinationVerification();
          destinationStatus =
              'Institution destinataire indisponible. Choisissez-en une autre.';
        } else if (destinationInstitution != null &&
            destinationVerified &&
            destinationAccount != null) {
          final refreshedInstitution = institutions.firstWhere(
            (institution) =>
                _institutionId(institution) == destinationInstitution,
          );
          if (_institutionDetailsChanged(
            destinationAccount!['institution'],
            refreshedInstitution,
          )) {
            _destinationLookupGeneration++;
            _clearDestinationVerification();
            destinationStatus =
                'Institution actualisée. Vérifiez à nouveau le destinataire.';
          }
        }
        loading = false;
      });
    } on DioException {
      if (!mounted) return;
      setState(() {
        loading = false;
        loadError = 'Impossible de charger les données du virement.';
      });
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() {
        loading = false;
        loadError = error.message;
      });
    }
  }

  int? _accountId(Map<String, dynamic> account) =>
      int.tryParse(account['id']?.toString() ?? '');

  int? _institutionId(Map<String, dynamic> institution) =>
      int.tryParse(institution['id']?.toString() ?? '');

  bool _institutionDetailsChanged(
    Object? previous,
    Map<String, dynamic> current,
  ) {
    if (previous is! Map) return true;
    final previousInstitution = Map<String, dynamic>.from(previous);
    if (_institutionId(previousInstitution) != _institutionId(current)) {
      return true;
    }
    return [
      'name',
      'short_name',
      'logo',
    ].any((field) => previousInstitution[field] != current[field]);
  }

  void _clearDestinationVerification() {
    destinationAccount = null;
    destinationVerified = false;
    destinationLoading = false;
    destinationStatus = 'Destinataire non vérifié. Vérifiez les informations avant le virement.';
  }

  void _markDestinationUnverified() {
    _destinationLookupGeneration++;
    setState(_clearDestinationVerification);
  }

  Map<String, dynamic> _accountInstitution(Map<String, dynamic> account) {
    final rawInstitution = account['institution_detail'];
    return rawInstitution is Map
        ? Map<String, dynamic>.from(rawInstitution)
        : <String, dynamic>{};
  }

  Future<void> _chooseSourceAccount() async {
    if (accounts.isEmpty) return;
    final selected = await showModalBottomSheet<int>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
              child: Text(
                'Choisir le compte source',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            ...accounts.map((account) {
              final institution = _accountInstitution(account);
              final balance = account['balance']?.toString() ?? '0.00';
              final currency = account['currency']?.toString() ?? 'MGA';
              return ListTile(
                leading: InstitutionLogo(institution: institution, size: 40),
                title: Text(
                  institution['name']?.toString() ?? 'Institution inconnue',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${account['masked_account_number'] ?? 'Numéro indisponible'}\n'
                  'Solde disponible : $balance $currency',
                ),
                isThreeLine: true,
                onTap: () =>
                    Navigator.of(sheetContext).pop(_accountId(account)),
              );
            }),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;
    setState(() => source = selected);
  }

  Widget _sourceAccountDisplay(
    Map<String, dynamic> account, {
    required double width,
  }) {
    final institution = _accountInstitution(account);
    final institutionName =
        institution['name']?.toString() ?? 'Institution inconnue';
    final accountNumber =
        account['masked_account_number']?.toString() ?? 'Numéro indisponible';
    final balance = account['balance']?.toString() ?? '0.00';
    final currency = account['currency']?.toString() ?? 'MGA';

    return SizedBox(
      width: width,
      height: 72,
      key: const ValueKey('source-account-summary'),
      child: Row(
        children: [
          InstitutionLogo(institution: institution, size: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  institutionName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  accountNumber,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'Solde disponible : $balance $currency',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _lookupDestination() async {
    final institutionId = destinationInstitution;
    final accountNumber = destinationNumber.text.trim();
    final name = recipientName.text.trim();
    if (destinationInstitution == null ||
        accountNumber.isEmpty ||
        name.isEmpty) {
      setState(() {
        _clearDestinationVerification();
        destinationStatus = 'Non vérifié : renseignez le nom, l’institution et le numéro du compte.';
      });
      return;
    }

    final lookupGeneration = ++_destinationLookupGeneration;
    setState(() {
      destinationAccount = null;
      destinationVerified = false;
      destinationLoading = true;
      destinationStatus = 'Vérification du destinataire en cours…';
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .get(
            '/api/accounts/destinations/',
            query: {
              'institution': institutionId,
              'account_number': accountNumber,
              'recipient_name': name,
            },
          );
      if (!mounted || lookupGeneration != _destinationLookupGeneration) return;
      if (response.data is! Map || response.data['institution'] is! Map) {
        throw const FormatException(
          'Réponse de vérification du destinataire invalide.',
        );
      }
      final verifiedAccount = Map<String, dynamic>.from(response.data);
      final verifiedInstitution = Map<String, dynamic>.from(
        verifiedAccount['institution'] as Map,
      );
      if (_institutionId(verifiedInstitution) != institutionId) {
        throw const FormatException(
          'Le compte confirmé ne correspond pas à l’institution choisie.',
        );
      }
      setState(() {
        destinationAccount = verifiedAccount;
        destinationVerified = true;
        destinationStatus = 'Destinataire vérifié.';
      });
    } on DioException catch (error) {
      if (!mounted || lookupGeneration != _destinationLookupGeneration) return;
      final responseData = error.response?.data;
      final detail = responseData is Map
          ? responseData['detail']?.toString()
          : null;
      setState(() {
        destinationAccount = null;
        destinationVerified = false;
        destinationStatus =
            'Vérification impossible : ${detail ?? 'compte introuvable'}.';
      });
    } on FormatException catch (error) {
      if (!mounted || lookupGeneration != _destinationLookupGeneration) return;
      setState(() {
        destinationAccount = null;
        destinationVerified = false;
        destinationStatus = 'Vérification impossible : ${error.message}';
      });
    } finally {
      if (mounted && lookupGeneration == _destinationLookupGeneration) {
        setState(() => destinationLoading = false);
      }
    }
  }

  Future<void> _transfer() async {
    if (source == null || destinationAccount == null || !destinationVerified) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Sélectionnez le compte source et recherchez le destinataire',
          ),
        ),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Confirmer le virement'),
        content: Text(
          'Envoyer ${amount.text.trim()} MGA à '
          '${destinationAccount!['confirmed_name']} '
          '(${destinationAccount!['institution']['name']}, '
          '${destinationAccount!['masked_account_number']})',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => loading = true);
    try {
      final response = await ref.read(apiClientProvider).post(
        '/api/accounts/transfer/internal/',
        {
          'source_account': source,
          'destination_account': destinationAccount!['id'],
          'institution': destinationInstitution,
          'recipient_name': recipientName.text.trim(),
          'amount': amount.text,
          'note': note.text,
          'idempotency_key': const Uuid().v4(),
        },
      );
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Reçu du virement simulé'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Référence : ${response.data['reference']}'),
              const SizedBox(height: 6),
              Text('Montant : ${response.data['amount']} MGA'),
              const SizedBox(height: 6),
              Text('Destinataire : ${destinationAccount!['confirmed_name']}'),
              const SizedBox(height: 6),
              Text(
                'Institution : ${destinationAccount!['institution']['name']}',
              ),
              const SizedBox(height: 6),
              const Text('Statut : effectué'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fermer'),
            ),
          ],
        ),
      );
      amount.clear();
      await _load();
    } on DioException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.response?.data['detail']?.toString() ?? 'Virement impossible',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const DemoNotice(),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: loading ? null : _selectBeneficiary,
                icon: const Icon(Icons.people_outline),
                label: const Text('Choisir un bénéficiaire enregistré'),
              ),
            ),
            if (loadError != null) ...[
              Card(
                child: ListTile(
                  leading: const Icon(Icons.cloud_off_outlined),
                  title: Text(loadError!),
                  trailing: IconButton(
                    tooltip: 'Réessayer',
                    onPressed: _load,
                    icon: const Icon(Icons.refresh),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Text(
              'Virement vers un client MadaBank',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                key: const ValueKey('refresh-transfer-data'),
                tooltip: 'Actualiser les données',
                onPressed: loading ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                Map<String, dynamic>? selectedAccount;
                for (final account in accounts) {
                  if (_accountId(account) == source) {
                    selectedAccount = account;
                    break;
                  }
                }
                return InputDecorator(
                  decoration: const InputDecoration(labelText: 'Compte source'),
                  child: accounts.isEmpty
                      ? Text(
                          loading
                              ? 'Chargement des comptes…'
                              : 'Aucun compte disponible',
                        )
                      : InkWell(
                          key: const ValueKey('source-account-selector'),
                          borderRadius: BorderRadius.circular(8),
                          onTap: loading ? null : _chooseSourceAccount,
                          child: Row(
                            children: [
                              Expanded(
                                child: selectedAccount == null
                                    ? const Text(
                                        'Sélectionner un compte',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      )
                                    : _sourceAccountDisplay(
                                        selectedAccount,
                                        width: (constraints.maxWidth - 72)
                                            .clamp(0.0, double.infinity)
                                            .toDouble(),
                                      ),
                              ),
                              const Icon(Icons.arrow_drop_down),
                            ],
                          ),
                        ),
                );
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: recipientName,
              onChanged: (_) => _markDestinationUnverified(),
              decoration: const InputDecoration(
                labelText: 'Nom et prénom du destinataire',
              ),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth = (constraints.maxWidth - 56)
                    .clamp(0.0, double.infinity)
                    .toDouble();
                Widget itemContent(Map<String, dynamic> institution) =>
                    SizedBox(
                      width: itemWidth,
                      child: Row(
                        children: [
                          InstitutionLogo(institution: institution, size: 34),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              institution['name']?.toString() ??
                                  'Institution inconnue',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    );

                return DropdownButtonFormField<int>(
                  key: ValueKey<String>(
                    'destination-institution-${destinationInstitution ?? 'none'}',
                  ),
                  initialValue: destinationInstitution,
                  decoration: const InputDecoration(
                    labelText: 'Institution destinataire',
                  ),
                  isExpanded: true,
                  selectedItemBuilder: (context) => institutions
                      .map(
                        (item) => itemContent(Map<String, dynamic>.from(item)),
                      )
                      .toList(growable: false),
                  items: institutions
                      .map((item) {
                        final institution = Map<String, dynamic>.from(item);
                        return DropdownMenuItem<int>(
                          value: _institutionId(institution),
                          child: itemContent(institution),
                        );
                      })
                      .toList(growable: false),
                  onChanged: (value) {
                    if (value == destinationInstitution) return;
                    setState(() {
                      destinationInstitution = value;
                      _destinationLookupGeneration++;
                      _clearDestinationVerification();
                    });
                  },
                );
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: destinationNumber,
              onChanged: (_) => _markDestinationUnverified(),
              decoration: const InputDecoration(
                labelText: 'Numéro du compte destinataire',
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: loading || destinationLoading
                  ? null
                  : _lookupDestination,
              icon: destinationLoading
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.verified_user_outlined),
              label: Text(
                destinationLoading
                    ? 'Vérification en cours…'
                    : 'Vérifier le destinataire',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              destinationStatus,
              key: const ValueKey('destination-verification-status'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (destinationAccount != null) ...[
              const SizedBox(height: 8),
              Card(
                child: ListTile(
                  leading: ProfileAvatar(
                    radius: 24,
                    avatarUrl: destinationAccount!['recipient_avatar']
                        ?.toString(),
                    name: destinationAccount!['confirmed_name']?.toString(),
                  ),
                  title: Text(
                    destinationAccount!['confirmed_name']?.toString() ??
                        'Identité confirmée',
                  ),
                  subtitle: Text(
                    '${(destinationAccount!['institution'] as Map)['name']} • '
                    '${destinationAccount!['account_type']} • '
                    '${destinationAccount!['masked_account_number']} • vérifié',
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Montant'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              decoration: const InputDecoration(labelText: 'Motif'),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: loading ? null : _transfer,
              child: Text(
                loading ? 'Traitement...' : 'Confirmer le virement simulé',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
