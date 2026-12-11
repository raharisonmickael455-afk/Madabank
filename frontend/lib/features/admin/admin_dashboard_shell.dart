import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../main.dart';
import '../../shared/madagascar_image_carousel.dart';

class AdminDashboardShell extends ConsumerStatefulWidget {
  const AdminDashboardShell({super.key, required this.onLogout});

  final VoidCallback onLogout;

  @override
  ConsumerState<AdminDashboardShell> createState() =>
      _AdminDashboardShellState();
}

class _AdminDashboardShellState extends ConsumerState<AdminDashboardShell> {
  static const _sections = [
    ('Vue générale', Icons.space_dashboard_outlined),
    ('Clients', Icons.people_outline),
    ('Marchands', Icons.storefront_outlined),
    ('Finances DEMO', Icons.account_balance_wallet_outlined),
    ('Institutions', Icons.account_balance_outlined),
    ('Support', Icons.support_agent_outlined),
    ('Notifications', Icons.notifications_none),
    ('Journaux d’audit', Icons.fact_check_outlined),
    ('Paramètres', Icons.settings_outlined),
  ];

  int _index = 0;
  final _clientSearch = TextEditingController();
  String _clientStatus = 'all';
  late Future<Response<dynamic>> _request;

  String get _path => switch (_index) {
    0 => '/api/admin/dashboard/',
    1 => '/api/admin/clients/',
    2 => '/api/admin/merchants/',
    3 => '/api/admin/finance/',
    4 => '/api/admin/institutions/',
    5 => '/api/admin/support/',
    6 => '/api/admin/notifications/',
    7 => '/api/admin/audit/',
    _ => '/api/admin/settings/',
  };

  @override
  void initState() {
    super.initState();
    _request = ref.read(apiClientProvider).get('/api/admin/dashboard/');
  }

  void _selectSection(int index) {
    setState(() {
      _index = index;
      _request = ref
          .read(apiClientProvider)
          .get(
            _path,
            query: index == 1
                ? {
                    if (_clientSearch.text.trim().isNotEmpty)
                      'search': _clientSearch.text.trim(),
                    if (_clientStatus != 'all') 'active': _clientStatus,
                  }
                : null,
          );
    });
  }

  void _refresh() {
    setState(() {
      _request = ref
          .read(apiClientProvider)
          .get(
            _path,
            query: _index == 1
                ? {
                    if (_clientSearch.text.trim().isNotEmpty)
                      'search': _clientSearch.text.trim(),
                    if (_clientStatus != 'all') 'active': _clientStatus,
                  }
                : null,
          );
    });
  }

  @override
  void dispose() {
    _clientSearch.dispose();
    super.dispose();
  }

