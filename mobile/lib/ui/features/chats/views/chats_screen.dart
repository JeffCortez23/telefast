import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/liquid_glass.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';
import '../../camera/views/in_app_camera_screen.dart';
import '../../conversation/views/conversation_screen.dart';
import '../../secret/views/secret_chat_screen.dart';
import 'drawer_modals.dart';
import 'forum_topics_screen.dart';
import 'global_search_screen.dart';
import 'stories_widgets.dart';

/// Authentic TeleFast Mobile Chats screen matching modern Telegram Android/iOS Liquid Glass:
/// - Left-aligned bold `TeleFast` title + right `⋮` quick menu (`Dark Mode`, `Archived`, `Contacts`, `Calls`, `New Group`, `Saved Messages`).
/// - Full-width `Search Chats` pill opening the multi-tab Global Search (`Chats | Channels | Media | Links | Files | Music | Voice`).
/// - Folder tabs with unread badges + floating circular blue Compose FAB above the bottom Liquid Glass tab bar.
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({
    super.key,
    required this.repository,
    this.onSwitchToContacts,
    this.onOpenCalls,
  });

  final TeleFastRepository repository;
  final VoidCallback? onSwitchToContacts;
  final VoidCallback? onOpenCalls;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  final _searchController = TextEditingController();
  bool _unreadOnly = false;
  bool _editMode = false;
  final String _query = '';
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
    final ignoreMuted = repo.tweaks.ignoreMutedCount;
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

  Future<void> _openQuickCamera() async {
    final result = await InAppCameraScreen.open(context);
    if (result == null || !mounted) return;
    final repo = widget.repository;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final targets = repo.dialogs.where((d) => !d.archived).toList();
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          minChildSize: 0.35,
          maxChildSize: 0.9,
          builder: (_, scrollCtrl) => Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Send to...',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  controller: scrollCtrl,
                  itemCount: targets.length,
                  itemBuilder: (_, i) {
                    final d = targets[i];
                    return ListTile(
                      leading: AvatarView(
                        peerId: d.peerId,
                        title: d.title,
                        avatarPath: d.avatarPath,
                        radius: 21,
                      ),
                      title: Text(d.title),
                      onTap: () {
                        Navigator.pop(ctx);
                        if (result.isVideo) {
                          repo.sendVideoNote(
                            d.peerId,
                            result.path,
                            durationSecs: result.durationSecs < 1
                                ? 1
                                : result.durationSecs,
                            roundMessage: result.roundMessage,
                            caption:
                                result.roundMessage ? '' : result.caption,
                          );
                        } else {
                          repo.sendAttachment(
                            d.peerId,
                            result.path,
                            caption: result.caption,
                          );
                        }
                        _openChat(d);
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
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SecretChatsListScreen(repository: repo),
                ),
              );
            },
            child: const Text('Secret Chats (E2EE) 🔒'),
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
        message: widget.repository.tweaks.showIds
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
    final glass = repo.tweaks.transparentBars;
    final filtered = _filteredDialogs(repo);
    final archivedDialogs = repo.dialogs.where((d) => d.archived).toList();
    final compact = repo.settings.compactChatList;
    final use24h = repo.settings.use24hTime;
    final showBadges = repo.settings.showUnreadBadges;
    final showFolders = repo.tweaks.showFoldersOnTop &&
        repo.folders.isNotEmpty &&
        _selectedFolderId != -1;
    final showStories = _selectedFolderId == null &&
        _query.isEmpty &&
        !_unreadOnly &&
        repo.stories.isNotEmpty;
    final showSecretRow = _selectedFolderId == null &&
        _query.isEmpty &&
        !_unreadOnly &&
        repo.secretChats.isNotEmpty;
    final showArchiveBanner = _selectedFolderId == null &&
        _query.isEmpty &&
        !_unreadOnly &&
        archivedDialogs.isNotEmpty;
    final leadingItems = (showStories ? 1 : 0) +
        (showSecretRow ? 1 : 0) +
        (showArchiveBanner ? 1 : 0);

    final topInset = MediaQuery.of(context).padding.top;
    final headerHeight = topInset + 102 + (showFolders ? 48 : 0);

    return Scaffold(
      body: Stack(
        children: [
          // Full-bleed scrolling chat list gliding behind Liquid Glass header & tab bar
          if (filtered.isEmpty && !showArchiveBanner && !showStories)
            Center(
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
          else
            ListView.separated(
              scrollCacheExtent: const ScrollCacheExtent.pixels(650),
              padding: EdgeInsets.fromLTRB(
                0,
                headerHeight,
                0,
                MediaQuery.of(context).padding.bottom + 90,
              ),
              itemCount: filtered.length + leadingItems,
              separatorBuilder: (_, idx) {
                if (showStories && idx == 0) {
                  return Divider(
                    height: 0.5,
                    color: colors.subtleBorder.withValues(alpha: 0.35),
                  );
                }
                return Divider(
                  height: 0.5,
                  indent: compact ? 70 : 80,
                  color: colors.subtleBorder.withValues(alpha: 0.35),
                );
              },
              itemBuilder: (context, index) {
                if (showStories && index == 0) {
                  return StoriesStrip(
                    stories: repo.stories,
                    onTapStory: (peerIdx) {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => InAppStoryViewer(
                            repository: repo,
                            initialPeerIndex: peerIdx,
                          ),
                        ),
                      );
                    },
                  );
                }
                final adjIndex = index - (showStories ? 1 : 0);
                if (showSecretRow && adjIndex == 0) {
                  return InkWell(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              SecretChatsListScreen(repository: repo),
                        ),
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: const Color(0xFF34C759)
                                  .withValues(alpha: 0.16),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              CupertinoIcons.lock_shield_fill,
                              color: Color(0xFF34C759),
                              size: 23,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Secret Chats (E2EE)',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF34C759),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${repo.secretChats.length} end-to-end encrypted chat(s)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: colors.secondaryText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            CupertinoIcons.chevron_forward,
                            size: 16,
                            color: colors.secondaryText,
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final archIndex = adjIndex - (showSecretRow ? 1 : 0);
                if (showArchiveBanner && archIndex == 0) {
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
                final d = filtered[index - leadingItems];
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

                if (_editMode) return RepaintBoundary(child: row);

                return RepaintBoundary(
                  child: Dismissible(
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
                ),
                );
              },
            ),

          // Subtle top luminance scrim so floating Liquid Glass header pops effortlessly
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: headerHeight + 12,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      theme.scaffoldBackgroundColor.withValues(alpha: 0.88),
                      theme.scaffoldBackgroundColor.withValues(alpha: 0.48),
                      theme.scaffoldBackgroundColor.withValues(alpha: 0.0),
                    ],
                    stops: const [0.0, 0.72, 1.0],
                  ),
                ),
              ),
            ),
          ),

          // Floating iOS 26 Liquid Glass Header + Search Capsule + Folder Pills
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (_selectedFolderId == -1)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              LiquidGlassButton(
                                enabled: glass,
                                height: 38,
                                minWidth: 38,
                                padding: EdgeInsets.zero,
                                onTap: () =>
                                    setState(() => _selectedFolderId = null),
                                child: Icon(
                                  CupertinoIcons.back,
                                  size: 19,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Text(
                                'Archived Chats',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ],
                          )
                        else if (_editMode)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              LiquidGlassButton(
                                enabled: glass,
                                height: 36,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                onTap: () {
                                  setState(() {
                                    _editMode = false;
                                    _selectedForEdit.clear();
                                  });
                                },
                                child: Text(
                                  'Done',
                                  style: TextStyle(
                                    color: theme.colorScheme.primary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                '${_selectedForEdit.length} Selected',
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          )
                        else
                          const Padding(
                            padding: EdgeInsets.only(left: 4),
                            child: Text(
                              'TeleFast',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                              ),
                            ),
                          ),
                        if (_editMode && _selectedForEdit.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              LiquidGlassButton(
                                enabled: glass,
                                height: 36,
                                minWidth: 36,
                                padding: EdgeInsets.zero,
                                onTap: () {
                                  for (final id in _selectedForEdit) {
                                    repo.markAsRead(id);
                                  }
                                  setState(() {
                                    _editMode = false;
                                    _selectedForEdit.clear();
                                  });
                                },
                                child: Icon(
                                  CupertinoIcons.checkmark_alt,
                                  color: theme.colorScheme.primary,
                                  size: 19,
                                ),
                              ),
                              const SizedBox(width: 8),
                              LiquidGlassButton(
                                enabled: glass,
                                height: 36,
                                minWidth: 36,
                                padding: EdgeInsets.zero,
                                onTap: () {
                                  for (final id in _selectedForEdit) {
                                    repo.toggleArchiveDialog(id, true);
                                  }
                                  setState(() {
                                    _editMode = false;
                                    _selectedForEdit.clear();
                                  });
                                },
                                child: Icon(
                                  CupertinoIcons.archivebox,
                                  color: theme.colorScheme.primary,
                                  size: 18,
                                ),
                              ),
                            ],
                          )
                        else
                          PopupMenuButton<String>(
                            tooltip: 'Menu',
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                            color: colors.iosCardBg,
                            icon: Icon(
                              CupertinoIcons.ellipsis_vertical,
                              color: theme.colorScheme.onSurface,
                              size: 21,
                            ),
                            onSelected: (value) {
                              switch (value) {
                                case 'theme':
                                  final next =
                                      theme.brightness == Brightness.dark
                                          ? TeleFastThemeMode.light
                                          : TeleFastThemeMode.iosOled;
                                  repo.setThemeMode(next);
                                case 'archived':
                                  setState(() => _selectedFolderId = -1);
                                case 'contacts':
                                  widget.onSwitchToContacts?.call();
                                case 'calls':
                                  widget.onOpenCalls?.call();
                                case 'group':
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          NewGroupScreen(repository: repo),
                                    ),
                                  );
                                case 'saved':
                                  if (repo.account != null) {
                                    final saved =
                                        repo.dialogById(repo.account!.id);
                                    if (saved != null) _openChat(saved);
                                  }
                                case 'unread':
                                  setState(() => _unreadOnly = !_unreadOnly);
                                case 'edit':
                                  setState(() {
                                    _editMode = true;
                                    _selectedForEdit.clear();
                                  });
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'theme',
                                child: Row(
                                  children: [
                                    Icon(
                                      theme.brightness == Brightness.dark
                                          ? CupertinoIcons.sun_max
                                          : CupertinoIcons.moon,
                                      size: 19,
                                    ),
                                    const SizedBox(width: 12),
                                    Text(
                                      theme.brightness == Brightness.dark
                                          ? 'Light Mode'
                                          : 'Night Mode',
                                    ),
                                  ],
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'archived',
                                child: Row(
                                  children: [
                                    Icon(CupertinoIcons.archivebox, size: 19),
                                    SizedBox(width: 12),
                                    Text('Archived Chats'),
                                  ],
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'contacts',
                                child: Row(
                                  children: [
                                    Icon(CupertinoIcons.person_2, size: 19),
                                    SizedBox(width: 12),
                                    Text('Contacts'),
                                  ],
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'calls',
                                child: Row(
                                  children: [
                                    Icon(CupertinoIcons.phone, size: 19),
                                    SizedBox(width: 12),
                                    Text('Calls'),
                                  ],
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'group',
                                child: Row(
                                  children: [
                                    Icon(CupertinoIcons.group, size: 19),
                                    SizedBox(width: 12),
                                    Text('New Group'),
                                  ],
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'saved',
                                child: Row(
                                  children: [
                                    Icon(CupertinoIcons.bookmark, size: 19),
                                    SizedBox(width: 12),
                                    Text('Saved Messages'),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'unread',
                                child: Row(
                                  children: [
                                    Icon(
                                      _unreadOnly
                                          ? CupertinoIcons
                                              .checkmark_circle_fill
                                          : CupertinoIcons
                                              .line_horizontal_3_decrease,
                                      size: 19,
                                    ),
                                    const SizedBox(width: 12),
                                    Text(
                                      _unreadOnly
                                          ? 'Show All Chats'
                                          : 'Unread Only',
                                    ),
                                  ],
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'edit',
                                child: Row(
                                  children: [
                                    Icon(CupertinoIcons.checkmark_circle,
                                        size: 19),
                                    SizedBox(width: 12),
                                    Text('Select Chats'),
                                  ],
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Full-width "Search Chats" Pill (opens Multi-Tab Global Search!)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: GestureDetector(
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                GlobalSearchScreen(repository: repo),
                          ),
                        );
                      },
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: colors.iosSearchFill,
                          borderRadius: BorderRadius.circular(19),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              CupertinoIcons.search,
                              size: 16.5,
                              color: colors.secondaryText,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Search Chats',
                              style: TextStyle(
                                color: colors.secondaryText,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Floating Rounded Folder Pill Strip (matches reference `#01/#13`)
                  if (showFolders) ...[
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: LiquidGlassSurface(
                        enabled: glass,
                        elevated: false,
                        borderRadius: BorderRadius.circular(20),
                        padding: const EdgeInsets.all(3),
                        child: SizedBox(
                          height: 34,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              if (!repo.tweaks.hideAllChatsFolder)
                                _IosFolderTextTab(
                                  label: 'All',
                                  unreadCount: 0,
                                  selected: _selectedFolderId == null,
                                  onTap: () =>
                                      setState(() => _selectedFolderId = null),
                                ),
                              for (final folder in repo.folders)
                                _IosFolderTextTab(
                                  label: _folderLabel(folder),
                                  unreadCount: showBadges
                                      ? _unreadCountForFolder(repo, folder)
                                      : 0,
                                  selected: _selectedFolderId == folder.id,
                                  onTap: () => setState(
                                    () => _selectedFolderId = folder.id,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Stacked Circular Camera + Blue Compose FAB tucked cleanly above Bottom Tab Bar (`#01`)
          if (!_editMode)
            Positioned(
              right: 16,
              bottom: MediaQuery.of(context).padding.bottom + 14,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LiquidGlassButton(
                    enabled: glass,
                    height: 42,
                    minWidth: 42,
                    padding: EdgeInsets.zero,
                    onTap: _openQuickCamera,
                    child: Icon(
                      CupertinoIcons.camera,
                      size: 19.5,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: 54,
                    height: 54,
                    child: FloatingActionButton(
                      heroTag: 'chats_compose_fab',
                      elevation: 4,
                      backgroundColor: theme.colorScheme.primary,
                      foregroundColor: theme.colorScheme.onPrimary,
                      shape: const CircleBorder(),
                      onPressed: _showComposeSheet,
                      child: const Icon(
                        CupertinoIcons.chat_bubble_text_fill,
                        size: 24,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

String _folderLabel(ChatFolder folder) {
  final emo = folder.emoticon?.trim() ?? '';
  final title = folder.title.trim();
  if (emo.isEmpty) return title;
  if (title.isEmpty) return emo;
  if (title.contains(emo)) return title;
  return '$emo $title';
}

class _IosFolderTextTab extends StatelessWidget {
  const _IosFolderTextTab({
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
    final activeColor = theme.colorScheme.primary;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? activeColor.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(17),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? activeColor : colors.secondaryText,
              ),
            ),
            if (unreadCount > 0) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 1.5,
                ),
                decoration: BoxDecoration(
                  color: activeColor,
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
              backgroundColor: colors.secondaryText.withValues(alpha: 0.24),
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
                          color: colors.secondaryText.withValues(alpha: 0.28),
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
                      if (dialog.pinned && dialog.unreadCount == 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.iosSearchFill,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.pin_fill,
                                size: 11,
                                color: colors.secondaryText,
                              ),
                              if (timeText.isNotEmpty) ...[
                                const SizedBox(width: 3),
                                Text(
                                  timeText,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: colors.secondaryText,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        )
                      else
                        Text(
                          timeText,
                          style: TextStyle(
                            fontSize: 12.5,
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
