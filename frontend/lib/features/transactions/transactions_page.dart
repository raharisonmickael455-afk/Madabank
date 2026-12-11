import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../main.dart';

class TransactionsPage extends ConsumerStatefulWidget {
  const TransactionsPage({super.key});

  @override
  ConsumerState<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends ConsumerState<TransactionsPage> {
  final _searchController = TextEditingController();
  List<Map<String, dynamic>> _transactions = [];
  int _count = 0;
  int _page = 1;
  String _kind = 'all';
  String _status = 'all';
  DateTimeRange? _dateRange;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({int? page}) async {
    if (!mounted) return;
    final requestedPage = page ?? _page;
    setState(() {
      _loading = true;
      _error = null;
    });
    final query = <String, dynamic>{
      'page': requestedPage,
      'page_size': 20,
      if (_searchController.text.trim().isNotEmpty)
        'search': _searchController.text.trim(),
      if (_kind != 'all') 'kind': _kind,
      if (_status != 'all') 'status': _status,
      if (_dateRange != null)
        'date_from': _dateRange!.start.toIso8601String().substring(0, 10),
      if (_dateRange != null)
        'date_to': _dateRange!.end.toIso8601String().substring(0, 10),
    };
    try {
      final response = await ref
          .read(apiClientProvider)
          .get('/api/transactions/', query: query);
      final data = response.data;
      if (data is! Map || data['results'] is! List || data['count'] is! int) {
        throw const FormatException(
          'Le serveur a renvoyé un historique de transactions invalide.',
        );
      }
      if (!mounted) return;
      setState(() {
        _transactions = (data['results'] as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _count = data['count'] as int;
        _page = requestedPage;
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
    return 'Impossible de charger l’historique. Vérifiez la connexion puis réessayez.';
  }

  Future<void> _chooseDateRange() async {
    final today = DateTime.now();
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 10),
      lastDate: DateTime(today.year, today.month, today.day),
      initialDateRange: _dateRange,
      helpText: 'Filtrer par période',
      saveText: 'Appliquer',
    );
    if (selected == null || !mounted) return;
    setState(() => _dateRange = selected);
    await _load(page: 1);
  }

  void _openDetail(Map<String, dynamic> transaction) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TransactionDetailPage(transaction: transaction),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lastPage = _count == 0 ? 1 : (_count / 20).ceil();
    return Scaffold(
      appBar: AppBar(title: const Text('Historique des transactions')),
      body: RefreshIndicator(
        onRefresh: () => _load(page: 1),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _load(page: 1),
                      decoration: InputDecoration(
                        labelText:
                            'Rechercher une référence ou un destinataire',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: IconButton(
                          tooltip: 'Lancer la recherche',
                          onPressed: () => _load(page: 1),
                          icon: const Icon(Icons.arrow_forward),
                        ),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final filters = [
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _kind,
                            decoration: const InputDecoration(
                              labelText: 'Type',
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'all',
                                child: Text('Tous les types'),
                              ),
                              DropdownMenuItem(
                                value: 'internal',
                                child: Text('Virement interne'),
                              ),
                              DropdownMenuItem(
                                value: 'external',
                                child: Text('Virement externe simulé'),
                              ),
                              DropdownMenuItem(
                                value: 'qr_payment',
                                child: Text('Paiement QR simulé'),
                              ),
                              DropdownMenuItem(
                                value: 'reward',
                                child: Text('Récompense fidélité'),
                              ),
                              DropdownMenuItem(
                                value: 'initial',
                                child: Text('Solde initial'),
                              ),
                              DropdownMenuItem(
                                value: 'demo_credit',
                                child: Text('Bonus DEMO'),
                              ),
                            ],
                            onChanged: (value) {
                              if (value == null) return;
                              setState(() => _kind = value);
                              _load(page: 1);
                            },
                          ),
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _status,
                            decoration: const InputDecoration(
                              labelText: 'Statut',
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'all',
                                child: Text('Tous les statuts'),
                              ),
                              DropdownMenuItem(
                                value: 'pending',
                                child: Text('En attente'),
                              ),
                              DropdownMenuItem(
                                value: 'completed',
                                child: Text('Terminée'),
                              ),
                              DropdownMenuItem(
                                value: 'failed',
                                child: Text('Échouée'),
                              ),
                              DropdownMenuItem(
                                value: 'cancelled',
                                child: Text('Annulée'),
                              ),
                            ],
                            onChanged: (value) {
                              if (value == null) return;
                              setState(() => _status = value);
                              _load(page: 1);
                            },
                          ),
                        ];
                        if (constraints.maxWidth < 560) {
                          return Column(
                            children: [
                              filters[0],
                              const SizedBox(height: 10),
                              filters[1],
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: filters[0]),
                            const SizedBox(width: 12),
                            Expanded(child: filters[1]),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _chooseDateRange,
                          icon: const Icon(Icons.date_range),
                          label: Text(
                            _dateRange == null
                                ? 'Choisir une période'
                                : '${DateFormat('dd/MM/yy').format(_dateRange!.start)} – '
                                      '${DateFormat('dd/MM/yy').format(_dateRange!.end)}',
                          ),
                        ),
                        if (_dateRange != null)
                          TextButton(
                            onPressed: () {
                              setState(() => _dateRange = null);
                              _load(page: 1);
                            },
                            child: const Text('Effacer la période'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (_error != null)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.error_outline),
                  title: Text(_error!),
                  trailing: IconButton(
                    tooltip: 'Réessayer',
                    onPressed: () => _load(),
                    icon: const Icon(Icons.refresh),
                  ),
                ),
              )
            else if (_loading && _transactions.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_transactions.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('Aucune transaction ne correspond aux filtres.'),
                ),
              )
            else
              ..._transactions.map(
                (transaction) => Card(
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    leading: CircleAvatar(
                      child: Icon(_transactionIcon(transaction['kind'])),
                    ),
                    title: Text(
                      _transactionTitle(transaction),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${_dateLabel(transaction['created_at'])} · '
                      '${_statusLabel(transaction['status'])}\n'
                      '${transaction['reference'] ?? ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    isThreeLine: true,
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${transaction['direction'] == 'received' ? '+' : '-'}'
                          '${transaction['amount'] ?? '0'} '
                          '${transaction['currency'] ?? 'MGA'}',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const Icon(Icons.chevron_right, size: 18),
                      ],
                    ),
                    onTap: () => _openDetail(transaction),
                  ),
                ),
              ),
            if (_loading && _transactions.isNotEmpty)
              const LinearProgressIndicator(),
            const SizedBox(height: 12),
            if (_count > 0)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('$_count transaction(s) · page $_page/$lastPage'),
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Page précédente',
                        onPressed: _loading || _page <= 1
                            ? null
                            : () => _load(page: _page - 1),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      IconButton(
                        tooltip: 'Page suivante',
                        onPressed: _loading || _page >= lastPage
                            ? null
                            : () => _load(page: _page + 1),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class TransactionDetailPage extends ConsumerStatefulWidget {
  const TransactionDetailPage({super.key, required this.transaction});

  final Map<String, dynamic> transaction;

  @override
  ConsumerState<TransactionDetailPage> createState() =>
      _TransactionDetailPageState();
}

class _TransactionDetailPageState extends ConsumerState<TransactionDetailPage> {
  late Map<String, dynamic> _transaction;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _transaction = Map<String, dynamic>.from(widget.transaction);
    _load();
  }

  Future<void> _load() async {
    final id = _transaction['id'];
    if (id is! int) {
      setState(() {
        _loading = false;
        _error = 'Identifiant de transaction invalide.';
      });
      return;
    }
    try {
      final response = await ref
          .read(apiClientProvider)
          .get('/api/transactions/$id/');
      if (response.data is! Map) {
        throw const FormatException('Détail de transaction invalide.');
      }
      if (!mounted) return;
      setState(() {
        _transaction = Map<String, dynamic>.from(response.data);
        _loading = false;
        _error = null;
      });
    } on DioException catch (error) {
      if (!mounted) return;
      final data = error.response?.data;
      setState(() {
        _loading = false;
        _error = data is Map && data['detail'] is String
            ? data['detail'] as String
            : 'Impossible de charger le détail de cette transaction.';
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
    appBar: AppBar(title: const Text('Détail de la transaction')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_loading) const LinearProgressIndicator(),
        if (_error != null)
          Card(
            child: ListTile(
              leading: const Icon(Icons.error_outline),
              title: Text(_error!),
              trailing: IconButton(
                tooltip: 'Réessayer',
                onPressed: _load,
                icon: const Icon(Icons.refresh),
              ),
            ),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _transactionTitle(_transaction),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  '${_transaction['amount'] ?? '0'} '
                  '${_transaction['currency'] ?? 'MGA'}',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 16),
                const Chip(
                  avatar: Icon(Icons.science_outlined, size: 18),
                  label: Text('Opération simulée DEMO'),
                ),
              ],
            ),
          ),
        ),
        Card(
          child: Column(
            children: [
              _detailRow('Référence', _transaction['reference']),
              _detailRow('Date', _dateLabel(_transaction['created_at'])),
              _detailRow('Statut', _statusLabel(_transaction['status'])),
              _detailRow('Type', _kindLabel(_transaction['kind'])),
              _detailRow('Frais simulés', _transaction['fee']),
              _detailRow('Sens', _directionLabel(_transaction['direction'])),
              _detailRow(
                'Institution source',
                _transaction['source_institution'],
              ),
              _detailRow('Compte source', _transaction['source_account']),
              _detailRow('Destinataire', _transaction['recipient_name']),
              _detailRow(
                'Institution destination',
                _transaction['destination_institution'],
              ),
              _detailRow(
                'Compte destination',
                _transaction['destination_account'],
              ),
              _detailRow('Motif', _transaction['note']),
            ],
          ),
        ),
      ],
    ),
  );
}

