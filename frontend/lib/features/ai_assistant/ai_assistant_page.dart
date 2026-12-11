import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../main.dart';

class AIAssistantPage extends ConsumerStatefulWidget {
  const AIAssistantPage({super.key});

  @override
  ConsumerState<AIAssistantPage> createState() => _AIAssistantPageState();
}

class _AIAssistantPageState extends ConsumerState<AIAssistantPage> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<Map<String, dynamic>> _messages = [];
  List<Map<String, dynamic>> _conversations = [];
  int? _conversationId;
  bool _loading = false;
  String? _error;
  Timer? _retryTimer;
  int _retrySecondsRemaining = 0;
  int? _retryStatusCode;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _asMaps(dynamic value) => value is Iterable
      ? value.whereType<Map>().map(Map<String, dynamic>.from).toList()
      : <Map<String, dynamic>>[];

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final api = ref.read(apiClientProvider);
      final responses = await Future.wait([
        api.get('/api/ai/chat/'),
        api.get('/api/ai/conversations/'),
      ]);
      final data = responses[0].data;
      if (!mounted || data is! Map) return;
      setState(() {
        _conversationId = data['conversation_id'] as int?;
        _messages
          ..clear()
          ..addAll(_asMaps(data['messages']));
        _conversations = _asMaps(responses[1].data);
      });
    } on DioException catch (error) {
      if (mounted) {
        setState(
          () => _error = _errorDetail(
            error,
            fallback: 'Impossible de charger la conversation.',
          ),
        );
      }
    }
  }

  Future<void> _refreshConversations() async {
    final response = await ref
        .read(apiClientProvider)
        .get('/api/ai/conversations/');
    if (!mounted) return;
    setState(() => _conversations = _asMaps(response.data));
  }

  Future<void> _openConversation(int id) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .get('/api/ai/conversations/$id/');
      final data = response.data;
      if (!mounted || data is! Map) return;
      setState(() {
        _conversationId = id;
        _messages
          ..clear()
          ..addAll(_asMaps(data['messages']));
      });
    } on DioException catch (error) {
      if (mounted) {
        setState(
          () => _error = _errorDetail(
            error,
            fallback: 'Impossible d’ouvrir cette conversation.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _newConversation() {
    setState(() {
      _conversationId = null;
      _messages.clear();
      _error = null;
      _controller.clear();
    });
  }

  Future<void> _send() async {
    final message = _controller.text.trim();
    if (message.isEmpty || _loading || _retrySecondsRemaining > 0) return;
    setState(() {
      _loading = true;
      _error = null;
      _messages.add({'role': 'user', 'content': message});
      _controller.clear();
    });
    try {
      final response = await ref.read(apiClientProvider).postLongRunning(
        '/api/ai/chat/',
        {
          'message': message,
          if (_conversationId != null) 'conversation_id': _conversationId,
        },
      );
      final data = response.data;
      if (!mounted || data is! Map) return;
      setState(() {
        _conversationId = data['conversation_id'] as int?;
        _messages.removeWhere(
          (item) => item['role'] == 'user' && item['id'] == null,
        );
        if (data['user_message'] is Map) {
          _messages.add(Map<String, dynamic>.from(data['user_message'] as Map));
        }
        if (data['message'] is Map) {
          _messages.add(Map<String, dynamic>.from(data['message'] as Map));
        }
      });
      await _refreshConversations();
    } on DioException catch (error) {
      final data = error.response?.data;
      if (data is Map && data['conversation_id'] is int) {
        _conversationId = data['conversation_id'] as int;
        await _reloadCurrentConversation();
        await _refreshConversations();
        if (mounted) {
          setState(
            () => _error = _errorDetail(
              error,
              fallback: 'MadaBank AI est temporairement indisponible.',
            ),
          );
        }
      } else if (mounted) {
        setState(
          () => _error = _errorDetail(
            error,
            fallback: 'MadaBank AI est temporairement indisponible.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
      await _scrollToBottom();
    }
  }

  Future<void> _scrollToBottom() async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (_scrollController.hasClients) {
      await _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _reloadCurrentConversation() async {
    final id = _conversationId;
    if (id == null) return;
    final response = await ref
        .read(apiClientProvider)
        .get('/api/ai/conversations/$id/');
    if (!mounted || response.data is! Map) return;
    setState(() {
      _messages
        ..clear()
        ..addAll(_asMaps(response.data['messages']));
    });
  }

  Future<void> _editMessage(Map<String, dynamic> message) async {
    final id = _conversationId;
    final messageId = message['id'];
    if (id == null || messageId is! int) return;
    final controller = TextEditingController(
      text: message['content']?.toString() ?? '',
    );
    final updatedText = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Modifier votre question'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 2000,
          minLines: 2,
          maxLines: 6,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                Navigator.pop(dialogContext, controller.text.trim());
              }
            },
            child: const Text('Régénérer'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updatedText == null || !mounted) return;
    setState(() => _loading = true);
    try {
      await ref.read(apiClientProvider).patchLongRunning(
        '/api/ai/conversations/$id/messages/$messageId/edit/',
        {'message': updatedText},
      );
      await _reloadCurrentConversation();
      await _refreshConversations();
    } on DioException catch (error) {
      if (mounted) {
        setState(
          () => _error = _errorDetail(
            error,
            fallback: 'La question n’a pas pu être modifiée.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _deleteMessage(Map<String, dynamic> message) async {
    final id = _conversationId;
    final messageId = message['id'];
    if (id == null || messageId is! int) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Supprimer ce message ?'),
        content: const Text(
          'Les messages suivants de cette conversation seront également supprimés.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _loading = true);
    try {
      await ref
          .read(apiClientProvider)
          .delete('/api/ai/conversations/$id/messages/$messageId/');
      await _reloadCurrentConversation();
      await _refreshConversations();
    } on DioException catch (error) {
      if (mounted) {
        setState(
          () => _error = _errorDetail(
            error,
            fallback: 'Le message n’a pas pu être supprimé.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _messageAction(
    String action,
    Map<String, dynamic> message,
  ) async {
    if (_loading) return;
    if (action == 'edit') {
      await _editMessage(message);
      return;
    }
    if (action == 'delete') {
      await _deleteMessage(message);
      return;
    }
    final id = _conversationId;
    final messageId = message['id'];
    if (id == null || messageId is! int) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final path = '/api/ai/conversations/$id/messages/$messageId';
      if (action == 'regenerate') {
        await ref
            .read(apiClientProvider)
            .postLongRunning('$path/regenerate/', {});
        await _reloadCurrentConversation();
      } else if (action == 'continue') {
        await ref
            .read(apiClientProvider)
            .postLongRunning('$path/continue/', {});
        await _reloadCurrentConversation();
      } else if (action == 'report') {
        await ref.read(apiClientProvider).post('$path/report/', {});
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Merci pour votre signalement.')),
          );
        }
        await _reloadCurrentConversation();
      }
      await _refreshConversations();
    } on DioException catch (error) {
      if (mounted) {
        setState(
          () => _error = _errorDetail(
            error,
            fallback: 'Cette action n’a pas pu être effectuée.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _deleteConversation(Map<String, dynamic> conversation) async {
    final id = conversation['id'];
    if (id is! int) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Supprimer la conversation ?'),
        content: const Text(
          'Cette action supprimera son historique MadaBank AI.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(apiClientProvider).delete('/api/ai/conversations/$id/');
      if (_conversationId == id) {
        setState(() {
          _conversationId = null;
          _messages.clear();
          _error = null;
        });
      }
      await _refreshConversations();
    } on DioException catch (error) {
      if (mounted) {
        setState(
          () => _error = _errorDetail(
            error,
            fallback: 'La conversation n’a pas pu être supprimée.',
          ),
        );
      }
    }
  }

  String _errorDetail(DioException error, {required String fallback}) {
    final statusCode = error.response?.statusCode;
    if (statusCode == 429 || statusCode == 503) {
      _startRetryCooldown(error);
      return _geminiStatusMessage(
        statusCode,
        _retrySecondsRemaining > 0
            ? _retrySecondsRemaining
            : _retryAfterSeconds(error),
      );
    }
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return 'MadaBank AI met trop de temps à répondre. Votre conversation '
          'reste disponible; vérifiez la connexion puis réessayez.';
    }
    final data = error.response?.data;
    if (data is Map) {
      final detail = data['detail'] ?? data['answer'];
      if (detail is String && detail.isNotEmpty) return detail;
    }
    return fallback;
  }

  int? _retryAfterSeconds(DioException error) {
    final header = error.response?.headers.value('retry-after');
    final headerSeconds = int.tryParse(header ?? '');
    if (headerSeconds != null && headerSeconds >= 0) return headerSeconds;
    final data = error.response?.data;
    if (data is Map) {
      final value = data['retry_after_seconds'];
      final seconds = value is int
          ? value
          : int.tryParse(value?.toString() ?? '');
      if (seconds != null && seconds >= 0) return seconds;
    }
    return null;
  }

  void _startRetryCooldown(DioException error) {
    final statusCode = error.response?.statusCode;
    final seconds = _retryAfterSeconds(error);
    if ((statusCode != 429 && statusCode != 503) ||
        seconds == null ||
        seconds <= 0) {
      return;
    }
    _retryTimer?.cancel();
    _retryStatusCode = statusCode;
    _retrySecondsRemaining = seconds;
    late final Timer timer;
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _retrySecondsRemaining--;
        if (_retrySecondsRemaining <= 0) {
          _retrySecondsRemaining = 0;
          _retryStatusCode = null;
          _error = 'Le délai recommandé est écoulé. Vous pouvez réessayer.';
          timer.cancel();
        } else {
          _error = _geminiStatusMessage(statusCode, _retrySecondsRemaining);
        }
      });
    });
    _retryTimer = timer;
  }

  String _geminiStatusMessage(int? statusCode, int? retryAfterSeconds) {
    if (statusCode == 429) {
      if (retryAfterSeconds != null && retryAfterSeconds > 0) {
        return 'Gemini limite temporairement les requêtes. Réessayez dans '
            '$retryAfterSeconds s.';
      }
      return 'Gemini limite temporairement les requêtes. Réessayez dans '
          'quelques instants.';
    }
    if (retryAfterSeconds != null && retryAfterSeconds > 0) {
      return 'MadaBank AI est momentanément indisponible. Réessayez dans '
          '$retryAfterSeconds s.';
    }
    return 'MadaBank AI est momentanément indisponible. Réessayez plus tard.';
  }

  Widget _messageActions(Map<String, dynamic> message) {
    final role = message['role'];
    final isAssistant = role == 'assistant';
    final isError = message['is_error'] == true;
    final isReported = message['is_reported'] == true;
    final isTruncated = message['is_truncated'] == true;
    final actions = <(String, String)>[
      if (!isAssistant) ('edit', 'Modifier et régénérer'),
      if (isAssistant && isTruncated) ('continue', 'Continuer la réponse'),
      if (isAssistant && !isError) ('regenerate', 'Régénérer la réponse'),
      if (isAssistant && !isError && !isReported)
        ('report', 'Signaler la réponse'),
      ('delete', 'Supprimer ce message'),
    ];
    if (message['id'] is! int || _conversationId == null) {
      return const SizedBox.shrink();
    }
    return PopupMenuButton<String>(
      tooltip: 'Actions sur le message',
      enabled: !_loading,
      onSelected: (value) => _messageAction(value, message),
      itemBuilder: (context) => [
        for (final (value, label) in actions)
          PopupMenuItem(value: value, child: Text(label)),
      ],
    );
  }

  Widget _conversationDrawer() {
    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Historique MadaBank AI',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  _newConversation();
                },
                icon: const Icon(Icons.add),
                label: const Text('Nouvelle conversation'),
              ),
            ),
            const Divider(height: 24),
            Expanded(
              child: _conversations.isEmpty
                  ? const Center(
                      child: Text('Vos conversations apparaîtront ici.'),
                    )
                  : ListView.builder(
                      itemCount: _conversations.length,
                      itemBuilder: (context, index) {
                        final item = _conversations[index];
                        final id = item['id'];
                        return ListTile(
                          selected: id == _conversationId,
                          leading: const Icon(Icons.chat_bubble_outline),
                          title: Text(
                            item['title']?.toString() ??
                                'Nouvelle conversation',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: id is int
                              ? () {
                                  Navigator.of(context).pop();
                                  _openConversation(id);
                                }
                              : null,
                          trailing: PopupMenuButton<String>(
                            tooltip: 'Actions sur la conversation',
                            onSelected: (action) {
                              if (action == 'delete') {
                                _deleteConversation(item);
                              }
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('Supprimer'),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _messageBubble(
    BuildContext context,
    ThemeData theme,
    Map<String, dynamic> message,
  ) {
    final isUser = message['role'] == 'user';
    final isError = message['is_error'] == true;
    final color = isError
        ? theme.colorScheme.errorContainer
        : isUser
        ? theme.colorScheme.primaryContainer
        : theme.colorScheme.surfaceContainerHighest;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: Card(
          color: color,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 200),
                      child: Text(
                        isUser ? 'Vous' : 'MadaBank AI',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                    _messageActions(message),
                  ],
                ),
                if (isUser)
                  SelectableText(message['content']?.toString() ?? '')
                else
                  MarkdownBody(
                    data: message['content']?.toString() ?? '',
                    selectable: true,
                    styleSheet: MarkdownStyleSheet.fromTheme(theme),
                  ),
                if (message['is_truncated'] == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Réponse interrompue par la limite de génération.',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                if (message['is_reported'] == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Réponse signalée',
                      style: theme.textTheme.labelMedium,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visibleError = _retrySecondsRemaining > 0 && _retryStatusCode != null
        ? _geminiStatusMessage(_retryStatusCode, _retrySecondsRemaining)
        : _error;
    return Scaffold(
      drawer: _conversationDrawer(),
      appBar: AppBar(
        title: const Text(
          'MadaBank AI',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (MediaQuery.sizeOf(context).width >= 240)
            IconButton(
              tooltip: 'Nouvelle conversation',
              onPressed: _newConversation,
              icon: const Icon(Icons.add_comment_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              children: [
                if (visibleError != null)
                  Material(
                    color: theme.colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline,
                            color: theme.colorScheme.onErrorContainer,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              visibleError,
                              style: TextStyle(
                                color: theme.colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: ListView(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(20),
                    children: [
                      if (_messages.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'Bonjour ! Posez-moi une question sur MadaBank.',
                            ),
                          ),
                        ),
                      for (final message in _messages)
                        _messageBubble(context, theme, message),
                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              SizedBox(width: 10),
                              Text('MadaBank AI réfléchit…'),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          maxLines: 3,
                          minLines: 1,
                          maxLength: 2000,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: const InputDecoration(
                            hintText: 'Posez une question à MadaBank AI',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        tooltip: 'Envoyer',
                        onPressed: _loading || _retrySecondsRemaining > 0
                            ? null
                            : _send,
                        icon: const Icon(Icons.send),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
