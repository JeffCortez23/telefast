import 'dart:async';
import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';
import '../../conversation/views/conversation_screen.dart';
import 'drawer_modals.dart';
import 'forum_topics_screen.dart';

/// Authentic Telegram iOS Chats screen:
/// - Frosted navigation bar (`Edit` · `Chats` · Compose)
/// - Rounded iOS Search bar + Unread quick filter
/// - Telegram iOS Folder underline tabs + Archived Chats row
/// - Swipe-right (Pin / Read) & Swipe-left (Mute / Archive) + Draft indicator
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  final _searchController = TextEditingController();
  bool _unreadOnly = false;
  bool _editMode = false;
  String _query = '';
  int? _selectedFolderId; // null = All, -1 = Archived
  final Set<int> _selectedForEdit = {};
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
    final ignoreMuted = repo.neko.ignoreMutedCount;
    var total = 0;
    for (final d in repo.dialogs) {
      final matches = folder == null ? !d.archived : folder.matches(d);
      if (matches && d.unreadCount > 0 && (!ignoreMuted || !d.muted)) {
        total += 1;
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
    if (_editMode) {
      setState(() {
        if (!_selectedForEdit.add(dialog.peerId)) {
          _selectedForEdit.remove(dialog.peerId);
        }
      });
      return;
    }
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

  void _showComposeSheet() {
    final repo = widget.repository;
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('New Message'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ContactsScreen(repository: repo),
                ),
              );
            },
            child: const Text('New Private Chat (Contacts)'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => NewGroupScreen(repository: repo),
                ),
              );
            },
            child: const Text('New Group'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => NewChannelScreen(repository: repo),
                ),
              );
            },
            child: const Text('New Channel'),
          ),
          if (repo.account != null)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(ctx);
                final saved = repo.dialogById(repo.account!.id);
                if (saved != null) _openChat(saved);
              },
              child: const Text('Saved Messages'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  void _showChatContextMenu(DialogSummary d) {
    HapticFeedback.mediumImpact();
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(d.title),
        message: widget.repository.neko.showIds
            ? Text('Peer ID: ${d.peerId}')
            : null,
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              widget.repository.togglePinDialog(d.peerId, !d.pinned);
            },
            child: Text(d.pinned ? 'Unpin' : 'Pin'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              widget.repository.toggleMuteDialog(d.peerId, !d.muted);
            },
            child: Text(d.muted ? 'Unmute' : 'Mute'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              widget.repository.toggleArchiveDialog(d.peerId, !d.archived);
            },
            child: Text(d.archived ? 'Unarchive' : 'Archive'),
          ),
          if (d.unreadCount > 0)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(ctx);
                widget.repository.markAsRead(d.peerId);
              },
              child: const Text('Mark as Read'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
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
    final archivedDialogs = repo.dialogs.where((d) => d.archived).toList();
    final compact = repo.settings.compactChatList;
    final use24h = repo.settings.use24hTime;
    final showBadges = repo.settings.showUnreadBadges;
    final showArchiveBanner = _selectedFolderId == null &&
        _query.isEmpty &&
        !_unreadOnly &&
        archivedDialogs.isNotEmpty;

    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(48),
        child: ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: repo.neko.transparentBars ? 22 : 0,
              sigmaY: repo.neko.transparentBars ? 22 : 0,
            ),
            child: AppBar(
              toolbarHeight: 48,
              backgroundColor: repo.neko.transparentBars
                  ? colors.iosBarBg
                  : theme.colorScheme.surface,
              leadingWidth: 78,
              leading: _selectedFolderId == -1
                  ? TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.only(left: 6),
                      ),
                      icon: Icon(
                        CupertinoIcons.back,
                        size: 20,
                        color: theme.colorScheme.primary,
                      ),
                      label: Text(
                        'Chats',
                        style: TextStyle(
                          color: theme.colorScheme.primary,
                          fontSize: 15,
                        ),
                      ),
                      onPressed: () => setState(() => _selectedFolderId = null),
                    )
                  : TextButton(
                      onPressed: () {
                        setState(() {
                          _editMode = !_editMode;
                          _selectedForEdit.clear();
                        });
                      },
                      child: Text(
                        _editMode ? 'Done' : 'Edit',
                        style: TextStyle(
                          color: theme.colorScheme.primary,
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
              title: Text(
                _selectedFolderId == -1
                    ? 'Archived Chats'
                    : _editMode && _selectedForEdit.isNotEmpty
                        ? '${_selectedForEdit.length} Selected'
                        : 'Chats',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              actions: [
                if (_editMode && _selectedForEdit.isNotEmpty) ...[
                  IconButton(
                    tooltip: 'Mark selected as read',
                    icon: Icon(
                      CupertinoIcons.checkmark_alt_circle,
                      color: theme.colorScheme.primary,
                    ),
                    onPressed: () {
                      for (final id in _selectedForEdit) {
                        repo.markAsRead(id);
                      }
                      setState(() {
                        _editMode = false;
                        _selectedForEdit.clear();
                      });
                    },
                  ),
                  IconButton(
                    tooltip: 'Archive selected',
                    icon: Icon(
                      CupertinoIcons.archivebox,
                      color: theme.colorScheme.primary,
                    ),
                    onPressed: () {
                      for (final id in _selectedForEdit) {
                        repo.toggleArchiveDialog(id, true);
                      }
                      setState(() {
                        _editMode = false;
                        _selectedForEdit.clear();
                      });
                    },
                  ),
                ] else
                  IconButton(
                    tooltip: 'New Message',
                    icon: Icon(
                      CupertinoIcons.square_pencil,
                      color: theme.colorScheme.primary,
                      size: 22,
                    ),
                    onPressed: _showComposeSheet,
                  ),
              ],
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          // Telegram iOS Search bar + Unread quick pill
          Container(
            color: theme.scaffoldBackgroundColor,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    height: 36,
                    decoration: BoxDecoration(
                      color: colors.iosSearchFill,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: TextField(
                      controller: _searchController,
                      onChanged: (v) => setState(() => _query = v),
                      style: const TextStyle(fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'Search for messages or users',
                        hintStyle: TextStyle(
                          color: colors.secondaryText,
                          fontSize: 14.5,
                        ),
                        prefixIcon: Icon(
                          CupertinoIcons.search,
                          size: 18,
                          color: colors.secondaryText,
                        ),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 34,
                        ),
                        suffixIcon: _query.isNotEmpty
                            ? IconButton(
                                padding: EdgeInsets.zero,
                                icon: Icon(
                                  CupertinoIcons.clear_circled_solid,
                                  size: 17,
                                  color: colors.secondaryText,
                                ),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _query = '');
                                },
                              )
                            : null,
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() => _unreadOnly = !_unreadOnly),
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: _unreadOnly
                          ? theme.colorScheme.primary
                          : colors.iosSearchFill,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      CupertinoIcons.line_horizontal_3_decrease,
                      size: 18,
                      color: _unreadOnly
                          ? theme.colorScheme.onPrimary
                          : colors.secondaryText,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Telegram iOS Folder Underline Tabs
          if (repo.neko.showFoldersOnTop && repo.folders.isNotEmpty && _selectedFolderId != -1)
            _buildIosFolderTabs(repo, colors, showBadges),

          // Virtualized Chat List
          Expanded(
            child: filtered.isEmpty && !showArchiveBanner
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (repo.dialogs.isEmpty) ...[
                          const CupertinoActivityIndicator(radius: 14),
                          const SizedBox(height: 14),
                          Text(
                            'Syncing chats via Rust MTProto...',
                            style: TextStyle(color: colors.secondaryText),
                          ),
                        ] else ...[
                          Icon(
                            CupertinoIcons.chat_bubble_2,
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
                    padding: const EdgeInsets.only(bottom: 84),
                    itemCount: filtered.length + (showArchiveBanner ? 1 : 0),
                    separatorBuilder: (_, _) => Divider(
                      height: 0.5,
                      indent: compact ? 70 : 80,
                      color: colors.subtleBorder.withValues(alpha: 0.65),
                    ),
                    itemBuilder: (context, index) {
                      if (showArchiveBanner && index == 0) {
                        return _ArchivedRow(
                          count: archivedDialogs.length,
                          preview: archivedDialogs
                              .take(3)
                              .map((d) => d.title)
                              .join(', '),
                          colors: colors,
                          onTap: () => setState(() => _selectedFolderId = -1),
                        );
                      }
                      final d = filtered[index - (showArchiveBanner ? 1 : 0)];
                      repo.requestAvatarIfNeeded(d.peerId, d.avatarPath);
                      final draft = repo.draftFor(d.peerId);

                      final row = _IosDialogRow(
                        dialog: d,
                        draft: draft,
                        compact: compact,
                        showUnreadBadge: showBadges,
                        editMode: _editMode,
                        selectedForEdit: _selectedForEdit.contains(d.peerId),
                        timeText: _formatTime(d.lastMessageDate, use24h),
                        colors: colors,
                        onTap: () => _openChat(d),
                        onLongPress: () => _showChatContextMenu(d),
                      );

                      if (_editMode) return row;

                      // Authentic Telegram iOS Swipe Actions (right = Pin/Read, left = Mute/Archive)
                      return Dismissible(
                        key: ValueKey('chat-${d.peerId}'),
                        background: Container(
                          color: const Color(0xFF007AFF),
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.only(left: 22),
                          child: Row(
                            children: [
                              Icon(
                                d.unreadCount > 0
                                    ? CupertinoIcons.chat_bubble_fill
                                    : (d.pinned
                                        ? CupertinoIcons.pin_slash_fill
                                        : CupertinoIcons.pin_fill),
                                color: Colors.white,
                                size: 22,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                d.unreadCount > 0
                                    ? 'Read'
                                    : (d.pinned ? 'Unpin' : 'Pin'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        secondaryBackground: Container(
                          color: d.archived
                              ? const Color(0xFF34C759)
                              : const Color(0xFFFF9500),
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 22),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                d.archived ? 'Unarchive' : 'Mute',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                d.archived
                                    ? CupertinoIcons.tray_arrow_up_fill
                                    : (d.muted
                                        ? CupertinoIcons.bell_fill
                                        : CupertinoIcons.bell_slash_fill),
                                color: Colors.white,
                                size: 22,
                              ),
                            ],
                          ),
                        ),
                        confirmDismiss: (dir) async {
                          HapticFeedback.lightImpact();
                          if (dir == DismissDirection.startToEnd) {
                            if (d.unreadCount > 0) {
                              repo.markAsRead(d.peerId);
                            } else {
                              repo.togglePinDialog(d.peerId, !d.pinned);
                            }
                          } else {
                            if (d.archived) {
                              repo.toggleArchiveDialog(d.peerId, false);
                            } else {
                              repo.toggleMuteDialog(d.peerId, !d.muted);
                            }
                          }
                          return false;
                        },
                        child: row,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildIosFolderTabs(
    TeleFastRepository repo,
    TeleFastColors colors,
    bool showBadges,
  ) {
    final allUnread = showBadges ? _unreadCountForFolder(repo, null) : 0;

    return Container(
      height: 40,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: colors.subtleBorder.withValues(alpha: 0.7),
            width: 0.5,
          ),
        ),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        children: [
          _IosFolderTab(
            label: 'All Chats',
            unreadCount: allUnread,
            selected: _selectedFolderId == null,
            onTap: () => setState(() => _selectedFolderId = null),
          ),
          for (final folder in repo.folders)
            _IosFolderTab(
              label: folder.emoticon != null && folder.emoticon!.isNotEmpty
                  ? '${folder.emoticon} ${folder.title}'
                  : folder.title,
              unreadCount: showBadges ? _unreadCountForFolder(repo, folder) : 0,
              selected: _selectedFolderId == folder.id,
              onTap: () => setState(() => _selectedFolderId = folder.id),
            ),
        ],
      ),
    );
  }
}

class _IosFolderTab extends StatelessWidget {
  const _IosFolderTab({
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
    final colors = theme.extension<TeleFastColors>()!;
    final textColor = selected ? theme.colorScheme.primary : colors.secondaryText;

    return InkWell(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? theme.colorScheme.primary : Colors.transparent,
              width: 2.5,
            ),
          ),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: textColor,
              ),
            ),
            if (unreadCount > 0) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
                decoration: BoxDecoration(
                  color: selected
                      ? theme.colorScheme.primary
                      : colors.secondaryText.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  unreadCount > 99 ? '99+' : '$unreadCount',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: selected ? theme.colorScheme.onPrimary : Colors.white,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ArchivedRow extends StatelessWidget {
  const _ArchivedRow({
    required this.count,
    required this.preview,
    required this.colors,
    required this.onTap,
  });

  final int count;
  final String preview;
  final TeleFastColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: colors.secondaryText.withValues(alpha: 0.25),
              child: Icon(
                CupertinoIcons.archivebox_fill,
                color: colors.secondaryText,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Archived Chats',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.secondaryText.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$count',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    preview,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, color: colors.secondaryText),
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

class _IosDialogRow extends StatelessWidget {
  const _IosDialogRow({
    required this.dialog,
    required this.draft,
    required this.compact,
    required this.showUnreadBadge,
    required this.editMode,
    required this.selectedForEdit,
    required this.timeText,
    required this.colors,
    required this.onTap,
    required this.onLongPress,
  });

  final DialogSummary dialog;
  final String draft;
  final bool compact;
  final bool showUnreadBadge;
  final bool editMode;
  final bool selectedForEdit;
  final String timeText;
  final TeleFastColors colors;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasDraft = draft.trim().isNotEmpty;

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: compact ? 7 : 9.5,
        ),
        child: Row(
          children: [
            if (editMode)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Icon(
                  selectedForEdit
                      ? CupertinoIcons.check_mark_circled_solid
                      : CupertinoIcons.circle,
                  color: selectedForEdit
                      ? theme.colorScheme.primary
                      : colors.secondaryText,
                  size: 22,
                ),
              ),
            AvatarView(
              peerId: dialog.peerId,
              title: dialog.title,
              avatarPath: dialog.avatarPath,
              radius: compact ? 23 : 27,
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
                            CupertinoIcons.rectangle_stack_fill,
                            size: 14,
                            color: theme.colorScheme.primary,
                          ),
                        )
                      else if (dialog.peerKind == PeerKind.group)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Icon(
                            CupertinoIcons.person_2_fill,
                            size: 14,
                            color: colors.secondaryText,
                          ),
                        )
                      else if (dialog.peerKind == PeerKind.channel)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Icon(
                            CupertinoIcons.speaker_2_fill,
                            size: 13.5,
                            color: colors.secondaryText,
                          ),
                        ),
                      Expanded(
                        child: Text(
                          dialog.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: compact ? 15 : 16,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      if (dialog.isVerified)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Icon(
                            CupertinoIcons.checkmark_seal_fill,
                            size: 15,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      if (dialog.muted)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Icon(
                            CupertinoIcons.speaker_slash_fill,
                            size: 13,
                            color: colors.secondaryText,
                          ),
                        ),
                      const SizedBox(width: 6),
                      Text(
                        timeText,
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.secondaryText,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: compact ? 2 : 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: hasDraft
                            ? Text.rich(
                                TextSpan(
                                  children: [
                                    const TextSpan(
                                      text: 'Draft: ',
                                      style: TextStyle(
                                        color: Color(0xFFFF3B30),
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    TextSpan(
                                      text: draft.replaceAll('\n', ' '),
                                      style: TextStyle(
                                        color: colors.secondaryText,
                                      ),
                                    ),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: compact ? 13.5 : 14.5,
                                ),
                              )
                            : Text(
                                dialog.lastMessageText.isEmpty
                                    ? 'No messages yet'
                                    : dialog.lastMessageText.replaceAll('\n', ' '),
                                maxLines: compact ? 1 : 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: compact ? 13.5 : 14.2,
                                  height: 1.25,
                                  color: colors.secondaryText,
                                ),
                              ),
                      ),
                      if (dialog.pinned && dialog.unreadCount == 0)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Icon(
                            CupertinoIcons.pin_fill,
                            size: 14,
                            color: colors.secondaryText,
                          ),
                        ),
                      if (showUnreadBadge && dialog.unreadCount > 0)
                        Container(
                          margin: const EdgeInsets.only(left: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: dialog.muted
                                ? colors.secondaryText.withValues(alpha: 0.42)
                                : theme.colorScheme.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            dialog.unreadCount > 999
                                ? '999+'
                                : '${dialog.unreadCount}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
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
