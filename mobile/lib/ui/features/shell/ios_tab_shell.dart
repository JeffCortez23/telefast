import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/telefast_repository.dart';
import '../../core/liquid_glass.dart';
import '../../core/theme.dart';
import '../../core/widgets/avatar_view.dart';
import '../calls/views/call_screen.dart';
import '../chats/views/chats_screen.dart';
import '../chats/views/drawer_modals.dart';
import '../conversation/views/conversation_screen.dart';
import '../settings/views/settings_screen.dart';

/// Authentic iOS 26 Liquid Glass 4-tab navigation shell:
/// Contacts · Calls · Chats (with unread badge) · Settings
class IosTabShell extends StatefulWidget {
  const IosTabShell({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<IosTabShell> createState() => _IosTabShellState();
}

class _IosTabShellState extends State<IosTabShell> {
  int _tabIndex = 2; // Start on Chats

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final unread =
        repo.settings.showUnreadBadges ? repo.totalUnreadBadgeCount : 0;
    final glass = repo.tweaks.transparentBars;

    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: _tabIndex,
        children: [
          _IosContactsTab(repository: repo),
          _IosCallsTab(repository: repo),
          ChatsScreen(repository: repo),
          SettingsScreen(repository: repo, embeddedInTab: true),
        ],
      ),
      bottomNavigationBar: LiquidGlassTabBar(
        currentIndex: _tabIndex,
        glassEnabled: glass,
        onTap: (idx) {
          setState(() => _tabIndex = idx);
          if (idx == 0 && repo.contacts.isEmpty && !repo.loadingContacts) {
            repo.loadContacts();
          } else if (idx == 1 && repo.calls.isEmpty && !repo.loadingCalls) {
            repo.loadCallHistory();
          }
        },
        tabs: [
          const LiquidGlassTabSpec(
            icon: CupertinoIcons.person_crop_circle,
            activeIcon: CupertinoIcons.person_crop_circle_fill,
            label: 'Contacts',
          ),
          const LiquidGlassTabSpec(
            icon: CupertinoIcons.phone,
            activeIcon: CupertinoIcons.phone_fill,
            label: 'Calls',
          ),
          LiquidGlassTabSpec(
            icon: CupertinoIcons.chat_bubble_2,
            activeIcon: CupertinoIcons.chat_bubble_2_fill,
            label: 'Chats',
            badgeCount: unread,
          ),
          const LiquidGlassTabSpec(
            icon: CupertinoIcons.settings,
            activeIcon: CupertinoIcons.settings_solid,
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}

class _IosContactsTab extends StatefulWidget {
  const _IosContactsTab({required this.repository});

  final TeleFastRepository repository;

  @override
  State<_IosContactsTab> createState() => _IosContactsTabState();
}

class _IosContactsTabState extends State<_IosContactsTab> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  bool _sortByOnline = true;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    final glass = repo.tweaks.transparentBars;
    final topPad = MediaQuery.of(context).padding.top;

    final q = _query.trim().toLowerCase();
    final list = repo.contacts.where((c) {
      if (q.isEmpty) return true;
      return c.title.toLowerCase().contains(q) ||
          (c.username?.toLowerCase().contains(q) ?? false);
    }).toList();

    if (_sortByOnline) {
      list.sort((a, b) {
        if (a.online != b.online) return a.online ? -1 : 1;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    } else {
      list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    }

    return Scaffold(
      body: Stack(
        children: [
          if (repo.loadingContacts && list.isEmpty)
            const Center(child: CupertinoActivityIndicator(radius: 13))
          else if (list.isEmpty)
            Center(
              child: LiquidGlassButton(
                enabled: glass,
                onTap: repo.loadContacts,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      CupertinoIcons.refresh,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Load Telegram Contacts',
                      style: TextStyle(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ListView.separated(
              padding: EdgeInsets.fromLTRB(0, topPad + 114, 0, 108),
              itemCount: list.length,
              separatorBuilder: (_, _) => Divider(
                height: 0.5,
                indent: 72,
                color: colors.subtleBorder.withValues(alpha: 0.55),
              ),
              itemBuilder: (context, i) {
                final c = list[i];
                repo.requestAvatarIfNeeded(c.peerId, c.avatarPath);
                return ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 2,
                  ),
                  leading: AvatarView(
                    peerId: c.peerId,
                    title: c.title,
                    avatarPath: c.avatarPath,
                    radius: 21,
                    online: c.online,
                  ),
                  title: Text(
                    c.title,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    c.online
                        ? 'online'
                        : (c.username != null && c.username!.isNotEmpty)
                            ? '@${c.username}'
                            : 'last seen recently',
                    style: TextStyle(
                      fontSize: 13,
                      color: c.online
                          ? theme.colorScheme.primary
                          : colors.secondaryText,
                    ),
                  ),
                  onTap: () {
                    repo.selectChat(c.peerId);
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ConversationScreen(
                          repository: repo,
                          chatId: c.peerId,
                        ),
                      ),
                    );
                  },
                );
              },
            ),

          // Floating iOS 26 Liquid Glass Header + Search Capsule
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        LiquidGlassButton(
                          enabled: glass,
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          onTap: () =>
                              setState(() => _sortByOnline = !_sortByOnline),
                          child: Text(
                            _sortByOnline ? 'Online' : 'Name',
                            style: TextStyle(
                              color: theme.colorScheme.primary,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        LiquidGlassSurface(
                          enabled: glass,
                          borderRadius: BorderRadius.circular(20),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 9,
                          ),
                          child: const Text(
                            'Contacts',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        LiquidGlassButton(
                          enabled: glass,
                          height: 40,
                          minWidth: 40,
                          padding: EdgeInsets.zero,
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => NewGroupScreen(repository: repo),
                              ),
                            );
                          },
                          child: Icon(
                            CupertinoIcons.add,
                            color: theme.colorScheme.primary,
                            size: 22,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LiquidGlassSurface(
                      enabled: glass,
                      borderRadius: BorderRadius.circular(20),
                      blurSigma: 22,
                      elevated: false,
                      child: SizedBox(
                        height: 38,
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (v) => setState(() => _query = v),
                          style: const TextStyle(fontSize: 15),
                          decoration: InputDecoration(
                            hintText: 'Search contacts',
                            hintStyle: TextStyle(
                              color: colors.secondaryText,
                              fontSize: 14.5,
                            ),
                            prefixIcon: Icon(
                              CupertinoIcons.search,
                              size: 17,
                              color: colors.secondaryText,
                            ),
                            prefixIconConstraints:
                                const BoxConstraints(minWidth: 36),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 9),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IosCallsTab extends StatefulWidget {
  const _IosCallsTab({required this.repository});

  final TeleFastRepository repository;

  @override
  State<_IosCallsTab> createState() => _IosCallsTabState();
}

class _IosCallsTabState extends State<_IosCallsTab> {
  bool _missedOnly = false;

  String _formatDate(int unixSecs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(unixSecs * 1000);
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    final glass = repo.tweaks.transparentBars;
    final topPad = MediaQuery.of(context).padding.top;
    final calls = repo.calls.where((c) => !_missedOnly || c.missed).toList();

    return Scaffold(
      body: Stack(
        children: [
          if (repo.loadingCalls && calls.isEmpty)
            const Center(child: CupertinoActivityIndicator(radius: 13))
          else if (calls.isEmpty)
            Center(
              child: Text(
                _missedOnly ? 'No missed calls' : 'No recent calls',
                style: TextStyle(color: colors.secondaryText),
              ),
            )
          else
            ListView.separated(
              padding: EdgeInsets.fromLTRB(0, topPad + 68, 0, 108),
              itemCount: calls.length,
              separatorBuilder: (_, _) => Divider(
                height: 0.5,
                indent: 72,
                color: colors.subtleBorder.withValues(alpha: 0.55),
              ),
              itemBuilder: (context, i) {
                final c = calls[i];
                final dialog = repo.dialogById(c.peerId);
                final dur = c.durationSecs != null && c.durationSecs! > 0
                    ? ' (${c.durationSecs! ~/ 60}m ${c.durationSecs! % 60}s)'
                    : '';
                final statusLabel = c.missed
                    ? 'Missed'
                    : c.outgoing
                        ? 'Outgoing$dur'
                        : 'Incoming$dur';
                return ListTile(
                  leading: AvatarView(
                    peerId: c.peerId,
                    title: c.peerTitle,
                    avatarPath: dialog?.avatarPath,
                    radius: 21,
                  ),
                  title: Text(
                    c.peerTitle,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: c.missed ? const Color(0xFFFF3B30) : null,
                    ),
                  ),
                  subtitle: Row(
                    children: [
                      Icon(
                        c.video
                            ? CupertinoIcons.video_camera_solid
                            : CupertinoIcons.phone_fill,
                        size: 13,
                        color: colors.secondaryText,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        statusLabel,
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.secondaryText,
                        ),
                      ),
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _formatDate(c.date),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.secondaryText,
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 34,
                          minHeight: 34,
                        ),
                        icon: Icon(
                          c.video
                              ? CupertinoIcons.videocam_fill
                              : CupertinoIcons.phone_fill,
                          size: 19,
                          color: theme.colorScheme.primary,
                        ),
                        onPressed: () => CallScreen.launch(
                          context,
                          repository: repo,
                          peerId: c.peerId,
                          peerTitle: c.peerTitle,
                          video: c.video,
                          avatarPath: dialog?.avatarPath,
                        ),
                      ),
                    ],
                  ),
                  onTap: () {
                    repo.selectChat(c.peerId);
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ConversationScreen(
                          repository: repo,
                          chatId: c.peerId,
                        ),
                      ),
                    );
                  },
                );
              },
            ),

          // Floating iOS 26 Liquid Glass Calls Header
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const SizedBox(width: 40),
                    LiquidGlassSurface(
                      enabled: glass,
                      borderRadius: BorderRadius.circular(22),
                      padding: const EdgeInsets.all(3),
                      child: CupertinoSlidingSegmentedControl<bool>(
                        groupValue: _missedOnly,
                        backgroundColor: Colors.transparent,
                        thumbColor: theme.colorScheme.primary.withValues(
                          alpha: 0.25,
                        ),
                        children: const {
                          false: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 18),
                            child: Text('All', style: TextStyle(fontSize: 13.5)),
                          ),
                          true: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 14),
                            child: Text(
                              'Missed',
                              style: TextStyle(fontSize: 13.5),
                            ),
                          ),
                        },
                        onValueChanged: (v) {
                          if (v != null) setState(() => _missedOnly = v);
                        },
                      ),
                    ),
                    LiquidGlassButton(
                      enabled: glass,
                      height: 40,
                      minWidth: 40,
                      padding: EdgeInsets.zero,
                      onTap: repo.loadCallHistory,
                      child: Icon(
                        CupertinoIcons.refresh,
                        color: theme.colorScheme.primary,
                        size: 19,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
