import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/emoji_catalog.dart';
import '../../../core/liquid_glass.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';
import '../../chats/views/drawer_modals.dart';
import '../../conversation/views/conversation_screen.dart';
import 'folder_editor_screen.dart';

/// Authentic Telegram iOS Grouped Settings screen + TeleFast Power Tweaks.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.repository,
    this.embeddedInTab = false,
  });

  final TeleFastRepository repository;
  final bool embeddedInTab;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;
        final acc = repository.account;
        final hidePhone = repository.tweaks.hidePhoneNumber;

        final phoneText = acc?.phone != null && acc!.phone!.isNotEmpty
            ? (hidePhone ? '+•• ••• ••• •••' : '+${acc.phone}')
            : null;
        final subtitleParts = [
          ?phoneText,
          if (acc?.username != null && acc!.username!.isNotEmpty)
            '@${acc.username}',
        ].join(' · ');

        final glassEnabled = repository.tweaks.transparentBars;
        final topInset = MediaQuery.of(context).padding.top;

        return Scaffold(
          backgroundColor: colors.iosGroupedBg,
          body: Stack(
            children: [
              ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  topInset + 14,
                  16,
                  embeddedInTab ? 108 : 36,
                ),
                children: [
                  // Authentic Settings Top Row (`#05`): QR orb (left) + Centered Avatar with Camera badge + `[🔍 | ⋮]` pill (right)
                  if (acc != null) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!embeddedInTab)
                          LiquidGlassButton(
                            enabled: glassEnabled,
                            height: 40,
                            minWidth: 40,
                            padding: EdgeInsets.zero,
                            onTap: () => Navigator.of(context).maybePop(),
                            child: Icon(
                              CupertinoIcons.chevron_back,
                              size: 20,
                              color: theme.colorScheme.onSurface,
                            ),
                          )
                        else
                          LiquidGlassButton(
                            enabled: glassEnabled,
                            height: 40,
                            minWidth: 40,
                            padding: EdgeInsets.zero,
                            onTap: () => _showMyQrSheet(context, acc, colors),
                            child: Icon(
                              CupertinoIcons.qrcode,
                              size: 20,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: GestureDetector(
                            onTap: () =>
                                showMyProfileSheet(context, repository),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                AvatarView(
                                  peerId: acc.id,
                                  title: acc.displayName,
                                  avatarPath: acc.avatarPath,
                                  radius: 48,
                                ),
                                Positioned(
                                  right: 0,
                                  bottom: 0,
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.primary,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: colors.iosGroupedBg,
                                        width: 2.2,
                                      ),
                                    ),
                                    child: Icon(
                                      CupertinoIcons.camera_fill,
                                      size: 13.5,
                                      color: theme.colorScheme.onPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        LiquidGlassSurface(
                          enabled: glassEnabled,
                          borderRadius: BorderRadius.circular(20),
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: SizedBox(
                            height: 40,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Appearance & Theme',
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 36,
                                    minHeight: 36,
                                  ),
                                  icon: Icon(
                                    theme.brightness == Brightness.dark
                                        ? CupertinoIcons.sun_max
                                        : CupertinoIcons.moon,
                                    size: 18.5,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                  onPressed: () {
                                    final next =
                                        theme.brightness == Brightness.dark
                                            ? TeleFastThemeMode.light
                                            : TeleFastThemeMode.iosOled;
                                    repository.setThemeMode(next);
                                  },
                                ),
                                PopupMenuButton<String>(
                                  padding: EdgeInsets.zero,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  color: colors.iosCardBg,
                                  icon: Icon(
                                    CupertinoIcons.ellipsis_vertical,
                                    size: 18.5,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                  onSelected: (v) async {
                                    switch (v) {
                                      case 'edit':
                                        showMyProfileSheet(context, repository);
                                      case 'tweaks':
                                        Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) =>
                                                TeleFastTweaksScreen(
                                              repository: repository,
                                            ),
                                          ),
                                        );
                                      case 'logout':
                                        final confirm =
                                            await showCupertinoDialog<bool>(
                                          context: context,
                                          builder: (ctx) =>
                                              CupertinoAlertDialog(
                                            title: const Text(
                                              'Sign Out of TeleFast?',
                                            ),
                                            content: const Text(
                                              'Your local session will be closed on this device.',
                                            ),
                                            actions: [
                                              CupertinoDialogAction(
                                                onPressed: () =>
                                                    Navigator.pop(ctx, false),
                                                child: const Text('Cancel'),
                                              ),
                                              CupertinoDialogAction(
                                                isDestructiveAction: true,
                                                onPressed: () =>
                                                    Navigator.pop(ctx, true),
                                                child: const Text('Sign Out'),
                                              ),
                                            ],
                                          ),
                                        );
                                        if (confirm == true) {
                                          repository.signOut();
                                        }
                                    }
                                  },
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                      value: 'edit',
                                      child: Row(
                                        children: [
                                          Icon(CupertinoIcons.pencil, size: 18),
                                          SizedBox(width: 10),
                                          Text('Edit Profile'),
                                        ],
                                      ),
                                    ),
                                    PopupMenuItem(
                                      value: 'tweaks',
                                      child: Row(
                                        children: [
                                          Icon(
                                            CupertinoIcons.slider_horizontal_3,
                                            size: 18,
                                          ),
                                          SizedBox(width: 10),
                                          Text('TeleFast Settings'),
                                        ],
                                      ),
                                    ),
                                    PopupMenuItem(
                                      value: 'logout',
                                      child: Row(
                                        children: [
                                          Icon(
                                            CupertinoIcons.square_arrow_right,
                                            size: 18,
                                            color: Color(0xFFFF3B30),
                                          ),
                                          SizedBox(width: 10),
                                          Text(
                                            'Log Out',
                                            style: TextStyle(
                                              color: Color(0xFFFF3B30),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: Text(
                        acc.displayName,
                        style: const TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.35,
                        ),
                      ),
                    ),
                    if (subtitleParts.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Center(
                        child: Text(
                          subtitleParts,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: colors.secondaryText,
                          ),
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 18),

                  // Multi-Account Switcher Card
                  if (repository.accounts.isNotEmpty) ...[
                    _IosSettingsGroup(
                      children: [
                        for (final slot in repository.accounts) ...[
                          InkWell(
                            onTap: () {
                              if (!slot.active) {
                                HapticFeedback.mediumImpact();
                                repository.switchAccount(slot.slotId);
                              }
                            },
                            onLongPress: repository.accounts.length > 1
                                ? () async {
                                    final ok = await showCupertinoDialog<bool>(
                                      context: context,
                                      builder: (ctx) => CupertinoAlertDialog(
                                        title: Text('Remove "${slot.name}"?'),
                                        content: const Text(
                                          'This removes the local session for this account slot.',
                                        ),
                                        actions: [
                                          CupertinoDialogAction(
                                            onPressed: () =>
                                                Navigator.pop(ctx, false),
                                            child: const Text('Cancel'),
                                          ),
                                          CupertinoDialogAction(
                                            isDestructiveAction: true,
                                            onPressed: () =>
                                                Navigator.pop(ctx, true),
                                            child: const Text('Remove'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (ok == true) {
                                      repository.removeAccount(slot.slotId);
                                    }
                                  }
                                : null,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                              child: Row(
                                children: [
                                  AvatarView(
                                    peerId: slot.userId,
                                    title: slot.name,
                                    avatarPath: slot.avatarPath,
                                    radius: 17,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          slot.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: slot.active
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                        ),
                                        if (slot.username != null &&
                                            slot.username!.isNotEmpty)
                                          Text(
                                            '@${slot.username}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: colors.secondaryText,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (slot.active)
                                    Icon(
                                      CupertinoIcons.check_mark_circled_solid,
                                      size: 20,
                                      color: theme.colorScheme.primary,
                                    ),
                                ],
                              ),
                            ),
                          ),
                          Divider(
                            height: 0.5,
                            indent: 56,
                            color: colors.subtleBorder.withValues(alpha: 0.65),
                          ),
                        ],
                        InkWell(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            repository.addAccount();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primary
                                        .withValues(alpha: 0.14),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    CupertinoIcons.add,
                                    size: 18,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  'Add Account',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w600,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Main 9-Row Settings Card matching reference `#05`
                  _IosSettingsGroup(
                    children: [
                      _IosSettingsTile(
                        icon: CupertinoIcons.person_crop_circle_fill,
                        iconBg: const Color(0xFF2AABEE),
                        title: 'Account',
                        subtitle: 'Number, Username, Bio',
                        onTap: () => showMyProfileSheet(context, repository),
                      ),
                      _IosSettingsTile(
                        icon: CupertinoIcons.chat_bubble_text_fill,
                        iconBg: const Color(0xFFF5A623),
                        title: 'Chat Settings',
                        subtitle:
                            'Wallpaper, ${repository.settings.themeMode.label}, corners',
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AppearanceSettingsScreen(
                                repository: repository,
                              ),
                            ),
                          );
                        },
                      ),
                      _IosSettingsTile(
                        icon: CupertinoIcons.lock_shield_fill,
                        iconBg: const Color(0xFF4CD964),
                        title: 'Privacy and Security',
                        subtitle: 'Phone masking, IDs, call confirmations',
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => PrivacySecuritySettingsScreen(
                                repository: repository,
                              ),
                            ),
                          );
                        },
                      ),
                      _IosSettingsTile(
                        icon: CupertinoIcons.bell_fill,
                        iconBg: const Color(0xFFFF3B30),
                        title: 'Notifications',
                        subtitle: 'Badges, muted chats, reactions',
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ChatEmojiSettingsScreen(
                                repository: repository,
                              ),
                            ),
                          );
                        },
                      ),
                      _IosSettingsTile(
                        icon: CupertinoIcons.chart_pie_fill,
                        iconBg: const Color(0xFF3378FF),
                        title: 'Data and Storage',
                        subtitle: 'Media download settings, local cache',
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => DataStorageSettingsScreen(
                                repository: repository,
                              ),
                            ),
                          );
                        },
                      ),
                      _IosSettingsTile(
                        icon: CupertinoIcons.folder_fill,
                        iconBg: const Color(0xFF2AABEE),
                        title: 'Chat Folders',
                        subtitle: 'Sort chats into folders',
                        trailingText: '${repository.folders.length}',
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ChatFoldersSettingsScreen(
                                repository: repository,
                              ),
                            ),
                          );
                        },
                      ),
                      _IosSettingsTile(
                        icon: CupertinoIcons.device_laptop,
                        iconBg: const Color(0xFF2CC5D8),
                        title: 'Devices',
                        subtitle: 'Manage connected devices',
                        trailingText: repository.sessions.isNotEmpty
                            ? '${repository.sessions.length}'
                            : null,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ActiveSessionsScreen(
                                repository: repository,
                              ),
                            ),
                          );
                        },
                      ),
                      _IosSettingsTile(
                        icon: CupertinoIcons.battery_25,
                        iconBg: const Color(0xFFFF9500),
                        title: 'Power Saving',
                        subtitle: 'Control blur & wallpaper effects',
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => PowerSavingSettingsScreen(
                                repository: repository,
                              ),
                            ),
                          );
                        },
                      ),
                      _IosSettingsTile(
                        icon: CupertinoIcons.globe,
                        iconBg: const Color(0xFFAF52DE),
                        title: 'Language',
                        subtitle: 'English',
                        showDivider: false,
                        onTap: () {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Inline message translation is enabled in TeleFast Settings → Chat',
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Dedicated Standalone TeleFast Settings Card (`#05` -> `#28`)
                  _IosSettingsGroup(
                    children: [
                      _IosSettingsTile(
                        icon: CupertinoIcons.settings_solid,
                        iconBg: const Color(0xFF90CAF9),
                        title: 'TeleFast Settings',
                        showDivider: false,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  TeleFastTweaksScreen(repository: repository),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Shortcuts Card
                  _IosSettingsGroup(
                    children: [
                      _IosSettingsTile(
                        icon: CupertinoIcons.bookmark_fill,
                        iconBg: const Color(0xFF2AABEE),
                        title: 'Saved Messages',
                        onTap: () {
                          if (acc != null) {
                            repository.selectChat(acc.id);
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ConversationScreen(
                                  repository: repository,
                                  chatId: acc.id,
                                ),
                              ),
                            );
                          }
                        },
                      ),
                      _IosSettingsTile(
                        icon: CupertinoIcons.phone_fill,
                        iconBg: const Color(0xFF34C759),
                        title: 'Recent Calls',
                        showDivider: false,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  CallsScreen(repository: repository),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: Text(
                      'TeleFast v${repository.coreVersion} · Rust MTProto + SQLite WAL',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.secondaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  void _showMyQrSheet(
    BuildContext context,
    AccountInfo acc,
    TeleFastColors colors,
  ) {
    final link = acc.username != null && acc.username!.isNotEmpty
        ? 'https://t.me/${acc.username}'
        : 'tg://user?id=${acc.id}';
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.iosCardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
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
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Scan this QR code to open your Telegram profile',
              style: TextStyle(fontSize: 13, color: colors.secondaryText),
            ),
          ],
        ),
      ),
    );
  }
}

class AppearanceSettingsScreen extends StatelessWidget {
  const AppearanceSettingsScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;
        final s = repository.settings;

        return _LiquidSubpageScaffold(
          title: 'Appearance',
          glassEnabled: repository.tweaks.transparentBars,
          children: [
              // Live iOS 26 Liquid Glass & Gradient Wallpaper Bubble Preview Card
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: colors.chatWallpaperGradient,
                    ),
                  ),
                  child: CustomPaint(
                    painter: s.showWallpaper
                        ? DoodleWallpaperPainter(tint: colors.doodleTint)
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: CustomPaint(
                              painter: IosBubblePainter(
                                color: colors.bubbleIncoming,
                                outgoing: false,
                                radius: s.bubbleCornerRadius,
                                showTail: !repository.tweaks.disableBubbleTails,
                              ),
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(17, 8, 12, 8),
                                child: Text(
                                  'TeleFast iOS 26 Liquid Glass looks crisp! ⚡',
                                  style: TextStyle(
                                    fontSize: s.messageFontSize,
                                    color: colors.bubbleTextIncoming,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: CustomPaint(
                              painter: IosBubblePainter(
                                color: colors.bubbleOutgoing,
                                outgoing: true,
                                radius: s.bubbleCornerRadius,
                                showTail: !repository.tweaks.disableBubbleTails,
                              ),
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 8, 17, 8),
                                child: Text(
                                  '0% idle CPU & native Rust MTProto 🦀',
                                  style: TextStyle(
                                    fontSize: s.messageFontSize,
                                    color: colors.bubbleTextOutgoing,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),

              _GroupHeader('COLOR THEME'),
              _IosSettingsGroup(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final mode in TeleFastThemeMode.values)
                          ChoiceChip(
                            label: Text(mode.label),
                            selected: s.themeMode == mode,
                            onSelected: (_) => repository.setThemeMode(mode),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Telegram Cloud Themes (`account.getThemes`)
              Row(
                children: [
                  const Expanded(child: _GroupHeader('TELEGRAM CLOUD THEMES')),
                  TextButton.icon(
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      repository.loadCloudThemes();
                    },
                    icon: const Icon(CupertinoIcons.cloud_download, size: 15),
                    label: const Text('Sync', style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
              if (repository.cloudThemes.isEmpty)
                _IosSettingsGroup(
                  children: [
                    ListTile(
                      leading: Icon(
                        CupertinoIcons.cloud,
                        color: theme.colorScheme.primary,
                      ),
                      title: const Text('Sync Telegram Cloud Themes'),
                      subtitle: Text(
                        'Fetch official dark/light themes from Telegram',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.secondaryText,
                        ),
                      ),
                      onTap: repository.loadCloudThemes,
                    ),
                  ],
                )
              else
                SizedBox(
                  height: 92,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: repository.cloudThemes.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (_, idx) {
                      final ct = repository.cloudThemes[idx];
                      final selected = repository.activeCloudTheme?.id == ct.id &&
                          repository.activeCloudTheme?.isDark == ct.isDark;
                      final bgColors = ct.wallpaperColors.length >= 2
                          ? ct.wallpaperColors.take(2).map(Color.new).toList()
                          : [
                              ct.isDark
                                  ? const Color(0xFF17212B)
                                  : const Color(0xFFE7EFF7),
                              Color(ct.accentArgb).withValues(alpha: 0.42),
                            ];
                      return GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          repository.applyCloudTheme(ct);
                        },
                        child: Container(
                          width: 92,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: bgColors,
                            ),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: selected
                                  ? theme.colorScheme.primary
                                  : Colors.white.withValues(alpha: 0.25),
                              width: selected ? 2.4 : 1,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Container(
                                    width: 16,
                                    height: 16,
                                    decoration: BoxDecoration(
                                      color: Color(ct.accentArgb),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  if (ct.emoticon != null)
                                    Text(
                                      ct.emoticon!,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                ],
                              ),
                              Text(
                                ct.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: ct.isDark
                                      ? Colors.white
                                      : const Color(0xFF111111),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 16),

              _GroupHeader('ACCENT COLOR'),
              _IosSettingsGroup(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final accent in AccentOverrideChoice.values)
                          GestureDetector(
                            onTap: () => repository.setAccentOverride(accent),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: accent.argb != null
                                        ? Color(accent.argb!)
                                        : theme.colorScheme.primary,
                                    border: Border.all(
                                      color: s.accentOverride == accent
                                          ? theme.colorScheme.onSurface
                                          : Colors.transparent,
                                      width: 2.4,
                                    ),
                                  ),
                                  child: s.accentOverride == accent
                                      ? const Icon(
                                          CupertinoIcons.checkmark_alt,
                                          size: 18,
                                          color: Colors.white,
                                        )
                                      : null,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  accent.label,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: s.accentOverride == accent
                                        ? theme.colorScheme.onSurface
                                        : colors.secondaryText,
                                    fontWeight: s.accentOverride == accent
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              _GroupHeader('TEXT & CORNERS'),
              _IosSettingsGroup(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Text Size'),
                        Text(
                          '${s.messageFontSize.toStringAsFixed(1)} pt',
                          style: TextStyle(color: colors.secondaryText),
                        ),
                      ],
                    ),
                  ),
                  Slider(
                    value: s.messageFontSize,
                    min: 12.0,
                    max: 20.0,
                    divisions: 16,
                    onChanged: (v) => repository
                        .updateSettings(s.copyWith(messageFontSize: v)),
                  ),
                  Divider(height: 0.5, indent: 16, color: colors.subtleBorder),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Message Corners'),
                        Text(
                          '${s.bubbleCornerRadius.round()} px',
                          style: TextStyle(color: colors.secondaryText),
                        ),
                      ],
                    ),
                  ),
                  Slider(
                    value: s.bubbleCornerRadius,
                    min: 8.0,
                    max: 22.0,
                    divisions: 14,
                    onChanged: (v) => repository
                        .updateSettings(s.copyWith(bubbleCornerRadius: v)),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              _IosSettingsGroup(
                children: [
                  _IosSwitchTile(
                    title: 'Chat Doodle Wallpaper',
                    value: s.showWallpaper,
                    onChanged: (v) =>
                        repository.updateSettings(s.copyWith(showWallpaper: v)),
                  ),
                  _IosSwitchTile(
                    title: '24-Hour Time',
                    value: s.use24hTime,
                    onChanged: (v) =>
                        repository.updateSettings(s.copyWith(use24hTime: v)),
                  ),
                  _IosSwitchTile(
                    title: 'Compact Chat List',
                    value: s.compactChatList,
                    onChanged: (v) => repository
                        .updateSettings(s.copyWith(compactChatList: v)),
                  ),
                  _IosSwitchTile(
                    title: 'Show Unread Badges',
                    value: s.showUnreadBadges,
                    showDivider: false,
                    onChanged: (v) => repository
                        .updateSettings(s.copyWith(showUnreadBadges: v)),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}

class ChatEmojiSettingsScreen extends StatelessWidget {
  const ChatEmojiSettingsScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final s = repository.settings;

        return _LiquidSubpageScaffold(
          title: 'Chat & Emoji',
          glassEnabled: repository.tweaks.transparentBars,
          children: [
              _GroupHeader('EMOJI'),
              _IosSettingsGroup(
                children: [
                  _IosSwitchTile(
                    title: 'Large (Jumbo) Emojis',
                    value: s.largeEmoji,
                    onChanged: (v) =>
                        repository.updateSettings(s.copyWith(largeEmoji: v)),
                  ),
                  _IosSwitchTile(
                    title: 'Auto-Replace Emoticons (:), <3)',
                    value: s.replaceEmojiAutomatically,
                    onChanged: (v) => repository.updateSettings(
                      s.copyWith(replaceEmojiAutomatically: v),
                    ),
                  ),
                  _IosSwitchTile(
                    title: 'Suggest Emoji by :keyword',
                    value: s.suggestEmojiByKeyword,
                    showDivider: false,
                    onChanged: (v) => repository
                        .updateSettings(s.copyWith(suggestEmojiByKeyword: v)),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _GroupHeader('QUICK REACTION'),
              _IosSettingsGroup(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final emoji in quickReactions)
                          ChoiceChip(
                            label: Text(
                              emoji,
                              style: const TextStyle(fontSize: 18),
                            ),
                            selected: s.quickReaction == emoji,
                            onSelected: (_) => repository.updateSettings(
                              s.copyWith(quickReaction: emoji),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _GroupHeader('MESSAGING'),
              _IosSettingsGroup(
                children: [
                  _IosSwitchTile(
                    title: 'Send Typing Status',
                    value: s.sendTypingStatus,
                    onChanged: (v) => repository
                        .updateSettings(s.copyWith(sendTypingStatus: v)),
                  ),
                  _IosSwitchTile(
                    title: 'Auto-Mark Chats as Read',
                    value: s.autoMarkRead,
                    onChanged: (v) =>
                        repository.updateSettings(s.copyWith(autoMarkRead: v)),
                  ),
                  _IosSwitchTile(
                    title: 'Confirm Before Deleting',
                    value: s.confirmDeleteMessage,
                    showDivider: false,
                    onChanged: (v) => repository.updateSettings(
                      s.copyWith(confirmDeleteMessage: v),
                    ),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}

/// TeleFast Settings Hub matching reference `#28`:
/// Centered TeleFast badge + version + 5 structured monochrome outline-icon categories
/// (`General`, `Appearance`, `Chat`, `Passcode`, `Other`) + open-source links card.
class TeleFastTweaksScreen extends StatelessWidget {
  const TeleFastTweaksScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;
        final t = repository.tweaks;

        return _LiquidSubpageScaffold(
          title: '',
          glassEnabled: t.transparentBars,
          trailing: LiquidGlassButton(
            enabled: t.transparentBars,
            height: 40,
            minWidth: 40,
            padding: EdgeInsets.zero,
            onTap: () {
              final pretty = const JsonEncoder.withIndent('  ')
                  .convert(t.toJson());
              Clipboard.setData(ClipboardData(text: pretty));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('TeleFast Settings JSON copied')),
              );
            },
            child: Icon(
              CupertinoIcons.share,
              size: 19,
              color: theme.colorScheme.onSurface,
            ),
          ),
          children: [
            Center(
              child: Container(
                width: 78,
                height: 78,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Icon(
                  CupertinoIcons.bolt_fill,
                  size: 40,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Center(
              child: Text(
                'TeleFast',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Center(
              child: Text(
                'v${repository.coreVersion} (Rust MTProto)',
                style: TextStyle(fontSize: 13.5, color: colors.secondaryText),
              ),
            ),
            const SizedBox(height: 22),

            // 5-Section Category Card (`#28`)
            _IosSettingsGroup(
              children: [
                _OutlineSettingsTile(
                  icon: CupertinoIcons.square_grid_2x2,
                  title: 'General',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          _TeleFastGeneralSubpage(repository: repository),
                    ),
                  ),
                ),
                _OutlineSettingsTile(
                  icon: CupertinoIcons.paintbrush,
                  title: 'Appearance',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          _TeleFastAppearanceSubpage(repository: repository),
                    ),
                  ),
                ),
                _OutlineSettingsTile(
                  icon: CupertinoIcons.chat_bubble,
                  title: 'Chat',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          _TeleFastChatSubpage(repository: repository),
                    ),
                  ),
                ),
                _OutlineSettingsTile(
                  icon: CupertinoIcons.lock,
                  title: 'Passcode',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          PrivacySecuritySettingsScreen(repository: repository),
                    ),
                  ),
                ),
                _OutlineSettingsTile(
                  icon: CupertinoIcons.star,
                  title: 'Other',
                  showDivider: false,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          _TeleFastOtherSubpage(repository: repository),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Links & Project Card (`#28`)
            _IosSettingsGroup(
              children: [
                _OutlineSettingsTile(
                  icon: CupertinoIcons.link,
                  title: 'Source Code',
                  trailingAccentText: 'GitHub',
                  onTap: () => launchUrl(
                    Uri.parse('https://github.com/JeffCortez23/telefast'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                _OutlineSettingsTile(
                  icon: CupertinoIcons.doc_on_clipboard,
                  title: 'Export Settings Backup',
                  subtitle: 'Copy JSON configuration to clipboard',
                  showDivider: false,
                  onTap: () {
                    final pretty = const JsonEncoder.withIndent('  ')
                        .convert(t.toJson());
                    Clipboard.setData(ClipboardData(text: pretty));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('TeleFast Settings JSON copied'),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _TeleFastGeneralSubpage extends StatelessWidget {
  const _TeleFastGeneralSubpage({required this.repository});
  final TeleFastRepository repository;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final t = repository.tweaks;
        return _LiquidSubpageScaffold(
          title: 'General',
          glassEnabled: t.transparentBars,
          children: [
            _GroupHeader('PRIVACY'),
            _IosSettingsGroup(
              children: [
                _IosSwitchTile(
                  title: 'Hide Phone Number',
                  subtitle: 'Mask your phone number in Settings & Profile',
                  value: t.hidePhoneNumber,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(hidePhoneNumber: v)),
                ),
                _IosSwitchTile(
                  title: 'Show Peer & Message IDs',
                  subtitle: 'Display numeric Telegram IDs in Info & Menus',
                  value: t.showIds,
                  showDivider: false,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(showIds: v)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _GroupHeader('BEHAVIOR & CONFIRMATIONS'),
            _IosSettingsGroup(
              children: [
                _IosSwitchTile(
                  title: 'Ignore Muted Count in Badges',
                  subtitle: 'Only count unmuted chats on the Chats badge',
                  value: t.ignoreMutedCount,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(ignoreMutedCount: v)),
                ),
                _IosSwitchTile(
                  title: 'Ask Before Calling',
                  subtitle: 'Confirm before placing voice or video calls',
                  value: t.askBeforeCall,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(askBeforeCall: v)),
                ),
                _IosSwitchTile(
                  title: 'Confirm Voice & Video Notes',
                  value: t.confirmBeforeAvMessage,
                  onChanged: (v) => repository.updateTweaks(
                    t.copyWith(confirmBeforeAvMessage: v),
                  ),
                ),
                _IosSwitchTile(
                  title: 'Disable Number Rounding',
                  subtitle: 'Show exact member/view counts',
                  value: t.disableNumberRounding,
                  showDivider: false,
                  onChanged: (v) => repository.updateTweaks(
                    t.copyWith(disableNumberRounding: v),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _TeleFastAppearanceSubpage extends StatelessWidget {
  const _TeleFastAppearanceSubpage({required this.repository});
  final TeleFastRepository repository;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final t = repository.tweaks;
        return _LiquidSubpageScaffold(
          title: 'Appearance',
          glassEnabled: t.transparentBars,
          children: [
            _GroupHeader('INTERFACE & LIQUID GLASS'),
            _IosSettingsGroup(
              children: [
                _IosSwitchTile(
                  title: 'Liquid Glass Floating Bars',
                  subtitle: 'Translucent floating header, composer & tab bar',
                  value: t.transparentBars,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(transparentBars: v)),
                ),
                _IosSwitchTile(
                  title: 'Show Folder Pill Bar on Top',
                  value: t.showFoldersOnTop,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(showFoldersOnTop: v)),
                ),
                _IosSwitchTile(
                  title: 'Hide "All" Folder Tab',
                  value: t.hideAllChatsFolder,
                  onChanged: (v) => repository.updateTweaks(
                    t.copyWith(hideAllChatsFolder: v),
                  ),
                ),
                _IosSwitchTile(
                  title: 'Show Seconds in Timestamps',
                  value: t.showSecondsInTime,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(showSecondsInTime: v)),
                ),
                _IosSwitchTile(
                  title: 'Disable Bubble Tails',
                  value: t.disableBubbleTails,
                  showDivider: false,
                  onChanged: (v) => repository.updateTweaks(
                    t.copyWith(disableBubbleTails: v),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _TeleFastChatSubpage extends StatelessWidget {
  const _TeleFastChatSubpage({required this.repository});
  final TeleFastRepository repository;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final t = repository.tweaks;
        final colors = Theme.of(context).extension<TeleFastColors>()!;
        return _LiquidSubpageScaffold(
          title: 'Chat',
          glassEnabled: t.transparentBars,
          children: [
            _GroupHeader('STICKERS'),
            _IosSettingsGroup(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Sticker Size',
                        style: TextStyle(fontSize: 15.5),
                      ),
                      Text(
                        '${t.stickerSize.round()} px',
                        style: TextStyle(color: colors.secondaryText),
                      ),
                    ],
                  ),
                ),
                Slider(
                  value: t.stickerSize,
                  min: 100,
                  max: 220,
                  divisions: 12,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(stickerSize: v)),
                ),
                Divider(height: 0.5, indent: 16, color: colors.subtleBorder),
                _IosSwitchTile(
                  title: 'Confirm Before Sending Sticker',
                  value: t.confirmBeforeSendingSticker,
                  onChanged: (v) => repository.updateTweaks(
                    t.copyWith(confirmBeforeSendingSticker: v),
                  ),
                ),
                _IosSwitchTile(
                  title: 'Hide Time on Stickers',
                  value: t.hideTimeOnSticker,
                  showDivider: false,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(hideTimeOnSticker: v)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _GroupHeader('GESTURES & SCROLLING'),
            _IosSettingsGroup(
              children: [
                _IosSwitchTile(
                  title: 'Swipe Message to Reply',
                  value: t.swipeToReply,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(swipeToReply: v)),
                ),
                _IosSwitchTile(
                  title: 'Hide Keyboard on Chat Scroll',
                  value: t.hideKeyboardOnScroll,
                  onChanged: (v) => repository.updateTweaks(
                    t.copyWith(hideKeyboardOnScroll: v),
                  ),
                ),
                _OutlineSettingsTile(
                  icon: CupertinoIcons.hand_draw,
                  title: 'Double-Tap Action',
                  trailingAccentText: t.doubleTapAction.label,
                  showDivider: false,
                  onTap: () {
                    showCupertinoModalPopup<void>(
                      context: context,
                      builder: (ctx) => CupertinoActionSheet(
                        title: const Text('Double-Tap on Message'),
                        actions: [
                          for (final action in MessageDoubleTapAction.values)
                            CupertinoActionSheetAction(
                              onPressed: () {
                                Navigator.pop(ctx);
                                repository.updateTweaks(
                                  t.copyWith(doubleTapAction: action),
                                );
                              },
                              child: Text(action.label),
                            ),
                        ],
                        cancelButton: CupertinoActionSheetAction(
                          isDefaultAction: true,
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Cancel'),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            _GroupHeader('MESSAGE CONTEXT MENU'),
            _IosSettingsGroup(
              children: [
                _IosSwitchTile(
                  title: 'Inline Translate',
                  value: t.showTranslate,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(showTranslate: v)),
                ),
                _IosSwitchTile(
                  title: 'Forward Without Quote',
                  value: t.showNoQuoteForward,
                  onChanged: (v) => repository.updateTweaks(
                    t.copyWith(showNoQuoteForward: v),
                  ),
                ),
                _IosSwitchTile(
                  title: 'Save to Saved Messages',
                  value: t.showSaveToSaved,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(showSaveToSaved: v)),
                ),
                _IosSwitchTile(
                  title: 'Repeat Message (+1)',
                  value: t.showRepeatMessage,
                  onChanged: (v) => repository.updateTweaks(
                    t.copyWith(showRepeatMessage: v),
                  ),
                ),
                _IosSwitchTile(
                  title: 'Message Details Inspector',
                  value: t.showMessageDetails,
                  showDivider: false,
                  onChanged: (v) => repository.updateTweaks(
                    t.copyWith(showMessageDetails: v),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _TeleFastOtherSubpage extends StatelessWidget {
  const _TeleFastOtherSubpage({required this.repository});
  final TeleFastRepository repository;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final t = repository.tweaks;
        return _LiquidSubpageScaffold(
          title: 'Other',
          glassEnabled: t.transparentBars,
          children: [
            _GroupHeader('ENGINE & DIAGNOSTICS'),
            _IosSettingsGroup(
              children: [
                _OutlineSettingsTile(
                  icon: CupertinoIcons.bolt,
                  title: 'Rust MTProto Core',
                  trailingAccentText: 'v${repository.coreVersion}',
                  onTap: () {},
                ),
                _OutlineSettingsTile(
                  icon: CupertinoIcons.trash,
                  title: 'Clear Local Media Cache',
                  onTap: () {
                    repository.clearMediaCache();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Media cache cleared')),
                    );
                  },
                ),
                _OutlineSettingsTile(
                  icon: CupertinoIcons.doc_on_clipboard,
                  title: 'Copy Settings JSON',
                  showDivider: false,
                  onTap: () {
                    final pretty = const JsonEncoder.withIndent('  ')
                        .convert(t.toJson());
                    Clipboard.setData(ClipboardData(text: pretty));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('TeleFast Settings JSON copied'),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class PrivacySecuritySettingsScreen extends StatelessWidget {
  const PrivacySecuritySettingsScreen({super.key, required this.repository});
  final TeleFastRepository repository;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final t = repository.tweaks;
        return _LiquidSubpageScaffold(
          title: 'Privacy and Security',
          glassEnabled: t.transparentBars,
          children: [
            _GroupHeader('PRIVACY'),
            _IosSettingsGroup(
              children: [
                _IosSwitchTile(
                  title: 'Hide Phone Number',
                  subtitle: 'Mask phone number in Settings & Profile',
                  value: t.hidePhoneNumber,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(hidePhoneNumber: v)),
                ),
                _IosSwitchTile(
                  title: 'Ask Before Calling',
                  value: t.askBeforeCall,
                  showDivider: false,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(askBeforeCall: v)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _GroupHeader('SECURITY'),
            _IosSettingsGroup(
              children: [
                _OutlineSettingsTile(
                  icon: CupertinoIcons.device_laptop,
                  title: 'Active Sessions',
                  trailingAccentText: repository.sessions.isNotEmpty
                      ? '${repository.sessions.length}'
                      : 'View',
                  showDivider: false,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          ActiveSessionsScreen(repository: repository),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class ChatFoldersSettingsScreen extends StatelessWidget {
  const ChatFoldersSettingsScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  String _describeFolder(ChatFolder f) {
    final parts = <String>[];
    if (f.contacts) parts.add('Contacts');
    if (f.nonContacts) parts.add('Non-Contacts');
    if (f.groups) parts.add('Groups');
    if (f.broadcasts) parts.add('Channels');
    if (f.bots) parts.add('Bots');
    if (f.includePeers.isNotEmpty) parts.add('${f.includePeers.length} chats');
    if (f.excludeRead) parts.add('Unread only');
    return parts.isEmpty ? 'Custom folder' : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final colors = Theme.of(context).extension<TeleFastColors>()!;
        final folders = repository.folders;
        return _LiquidSubpageScaffold(
          title: 'Chat Folders',
          glassEnabled: repository.tweaks.transparentBars,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          FolderEditorScreen(repository: repository),
                    ),
                  );
                },
                icon: const Icon(CupertinoIcons.add, size: 18),
                label: const Text(
                  'Create New Folder',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            _GroupHeader('TELEGRAM FOLDERS (${folders.length})'),
            if (folders.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Text(
                    'No custom chat folders synced yet',
                    style: TextStyle(color: colors.secondaryText),
                  ),
                ),
              )
            else
              _IosSettingsGroup(
                children: [
                  for (var i = 0; i < folders.length; i++) ...[
                    ListTile(
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => FolderEditorScreen(
                              repository: repository,
                              existing: folders[i],
                            ),
                          ),
                        );
                      },
                      leading: CircleAvatar(
                        backgroundColor: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.14),
                        child: Text(
                          (folders[i].emoticon?.trim().isNotEmpty ?? false)
                              ? folders[i].emoticon!.trim()
                              : '📁',
                          style: const TextStyle(fontSize: 18),
                        ),
                      ),
                      title: Text(
                        folders[i].title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15.5,
                        ),
                      ),
                      subtitle: Text(
                        _describeFolder(folders[i]),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.secondaryText,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: 'Delete folder',
                        icon: const Icon(
                          CupertinoIcons.trash,
                          size: 18,
                          color: Color(0xFFFF3B30),
                        ),
                        onPressed: () async {
                          final ok = await showCupertinoDialog<bool>(
                            context: context,
                            builder: (ctx) => CupertinoAlertDialog(
                              title: Text('Delete "${folders[i].title}"?'),
                              content: const Text(
                                'Chats inside will stay in All Chats.',
                              ),
                              actions: [
                                CupertinoDialogAction(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('Cancel'),
                                ),
                                CupertinoDialogAction(
                                  isDestructiveAction: true,
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('Delete'),
                                ),
                              ],
                            ),
                          );
                          if (ok == true) {
                            repository.deleteFolder(folders[i].id);
                          }
                        },
                      ),
                    ),
                    if (i + 1 < folders.length)
                      Divider(
                        height: 0.5,
                        indent: 68,
                        color: colors.subtleBorder.withValues(alpha: 0.6),
                      ),
                  ],
                ],
              ),
          ],
        );
      },
    );
  }
}

class PowerSavingSettingsScreen extends StatelessWidget {
  const PowerSavingSettingsScreen({super.key, required this.repository});
  final TeleFastRepository repository;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final t = repository.tweaks;
        final s = repository.settings;
        return _LiquidSubpageScaffold(
          title: 'Power Saving',
          glassEnabled: t.transparentBars,
          children: [
            _GroupHeader('VISUAL EFFECTS'),
            _IosSettingsGroup(
              children: [
                _IosSwitchTile(
                  title: 'Liquid Glass Blur Effects',
                  subtitle: 'Turn off to save GPU power on low battery',
                  value: t.transparentBars,
                  onChanged: (v) =>
                      repository.updateTweaks(t.copyWith(transparentBars: v)),
                ),
                _IosSwitchTile(
                  title: 'Chat Doodle Wallpaper',
                  value: s.showWallpaper,
                  onChanged: (v) =>
                      repository.updateSettings(s.copyWith(showWallpaper: v)),
                ),
                _IosSwitchTile(
                  title: 'Auto-Download Media',
                  value: repository.autoDownloadMedia,
                  showDivider: false,
                  onChanged: repository.setAutoDownloadMedia,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class DataStorageSettingsScreen extends StatelessWidget {
  const DataStorageSettingsScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        return _LiquidSubpageScaffold(
          title: 'Data and Storage',
          glassEnabled: repository.tweaks.transparentBars,
          children: [
              _GroupHeader('AUTOMATIC MEDIA DOWNLOAD'),
              _IosSettingsGroup(
                children: [
                  _IosSwitchTile(
                    title: 'Auto-Download Photos & Stickers',
                    value: repository.autoDownloadMedia,
                    showDivider: false,
                    onChanged: repository.setAutoDownloadMedia,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _GroupHeader('LOCAL CACHE'),
              _IosSettingsGroup(
                children: [
                  _IosSettingsTile(
                    icon: CupertinoIcons.trash_fill,
                    iconBg: const Color(0xFFFF3B30),
                    title: 'Clear Media Cache',
                    showDivider: false,
                    showChevron: false,
                    onTap: () => repository.clearMediaCache(),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}

class ActiveSessionsScreen extends StatefulWidget {
  const ActiveSessionsScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<ActiveSessionsScreen> createState() => _ActiveSessionsScreenState();
}

class _ActiveSessionsScreenState extends State<ActiveSessionsScreen> {
  @override
  void initState() {
    super.initState();
    widget.repository.loadActiveSessions();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;
        final sessions = widget.repository.sessions;
        final glassEnabled = widget.repository.tweaks.transparentBars;
        final topInset = MediaQuery.of(context).padding.top;

        return Scaffold(
          backgroundColor: colors.iosGroupedBg,
          body: Stack(
            children: [
              widget.repository.loadingSessions && sessions.isEmpty
                  ? const Center(child: CupertinoActivityIndicator(radius: 14))
                  : sessions.isEmpty
                      ? Center(
                          child: Text(
                            'No active sessions reported',
                            style: TextStyle(color: colors.secondaryText),
                          ),
                        )
                      : ListView(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            topInset + 68,
                            16,
                            36,
                          ),
                          children: [
                            _GroupHeader('ACTIVE SESSIONS (${sessions.length})'),
                            _IosSettingsGroup(
                              children: [
                                for (var i = 0; i < sessions.length; i++) ...[
                                  ListTile(
                                    leading: Container(
                                      width: 32,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        color: sessions[i].current
                                            ? const Color(0xFF34C759)
                                            : const Color(0xFF007AFF),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Icon(
                                        sessions[i]
                                                    .platform
                                                    .toLowerCase()
                                                    .contains('android') ||
                                                sessions[i]
                                                    .platform
                                                    .toLowerCase()
                                                    .contains('ios')
                                            ? CupertinoIcons
                                                .device_phone_portrait
                                            : CupertinoIcons.device_laptop,
                                        color: Colors.white,
                                        size: 18,
                                      ),
                                    ),
                                    title: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            sessions[i].deviceModel,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 15,
                                            ),
                                          ),
                                        ),
                                        if (sessions[i].current)
                                          Text(
                                            'This device',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: theme.colorScheme.primary,
                                            ),
                                          ),
                                      ],
                                    ),
                                    subtitle: Text(
                                      '${sessions[i].appName} ${sessions[i].appVersion} · ${sessions[i].platform}\n${sessions[i].country} · ${sessions[i].ip}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.secondaryText,
                                      ),
                                    ),
                                    isThreeLine: true,
                                    trailing: sessions[i].current
                                        ? null
                                        : IconButton(
                                            tooltip: 'Terminate session',
                                            icon: const Icon(
                                              CupertinoIcons.xmark_circle_fill,
                                              color: Color(0xFFFF3B30),
                                            ),
                                            onPressed: () => widget.repository
                                                .terminateSession(
                                              sessions[i].hash,
                                            ),
                                          ),
                                  ),
                                  if (i + 1 < sessions.length)
                                    Divider(
                                      height: 0.5,
                                      indent: 60,
                                      color: colors.subtleBorder,
                                    ),
                                ],
                              ],
                            ),
                          ],
                        ),
              Positioned(
                top: topInset + 8,
                left: 14,
                right: 14,
                child: Row(
                  children: [
                    LiquidGlassButton(
                      enabled: glassEnabled,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      onTap: () => Navigator.of(context).maybePop(),
                      child: Icon(
                        CupertinoIcons.chevron_back,
                        size: 20,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const Spacer(),
                    LiquidGlassSurface(
                      enabled: glassEnabled,
                      borderRadius: BorderRadius.circular(22),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      child: const Text(
                        'Devices',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.25,
                        ),
                      ),
                    ),
                    const Spacer(),
                    LiquidGlassButton(
                      enabled: glassEnabled,
                      padding: EdgeInsets.zero,
                      onTap: widget.repository.loadActiveSessions,
                      child: Icon(
                        CupertinoIcons.refresh,
                        size: 19,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LiquidSubpageScaffold extends StatelessWidget {
  const _LiquidSubpageScaffold({
    required this.title,
    required this.glassEnabled,
    required this.children,
    this.trailing,
  });

  final String title;
  final bool glassEnabled;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    final topInset = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: colors.iosGroupedBg,
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.fromLTRB(16, topInset + 64, 16, 36),
            children: children,
          ),
          Positioned(
            top: topInset + 8,
            left: 14,
            right: 14,
            child: Row(
              children: [
                LiquidGlassButton(
                  enabled: glassEnabled,
                  height: 40,
                  minWidth: 40,
                  padding: EdgeInsets.zero,
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Icon(
                    CupertinoIcons.back,
                    size: 20,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const Spacer(),
                if (title.isNotEmpty)
                  LiquidGlassSurface(
                    enabled: glassEnabled,
                    borderRadius: BorderRadius.circular(20),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 9,
                    ),
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.25,
                      ),
                    ),
                  ),
                const Spacer(),
                trailing ?? const SizedBox(width: 40),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OutlineSettingsTile extends StatelessWidget {
  const _OutlineSettingsTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailingAccentText,
    this.showDivider = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? trailingAccentText;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 21,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.84),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 1.5),
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colors.secondaryText,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailingAccentText != null)
                  Text(
                    trailingAccentText!,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: theme.colorScheme.primary,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (showDivider)
          Divider(
            height: 0.5,
            indent: 54,
            color: colors.subtleBorder.withValues(alpha: 0.6),
          ),
      ],
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<TeleFastColors>()!;
    return Padding(
      padding: const EdgeInsets.only(left: 14, bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: colors.secondaryText,
        ),
      ),
    );
  }
}

class _IosSettingsGroup extends StatelessWidget {
  const _IosSettingsGroup({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).extension<TeleFastColors>()!;
    return Material(
      color: colors.iosCardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.045),
          width: 0.7,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

class _IosSettingsTile extends StatelessWidget {
  const _IosSettingsTile({
    required this.icon,
    required this.iconBg,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailingText,
    this.showDivider = true,
    this.showChevron = true,
  });

  final IconData icon;
  final Color iconBg;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final String? trailingText;
  final bool showDivider;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<TeleFastColors>()!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10.5),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: iconBg,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: Colors.white, size: 17),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 1.5),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colors.secondaryText,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailingText != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(
                      trailingText!,
                      style: TextStyle(
                        fontSize: 15,
                        color: colors.secondaryText,
                      ),
                    ),
                  ),
                if (showChevron)
                  Icon(
                    CupertinoIcons.chevron_forward,
                    size: 16,
                    color: colors.secondaryText.withValues(alpha: 0.7),
                  ),
              ],
            ),
          ),
        ),
        if (showDivider)
          Divider(
            height: 0.5,
            indent: 56,
            color: colors.subtleBorder.withValues(alpha: 0.7),
          ),
      ],
    );
  }
}

class _IosSwitchTile extends StatelessWidget {
  const _IosSwitchTile({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.showDivider = true,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<TeleFastColors>()!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 15.5)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.secondaryText,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              CupertinoSwitch(
                value: value,
                activeTrackColor: const Color(0xFF34C759),
                onChanged: onChanged,
              ),
            ],
          ),
        ),
        if (showDivider)
          Divider(
            height: 0.5,
            indent: 16,
            color: colors.subtleBorder.withValues(alpha: 0.7),
          ),
      ],
    );
  }
}
