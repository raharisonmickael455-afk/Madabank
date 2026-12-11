import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../main.dart';

class MerchantPage extends ConsumerStatefulWidget {
  const MerchantPage({super.key});

  @override
  ConsumerState<MerchantPage> createState() => _MerchantPageState();
}

class _MerchantPageState extends ConsumerState<MerchantPage> {
  Map<String, dynamic>? _merchant;
  Map<String, dynamic>? _dashboard;
  bool _loading = true;
  bool _saving = false;
  bool _missingProfile = false;
  String? _error;
  String? _dashboardError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
      _dashboardError = null;
    });
    try {
      final response = await ref.read(apiClientProvider).get('/api/merchants/');
      if (response.data is! Map) {
        throw const FormatException('Profil marchand invalide.');
      }
      final merchant = Map<String, dynamic>.from(response.data);
      Map<String, dynamic>? dashboard;
      String? dashboardError;
      try {
        final dashboardResponse = await ref
            .read(apiClientProvider)
            .get('/api/merchants/dashboard/');
        if (dashboardResponse.data is Map) {
          dashboard = Map<String, dynamic>.from(dashboardResponse.data);
        } else {
          dashboardError = 'Réponse du tableau marchand invalide.';
        }
      } on DioException {
        dashboardError =
            'Le profil est chargé, mais ses statistiques sont indisponibles.';
      }
      if (!mounted) return;
      setState(() {
        _merchant = merchant;
        _dashboard = dashboard;
        _dashboardError = dashboardError;
        _missingProfile = false;
        _loading = false;
      });
    } on DioException catch (error) {
      if (!mounted) return;
      if (error.response?.statusCode == 404) {
        setState(() {
          _merchant = null;
          _dashboard = null;
          _missingProfile = true;
          _loading = false;
          _error = null;
        });
        return;
      }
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
    return 'Impossible de charger le profil marchand.';
  }

  Future<void> _editProfile() async {
    final merchant = _merchant;
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _MerchantFormDialog(merchant: merchant),
    );
    if (payload == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final api = ref.read(apiClientProvider);
      if (merchant == null) {
        await api.post('/api/merchants/', payload);
      } else {
        await api.patch('/api/merchants/', payload);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            merchant == null
                ? 'Profil marchand créé.'
                : 'Profil marchand mis à jour.',
          ),
        ),
      );
      await _load();
    } on DioException catch (error) {
      if (!mounted) return;
      final data = error.response?.data;
      final detail = data is Map
          ? data['detail']?.toString() ?? data.values.join(' ')
          : null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(detail ?? 'Enregistrement du profil impossible.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Espace marchand DEMO'),
      actions: [
        IconButton(
          tooltip: 'Actualiser',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Réessayer'),
                  ),
                ],
              ),
            ),
          )
        : _missingProfile
        ? _buildMissingProfile()
        : _buildDashboard(),
  );

  Widget _buildMissingProfile() => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.storefront_outlined, size: 48),
                const SizedBox(height: 12),
                Text(
                  'Aucun profil marchand',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Créez un profil DEMO pour présenter un code QR et '
                  'consulter les paiements simulés.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: _saving ? null : _editProfile,
                  icon: const Icon(Icons.add_business_outlined),
                  label: const Text('Créer mon profil'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buildDashboard() {
    final merchant = _merchant!;
    final recent = _dashboard?['recent_payments'];
    final payments = recent is List
        ? recent.whereType<Map>().map(Map<String, dynamic>.from).toList()
        : <Map<String, dynamic>>[];
    final qrCode = merchant['qr_code']?.toString() ?? '';
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(
                        child: Icon(Icons.storefront_outlined),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          merchant['business_name']?.toString() ??
                              'Profil marchand',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      Chip(
                        avatar: Icon(
                          merchant['is_active'] == true
                              ? Icons.check_circle_outline
                              : Icons.pause_circle_outline,
                          size: 18,
                        ),
                        label: Text(
                          merchant['is_active'] == true ? 'Actif' : 'Inactif',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _merchantDetail('Téléphone', merchant['phone']),
                  _merchantDetail(
                    'Enregistrement',
                    merchant['registration_number'],
                  ),
                  _merchantDetail('Adresse', merchant['address']),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _editProfile,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Modifier le profil'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (qrCode.isNotEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    Text(
                      'Code de paiement simulé',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Présentez ce QR à un client. Il devra vérifier le '
                      'marchand et confirmer le montant dans MadaBank.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(12),
                      child: QrImageView(
                        data: qrCode,
                        size: 220,
                        errorCorrectionLevel: QrErrorCorrectLevel.M,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SelectableText(qrCode),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          if (_dashboardError != null)
            Card(
              child: ListTile(
                leading: const Icon(Icons.cloud_off_outlined),
                title: Text(_dashboardError!),
                trailing: IconButton(
                  tooltip: 'Réessayer',
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                ),
              ),
            )
          else if (_dashboard != null) ...[
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 620 ? 2 : 1;
                final width =
                    (constraints.maxWidth - (columns - 1) * 12) / columns;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: width,
                      child: _statCard(
                        'Paiements simulés',
                        '${_dashboard!['payment_count'] ?? 0}',
                        Icons.receipt_long_outlined,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _statCard(
                        'Total reçu en DEMO',
                        '${_dashboard!['total_received'] ?? '0'} MGA',
                        Icons.south_west_outlined,
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            Text(
              'Paiements récents',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            if (payments.isEmpty)
              const Card(child: ListTile(title: Text('Aucun paiement simulé.')))
            else
              ...payments.map(
                (payment) => Card(
                  child: ListTile(
                    leading: const Icon(Icons.qr_code_2),
                    title: Text(
                      '${payment['amount'] ?? '0'} MGA · '
                      '${payment['status'] ?? 'Inconnu'}',
                    ),
                    subtitle: Text(
                      '${payment['reference'] ?? ''} · '
                      '${_formatDate(payment['created_at'])}',
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _statCard(String title, String value, IconData icon) => Card(
    child: ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(value, style: Theme.of(context).textTheme.titleLarge),
    ),
  );
}

Widget _merchantDetail(String label, Object? value) {
  final text = value?.toString().trim() ?? '';
  if (text.isEmpty || text == 'null') return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Text('$label : $text'),
  );
}

String _formatDate(Object? value) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  if (date == null) return 'Date indisponible';
  return DateFormat('dd/MM/yyyy HH:mm').format(date.toLocal());
}

class _MerchantFormDialog extends StatefulWidget {
  const _MerchantFormDialog({required this.merchant});

  final Map<String, dynamic>? merchant;

  @override
  State<_MerchantFormDialog> createState() => _MerchantFormDialogState();
}

class _MerchantFormDialogState extends State<_MerchantFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _businessName;
  late final TextEditingController _registrationNumber;
  late final TextEditingController _phone;
  late final TextEditingController _address;

  @override
  void initState() {
    super.initState();
    _businessName = TextEditingController(
      text: widget.merchant?['business_name']?.toString() ?? '',
    );
    _registrationNumber = TextEditingController(
      text: widget.merchant?['registration_number']?.toString() ?? '',
    );
    _phone = TextEditingController(
      text: widget.merchant?['phone']?.toString() ?? '',
    );
    _address = TextEditingController(
      text: widget.merchant?['address']?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _businessName.dispose();
    _registrationNumber.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState?.validate() != true) return;
    Navigator.pop(context, {
      'business_name': _businessName.text.trim(),
      'registration_number': _registrationNumber.text.trim(),
      'phone': _phone.text.trim(),
      'address': _address.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.merchant == null
          ? 'Créer un profil marchand'
          : 'Modifier le profil',
    ),
    content: Form(
      key: _formKey,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _businessName,
              maxLength: 150,
              decoration: const InputDecoration(labelText: 'Nom commercial'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Saisissez le nom commercial.'
                  : null,
            ),
            TextFormField(
              controller: _registrationNumber,
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: 'Numéro d’enregistrement (facultatif)',
              ),
            ),
            TextFormField(
              controller: _phone,
              maxLength: 20,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Téléphone'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Saisissez un numéro de téléphone.'
                  : null,
            ),
            TextFormField(
              controller: _address,
              maxLength: 255,
              decoration: const InputDecoration(
                labelText: 'Adresse (facultative)',
              ),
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
