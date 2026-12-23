import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_contacts/flutter_contacts.dart' as device_contacts;

import '../../../authentication/presentation/providers/auth_provider.dart';

class ContactItem {
  ContactItem.fromJson(Map<String, dynamic> json)
      : contactId = '${json['contactId']}',
        userId = json['userId'] == null ? null : int.parse('${json['userId']}'),
        name = '${json['name']}',
        phone = '${json['phone']}',
        isRegistered = json['isRegistered'] == true,
        canChat = json['canChat'] == true;
  final String contactId;
  final int? userId;
  final String name;
  final String phone;
  final bool isRegistered;
  final bool canChat;
}

class ContactsScreen extends ConsumerStatefulWidget {
  const ContactsScreen({super.key});
  @override
  ConsumerState<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends ConsumerState<ContactsScreen> {
  List<ContactItem> _contacts = [];
  bool _loading = true;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final body = await ref.read(apiClientProvider).getJson(
        '/api/v1/contacts',
        query: {'page': 1, 'limit': 100},
      );
      final items = (body['data'] as List)
          .cast<Map>()
          .map((e) => ContactItem.fromJson(Map<String, dynamic>.from(e)))
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      if (mounted) setState(() => _contacts = items);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addContact() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add contact'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
            TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile with country code')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Add')),
        ],
      ),
    );
    if (result != true) return;
    try {
      await ref.read(apiClientProvider).postJson('/api/v1/contacts', data: {
        'name': name.text.trim(),
        'phone': phone.text.trim(),
      });
      await _load();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _syncDeviceContacts() async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Import selected contacts'),
        content: const Text('Connectly will read mobile numbers only for contacts you explicitly select.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Continue')),
        ],
      ),
    );
    if (agreed != true) return;
    final status = await Permission.contacts.request();
    if (!status.isGranted) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Contact permission was not granted')));
      return;
    }
    final deviceContacts = await device_contacts.FlutterContacts.getAll(
      properties: {device_contacts.ContactProperty.phone},
    );
    final selected = <device_contacts.Contact>{};
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, setDialogState) => AlertDialog(
          title: const Text('Select contacts'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final contact in deviceContacts)
                  if (contact.phones.isNotEmpty)
                    CheckboxListTile(
                      value: selected.contains(contact),
                      title: Text(contact.displayName.toString()),
                      subtitle: Text(contact.phones.first.number.toString()),
                      onChanged: (checked) => setDialogState(() {
                        checked == true ? selected.add(contact) : selected.remove(contact);
                      }),
                    ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            FilledButton(
              onPressed: selected.isEmpty ? null : () => Navigator.pop(dialogContext),
              child: const Text('Sync'),
            ),
          ],
        ),
      ),
    );
    final payload = <Map<String, String>>[];
    final seen = <String>{};
    for (final contact in selected) {
      for (final phone in contact.phones.take(1)) {
        final number = phone.number.toString().trim();
        if (number.isNotEmpty && seen.add(number)) {
          payload.add({
            'name': contact.displayName.toString(),
            'phone': number,
          });
        }
        if (payload.length == 50) break;
      }
      if (payload.length == 50) break;
    }
    if (payload.isEmpty) return;
    for (var start = 0; start < payload.length; start += 50) {
      final batch = payload.skip(start).take(50).toList();
      await ref.read(apiClientProvider).postJson('/api/v1/contacts/sync', data: {'contacts': batch});
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _contacts.where((contact) {
      final query = _search.toLowerCase();
      return contact.name.toLowerCase().contains(query) || contact.phone.contains(query);
    }).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Contacts'),
        actions: [
          IconButton(onPressed: _syncDeviceContacts, tooltip: 'Sync selected contacts', icon: const Icon(Icons.sync)),
          IconButton(onPressed: _addContact, tooltip: 'Add contact', icon: const Icon(Icons.person_add)),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search contacts', border: OutlineInputBorder()),
              onChanged: (value) => setState(() => _search = value),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _load,
                    child: filtered.isEmpty
                        ? ListView(children: const [SizedBox(height: 180), Center(child: Text('No contacts found'))])
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (_, index) {
                              final contact = filtered[index];
                              return ListTile(
                                leading: CircleAvatar(child: Text(contact.name.isEmpty ? '?' : contact.name[0].toUpperCase())),
                                title: Text(contact.name),
                                subtitle: Text(contact.isRegistered
                                    ? (contact.canChat ? '${contact.phone} • Can chat' : '${contact.phone} • Chat unavailable')
                                    : '${contact.phone} • Not registered'),
                                trailing: contact.canChat && contact.userId != null
                                    ? IconButton(
                                        icon: const Icon(Icons.message_outlined),
                                        onPressed: () => context.push(
                                          '/chat/new-${contact.contactId}?receiverId=${contact.userId}&name=${Uri.encodeComponent(contact.name)}',
                                        ),
                                      )
                                    : null,
                              );
                            },
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}
