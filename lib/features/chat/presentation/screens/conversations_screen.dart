import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/chat_provider.dart';

class ConversationsScreen extends ConsumerWidget {
  const ConversationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conversations = ref.watch(conversationsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chats'),
        actions: [
          IconButton(
            tooltip: 'New chat',
            onPressed: () => context.push('/contacts'),
            icon: const Icon(Icons.edit_square),
          ),
        ],
      ),
      body: conversations.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Could not load conversations'),
              TextButton(onPressed: () => ref.invalidate(conversationsProvider), child: const Text('Retry')),
            ],
          ),
        ),
        data: (items) => RefreshIndicator(
          onRefresh: () async => ref.invalidate(conversationsProvider),
          child: items.isEmpty
              ? ListView(
                  children: const [
                    SizedBox(height: 240),
                    Icon(Icons.forum_outlined, size: 64),
                    SizedBox(height: 12),
                    Center(child: Text('No conversations yet')),
                  ],
                )
              : ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, index) {
                    final item = items[index];
                    return ListTile(
                      leading: CircleAvatar(child: Text(item.receiverName.isEmpty ? '?' : item.receiverName[0].toUpperCase())),
                      title: Text(item.receiverName),
                      subtitle: Text(item.lastMessage ?? 'Start a conversation', maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () => context.push(
                        '/chat/${item.id}?receiverId=${item.receiverId}&name=${Uri.encodeComponent(item.receiverName)}',
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
