import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/telefast_repository.dart';
import '../../core/theme.dart';
import '../../core/widgets/avatar_view.dart';
import '../chats/views/chats_screen.dart';
import '../chats/views/drawer_modals.dart';
import '../conversation/views/conversation_screen.dart';
import '../settings/views/settings_screen.dart';

/// Authentic Telegram iOS 4-tab root navigation shell:
/// Contacts · Calls · Chats (with unread badge) · Settings
class IosTabShell extends StatefulWidget {
  const IosTabShell({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<IosTabShell> createState() => _IosTabShellState();
}

class _IosTabShellState extends State<IosTabShell> {
  int _tabIndex = 2; // Start on Chats, just like Telegram iOS

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    final repo = widget.repository;
    final unread = repo.settings.showUnreadBadges ? repo.totalUnreadBadgeCount : 0;
    final transparentBars = repo.neko.transparentBars;

    final tabBarContent = SafeArea(
      top: false,
      child: SizedBox(
        height: 54,
        child: Row(
          children: [
            _IosTabItem(
              icon: _tabIndex == 0
                  ? CupertinoIcons.person_crop_circle_fill
                  : CupertinoIcons.person_crop_circle,
              label: 'Contacts',
              selected: _tabIndex == 0,
              onTap: () {
                setState(() => _tabIndex = 0);
                if (repo.contacts.isEmpty && !repo.loadingContacts) {
                  repo.loadContacts();
                }
              },
            ),
            _IosTabItem(
              icon: _tabIndex == 1
                  ? CupertinoIcons.phone_fill
                  : CupertinoIcons.phone,
              label: 'Calls',
              selected: _tabIndex == 1,
              onTap: () {
                setState(() => _tabIndex = 1);
                if (repo.calls.isEmpty && !repo.loadingCalls) {
                  repo.loadCallHistory();
                }
              },
            ),
            _IosTabItem(
              icon: _tabIndex == 2
                  ? CupertinoIcons.chat_bubble_2_fill
                  : CupertinoIcons.chat_bubble_2,
              label: 'Chats',
              badgeCount: unread,
              selected: _tabIndex == 2,
              onTap: () => setState(() => _tabIndex = 2),
            ),
            _IosTabItem(
              icon: _tabIndex == 3
                  ? CupertinoIcons.settings_solid
                  : CupertinoIcons.settings,
              label: 'Settings',
              selected: _tabIndex == 3,
              onTap: () => setState(() => _tabIndex = 3),
            ),
          ],
        ),
      ),
    );

    return Scaffold(
      extendBody: transparentBars,
      body: IndexedStack(
        index: _tabIndex,
        children: [
          _IosContactsTab(repository: repo),
          _IosCallsTab(repository: repo),
          ChatsScreen(repository: repo),
          SettingsScreen(repository: repo, embeddedInTab: true),
        ],
      ),
      bottomNavigationBar: ClipRect(
        child: transparentBars
            ? BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.iosBarBg,
                    border: Border(
                      top: BorderSide(
                        color: colors.subtleBorder.withValues(alpha: 0.7),
                        width: 0.5,
                      ),
                    ),
                  ),
                  child: tabBarContent,
                ),
              )
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  border: Border(
                    top: BorderSide(color: colors.subtleBorder, width: 0.5),
                  ),
                ),
                child: tabBarContent,
              ),
      ),
    );
  }
}

class _IosTabItem extends StatelessWidget {
  const _IosTabItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    final color = selected ? theme.colorScheme.primary : colors.secondaryText;

    return Expanded(
      child: InkWell(
        onTap: onTap,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(icon, size: 25, color: color),
                if (badgeCount > 0)
                  Positioned(
                    right: -12,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF3B30),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        badgeCount > 99 ? '99+' : '$badgeCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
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
      appBar: AppBar(
        leadingWidth: 74,
        leading: TextButton(
          onPressed: () => setState(() => _sortByOnline = !_sortByOnline),
          child: Text(
            _sortByOnline ? 'Online' : 'Name',
            style: TextStyle(
              color: theme.colorScheme.primary,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        title: const Text(
          'Contacts',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        actions: [
          IconButton(
            tooltip: 'New Group',
            icon: Icon(
              CupertinoIcons.add,
              color: theme.colorScheme.primary,
              size: 24,
            ),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => NewGroupScreen(repository: repo),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
            child: _IosSearchPill(
              controller: _searchCtrl,
              hint: 'Search contacts',
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: repo.loadingContacts && list.isEmpty
                ? const Center(child: CupertinoActivityIndicator(radius: 13))
                : list.isEmpty
                    ? Center(
                        child: TextButton.icon(
                          onPressed: repo.loadContacts,
                          icon: const Icon(CupertinoIcons.refresh),
                          label: const Text('Load Telegram Contacts'),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 84),
                        itemCount: list.length,
                        separatorBuilder: (_, _) => Divider(
                          height: 0.5,
                          indent: 72,
                          color: colors.subtleBorder.withValues(alpha: 0.7),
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
    final calls = repo.calls
        .where((c) => !_missedOnly || c.missed)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: CupertinoSlidingSegmentedControl<bool>(
          groupValue: _missedOnly,
          thumbColor: theme.colorScheme.surface,
          children: const {
            false: Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: Text('All', style: TextStyle(fontSize: 13.5)),
            ),
            true: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: Text('Missed', style: TextStyle(fontSize: 13.5)),
            ),
          },
          onValueChanged: (v) {
            if (v != null) setState(() => _missedOnly = v);
          },
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh calls',
            icon: Icon(
              CupertinoIcons.refresh,
              color: theme.colorScheme.primary,
              size: 20,
            ),
            onPressed: repo.loadCallHistory,
          ),
        ],
      ),
      body: repo.loadingCalls && calls.isEmpty
          ? const Center(child: CupertinoActivityIndicator(radius: 13))
          : calls.isEmpty
              ? Center(
                  child: Text(
                    _missedOnly ? 'No missed calls' : 'No recent calls',
                    style: TextStyle(color: colors.secondaryText),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 84),
                  itemCount: calls.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 0.5,
                    indent: 72,
                    color: colors.subtleBorder.withValues(alpha: 0.7),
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
                      trailing: Text(
                        _formatDate(c.date),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.secondaryText,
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
    );
  }
}

class _IosSearchPill extends StatelessWidget {
  const _IosSearchPill({
    required this.controller,
    required this.hint,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<TeleFastColors>()!;
    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: colors.iosSearchFill,
        borderRadius: BorderRadius.circular(11),
      ),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: const TextStyle(fontSize: 15),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: colors.secondaryText, fontSize: 15),
          prefixIcon: Icon(
            CupertinoIcons.search,
            size: 18,
            color: colors.secondaryText,
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 36),
          border: InputBorder.none,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
        ),
      ),
    );
  }
}
