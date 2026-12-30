import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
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

        return Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (acc != null)
                Card(
                  margin: const EdgeInsets.only(bottom: 16),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        AvatarView(
                          peerId: acc.id,
                          title: acc.displayName,
                          avatarPath: acc.avatarPath,
                          radius: 28,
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
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Text(
                'Appearance',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final mode in TeleFastThemeMode.values)
                    ChoiceChip(
                      label: Text(mode.label),
                      selected: repository.themeMode == mode,
                      onSelected: (_) => repository.setThemeMode(mode),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                'Data & Storage',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-download media'),
                subtitle: const Text(
                  'Automatically fetch photo & sticker previews when opening chats',
                ),
                value: repository.autoDownloadMedia,
                onChanged: repository.setAutoDownloadMedia,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cleaning_services_rounded),
                title: const Text('Clear media cache'),
                subtitle: const Text('Removes cached photos, avatars, and stickers'),
                onTap: () {
                  repository.clearMediaCache();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Clearing media cache...')),
                  );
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
