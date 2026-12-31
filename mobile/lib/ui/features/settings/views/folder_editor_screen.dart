import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';

/// Full Create / Edit Chat Folder screen (`messages.updateDialogFilter`).
class FolderEditorScreen extends StatefulWidget {
  const FolderEditorScreen({
    super.key,
    required this.repository,
    this.existing,
  });

  final TeleFastRepository repository;
  final ChatFolder? existing;

  @override
  State<FolderEditorScreen> createState() => _FolderEditorScreenState();
}

class _FolderEditorScreenState extends State<FolderEditorScreen> {
  late final TextEditingController _titleCtrl;
  String? _emoticon;
  late bool _contacts;
  late bool _nonContacts;
  late bool _groups;
  late bool _broadcasts;
  late bool _bots;
  late bool _excludeMuted;
  late bool _excludeRead;
  late bool _excludeArchived;
  late Set<int> _includePeers;
  late Set<int> _excludePeers;

  static const _iconChoices = [
    '📁', '💬', '👤', '👥', '📢', '🤖', '⭐', '💼', '🎮', '📚', '🏠', '❤️',
  ];

  @override
  void initState() {
    super.initState();
    final f = widget.existing;
    _titleCtrl = TextEditingController(text: f?.title ?? '');
    _emoticon = f?.emoticon;
    _contacts = f?.contacts ?? false;
    _nonContacts = f?.nonContacts ?? false;
    _groups = f?.groups ?? false;
    _broadcasts = f?.broadcasts ?? false;
    _bots = f?.bots ?? false;
    _excludeMuted = f?.excludeMuted ?? false;
    _excludeRead = f?.excludeRead ?? false;
    _excludeArchived = f?.excludeArchived ?? true;
    _includePeers = Set<int>.from(f?.includePeers ?? const []);
    _excludePeers = Set<int>.from(f?.excludePeers ?? const []);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a folder name')),
      );
      return;
    }
    final hasAnyInclude = _contacts ||
        _nonContacts ||
        _groups ||
        _broadcasts ||
        _bots ||
        _includePeers.isNotEmpty;
    if (!hasAnyInclude) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select at least one chat type or specific chat'),
        ),
      );
      return;
    }
    HapticFeedback.mediumImpact();
    widget.repository.saveFolder(
      FolderEditRequest(
        id: widget.existing?.id,
        title: title,
        emoticon: _emoticon,
        contacts: _contacts,
        nonContacts: _nonContacts,
        groups: _groups,
        broadcasts: _broadcasts,
        bots: _bots,
        excludeMuted: _excludeMuted,
        excludeRead: _excludeRead,
        excludeArchived: _excludeArchived,
        includePeerIds: _includePeers.toList(),
        excludePeerIds: _excludePeers.toList(),
        pinnedPeerIds: widget.existing?.pinnedPeers ?? const [],
      ),
    );
    Navigator.of(context).pop();
  }

  Future<void> _pickChats({required bool isExclude}) async {
    final targetSet = isExclude ? _excludePeers : _includePeers;
    final working = Set<int>.from(targetSet);
    var query = '';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Theme.of(context).colorScheme.primary;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final all = widget.repository.dialogs;
            final filtered = query.trim().isEmpty
                ? all
                : all
                    .where(
                      (d) => d.title
                          .toLowerCase()
                          .contains(query.trim().toLowerCase()),
                    )
                    .toList();
            return Container(
              height: MediaQuery.of(ctx).size.height * 0.78,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Row(
                      children: [
                        Text(
                          isExclude ? 'Excluded Chats' : 'Included Chats',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(true),
                          child: Text(
                            'Done (${working.length})',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: CupertinoSearchTextField(
                      placeholder: 'Search chats',
                      onChanged: (v) => setSheetState(() => query = v),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final d = filtered[i];
                        final checked = working.contains(d.peerId);
                        return ListTile(
                          leading: AvatarView(
                            peerId: d.peerId,
                            title: d.title,
                            avatarPath: d.avatarPath,
                            radius: 20,
                          ),
                          title: Text(
                            d.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Icon(
                            checked
                                ? CupertinoIcons.check_mark_circled_solid
                                : CupertinoIcons.circle,
                            color: checked ? accent : Colors.grey,
                          ),
                          onTap: () {
                            setSheetState(() {
                              if (checked) {
                                working.remove(d.peerId);
                              } else {
                                working.add(d.peerId);
                              }
                            });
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
      },
    );

    if (confirmed == true && mounted) {
      setState(() {
        if (isExclude) {
          _excludePeers = working;
        } else {
          _includePeers = working;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    final accent = theme.colorScheme.primary;
    final cardColor = colors.iosCardBg;

    return Scaffold(
      backgroundColor: colors.iosGroupedBg,
      appBar: AppBar(
        backgroundColor: colors.iosGroupedBg,
        surfaceTintColor: Colors.transparent,
        title: Text(
          widget.existing == null ? 'New Folder' : 'Edit Folder',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [
          TextButton(
            onPressed: _save,
            child: Text(
              'Save',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
        children: [
          // Name & Icon Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _titleCtrl,
                  maxLength: 12,
                  decoration: InputDecoration(
                    labelText: 'Folder Name',
                    hintText: 'e.g. Work, Unread, Channels',
                    prefixIcon: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(
                        _emoticon ?? '📁',
                        style: const TextStyle(fontSize: 22),
                      ),
                    ),
                    border: InputBorder.none,
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final em in _iconChoices)
                      GestureDetector(
                        onTap: () => setState(() => _emoticon = em),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: _emoticon == em
                                ? accent.withValues(alpha: 0.18)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: _emoticon == em
                                ? Border.all(color: accent, width: 1.5)
                                : null,
                          ),
                          alignment: Alignment.center,
                          child: Text(em, style: const TextStyle(fontSize: 19)),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),
          _sectionTitle('INCLUDED CHATS', colors),
          Container(
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                _switchRow('Contacts', _contacts, (v) => setState(() => _contacts = v)),
                _switchRow('Non-Contacts', _nonContacts, (v) => setState(() => _nonContacts = v)),
                _switchRow('Groups', _groups, (v) => setState(() => _groups = v)),
                _switchRow('Channels', _broadcasts, (v) => setState(() => _broadcasts = v)),
                _switchRow('Bots', _bots, (v) => setState(() => _bots = v)),
                ListTile(
                  leading: Icon(CupertinoIcons.plus_circle_fill, color: accent),
                  title: Text(
                    'Add Specific Chats',
                    style: TextStyle(color: accent, fontWeight: FontWeight.w600),
                  ),
                  trailing: Text(
                    _includePeers.isEmpty ? '' : '${_includePeers.length} selected',
                    style: TextStyle(fontSize: 13, color: colors.secondaryText),
                  ),
                  onTap: () => _pickChats(isExclude: false),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),
          _sectionTitle('EXCLUDED CHATS', colors),
          Container(
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                _switchRow('Muted Chats', _excludeMuted, (v) => setState(() => _excludeMuted = v)),
                _switchRow('Read Chats', _excludeRead, (v) => setState(() => _excludeRead = v)),
                _switchRow('Archived Chats', _excludeArchived, (v) => setState(() => _excludeArchived = v)),
                ListTile(
                  leading: const Icon(
                    CupertinoIcons.minus_circle_fill,
                    color: Color(0xFFFF3B30),
                  ),
                  title: const Text(
                    'Exclude Specific Chats',
                    style: TextStyle(
                      color: Color(0xFFFF3B30),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  trailing: Text(
                    _excludePeers.isEmpty ? '' : '${_excludePeers.length} excluded',
                    style: TextStyle(fontSize: 13, color: colors.secondaryText),
                  ),
                  onTap: () => _pickChats(isExclude: true),
                ),
              ],
            ),
          ),

          if (widget.existing != null) ...[
            const SizedBox(height: 22),
            FilledButton.tonal(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF3B30).withValues(alpha: 0.14),
                foregroundColor: const Color(0xFFFF3B30),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: () {
                widget.repository.deleteFolder(widget.existing!.id);
                Navigator.of(context).pop();
              },
              child: const Text(
                'Delete Folder',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(String text, TeleFastColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
          color: colors.secondaryText,
        ),
      ),
    );
  }

  Widget _switchRow(String title, bool value, ValueChanged<bool> onChanged) {
    return SwitchListTile.adaptive(
      title: Text(title, style: const TextStyle(fontSize: 15)),
      value: value,
      onChanged: onChanged,
    );
  }
}