Widget _detailRow(String label, Object? value) {
  final text = value?.toString().trim() ?? '';
  if (text.isEmpty || text == 'null') return const SizedBox.shrink();
  return ListTile(title: Text(label), subtitle: Text(text), dense: true);
}

String _transactionTitle(Map<String, dynamic> transaction) {
  final name = transaction['recipient_name']?.toString().trim();
  final kind = _kindLabel(transaction['kind']);
  return name == null || name.isEmpty ? kind : '$kind · $name';
}

String _kindLabel(Object? value) => switch (value?.toString()) {
  'internal' => 'Virement interne simulé',
  'external' => 'Virement externe simulé',
  'qr_payment' => 'Paiement QR simulé',
  'reward' => 'Récompense fidélité simulée',
  'initial' => 'Solde initial',
  'demo_credit' => 'Bonus de démonstration',
  _ => 'Transaction',
};

String _statusLabel(Object? value) => switch (value?.toString()) {
  'pending' => 'En attente',
  'completed' => 'Terminée',
  'failed' => 'Échouée',
  'cancelled' => 'Annulée',
  _ => value?.toString() ?? 'Inconnu',
};

String _directionLabel(Object? value) =>
    value == 'received' ? 'Entrant' : 'Sortant';

IconData _transactionIcon(Object? value) => switch (value?.toString()) {
  'internal' || 'external' => Icons.swap_horiz,
  'qr_payment' => Icons.qr_code_2,
  'reward' || 'demo_credit' => Icons.card_giftcard_outlined,
  _ => Icons.receipt_long_outlined,
};

String _dateLabel(Object? value) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  if (date == null) return 'Date indisponible';
  return DateFormat('dd/MM/yyyy HH:mm').format(date.toLocal());
}
