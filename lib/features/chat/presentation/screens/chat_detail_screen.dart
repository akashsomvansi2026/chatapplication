import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../authentication/presentation/providers/auth_provider.dart';
import '../providers/chat_provider.dart';

class ChatDetailScreen extends ConsumerStatefulWidget {
  const ChatDetailScreen({
    super.key,
    required this.conversationId,
    this.receiverId,
    this.receiverName,
  });
  final String conversationId;
  final int? receiverId;
  final String? receiverName;

  @override
  ConsumerState<ChatDetailScreen> createState() => _ChatDetailScreenState();
}

class _ChatDetailScreenState extends ConsumerState<ChatDetailScreen> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  final _messages = <ChatMessage>[];
  StreamSubscription<Map<String, dynamic>>? _socketSubscription;
  bool _loading = true;
  late String _conversationId;

  @override
  void initState() {
    super.initState();
    _conversationId = widget.conversationId;
    _load();
    _socketSubscription =
        ref.read(socketManagerProvider).messages.listen(_incoming);
  }

  @override
  void dispose() {
    _socketSubscription?.cancel();
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_conversationId.startsWith('new-')) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final body = await ref.read(apiClientProvider).getJson(
        '/api/v1/chat/conversations/$_conversationId/messages',
        query: {'page': 1, 'limit': 50},
      );
      final items = (body['data'] as List)
          .cast<Map>()
          .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e)))
          .toList()
          .reversed;
      if (mounted) setState(() {
        _messages
          ..clear()
          ..addAll(items);
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _incoming(Map<String, dynamic> data) {
    final message = ChatMessage.fromJson(data);
    if (message.conversationId != _conversationId) return;
    if (!mounted) return;
    setState(() {
      final existing = _messages.indexWhere((m) =>
          m.clientMessageId == message.clientMessageId ||
          m.id == message.id);
      if (existing >= 0) {
        _messages[existing] = message;
      } else {
        _messages.add(message);
      }
    });
  }

  Future<void> _send({ChatMessage? retry}) async {
    final auth = ref.read(authProvider);
    if (auth == null || widget.receiverId == null) return;
    final text = retry?.message ?? _controller.text.trim();
    if (text.isEmpty || text.length > 2000) return;
    final message = retry?.copyStatus('pending') ??
        ChatMessage(
          id: const Uuid().v4(),
          conversationId: widget.conversationId,
          senderId: auth.userId,
          receiverId: widget.receiverId!,
          clientMessageId: const Uuid().v4(),
          message: text,
          createdAt: DateTime.now().toUtc().toIso8601String(),
          status: 'pending',
        );
    setState(() {
      if (retry == null) {
        _messages.add(message);
      } else {
        final i = _messages.indexWhere((m) => m.clientMessageId == retry.clientMessageId);
        if (i >= 0) _messages[i] = message;
      }
    });
    _controller.clear();
    try {
      final response = await ref.read(socketManagerProvider).sendMessage(
        receiverId: message.receiverId,
        clientMessageId: message.clientMessageId,
        message: message.message,
      );
      if (response == null || response['success'] != true) {
        throw response?['message'] ?? 'Message rejected';
      }
      final saved = ChatMessage.fromJson(
        Map<String, dynamic>.from(response['data'] as Map),
      ).copyStatus('saved');
      _conversationId = saved.conversationId;
      if (mounted) setState(() {
        final i = _messages.indexWhere((m) => m.clientMessageId == saved.clientMessageId);
        if (i >= 0) {
          _messages[i] = saved;
        } else {
          _messages.add(saved);
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        final i = _messages.indexWhere((m) => m.clientMessageId == message.clientMessageId);
        if (i >= 0) _messages[i] = message.copyStatus('failed');
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString()), duration: const Duration(seconds: 3)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final name = widget.receiverName ?? 'Conversation';
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            CircleAvatar(radius: 18, child: Text(name.isEmpty ? '?' : name[0].toUpperCase())),
            const SizedBox(width: 10),
            Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          if (widget.receiverId != null)
            PopupMenuButton<String>(
              onSelected: (value) async {
                if (value == 'block') {
                  await ref.read(apiClientProvider).postJson('/api/v1/contacts/block', data: {'userId': widget.receiverId});
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('User blocked')));
                }
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'block', child: Text('Block user'))],
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                    ? const Center(child: Text('No messages yet'))
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.all(12),
                        itemCount: _messages.length,
                        itemBuilder: (_, index) {
                          final message = _messages[index];
                          final outgoing = message.senderId == auth?.userId;
                          return Align(
                            alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
                              child: Card(
                                color: outgoing
                                    ? Theme.of(context).colorScheme.primaryContainer
                                    : Theme.of(context).colorScheme.surfaceContainerHighest,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(message.message),
                                      const SizedBox(height: 4),
                                      if (message.status == 'failed')
                                        TextButton(onPressed: () => _send(retry: message), child: const Text('Retry'))
                                      else
                                        Text(
                                          message.status == 'pending' ? 'Saving...' : _time(message.createdAt),
                                          style: Theme.of(context).textTheme.labelSmall,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      maxLength: 2000,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'Message',
                        counterText: '',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(onPressed: () => _send(), icon: const Icon(Icons.send)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _time(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return '';
    return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}
