import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/emoji_catalog.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;
        final acc = repository.account;
        final s = repository.settings;

        return Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              if (acc != null)
                Card(
                  margin: const EdgeInsets.only(bottom: 18),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        AvatarView(
                          peerId: acc.id,
                          title: acc.displayName,
                          avatarPath: acc.avatarPath,
                          radius: 30,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                acc.displayName,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (acc.username != null &&
                                  acc.username!.isNotEmpty)
                                Text(
                                  '@${acc.username}',
                                  style: TextStyle(color: colors.secondaryText),
                                ),
                              if (acc.phone != null && acc.phone!.isNotEmpty)
                                Text(
                                  '+${acc.phone}',
                                  style: TextStyle(
                                    color: colors.secondaryText,
                                    fontSize: 12.5,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // --- Appearance ---
              _SectionTitle(label: 'Appearance'),
              const SizedBox(height: 8),
              Wrap(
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
              const SizedBox(height: 14),
              Text(
                'Accent Color',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.secondaryText,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final accent in AccentOverrideChoice.values)
                    ChoiceChip(
                      avatar: accent.argb != null
                          ? CircleAvatar(
                              radius: 8,
                              backgroundColor: Color(accent.argb!),
                            )
                          : null,
                      label: Text(accent.label),
                      selected: s.accentOverride == accent,
                      onSelected: (_) => repository.setAccentOverride(accent),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Message font size (${s.messageFontSize.toStringAsFixed(1)} pt)',
                ),
                subtitle: Slider(
                  value: s.messageFontSize,
                  min: 12.0,
                  max: 20.0,
                  divisions: 16,
                  onChanged: (v) => repository
                      .updateSettings(s.copyWith(messageFontSize: v)),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Bubble corner radius (${s.bubbleCornerRadius.round()} px)',
                ),
                subtitle: Slider(
                  value: s.bubbleCornerRadius,
                  min: 6.0,
                  max: 22.0,
                  divisions: 16,
                  onChanged: (v) => repository
                      .updateSettings(s.copyWith(bubbleCornerRadius: v)),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Chat doodle wallpaper'),
                subtitle: const Text('Subtle ZapFast vector doodle background'),
                value: s.showWallpaper,
                onChanged: (v) =>
                    repository.updateSettings(s.copyWith(showWallpaper: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('24-hour clock'),
                value: s.use24hTime,
                onChanged: (v) =>
                    repository.updateSettings(s.copyWith(use24hTime: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Compact chat list'),
                value: s.compactChatList,
                onChanged: (v) =>
                    repository.updateSettings(s.copyWith(compactChatList: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show unread badges'),
                value: s.showUnreadBadges,
                onChanged: (v) =>
                    repository.updateSettings(s.copyWith(showUnreadBadges: v)),
              ),

              const Divider(height: 28),

              // --- Chat, Emoji & Reactions ---
              _SectionTitle(label: 'Chat & Emoji'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Large (jumbo) emojis'),
                subtitle: const Text('Render 1–3 emojis large without a bubble'),
                value: s.largeEmoji,
                onChanged: (v) =>
                    repository.updateSettings(s.copyWith(largeEmoji: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-replace emoticons'),
                subtitle: const Text('Convert :) , <3 , :D on space'),
                value: s.replaceEmojiAutomatically,
                onChanged: (v) => repository.updateSettings(
                  s.copyWith(replaceEmojiAutomatically: v),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Suggest emoji by :keyword'),
                subtitle: const Text('Autocomplete :fire, :amor, :risa, etc.'),
                value: s.suggestEmojiByKeyword,
                onChanged: (v) => repository
                    .updateSettings(s.copyWith(suggestEmojiByKeyword: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Send typing status'),
                value: s.sendTypingStatus,
                onChanged: (v) =>
                    repository.updateSettings(s.copyWith(sendTypingStatus: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-mark chats as read'),
                value: s.autoMarkRead,
                onChanged: (v) =>
                    repository.updateSettings(s.copyWith(autoMarkRead: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Confirm before deleting message'),
                value: s.confirmDeleteMessage,
                onChanged: (v) => repository
                    .updateSettings(s.copyWith(confirmDeleteMessage: v)),
              ),
              const SizedBox(height: 6),
              Text(
                'Quick Double-Tap Reaction',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.secondaryText,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final emoji in quickReactions)
                    ChoiceChip(
                      label: Text(emoji, style: const TextStyle(fontSize: 18)),
                      selected: s.quickReaction == emoji,
                      onSelected: (_) => repository
                          .updateSettings(s.copyWith(quickReaction: emoji)),
                    ),
                ],
              ),

              const Divider(height: 28),

              // --- Data, Storage & Privacy ---
              _SectionTitle(label: 'Data, Storage & Devices'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-download media'),
                subtitle: const Text(
                  'Automatically fetch photo & sticker previews when opening chats',
                ),
                value: s.autoDownloadMedia,
                onChanged: repository.setAutoDownloadMedia,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.devices_rounded),
                title: const Text('Active Sessions (Devices)'),
                subtitle: const Text('View and terminate linked Telegram devices'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ActiveSessionsScreen(repository: repository),
                    ),
                  );
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cleaning_services_rounded),
                title: const Text('Clear media cache'),
                subtitle: const Text(
                  'Removes cached photos, avatars, and stickers',
                ),
                onTap: () {
                  repository.clearMediaCache();
                },
              ),

              const Divider(height: 28),

              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.memory_rounded),
                title: const Text('Engine'),
                subtitle: Text(
                  'telefast-core v${repository.coreVersion} (Rust MTProto + SQLite WAL)',
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Sign Out'),
                onPressed: () {
                  repository.signOut();
                  Navigator.of(context).popUntil((r) => r.isFirst);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.w700,
          ),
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

        return Scaffold(
          appBar: AppBar(
            title: const Text('Active Sessions'),
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                onPressed: widget.repository.loadActiveSessions,
              ),
            ],
          ),
          body: widget.repository.loadingSessions && sessions.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : sessions.isEmpty
                  ? Center(
                      child: Text(
                        'No active sessions reported',
                        style: TextStyle(color: colors.secondaryText),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(14),
                      itemCount: sessions.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final sess = sessions[i];
                        return Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: sess.current
                                  ? theme.colorScheme.primary
                                      .withValues(alpha: 0.2)
                                  : colors.subtleBorder,
                              child: Icon(
                                sess.platform.toLowerCase().contains('android') ||
                                        sess.platform.toLowerCase().contains('ios')
                                    ? Icons.smartphone_rounded
                                    : Icons.laptop_rounded,
                                color: sess.current
                                    ? theme.colorScheme.primary
                                    : colors.secondaryText,
                              ),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    sess.deviceModel,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (sess.current)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.primary,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      'This device',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: theme.colorScheme.onPrimary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            subtitle: Text(
                              '${sess.appName} ${sess.appVersion} · ${sess.platform}\n${sess.country} · ${sess.ip}',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.secondaryText,
                              ),
                            ),
                            isThreeLine: true,
                            trailing: sess.current
                                ? null
                                : IconButton(
                                    tooltip: 'Terminate session',
                                    icon: Icon(
                                      Icons.logout_rounded,
                                      color: theme.colorScheme.error,
                                    ),
                                    onPressed: () => widget.repository
                                        .terminateSession(sess.hash),
                                  ),
                          ),
                        );
                      },
                    ),
        );
      },
    );
  }
}
