import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../main.dart';
import '../../shared/demo_notice.dart';
import '../../shared/institution_logo.dart';

class AccountsPage extends ConsumerStatefulWidget {
  const AccountsPage({super.key});

  @override
  ConsumerState<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends ConsumerState<AccountsPage> {
  List<dynamic>? accounts;
  String? error;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => loading = true);
    try {
      final response = await ref.read(apiClientProvider).get('/api/accounts/');
      if (!mounted) return;
      setState(() {
        accounts = response.data;
        error = null;
        loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        error = 'Impossible de charger les comptes.';
        loading = false;
      });
    }
  }

  Future<void> _unlink(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Dissocier ce compte ?'),
        content: const Text('Cette association sera désactivée.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Dissocier'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(apiClientProvider).delete('/api/accounts/$id/');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (accounts == null || loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const DemoNotice(),
          if (error != null)
            Card(child: ListTile(title: Text(error!)))
          else if (accounts!.isEmpty)
            const Card(child: ListTile(title: Text('Aucun compte associé')))
          else
            ...accounts!.map((item) {
              final account = Map<String, dynamic>.from(item);
              final institution = Map<String, dynamic>.from(
                account['institution_detail'],
              );
              return Card(
                child: ListTile(
                  leading: InstitutionLogo(institution: institution),
                  title: Text(institution['name']),
                  subtitle: Text(
                    '${account['masked_account_number']} • ${account['currency']}\n'
                    '${account['balance']} ${account['currency']}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    tooltip: 'Dissocier le compte',
                    onPressed: () => _unlink(account['id']),
                    icon: const Icon(Icons.link_off),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
