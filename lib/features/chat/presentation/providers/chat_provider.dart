import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../authentication/presentation/providers/auth_provider.dart';

class ConversationItem {
  ConversationItem({
    required this.id,
    required this.receiverId,
    required this.receiverName,
    this.lastMessage,
    this.lastMessageAt,
  });
  final String id;
  final int receiverId;
  final String receiverName;
  final String? lastMessage;
  final String? lastMessageAt;

  factory ConversationItem.fromJson(Map<String, dynamic> json) => ConversationItem(
        id: '${json['id']}',
        receiverId: json['receiver_id'] is int
            ? json['receiver_id'] as int
            : int.parse('${json['receiver_id']}'),
        receiverName: '${json['receiver_name']}',
        lastMessage: json['last_message'] as String?,
        lastMessageAt: json['last_message_at'] as String?,
      );
}

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.receiverId,
    required this.clientMessageId,
    required this.message,
    required this.createdAt,
    this.status = 'saved',
  });
  final String id;
  final String conversationId;
  final int senderId;
  final int receiverId;
  final String clientMessageId;
  final String message;
  final String createdAt;
  final String status;

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        id: '${json['id']}',
        conversationId: '${json['conversationId']}',
        senderId: json['senderId'] is int ? json['senderId'] as int : int.parse('${json['senderId']}'),
        receiverId: json['receiverId'] is int ? json['receiverId'] as int : int.parse('${json['receiverId']}'),
        clientMessageId: '${json['clientMessageId']}',
        message: '${json['message']}',
        createdAt: '${json['createdAt']}',
      );

  ChatMessage copyStatus(String status) => ChatMessage(
        id: id,
        conversationId: conversationId,
        senderId: senderId,
        receiverId: receiverId,
        clientMessageId: clientMessageId,
        message: message,
        createdAt: createdAt,
        status: status,
      );
}

final conversationsProvider = FutureProvider<List<ConversationItem>>((ref) async {
  final api = ref.watch(apiClientProvider);
  final body = await api.getJson('/api/v1/chat/conversations', query: {'page': 1, 'limit': 20});
  final items = (body['data'] as List).cast<Map>().map((e) => ConversationItem.fromJson(Map<String, dynamic>.from(e))).toList();
  final auth = ref.read(authProvider);
  if (auth != null) {
    await ref.read(databaseProvider).replaceConversations(
      auth.userId.toString(),
      items.map((item) => {
        'id': item.id,
        'receiverId': item.receiverId,
        'receiverName': item.receiverName,
        'lastMessage': item.lastMessage,
        'lastMessageAt': item.lastMessageAt,
      }).toList(),
    );
  }
  return items;
});

class ChatRoomNotifier extends Notifier<List<ChatMessage>> {
  ChatRoomNotifier(this.conversationId, this.receiverId, this.receiverName);
  final String conversationId;
  final int? receiverId;
  final String? receiverName;

  StreamSubscription<Map<String, dynamic>>? _socketSubscription;

  @override
  List<ChatMessage> build() {
    ref.onDispose(() => _socketSubscription?.cancel());
    _load();
    _socketSubscription = ref.read(socketManagerProvider).messages.listen(_handleIncoming);
    return [];
  }

  Future<void> _load() async {
    if (conversationId.isEmpty) return;
    final auth = ref.read(authProvider);
    if (auth == null) return;
    final api = ref.read(apiClientProvider);
    final body = await api.getJson(
      '/api/v1/chat/conversations/$conversationId/messages',
      query: {'page': 1, 'limit': 50},
    );
    final items = (body['data'] as List)
        .cast<Map>()
        .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e)))
        .toList()
        .reversed
        .toList();
    state = _deduplicate([...state, ...items]);
  }

  void _handleIncoming(Map<String, dynamic> data) {
    final message = ChatMessage.fromJson(data);
    if (message.conversationId == conversationId) {
      state = _deduplicate([...state, message]);
    }
  }

  Future<void> send(String text) async {
    final auth = ref.read(authProvider);
    if (auth == null || receiverId == null) return;
    final trimmed = text.trim();
    if (trimmed.isEmpty || trimmed.length > 2000) return;
    final clientMessageId = const Uuid().v4();
    final now = DateTime.now().toUtc().toIso8601String();
    final pending = ChatMessage(
      id: clientMessageId,
      conversationId: conversationId,
      senderId: auth.userId,
      receiverId: receiverId!,
      clientMessageId: clientMessageId,
      message: trimmed,
      createdAt: now,
      status: 'pending',
    );
    state = _deduplicate([...state, pending]);
    await _sendOrRetry(pending);
  }

  Future<void> retry(ChatMessage message) async {
    await _sendOrRetry(message.copyStatus('pending'), retrying: true);
  }

  Future<void> _sendOrRetry(ChatMessage message, {bool retrying = false}) async {
    try {
      final response = await ref.read(socketManagerProvider).sendMessage(
        receiverId: message.receiverId,
        clientMessageId: message.clientMessageId,
        message: message.message,
      );
      if (response == null || response['success'] != true) {
        throw response?['message'] ?? 'Message rejected';
      }
      final saved = ChatMessage.fromJson(Map<String, dynamic>.from(response['data'] as Map))
          .copyStatus('saved');
      state = _deduplicate([
        ...state.where((item) => item.clientMessageId != saved.clientMessageId),
        saved,
      ]);
    } catch (_) {
      state = [
        for (final item in state)
          item.clientMessageId == message.clientMessageId ? item.copyStatus('failed') : item,
      ];
    }
  }

  List<ChatMessage> _deduplicate(List<ChatMessage> messages) {
    final byClientId = <String, ChatMessage>{};
    for (final message in messages) {
      byClientId[message.clientMessageId] = message;
    }
    final result = byClientId.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return result;
  }
}