  Future<void> _runAction(Future<void> Function() action) async {
    try {
      await action();
      if (!mounted) return;
      _refresh();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Modification enregistrée et auditée.')),
      );
    } on DioException catch (error) {
      if (!mounted) return;
      final body = error.response?.data;
      final detail = body is Map ? body['detail'] : null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            detail?.toString() ??
                'La modification a échoué. Vérifiez les données et réessayez.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MadagascarImageBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('MadaBank'),
              Text(
                'ESPACE ADMINISTRATEUR · DONNÉES DEMO',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Actualiser',
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: 'Déconnexion',
              onPressed: () async {
                try {
                  await ref.read(apiClientProvider).logout();
                } on DioException {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Session locale fermée ; le serveur n’a pas confirmé la révocation.',
                        ),
                      ),
                    );
                  }
                }
                if (context.mounted) widget.onLogout();
              },
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final content = _sectionContent();
            if (wide) {
              return Row(
                children: [
                  NavigationRail(
                    backgroundColor: Colors.transparent,
                    extended: constraints.maxWidth >= 1200,
                    selectedIndex: _index,
                    onDestinationSelected: _selectSection,
                    destinations: [
                      for (final section in _sections)
                        NavigationRailDestination(
                          icon: Icon(section.$2),
                          label: Text(section.$1),
                        ),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: content),
                ],
              );
            }
            return Column(
              children: [
                SizedBox(
                  height: 58,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    scrollDirection: Axis.horizontal,
                    itemCount: _sections.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) => ChoiceChip(
                      avatar: Icon(_sections[index].$2, size: 18),
                      label: Text(_sections[index].$1),
                      selected: _index == index,
                      onSelected: (_) => _selectSection(index),
                    ),
                  ),
                ),
                Expanded(child: content),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _sectionContent() => FutureBuilder<Response<dynamic>>(
    future: _request,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return _EmptyState(
          message: 'Impossible de charger cette section. Vérifiez votre rôle admin et la connexion.',
          onRetry: _refresh,
        );
      }
      return _buildSection(snapshot.data?.data);
    },
  );

  Widget _buildSection(Object? data) {
    final title = _sections[_index].$1;
    final actions = <Widget>[];
    if (_index == 2) {
      actions.add(
        FilledButton.icon(
          onPressed: _createMerchant,
          icon: const Icon(Icons.add),
          label: const Text('Créer marchand'),
        ),
      );
    } else if (_index == 3) {
      actions.add(
        FilledButton.icon(
          onPressed: _adjustWallet,
          icon: const Icon(Icons.tune),
          label: const Text('Ajustement audité'),
        ),
      );
    } else if (_index == 4) {
      actions.add(
        FilledButton.icon(
          onPressed: _editInstitution,
          icon: const Icon(Icons.add),
          label: const Text('Ajouter une institution'),
        ),
      );
    } else if (_index == 6) {
      actions.add(
        FilledButton.icon(
          onPressed: _sendNotification,
          icon: const Icon(Icons.send_outlined),
          label: const Text('Nouvelle notification'),
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1320),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                runSpacing: 12,
                spacing: 16,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(title, style: Theme.of(context).textTheme.headlineSmall),
                  ...actions,
                ],
              ),
              const SizedBox(height: 20),
              if (_index == 1) ...[
                LayoutBuilder(
                  builder: (context, constraints) {
                    final searchField = TextField(
                      controller: _clientSearch,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _refresh(),
                      decoration: const InputDecoration(
                        labelText: 'Rechercher un client',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                      ),
                    );
                    final statusFilter = SizedBox(
                      width: 190,
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: _clientStatus,
                        items: const [
                          DropdownMenuItem(
                            value: 'all',
                            child: Text('Tous les statuts'),
                          ),
                          DropdownMenuItem(
                            value: 'true',
                            child: Text('Actifs'),
                          ),
                          DropdownMenuItem(
                            value: 'false',
                            child: Text('Désactivés'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => _clientStatus = value);
                            _refresh();
                          }
                        },
                      ),
                    );
                    if (constraints.maxWidth < 520) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          searchField,
                          Align(
                            alignment: Alignment.centerRight,
                            child: statusFilter,
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: searchField),
                        const SizedBox(width: 12),
                        statusFilter,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
              ],
              Expanded(child: _sectionBody(data)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionBody(Object? data) {
    if (_index == 0) return _overview(data);
    if (_index == 3) return _finance(data);
    if (_index == 8) return _settings(data);
    if (data is! List) {
      return const _EmptyState(message: 'Réponse serveur inattendue.');
    }
    final items = data.whereType<Map>().map(_stringMap).toList();
    if (items.isEmpty) return const _EmptyState(message: 'Aucun élément.');
    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) => _itemCard(items[index]),
    );
  }

  Widget _overview(Object? data) {
    if (data is! Map) {
      return const _EmptyState(message: 'Réponse serveur inattendue.');
    }
    final summary = _stringMap(data);
    final metrics = [
      ('Clients', summary['clients'], Icons.people_alt_outlined),
      ('Marchands', summary['merchants'], Icons.storefront_outlined),
      ('Institutions', summary['institutions'], Icons.account_balance_outlined),
      ('Comptes DEMO', summary['demo_accounts'], Icons.wallet_outlined),
      ('Transactions', summary['transactions'], Icons.swap_horiz),
      (
        'Volume simulé',
        '${summary['simulated_volume'] ?? 0} ${summary['currency'] ?? 'MGA'}',
        Icons.insights_outlined,
      ),
    ];
    final activity = summary['recent_activity'];
    final logs = activity is List
        ? activity.whereType<Map>().map(_stringMap).toList()
        : <Map<String, dynamic>>[];
    return ListView(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 900
                ? 3
                : constraints.maxWidth >= 560
                ? 2
                : 1;
            final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final metric in metrics)
                  SizedBox(
                    width: width,
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Row(
                          children: [
                            Icon(metric.$3, size: 28),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(metric.$1),
                                  const SizedBox(height: 6),
                                  Text(
                                    '${metric.$2 ?? 0}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        Text('Activité récente', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        if (logs.isEmpty)
          const _EmptyState(message: 'Aucune activité enregistrée.')
        else
          for (final item in logs)
            Card(
              child: ListTile(
                leading: const Icon(Icons.history),
                title: Text('${item['action'] ?? 'Action'}'),
                subtitle: Text(
                  '${item['object_type'] ?? ''} · ${item['actor'] ?? 'Système'}',
                ),
                trailing: Text('${item['created_at'] ?? ''}'),
              ),
            ),
      ],
    );
  }

  Widget _finance(Object? data) {
    if (data is! Map) {
      return const _EmptyState(message: 'Réponse serveur inattendue.');
    }
    final values = _stringMap(data);
    final wallets = _toMaps(values['wallets']);
    final accounts = _toMaps(values['accounts']);
    final transactions = _toMaps(values['transactions']);
    return ListView(
      children: [
        Text(
          'Portefeuilles fictifs',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        for (final item in wallets)
          _itemCard({
            'title': '${item['owner'] ?? 'Client'} · DEMO',
            'subtitle':
                '${item['balance'] ?? '0'} ${item['currency'] ?? 'MGA'}',
            'reference': 'ID ${item['id'] ?? ''}',
          }),
        const SizedBox(height: 16),
        Text(
          'Comptes associés simulés',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        for (final item in accounts)
          _itemCard({
            'title':
                '${item['owner'] ?? 'Client'} · ${item['institution'] ?? 'Institution'}',
            'subtitle':
                '${item['balance'] ?? 0} ${item['currency'] ?? 'MGA'} · ${item['account_type'] ?? ''}',
            'reference': 'Compte ${item['id'] ?? ''}',
          }),
        const SizedBox(height: 16),
        Text(
          'Historique des transactions',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        for (final item in transactions)
          _itemCard({
            'title':
                '${item['kind'] ?? 'Transaction'} · ${item['amount'] ?? 0} ${item['currency'] ?? 'MGA'}',
            'subtitle':
                '${item['owner'] ?? ''} · ${item['status'] ?? ''} · ${item['note'] ?? ''}',
            'reference': '${item['reference'] ?? ''}',
          }),
      ],
    );
  }

  Widget _itemCard(Map<String, dynamic> item) {
    final id = item['id'];
    final active = item['is_active'];
    Widget? trailing;
    if (_index == 1 && active is bool) {
      trailing = Switch(
        value: active,
        onChanged: (value) => _runAction(
          () => ref.read(apiClientProvider).patch('/api/admin/clients/$id/', {
            'is_active': value,
          }),
        ),
      );
    } else if (_index == 2 && active is bool) {
      trailing = Switch(
        value: active,
        onChanged: (value) => _runAction(
          () => ref.read(apiClientProvider).patch('/api/admin/merchants/$id/', {
            'is_active': value,
          }),
        ),
      );
    } else if (_index == 4 && active is bool) {
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Modifier',
            onPressed: () => _editInstitution(item),
            icon: const Icon(Icons.edit_outlined),
          ),
          Switch(
            value: active,
            onChanged: (value) => _runAction(
              () => ref.read(apiClientProvider).patch(
                '/api/admin/institutions/$id/',
                {'is_active': value},
              ),
            ),
          ),
        ],
      );
    } else if (_index == 5 && id != null) {
      trailing = DropdownButton<String>(
        value: const {'open', 'in_progress', 'closed'}.contains(item['status'])
            ? item['status'] as String
            : 'open',
        items: const [
          DropdownMenuItem(value: 'open', child: Text('Ouvert')),
          DropdownMenuItem(value: 'in_progress', child: Text('En cours')),
          DropdownMenuItem(value: 'closed', child: Text('Fermé')),
        ],
        onChanged: (value) {
          if (value != null) {
            _runAction(
              () => ref.read(apiClientProvider).patch('/api/admin/support/', {
                'id': id,
                'status': value,
              }),
            );
          }
        },
      );
    }
    return Card(
      child: ListTile(
        leading: Icon(_iconForSection()),
        title: Text(
          '${item['title'] ?? item['business_name'] ?? item['username'] ?? item['name'] ?? item['subject'] ?? item['action'] ?? 'Élément'}',
        ),
        subtitle: Text(
          '${item['subtitle'] ?? item['email'] ?? item['phone'] ?? item['status'] ?? item['reference'] ?? item['message'] ?? ''}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: trailing,
        onTap: _index == 1 && id != null
            ? () => _showClientDetails(id)
            : _index == 2 && id != null
            ? () => _showMerchantDetails(id)
            : _index == 5 && id != null
            ? () => _replyToSupport(id, item)
            : null,
      ),
    );
  }

  IconData _iconForSection() => switch (_index) {
    1 => Icons.person_outline,
    2 => Icons.storefront_outlined,
    3 => Icons.receipt_long_outlined,
    4 => Icons.account_balance_outlined,
    5 => Icons.support_agent_outlined,
    6 => Icons.notifications_none,
    8 => Icons.settings_outlined,
    _ => Icons.history,
  };

  Widget _settings(Object? data) {
    if (data is! Map) {
      return const _EmptyState(message: 'Réponse serveur inattendue.');
    }
    final values = _stringMap(data);
    return ListView(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Préférences d’affichage',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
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
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text('Mode ${values['mode'] ?? 'DEMO'}'),
            subtitle: Text('${values['management'] ?? ''}'),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.payments_outlined),
            title: const Text('Devise de démonstration'),
            subtitle: Text('${values['currency'] ?? 'MGA'}'),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('Frais de virement externe simulé'),
            subtitle: Text(
              '${values['external_transfer_fee'] ?? '0'} ${values['currency'] ?? 'MGA'}',
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showClientDetails(Object id) async {
    try {
      final response = await ref
          .read(apiClientProvider)
          .get('/api/admin/clients/$id/');
      if (!mounted || response.data is! Map) return;
      final values = _stringMap(response.data as Map);
      final transactions = _toMaps(values['transactions']);
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            '${values['first_name'] ?? ''} ${values['last_name'] ?? ''} · ${values['username'] ?? ''}',
          ),
          content: SizedBox(
            width: 560,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text('${values['email'] ?? ''} · ${values['phone'] ?? ''}'),
                const SizedBox(height: 8),
                Text(
                  'Statut : ${values['is_active'] == true ? 'Actif' : 'Désactivé'}',
                ),
                Text('Transactions : ${transactions.length}'),
                const Divider(),
                for (final item in transactions)
                  ListTile(
                    dense: true,
                    title: Text(
                      '${item['kind']} · ${item['amount']} ${item['currency']}',
                    ),
                    subtitle: Text(
                      '${item['reference']} · ${item['created_at']}',
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fermer'),
            ),
          ],
        ),
      );
    } on DioException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Impossible de charger le détail client.'),
        ),
      );
    }
  }

  Future<void> _showMerchantDetails(Object id) async {
    try {
      final response = await ref
          .read(apiClientProvider)
          .get('/api/admin/merchants/$id/');
      if (!mounted || response.data is! Map) return;
      final values = _stringMap(response.data as Map);
      final payments = _toMaps(values['payments']);
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('${values['business_name'] ?? 'Marchand'}'),
          content: SizedBox(
            width: 560,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text('Propriétaire : ${values['owner'] ?? ''}'),
                Text('QR : ${values['qr_code'] ?? ''}'),
                Text(
                  'Statut : ${values['is_active'] == true ? 'Actif' : 'Désactivé'}',
                ),
                const Divider(),
                for (final item in payments)
                  ListTile(
                    dense: true,
                    title: Text(
                      '${item['amount']} ${item['currency']} · ${item['status']}',
                    ),
                    subtitle: Text(
                      '${item['reference']} · ${item['created_at']}',
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fermer'),
            ),
          ],
        ),
      );
    } on DioException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Impossible de charger le détail marchand.'),
        ),
      );
    }
  }

  Future<void> _createMerchant() async {
    final values = await _showFields('Créer un profil marchand', const [
      'ID client',
      'Nom commercial',
      'Téléphone',
    ]);
    if (values == null) return;
    final id = int.tryParse(values[0]);
    if (id == null) return;
    await _runAction(
      () => ref.read(apiClientProvider).post('/api/admin/merchants/', {
        'user_id': id,
        'business_name': values[1],
        'phone': values[2],
      }),
    );
  }

  Future<void> _adjustWallet() async {
    final values = await _showFields(
      'Ajustement de démonstration audité',
      const ['ID portefeuille', 'Montant (+/-)', 'Motif'],
    );
    if (values == null) return;
    final walletId = int.tryParse(values[0]);
    final amount = num.tryParse(values[1]);
    if (walletId == null || amount == null) return;
    await _runAction(
      () => ref.read(apiClientProvider).post('/api/admin/adjustments/', {
        'wallet_id': walletId,
        'amount': amount.toString(),
        'note': values[2],
      }),
    );
  }

  Future<void> _editInstitution([Map<String, dynamic>? existing]) async {
    final values = await _showFields(
      existing == null ? 'Ajouter une institution' : 'Modifier l’institution',
      const [
        'Nom',
        'Nom court',
        'Catégorie (bank, microfinance, mobile_money)',
        'Description',
        'Site web',
        'Logo',
      ],
      initialValues: [
        '${existing?['name'] ?? ''}',
        '${existing?['short_name'] ?? ''}',
        '${existing?['category'] ?? 'bank'}',
        '${existing?['description'] ?? ''}',
        '${existing?['website'] ?? ''}',
        '${existing?['logo'] ?? ''}',
      ],
    );
    if (values == null) return;
    final payload = {
      'name': values[0],
      'short_name': values[1],
      'category': values[2],
      'description': values[3],
      'website': values[4],
      'logo': values[5],
    };
    await _runAction(
      () => existing == null
          ? ref
                .read(apiClientProvider)
                .post('/api/admin/institutions/', payload)
          : ref
                .read(apiClientProvider)
                .patch('/api/admin/institutions/${existing['id']}/', payload),
    );
  }

  Future<void> _sendNotification() async {
    final values = await _showFields('Envoyer une notification', const [
      'ID utilisateur',
      'Titre',
      'Message',
    ]);
    if (values == null) return;
    final userId = int.tryParse(values[0]);
    if (userId == null) return;
    await _runAction(
      () => ref.read(apiClientProvider).post('/api/admin/notifications/', {
        'user_id': userId,
        'title': values[1],
        'message': values[2],
      }),
    );
  }

  Future<void> _replyToSupport(Object id, Map<String, dynamic> item) async {
    final values = await _showFields(
      'Répondre au ticket ${item['subject'] ?? ''}',
      const ['Réponse'],
    );
    if (values == null || values.single.isEmpty) return;
    await _runAction(
      () => ref.read(apiClientProvider).patch('/api/admin/support/', {
        'id': id,
        'status': item['status'] ?? 'open',
        'reply': values.single,
      }),
    );
  }

  Future<List<String>?> _showFields(
    String title,
    List<String> labels, {
    List<String>? initialValues,
  }) => showDialog<List<String>>(
    context: context,
    builder: (_) => _AdminFieldsDialog(
      title: title,
      labels: labels,
      initialValues: initialValues ?? List.filled(labels.length, ''),
    ),
  );
}

