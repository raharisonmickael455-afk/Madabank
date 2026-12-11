import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../main.dart';

class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  List<Map<String, dynamic>> _items = [];
  int _unread = 0;
  bool _loading = true;
  String? _error;

  String _detailLabel(String key) {
    final words = key.replaceAll('_', ' ').trim().split(RegExp(r'\s+'));
    if (words.isEmpty) return key;
    return words
        .map((word) => word.isEmpty
            ? word
            : '${word[0].toUpperCase()}${word.substring(1)}')
        .join(' ');
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .get('/api/notifications/');
      if (!mounted) return;
      final body = response.data;
      final items = body is Map ? body['items'] : null;
      setState(() {
        _unread = body is Map ? (body['unread'] as int? ?? 0) : 0;
        _items = items is Iterable
            ? items
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList()
            : <Map<String, dynamic>>[];
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Impossible de charger les notifications.';
      });
    }
  }

  Future<void> _markRead(Map<String, dynamic> item) async {
    final id = item['id'];
    if (id == null) return;
    try {
      await ref
          .read(apiClientProvider)
          .post('/api/notifications/$id/read/', {});
      await _load();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('La notification n’a pas pu être mise à jour.'),
        ),
      );
    }
  }

  Future<void> _openDetails(Map<String, dynamic> item) async {
    final details = item['details'] is Map
        ? Map<String, dynamic>.from(item['details'] as Map)
        : <String, dynamic>{};
    await showDialog<void>(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);
        return AlertDialog(
          title: Text(item['title']?.toString() ?? 'Notification'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(item['message']?.toString() ?? ''),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    for (final entry in details.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _detailLabel(entry.key),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            Text(entry.value?.toString() ?? ''),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Fermer'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: const Text('Réessayer'),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          Text('Notifications', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 6),
          Text(
            '$_unread non lue${_unread == 1 ? '' : 's'}',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          if (_items.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('Vous êtes à jour. Aucune notification reçue.'),
              ),
            )
          else
            ..._items.map((item) {
              final isRead = item['is_read'] == true;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  color: isRead
                      ? null
                      : theme.colorScheme.primaryContainer.withValues(
                          alpha: 0.55,
                        ),
                  child: ListTile(
                    leading: Icon(
                      isRead
                          ? Icons.notifications_none
                          : Icons.notifications_active_outlined,
                      color: isRead
                          ? theme.colorScheme.onSurfaceVariant
                          : theme.colorScheme.primary,
                    ),
                    title: Text(item['title']?.toString() ?? 'Notification'),
                    subtitle: Text(item['message']?.toString() ?? ''),
                    onTap: () => _openDetails(item),
                    trailing: isRead
                        ? null
                        : IconButton(
                            tooltip: 'Marquer comme lue',
                            onPressed: () => _markRead(item),
                            icon: const Icon(Icons.done),
                          ),
                  ),
                ),
              );
            }),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}
