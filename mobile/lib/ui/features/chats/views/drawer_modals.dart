import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';
import '../../conversation/views/conversation_screen.dart';

void showMyProfileSheet(BuildContext context, TeleFastRepository repo) {
  final acc = repo.account;
  if (acc == null) return;
  repo.loadPeerFullInfo(acc.id);
  final full = repo.peerFullInfoFor(acc.id);
  final firstCtrl = TextEditingController(text: acc.firstName);
  final lastCtrl = TextEditingController(text: acc.lastName);
  final bioCtrl = TextEditingController(text: full?.bio ?? '');

  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        MediaQuery.of(ctx).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AvatarView(
              peerId: acc.id,
              title: acc.displayName,
              avatarPath: acc.avatarPath,
              radius: 40,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: firstCtrl,
              decoration: InputDecoration(
                labelText: 'First Name',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: lastCtrl,
              decoration: InputDecoration(
                labelText: 'Last Name',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: bioCtrl,
              maxLines: 3,
              maxLength: 70,
              decoration: InputDecoration(
                labelText: 'Bio',
                hintText: 'Add a few words about yourself',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  final fn = firstCtrl.text.trim();
                  if (fn.isEmpty) return;
                  repo.updateProfile(
                    firstName: fn,
                    lastName: lastCtrl.text.trim(),
                    bio: bioCtrl.text.trim(),
                  );
                  Navigator.pop(ctx);
                },
                child: const Text('Save Profile'),
              ),
            ),
            const SizedBox(height: 8),
            if (acc.username != null && acc.username!.isNotEmpty)
              ListTile(
                dense: true,
                leading: const Icon(Icons.alternate_email_rounded),
                title: Text('@${acc.username}'),
                subtitle: const Text('Username'),
                trailing: IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: '@${acc.username}'));
                    Navigator.pop(ctx);
                  },
                ),
              ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.tag_rounded),
              title: Text('${acc.id}'),
              subtitle: const Text('Telegram User ID'),
              trailing: IconButton(
                icon: const Icon(Icons.copy_rounded, size: 18),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: '${acc.id}'));
                  Navigator.pop(ctx);
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    widget.repository.loadContacts();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final colors = Theme.of(context).extension<TeleFastColors>()!;
        final q = _query.trim().toLowerCase();
        final filtered = widget.repository.contacts.where((c) {
          if (q.isEmpty) return true;
          return c.title.toLowerCase().contains(q) ||
              (c.username?.toLowerCase().contains(q) ?? false) ||
              (c.phone?.toLowerCase().contains(q) ?? false);
        }).toList();

        return Scaffold(
          appBar: AppBar(title: const Text('Contacts')),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                child: TextField(
                  controller: _search,
                  decoration: InputDecoration(
                    hintText: 'Search contacts...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              Expanded(
                child: widget.repository.loadingContacts && filtered.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : filtered.isEmpty
                        ? Center(
                            child: Text(
                              'No contacts found',
                              style: TextStyle(color: colors.secondaryText),
                            ),
                          )
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (context, i) {
                              final c = filtered[i];
                              widget.repository
                                  .requestAvatarIfNeeded(c.peerId, c.avatarPath);
                              return ListTile(
                                leading: AvatarView(
                                  peerId: c.peerId,
                                  title: c.title,
                                  avatarPath: c.avatarPath,
                                  radius: 22,
                                  online: c.online,
                                ),
                                title: Text(
                                  c.title,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  c.online
                                      ? 'online'
                                      : c.username != null &&
                                              c.username!.isNotEmpty
                                          ? '@${c.username}'
                                          : c.phone != null
                                              ? '+${c.phone}'
                                              : 'last seen recently',
                                  style: TextStyle(
                                    color: c.online
                                        ? Theme.of(context).colorScheme.primary
                                        : colors.secondaryText,
                                  ),
                                ),
                                onTap: () {
                                  widget.repository.selectChat(c.peerId);
                                  Navigator.of(context).pushReplacement(
                                    MaterialPageRoute<void>(
                                      builder: (_) => ConversationScreen(
                                        repository: widget.repository,
                                        chatId: c.peerId,
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                          ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class CallsScreen extends StatefulWidget {
  const CallsScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends State<CallsScreen> {
  @override
  void initState() {
    super.initState();
    widget.repository.loadCallHistory();
  }

  String _formatCallMeta(CallRecord c) {
    final dt = DateTime.fromMillisecondsSinceEpoch(c.date * 1000);
    final dateStr =
        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final dir = c.missed
        ? 'Missed'
        : c.outgoing
            ? 'Outgoing'
            : 'Incoming';
    final dur = c.durationSecs != null && c.durationSecs! > 0
        ? ' · ${c.durationSecs! ~/ 60}m ${c.durationSecs! % 60}s'
        : '';
    return '$dir$dur · $dateStr';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;
        final calls = widget.repository.calls;

        return Scaffold(
          appBar: AppBar(title: const Text('Recent Calls')),
          body: widget.repository.loadingCalls && calls.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : calls.isEmpty
                  ? Center(
                      child: Text(
                        'No recent calls',
                        style: TextStyle(color: colors.secondaryText),
                      ),
                    )
                  : ListView.builder(
                      itemCount: calls.length,
                      itemBuilder: (context, i) {
                        final c = calls[i];
                        final dialog = widget.repository.dialogById(c.peerId);
                        return ListTile(
                          leading: AvatarView(
                            peerId: c.peerId,
                            title: c.peerTitle,
                            avatarPath: dialog?.avatarPath,
                            radius: 22,
                          ),
                          title: Text(
                            c.peerTitle,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Row(
                            children: [
                              Icon(
                                c.missed
                                    ? Icons.call_missed_rounded
                                    : c.outgoing
                                        ? Icons.call_made_rounded
                                        : Icons.call_received_rounded,
                                size: 15,
                                color: c.missed
                                    ? theme.colorScheme.error
                                    : const Color(0xFF22C55E),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  _formatCallMeta(c),
                                  style: TextStyle(color: colors.secondaryText),
                                ),
                              ),
                            ],
                          ),
                          trailing: Icon(
                            c.video ? Icons.videocam_rounded : Icons.call_rounded,
                            color: theme.colorScheme.primary,
                          ),
                          onTap: () {
                            widget.repository.selectChat(c.peerId);
                            Navigator.of(context).pushReplacement(
                              MaterialPageRoute<void>(
                                builder: (_) => ConversationScreen(
                                  repository: widget.repository,
                                  chatId: c.peerId,
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
        );
      },
    );
  }
}

class NewGroupScreen extends StatefulWidget {
  const NewGroupScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<NewGroupScreen> createState() => _NewGroupScreenState();
}

class _NewGroupScreenState extends State<NewGroupScreen> {
  final _titleController = TextEditingController();
  final _searchController = TextEditingController();
  final Set<int> _selectedIds = {};
  String _query = '';

  @override
  void initState() {
    super.initState();
    widget.repository.loadContacts();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _create() {
    final title = _titleController.text.trim();
    if (title.isEmpty || _selectedIds.isEmpty) return;
    widget.repository.createGroup(title, _selectedIds.toList());
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final q = _query.trim().toLowerCase();
        final contacts = widget.repository.contacts.where((c) {
          if (q.isEmpty) return true;
          return c.title.toLowerCase().contains(q) ||
              (c.username?.toLowerCase().contains(q) ?? false);
        }).toList();

        return Scaffold(
          appBar: AppBar(
            title: const Text('New Group'),
            actions: [
              TextButton(
                onPressed:
                    _titleController.text.trim().isNotEmpty &&
                            _selectedIds.isNotEmpty
                        ? _create
                        : null,
                child: const Text('Create'),
              ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  controller: _titleController,
                  decoration: const InputDecoration(
                    labelText: 'Group name',
                    prefixIcon: Icon(Icons.group_add_rounded),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Add members (${_selectedIds.length} selected)...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              Expanded(
                child: widget.repository.loadingContacts && contacts.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : ListView.builder(
                        itemCount: contacts.length,
                        itemBuilder: (context, i) {
                          final c = contacts[i];
                          final checked = _selectedIds.contains(c.peerId);
                          return CheckboxListTile(
                            value: checked,
                            onChanged: (val) {
                              setState(() {
                                if (val == true) {
                                  _selectedIds.add(c.peerId);
                                } else {
                                  _selectedIds.remove(c.peerId);
                                }
                              });
                            },
                            secondary: AvatarView(
                              peerId: c.peerId,
                              title: c.title,
                              avatarPath: c.avatarPath,
                              radius: 20,
                            ),
                            title: Text(c.title),
                            subtitle: c.username != null
                                ? Text('@${c.username}')
                                : null,
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class NewChannelScreen extends StatefulWidget {
  const NewChannelScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<NewChannelScreen> createState() => _NewChannelScreenState();
}

class _NewChannelScreenState extends State<NewChannelScreen> {
  final _titleController = TextEditingController();
  final _aboutController = TextEditingController();

  @override
  void dispose() {
    _titleController.dispose();
    _aboutController.dispose();
    super.dispose();
  }

  void _create() {
    final title = _titleController.text.trim();
    if (title.isEmpty) return;
    widget.repository.createChannel(title, _aboutController.text.trim());
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New Channel')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'Channel name',
                prefixIcon: Icon(Icons.campaign_rounded),
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _aboutController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Description (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _titleController.text.trim().isNotEmpty ? _create : null,
              icon: const Icon(Icons.check_rounded),
              label: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Create Channel'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