class _AdminFieldsDialog extends StatefulWidget {
  const _AdminFieldsDialog({
    required this.title,
    required this.labels,
    required this.initialValues,
  });

  final String title;
  final List<String> labels;
  final List<String> initialValues;

  @override
  State<_AdminFieldsDialog> createState() => _AdminFieldsDialogState();
}

class _AdminFieldsDialogState extends State<_AdminFieldsDialog> {
  late final List<TextEditingController> _controllers = [
    for (var index = 0; index < widget.labels.length; index++)
      TextEditingController(text: widget.initialValues[index]),
  ];

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < widget.labels.length; index++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: _controllers[index],
                  decoration: InputDecoration(
                    labelText: widget.labels[index],
                    border: const OutlineInputBorder(),
                  ),
                  maxLines:
                      widget.labels[index] == 'Message' ||
                          widget.labels[index] == 'Description'
                      ? 3
                      : 1,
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
      FilledButton(
        onPressed: () => Navigator.pop(
          context,
          _controllers.map((controller) => controller.text.trim()).toList(),
        ),
        child: const Text('Enregistrer'),
      ),
    ],
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.inbox_outlined,
            size: 42,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: const Text('Réessayer')),
          ],
        ],
      ),
    ),
  );
}

Map<String, dynamic> _stringMap(Map value) => {
  for (final entry in value.entries) entry.key.toString(): entry.value,
};

List<Map<String, dynamic>> _toMaps(Object? value) => value is List
    ? value.whereType<Map>().map(_stringMap).toList()
    : <Map<String, dynamic>>[];
