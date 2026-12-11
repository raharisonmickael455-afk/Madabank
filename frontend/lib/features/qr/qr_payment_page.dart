import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../main.dart';
import '../../shared/demo_notice.dart';
import '../../shared/institution_logo.dart';

class QrPaymentPage extends ConsumerStatefulWidget {
  const QrPaymentPage({super.key});

  @override
  ConsumerState<QrPaymentPage> createState() => _QrPaymentPageState();
}

class _QrPaymentPageState extends ConsumerState<QrPaymentPage> {
  final _codeController = TextEditingController();
  final _amountController = TextEditingController();
  List<Map<String, dynamic>> _accounts = [];
  Map<String, dynamic>? _merchant;
  int? _sourceAccount;
  bool _loading = false;
  bool _accountsLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  @override
  void dispose() {
    _codeController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _asMaps(Object? value) => (value as List)
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();

  Future<void> _loadAccounts() async {
    try {
      final response = await ref.read(apiClientProvider).get('/api/accounts/');
      if (response.data is! List) {
        throw const FormatException('La liste des comptes est invalide.');
      }
      if (!mounted) return;
      final accounts = _asMaps(response.data);
      setState(() {
        _accounts = accounts;
        _sourceAccount = accounts.isEmpty ? null : accounts.first['id'] as int?;
        _accountsLoading = false;
      });
    } on DioException catch (error) {
      if (!mounted) return;
      setState(() {
        _accountsLoading = false;
        _error = _errorMessage(error);
      });
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() {
        _accountsLoading = false;
        _error = error.message;
      });
    }
  }

  Future<void> _resolveMerchant() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) {
      setState(() => _error = 'Saisissez ou collez le code du QR marchand.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _merchant = null;
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .get('/api/qr/resolve/${Uri.encodeComponent(code)}/');
      if (response.data is! Map ||
          response.data['qr_code'] is! String ||
          response.data['merchant_name'] is! String) {
        throw const FormatException('Les informations du QR sont invalides.');
      }
      if (!mounted) return;
      setState(() {
        _merchant = Map<String, dynamic>.from(response.data);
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

  String _errorMessage(DioException error) {
    final data = error.response?.data;
    if (data is Map && data['detail'] is String) {
      return data['detail'] as String;
    }
    return 'Impossible de vérifier le QR ou le compte source.';
  }

  Future<void> _pay() async {
    final merchant = _merchant;
    final amountText = _amountController.text.trim().replaceAll(',', '.');
    final amount = double.tryParse(amountText);
    if (merchant == null) {
      setState(() => _error = 'Vérifiez d’abord le code QR du marchand.');
      return;
    }
    if (_sourceAccount == null) {
      setState(() => _error = 'Sélectionnez un compte source actif.');
      return;
    }
    if (amount == null || !amount.isFinite || amount <= 0) {
      setState(() => _error = 'Saisissez un montant supérieur à zéro.');
      return;
    }
    final account = _accounts.firstWhere(
      (item) => item['id'] == _sourceAccount,
      orElse: () => <String, dynamic>{},
    );
    if (account.isEmpty) {
      setState(() => _error = 'Le compte source sélectionné est introuvable.');
      return;
    }
    final institution = account['institution_detail'];
    final institutionName = institution is Map
        ? institution['name']?.toString() ?? 'Institution'
        : 'Institution';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmer le paiement QR DEMO'),
        content: Text(
          'Payer ${_amountController.text.trim()} ${account['currency'] ?? 'MGA'} '
          'à ${merchant['merchant_name']} depuis $institutionName ?\n\n'
          'Cette opération est simulée et sera enregistrée dans votre historique.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmer le paiement'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await ref.read(apiClientProvider).post('/api/qr/pay/', {
        'qr_code': merchant['qr_code'],
        'source_account': _sourceAccount,
        'amount': amountText,
        'idempotency_key': const Uuid().v4(),
      });
      final responseData = response.data;
      if (responseData is! Map || responseData['reference'] is! String) {
        throw const FormatException(
          'Le serveur n’a pas renvoyé la référence du paiement.',
        );
      }
      if (!mounted) return;
      setState(() => _loading = false);
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Paiement simulé enregistré'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Marchand : ${merchant['merchant_name']}'),
              Text('Référence : ${responseData['reference']}'),
              const SizedBox(height: 8),
              const Text(
                'Le solde est mis à jour en mode DEMO; aucun transfert réel '
                'n’a été effectué.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Terminé'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      _amountController.clear();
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Paiement QR simulé')),
    body: _accountsLoading
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const DemoNotice(),
              const SizedBox(height: 12),
              Text(
                'Vérifier le code marchand',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const Text(
                'Saisissez ou collez le code contenu dans le QR. Vérifiez le '
                'nom du marchand avant de confirmer le paiement.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _codeController,
                enabled: !_loading,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _resolveMerchant(),
                decoration: InputDecoration(
                  labelText: 'Code QR marchand',
                  prefixIcon: const Icon(Icons.qr_code_scanner),
                  suffixIcon: IconButton(
                    tooltip: 'Vérifier le marchand',
                    onPressed: _loading ? null : _resolveMerchant,
                    icon: const Icon(Icons.verified_outlined),
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_loading) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: ListTile(
                    leading: const Icon(Icons.error_outline),
                    title: Text(_error!),
                  ),
                ),
              ],
              if (_merchant != null) ...[
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.storefront_outlined),
                    ),
                    title: Text(_merchant!['merchant_name'].toString()),
                    subtitle: Text('Code vérifié : ${_merchant!['qr_code']}'),
                    trailing: const Icon(Icons.verified_user_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: _sourceAccount,
                  decoration: const InputDecoration(
                    labelText: 'Compte source DEMO',
                  ),
                  items: _accounts
                      .map(
                        (item) => DropdownMenuItem<int>(
                          value: item['id'] as int,
                          child: Row(
                            children: [
                              InstitutionLogo(
                                institution: Map<String, dynamic>.from(
                                  item['institution_detail'],
                                ),
                                size: 32,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${item['institution_detail']['name']} · '
                                  '${item['masked_account_number']} · '
                                  '${item['balance']} ${item['currency']}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: _loading
                      ? null
                      : (value) => setState(() => _sourceAccount = value),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _amountController,
                  enabled: !_loading,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Montant en MGA',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _loading ? null : _pay,
                  icon: const Icon(Icons.qr_code_2),
                  label: const Text('Vérifier et confirmer le paiement DEMO'),
                ),
              ],
            ],
          ),
  );
}
