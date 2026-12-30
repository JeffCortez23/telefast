import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';
import '../../conversation/views/conversation_screen.dart';
import '../../settings/views/settings_screen.dart';
import 'drawer_modals.dart';
import 'forum_topics_screen.dart';

class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  final _searchController = TextEditingController();
  bool _searching = false;
  bool _unreadOnly = false;
  bool _drawerAccountExpanded = false;
  String _query = '';
  int? _selectedFolderId; // null = All, -1 = Archived
  StreamSubscription<CreatedChatNotice>? _createdSub;

  @override
  void initState() {
    super.initState();
    _createdSub = widget.repository.chatCreated.listen((notice) {
      if (!mounted) return;
      widget.repository.selectChat(notice.chatId);
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ConversationScreen(
            repository: widget.repository,
            chatId: notice.chatId,
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    _createdSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  List<DialogSummary> _filteredDialogs(TeleFastRepository repo) {
    final q = _query.trim().toLowerCase();
    ChatFolder? activeFolder;
    if (_selectedFolderId != null && _selectedFolderId! >= 0) {
      for (final f in repo.folders) {
        if (f.id == _selectedFolderId) {
          activeFolder = f;
          break;
        }
      }
    }

    return repo.dialogs.where((d) {
      if (_selectedFolderId == -1) {
        if (!d.archived) return false;
      } else if (activeFolder != null) {
        if (!activeFolder.matches(d)) return false;
      } else {
        if (d.archived) return false;
      }

      if (_unreadOnly && d.unreadCount == 0) return false;

      if (q.isEmpty) return true;
      return d.title.toLowerCase().contains(q) ||
          (d.username?.toLowerCase().contains(q) ?? false) ||
          d.lastMessageText.toLowerCase().contains(q);
    }).toList();
  }

  int _unreadCountForFolder(TeleFastRepository repo, ChatFolder? folder) {
    var total = 0;
    for (final d in repo.dialogs) {
      final matches = folder == null ? !d.archived : folder.matches(d);
      if (matches && d.unreadCount > 0 && !d.muted) {
        total += d.unreadCount;
      }
    }
    return total;
  }

  String _formatTime(int unixSecs, bool use24h) {
    if (unixSecs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(unixSecs * 1000);
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      if (use24h) {
        final hh = dt.hour.toString().padLeft(2, '0');
        final mm = dt.minute.toString().padLeft(2, '0');
        return '$hh:$mm';
      }
      final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final mm = dt.minute.toString().padLeft(2, '0');
      final suffix = dt.hour >= 12 ? 'PM' : 'AM';
      return '$h:$mm $suffix';
    }
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${dt.day} ${months[dt.month - 1]}';
  }

  void _openChat(DialogSummary dialog) {
    if (dialog.isForum) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ForumTopicsScreen(
            repository: widget.repository,
            dialog: dialog,
          ),
        ),
      );
      return;
    }
    widget.repository.selectChat(dialog.peerId);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ConversationScreen(
          repository: widget.repository,
          chatId: dialog.peerId,
        ),
      ),
    );
  }

  void _showChatContextMenu(DialogSummary d) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                d.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
              ),
              title: Text(d.pinned ? 'Unpin chat' : 'Pin to top'),
              onTap: () {
                Navigator.pop(ctx);
                widget.repository.togglePinDialog(d.peerId, !d.pinned);
              },
            ),
            ListTile(
              leading: Icon(
                d.muted ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
              ),
              title: Text(d.muted ? 'Unmute notifications' : 'Mute notifications'),
              onTap: () {
                Navigator.pop(ctx);
                widget.repository.toggleMuteDialog(d.peerId, !d.muted);
              },
            ),
            ListTile(
              leading: Icon(
                d.archived ? Icons.unarchive_rounded : Icons.archive_rounded,
              ),
              title: Text(d.archived ? 'Unarchive chat' : 'Archive chat'),
              onTap: () {
                Navigator.pop(ctx);
                widget.repository.toggleArchiveDialog(d.peerId, !d.archived);
              },
            ),
            if (d.unreadCount > 0)
              ListTile(
                leading: const Icon(Icons.done_all_rounded),
                title: const Text('Mark as read'),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.repository.markAsRead(d.peerId);
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    final filtered = _filteredDialogs(repo);
    final archivedCount = repo.dialogs.where((d) => d.archived).length;
    final compact = repo.settings.compactChatList;
    final use24h = repo.settings.use24hTime;
    final showBadges = repo.settings.showUnreadBadges;

    return Scaffold(
      drawer: _buildDrawer(context, repo, colors),
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Search chats...',
                  border: InputBorder.none,
                ),
                onChanged: (v) => setState(() => _query = v),
              )
            : Text(
                _selectedFolderId == -1 ? 'Archived Chats' : 'TeleFast',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
        actions: [
          if (_selectedFolderId == -1)
            IconButton(
              tooltip: 'Back to All chats',
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => setState(() => _selectedFolderId = null),
            ),
          IconButton(
            tooltip: _unreadOnly ? 'Show all' : 'Filter unread',
            icon: Icon(
              _unreadOnly
                  ? Icons.mark_chat_unread_rounded
                  : Icons.mark_chat_unread_outlined,
              color: _unreadOnly ? theme.colorScheme.primary : null,
            ),
            onPressed: () => setState(() => _unreadOnly = !_unreadOnly),
          ),
          IconButton(
            icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
            onPressed: () {
              setState(() {
                _searching = !_searching;
                if (!_searching) {
                  _query = '';
                  _searchController.clear();
                }
              });
            },
          ),
        ],
      ),
      body: Column(
        children: [
          if (repo.folders.isNotEmpty || archivedCount > 0)
            _buildFolderTabs(repo, colors, archivedCount, showBadges),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (repo.dialogs.isEmpty) ...[
                          const CircularProgressIndicator(strokeWidth: 2.5),
                          const SizedBox(height: 14),
                          Text(
                            'Syncing chats via MTProto...',
                            style: TextStyle(color: colors.secondaryText),
                          ),
                        ] else ...[
                          Icon(
                            Icons.chat_bubble_outline_rounded,
                            size: 44,
                            color: colors.secondaryText,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'No chats match your filter',
                            style: TextStyle(color: colors.secondaryText),
                          ),
                        ],
                      ],
                    ),
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      indent: compact ? 68 : 78,
                      color: colors.subtleBorder.withValues(alpha: 0.6),
                    ),
                    itemBuilder: (context, index) {
                      final d = filtered[index];
                      repo.requestAvatarIfNeeded(d.peerId, d.avatarPath);
                      return _DialogRow(
                        dialog: d,
                        compact: compact,
                        showUnreadBadge: showBadges,
                        timeText: _formatTime(d.lastMessageDate, use24h),
                        colors: colors,
                        onTap: () => _openChat(d),
                        onLongPress: () => _showChatContextMenu(d),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'New Message (Contacts)',
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ContactsScreen(repository: repo),
            ),
          );
        },
        child: const Icon(Icons.edit_rounded),
      ),
    );
  }

  Widget _buildFolderTabs(
    TeleFastRepository repo,
    TeleFastColors colors,
    int archivedCount,
    bool showBadges,
  ) {
    final theme = Theme.of(context);
    final allUnread = showBadges ? _unreadCountForFolder(repo, null) : 0;

    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: colors.subtleBorder)),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        children: [
          _FolderChip(
            label: 'All',
            unreadCount: allUnread,
            selected: _selectedFolderId == null,
            onTap: () => setState(() => _selectedFolderId = null),
          ),
          for (final folder in repo.folders)
            _FolderChip(
              label: folder.emoticon != null && folder.emoticon!.isNotEmpty
                  ? '${folder.emoticon} ${folder.title}'
                  : folder.title,
              unreadCount: showBadges ? _unreadCountForFolder(repo, folder) : 0,
              selected: _selectedFolderId == folder.id,
              onTap: () => setState(() => _selectedFolderId = folder.id),
            ),
          if (archivedCount > 0)
            _FolderChip(
              label: 'Archive ($archivedCount)',
              unreadCount: 0,
              selected: _selectedFolderId == -1,
              onTap: () => setState(() => _selectedFolderId = -1),
            ),
        ],
      ),
    );
  }

  Widget _buildDrawer(
    BuildContext context,
    TeleFastRepository repo,
    TeleFastColors colors,
  ) {
    final theme = Theme.of(context);
    final acc = repo.account;
    final isDark = theme.brightness == Brightness.dark;

    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 20, 14, 16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border(bottom: BorderSide(color: colors.subtleBorder)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      GestureDetector(
                        onTap: () {
                          Navigator.pop(context);
                          showMyProfileSheet(context, repo);
                        },
                        child: AvatarView(
                          peerId: acc?.id ?? 0,
                          title: acc?.displayName ?? 'TeleFast',
                          avatarPath: acc?.avatarPath,
                          radius: 29,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Toggle Night Mode',
                        icon: Icon(
                          isDark
                              ? Icons.light_mode_rounded
                              : Icons.dark_mode_rounded,
                        ),
                        onPressed: () {
                          repo.setThemeMode(
                            isDark
                                ? TeleFastThemeMode.light
                                : TeleFastThemeMode.zapFastDark,
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: () => setState(
                      () => _drawerAccountExpanded = !_drawerAccountExpanded,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                acc?.displayName ?? 'TeleFast Account',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (acc?.username != null &&
                                  acc!.username!.isNotEmpty)
                                Text(
                                  '@${acc.username}',
                                  style: TextStyle(
                                    color: colors.secondaryText,
                                    fontSize: 13,
                                  ),
                                )
                              else if (acc?.phone != null &&
                                  acc!.phone!.isNotEmpty)
                                Text(
                                  '+${acc.phone}',
                                  style: TextStyle(
                                    color: colors.secondaryText,
                                    fontSize: 13,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Icon(
                          _drawerAccountExpanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          color: colors.secondaryText,
                        ),
                      ],
                    ),
                  ),
                  if (_drawerAccountExpanded && acc != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: theme.scaffoldBackgroundColor,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.verified_user_rounded,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'ID ${acc.id} · MTProto active',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.secondaryText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 6),
                children: [
                  ListTile(
                    leading: const Icon(Icons.account_circle_outlined),
                    title: const Text('My Profile'),
                    onTap: () {
                      Navigator.pop(context);
                      showMyProfileSheet(context, repo);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.group_add_outlined),
                    title: const Text('New Group'),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => NewGroupScreen(repository: repo),
                        ),
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.campaign_outlined),
                    title: const Text('New Channel'),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => NewChannelScreen(repository: repo),
                        ),
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.person_outline_rounded),
                    title: const Text('Contacts'),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ContactsScreen(repository: repo),
                        ),
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.call_outlined),
                    title: const Text('Calls'),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CallsScreen(repository: repo),
                        ),
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.bookmark_border_rounded),
                    title: const Text('Saved Messages'),
                    onTap: () {
                      Navigator.pop(context);
                      if (acc != null) {
                        final saved = repo.dialogById(acc.id);
                        if (saved != null) _openChat(saved);
                      }
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.archive_outlined),
                    title: const Text('Archived Chats'),
                    onTap: () {
                      Navigator.pop(context);
                      setState(() => _selectedFolderId = -1);
                    },
                  ),
                  const Divider(height: 16),
                  ListTile(
                    leading: const Icon(Icons.settings_outlined),
                    title: const Text('Settings'),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SettingsScreen(repository: repo),
                        ),
                      );
                    },
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.dark_mode_outlined),
                    title: const Text('Night Mode'),
                    value: isDark,
                    onChanged: (v) {
                      repo.setThemeMode(
                        v
                            ? TeleFastThemeMode.zapFastDark
                            : TeleFastThemeMode.light,
                      );
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'TeleFast Mobile v${repo.coreVersion} · Rust MTProto Core',
                style: TextStyle(color: colors.secondaryText, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FolderChip extends StatelessWidget {
  const _FolderChip({
    required this.label,
    required this.unreadCount,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int unreadCount;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: selected
                ? theme.colorScheme.primary
                : theme.colorScheme.primary.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(16),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? theme.colorScheme.onPrimary
                      : theme.colorScheme.onSurface,
                ),
              ),
              if (unreadCount > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? theme.colorScheme.onPrimary.withValues(alpha: 0.22)
                        : theme.colorScheme.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    unreadCount > 99 ? '99+' : '$unreadCount',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onPrimary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DialogRow extends StatelessWidget {
  const _DialogRow({
    required this.dialog,
    required this.compact,
    required this.showUnreadBadge,
    required this.timeText,
    required this.colors,
    required this.onTap,
    required this.onLongPress,
  });

  final DialogSummary dialog;
  final bool compact;
  final bool showUnreadBadge;
  final String timeText;
  final TeleFastColors colors;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: compact ? 7 : 10,
        ),
        child: Row(
          children: [
            AvatarView(
              peerId: dialog.peerId,
              title: dialog.title,
              avatarPath: dialog.avatarPath,
              radius: compact ? 22 : 26,
              online: dialog.online,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (dialog.isForum)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Icon(
                            Icons.forum_rounded,
                            size: 15,
                            color: theme.colorScheme.primary,
                          ),
                        )
                      else if (dialog.peerKind == PeerKind.group)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Icon(
                            Icons.group_rounded,
                            size: 16,
                            color: colors.secondaryText,
                          ),
                        )
                      else if (dialog.peerKind == PeerKind.channel)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Icon(
                            Icons.campaign_rounded,
                            size: 16,
                            color: colors.secondaryText,
                          ),
                        ),
                      Expanded(
                        child: Text(
                          dialog.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: compact ? 14.5 : 15.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (dialog.isVerified)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Icon(
                            Icons.verified_rounded,
                            size: 15,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      if (dialog.muted)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Icon(
                            Icons.volume_off_rounded,
                            size: 14,
                            color: colors.secondaryText,
                          ),
                        ),
                      const SizedBox(width: 6),
                      Text(
                        timeText,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.secondaryText,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: compact ? 2 : 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          dialog.lastMessageText.isEmpty
                              ? 'No messages yet'
                              : dialog.lastMessageText.replaceAll('\n', ' '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: compact ? 12.8 : 13.5,
                            color: colors.secondaryText,
                          ),
                        ),
                      ),
                      if (dialog.pinned)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Icon(
                            Icons.push_pin_rounded,
                            size: 15,
                            color: colors.secondaryText,
                          ),
                        ),
                      if (showUnreadBadge && dialog.unreadCount > 0)
                        Container(
                          margin: const EdgeInsets.only(left: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: dialog.muted
                                ? colors.secondaryText.withValues(alpha: 0.45)
                                : theme.colorScheme.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            dialog.unreadCount > 999
                                ? '999+'
                                : '${dialog.unreadCount}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: dialog.muted
                                  ? Colors.white
                                  : theme.colorScheme.onPrimary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
