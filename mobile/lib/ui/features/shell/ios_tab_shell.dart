import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../data/repositories/telefast_repository.dart';
import '../../../domain/models/telefast_models.dart';
import '../../core/liquid_glass.dart';
import '../../core/theme.dart';
import '../../core/widgets/avatar_view.dart';
import '../chats/views/chats_screen.dart';
import '../chats/views/drawer_modals.dart';
import '../conversation/views/conversation_screen.dart';
import '../settings/views/settings_screen.dart';

/// Authentic TeleFast Mobile 4-tab Floating Liquid Glass Navigation Shell:
/// Chats (with unread badge) · Contacts · Settings · Profile
class IosTabShell extends StatefulWidget {
  const IosTabShell({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<IosTabShell> createState() => _IosTabShellState();
}

class _IosTabShellState extends State<IosTabShell> {
  int _tabIndex = 0; // Start on Chats

  void _selectTab(int idx) {
    if (idx == _tabIndex) return;
    setState(() => _tabIndex = idx);
    if (idx == 1 && widget.repository.contacts.isEmpty) {
      widget.repository.loadContacts();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final repo = widget.repository;
        final unreadTotal = repo.totalUnreadBadgeCount;
        final glass = repo.tweaks.transparentBars;

        return Scaffold(
          extendBody: true,
          body: IndexedStack(
            index: _tabIndex,
            children: [
              ChatsScreen(
                repository: repo,
                onSwitchToContacts: () => _selectTab(1),
                onOpenCalls: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CallsScreen(repository: repo),
                    ),
                  );
                },
              ),
              _TeleFastContactsTab(repository: repo),
              SettingsScreen(repository: repo, embeddedInTab: true),
              _TeleFastProfileTab(
                repository: repo,
                onOpenSettingsTab: () => _selectTab(2),
              ),
            ],
          ),
          bottomNavigationBar: LiquidGlassTabBar(
            currentIndex: _tabIndex,
            onTap: _selectTab,
            glassEnabled: glass,
            tabs: [
              LiquidGlassTabSpec(
                icon: CupertinoIcons.chat_bubble_2,
                activeIcon: CupertinoIcons.chat_bubble_2_fill,
                label: 'Chats',
                badgeCount: unreadTotal,
              ),
              const LiquidGlassTabSpec(
                icon: CupertinoIcons.person_2,
                activeIcon: CupertinoIcons.person_2_fill,
                label: 'Contacts',
              ),
              const LiquidGlassTabSpec(
                icon: CupertinoIcons.settings,
                activeIcon: CupertinoIcons.settings_solid,
                label: 'Settings',
              ),
              LiquidGlassTabSpec(
                icon: CupertinoIcons.person_crop_circle,
                activeIcon: CupertinoIcons.person_crop_circle_fill,
                label: 'Profile',
                customIcon: repo.account != null
                    ? Container(
                        padding: const EdgeInsets.all(1.3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _tabIndex == 3
                                ? Theme.of(context).colorScheme.primary
                                : Colors.transparent,
                            width: 1.6,
                          ),
                        ),
                        child: AvatarView(
                          peerId: repo.account!.id,
                          title: repo.account!.displayName,
                          avatarPath: repo.account!.avatarPath,
                          radius: 10.5,
                        ),
                      )
                    : null,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Contacts Tab matching reference `#03/#04`:
/// Centered "Contacts", right floating `[🔍 | ⇅]` sort toggle, Invite Friends + Recent Calls,
/// "Sorted by last seen / name" list, and floating circular blue Add Contact FAB.
class _TeleFastContactsTab extends StatefulWidget {
  const _TeleFastContactsTab({required this.repository});

  final TeleFastRepository repository;

  @override
  State<_TeleFastContactsTab> createState() => _TeleFastContactsTabState();
}

class _TeleFastContactsTabState extends State<_TeleFastContactsTab> {
  final _searchCtrl = TextEditingController();
  bool _searching = false;
  String _query = '';
  bool _sortByName = false;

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

    final list = repo.contacts.where((c) {
      if (_query.trim().isEmpty) return true;
      final q = _query.trim().toLowerCase();
      return c.title.toLowerCase().contains(q) ||
          (c.username?.toLowerCase().contains(q) ?? false);
    }).toList();

    if (_sortByName) {
      list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    } else {
      list.sort((a, b) {
        if (a.online != b.online) return a.online ? -1 : 1;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    }

    final headerHeight = topPad + (_searching ? 106 : 62);

    return Scaffold(
      backgroundColor: colors.iosGroupedBg,
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.fromLTRB(12, headerHeight, 12, 114),
            children: [
              // Quick Actions Card (`Invite Friends` & `Recent Calls`)
              Material(
                color: colors.iosCardBg,
                borderRadius: BorderRadius.circular(18),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    ListTile(
                      leading: Container(
                        width: 34,
                        height: 34,
                        decoration: const BoxDecoration(
                          color: Color(0xFF2AABEE),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          CupertinoIcons.person_add_solid,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                      title: const Text(
                        'Invite Friends',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500),
                      ),
                      onTap: () {
                        Clipboard.setData(
                          const ClipboardData(
                            text: 'Join me on TeleFast — https://github.com/JeffCortez23/telefast',
                          ),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Invite link copied')),
                        );
                      },
                    ),
                    Divider(height: 0.5, indent: 64, color: colors.subtleBorder),
                    ListTile(
                      leading: Container(
                        width: 34,
                        height: 34,
                        decoration: const BoxDecoration(
                          color: Color(0xFF34C759),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          CupertinoIcons.phone_fill,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                      title: const Text(
                        'Recent Calls',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500),
                      ),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => CallsScreen(repository: repo),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.only(left: 12, bottom: 6),
                child: Text(
                  _sortByName ? 'Sorted by name' : 'Sorted by last seen',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
              if (repo.loadingContacts && list.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 42),
                  child: Center(child: CupertinoActivityIndicator(radius: 13)),
                )
              else if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 42),
                  child: Center(
                    child: Text(
                      'No contacts found',
                      style: TextStyle(color: colors.secondaryText),
                    ),
                  ),
                )
              else
                Material(
                  color: colors.iosCardBg,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (var i = 0; i < list.length; i++) ...[
                        Builder(
                          builder: (context) {
                            final c = list[i];
                            repo.requestAvatarIfNeeded(c.peerId, c.avatarPath);
                            return ListTile(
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
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15.5,
                                ),
                              ),
                              subtitle: Text(
                                c.online
                                    ? 'online'
                                    : (c.username != null &&
                                            c.username!.isNotEmpty)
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
                        if (i + 1 < list.length)
                          Divider(
                            height: 0.5,
                            indent: 68,
                            color: colors.subtleBorder.withValues(alpha: 0.6),
                          ),
                      ],
                    ],
                  ),
                ),
            ],
          ),

          // Floating Liquid Glass Contacts Header
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const SizedBox(width: 78),
                        const Text(
                          'Contacts',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        LiquidGlassSurface(
                          enabled: glass,
                          borderRadius: BorderRadius.circular(20),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: SizedBox(
                            height: 38,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 36,
                                    minHeight: 36,
                                  ),
                                  icon: Icon(
                                    _searching
                                        ? CupertinoIcons.xmark
                                        : CupertinoIcons.search,
                                    size: 18.5,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _searching = !_searching;
                                      if (!_searching) {
                                        _searchCtrl.clear();
                                        _query = '';
                                      }
                                    });
                                  },
                                ),
                                IconButton(
                                  tooltip: 'Sort contacts',
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 36,
                                    minHeight: 36,
                                  ),
                                  icon: Icon(
                                    CupertinoIcons.sort_down,
                                    size: 20,
                                    color: _sortByName
                                        ? theme.colorScheme.primary
                                        : theme.colorScheme.onSurface,
                                  ),
                                  onPressed: () => setState(
                                    () => _sortByName = !_sortByName,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_searching) ...[
                      const SizedBox(height: 8),
                      LiquidGlassSurface(
                        enabled: glass,
                        borderRadius: BorderRadius.circular(20),
                        elevated: false,
                        child: SizedBox(
                          height: 38,
                          child: TextField(
                            controller: _searchCtrl,
                            autofocus: true,
                            onChanged: (v) => setState(() => _query = v),
                            style: const TextStyle(fontSize: 15),
                            decoration: InputDecoration(
                              hintText: 'Search contacts',
                              hintStyle: TextStyle(color: colors.secondaryText),
                              prefixIcon: Icon(
                                CupertinoIcons.search,
                                size: 17,
                                color: colors.secondaryText,
                              ),
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 9,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),

          // Floating Blue Add Contact / New Group FAB tucked cleanly above tab bar
          Positioned(
            right: 16,
            bottom: MediaQuery.of(context).padding.bottom + 14,
            child: FloatingActionButton(
              heroTag: 'contacts_fab',
              backgroundColor: theme.colorScheme.primary,
              foregroundColor: theme.colorScheme.onPrimary,
              shape: const CircleBorder(),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => NewGroupScreen(repository: repo),
                  ),
                );
              },
              child: const Icon(CupertinoIcons.person_add_solid, size: 23),
            ),
          ),
        ],
      ),
    );
  }
}

/// 4th Tab: Own Profile Screen matching reference `#06`:
/// QR button (left), Avatar (center), `⋮` (right), Display Name + online + ID,
/// 3 rounded quick-action cards (`Set Photo`, `Edit Info`, `Settings`),
/// Account Metadata Card, and Saved Media Grid.
class _TeleFastProfileTab extends StatelessWidget {
  const _TeleFastProfileTab({
    required this.repository,
    required this.onOpenSettingsTab,
  });

  final TeleFastRepository repository;
  final VoidCallback onOpenSettingsTab;

  void _showQr(BuildContext context, AccountInfo acc, TeleFastColors colors) {
    final link = acc.username != null && acc.username!.isNotEmpty
        ? 'https://t.me/${acc.username}'
        : 'tg://user?id=${acc.id}';
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.iosCardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 34),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: QrImageView(
                data: link,
                size: 200,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              acc.username != null && acc.username!.isNotEmpty
                  ? '@${acc.username}'
                  : acc.displayName,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    final glass = repository.tweaks.transparentBars;
    final acc = repository.account;
    final topInset = MediaQuery.of(context).padding.top;

    final savedMessages = acc != null
        ? repository.messagesFor(acc.id).where((m) => m.media.isPhoto || m.media.isVideo).toList()
        : const <ChatMessage>[];

    return Scaffold(
      backgroundColor: colors.iosGroupedBg,
      body: acc == null
          ? const Center(child: CupertinoActivityIndicator(radius: 13))
          : ListView(
              padding: EdgeInsets.fromLTRB(14, topInset + 10, 14, 108),
              children: [
                // Top Row: QR (left), Avatar (center), Overflow (right)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LiquidGlassButton(
                      enabled: glass,
                      height: 38,
                      minWidth: 38,
                      padding: EdgeInsets.zero,
                      onTap: () => _showQr(context, acc, colors),
                      child: Icon(
                        CupertinoIcons.qrcode,
                        size: 19,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: AvatarView(
                        peerId: acc.id,
                        title: acc.displayName,
                        avatarPath: acc.avatarPath,
                        radius: 46,
                      ),
                    ),
                    LiquidGlassButton(
                      enabled: glass,
                      height: 38,
                      minWidth: 38,
                      padding: EdgeInsets.zero,
                      onTap: () => showMyProfileSheet(context, repository),
                      child: Icon(
                        CupertinoIcons.ellipsis_vertical,
                        size: 19,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Center(
                  child: Text(
                    acc.displayName,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Center(
                  child: Text(
                    'online',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                if (repository.tweaks.showIds) ...[
                  const SizedBox(height: 2),
                  Center(
                    child: Text(
                      'ID: ${acc.id}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.secondaryText,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 18),

                // 3 Quick-Action Rounded Cards (`Set Photo`, `Edit Info`, `Settings`)
                Row(
                  children: [
                    _ProfileActionCard(
                      icon: CupertinoIcons.camera,
                      label: 'Set Photo',
                      colors: colors,
                      onTap: () => showMyProfileSheet(context, repository),
                    ),
                    const SizedBox(width: 8),
                    _ProfileActionCard(
                      icon: CupertinoIcons.pencil,
                      label: 'Edit Info',
                      colors: colors,
                      onTap: () => showMyProfileSheet(context, repository),
                    ),
                    const SizedBox(width: 8),
                    _ProfileActionCard(
                      icon: CupertinoIcons.settings,
                      label: 'Settings',
                      colors: colors,
                      onTap: onOpenSettingsTab,
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Account Metadata Card
                Material(
                  color: colors.iosCardBg,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      if (acc.phone != null && acc.phone!.isNotEmpty)
                        ListTile(
                          title: Text(
                            repository.tweaks.hidePhoneNumber
                                ? '+•• ••• ••• •••'
                                : '+${acc.phone}',
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          subtitle: Text(
                            'Mobile',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.secondaryText,
                            ),
                          ),
                        ),
                      if (acc.phone != null &&
                          acc.phone!.isNotEmpty &&
                          acc.username != null &&
                          acc.username!.isNotEmpty)
                        Divider(
                          height: 0.5,
                          indent: 16,
                          color: colors.subtleBorder,
                        ),
                      if (acc.username != null && acc.username!.isNotEmpty)
                        ListTile(
                          title: Text(
                            '@${acc.username}',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w500,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          subtitle: Text(
                            'Username',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.secondaryText,
                            ),
                          ),
                          onTap: () {
                            Clipboard.setData(
                              ClipboardData(text: '@${acc.username}'),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Username copied')),
                            );
                          },
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Saved Media / Cloud Notes Section
                Container(
                  decoration: BoxDecoration(
                    color: colors.iosCardBg,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Text(
                            'Saved Media',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${savedMessages.length}',
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.secondaryText,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (savedMessages.isNotEmpty)
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 4,
                            crossAxisSpacing: 4,
                          ),
                          itemCount: savedMessages.length.clamp(0, 6),
                          itemBuilder: (_, i) {
                            final p = savedMessages[i].media.localPath ??
                                savedMessages[i].media.thumbPath;
                            return ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: p != null && File(p).existsSync()
                                  ? Image.file(File(p), fit: BoxFit.cover)
                                  : Container(color: colors.iosSearchFill),
                            );
                          },
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'Keep notes, links, and media in Saved Messages',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.secondaryText,
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                          ),
                          onPressed: () {
                            repository.selectChat(acc.id);
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ConversationScreen(
                                  repository: repository,
                                  chatId: acc.id,
                                ),
                              ),
                            );
                          },
                          icon: const Icon(CupertinoIcons.bookmark_fill, size: 17),
                          label: const Text('Open Saved Messages'),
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

class _ProfileActionCard extends StatelessWidget {
  const _ProfileActionCard({
    required this.icon,
    required this.label,
    required this.colors,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final TeleFastColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: colors.iosCardBg,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              children: [
                Icon(icon, size: 21),
                const SizedBox(height: 5),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
