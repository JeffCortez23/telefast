import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';
import '../../conversation/views/conversation_screen.dart';
import '../../settings/views/settings_screen.dart';

class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  final _searchController = TextEditingController();
  bool _searching = false;
  String _query = '';
  int? _selectedFolderId; // null = All, -1 = Archived

  @override
  void dispose() {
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

      if (q.isEmpty) return true;
      return d.title.toLowerCase().contains(q) ||
          (d.username?.toLowerCase().contains(q) ?? false) ||
          d.lastMessageText.toLowerCase().contains(q);
    }).toList();
  }

  String _formatTime(int unixSecs) {
    if (unixSecs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(unixSecs * 1000);
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      final hh = dt.hour.toString().padLeft(2, '0');
      final mm = dt.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    }
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${dt.day} ${months[dt.month - 1]}';
  }

  void _openChat(DialogSummary dialog) {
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

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    final filtered = _filteredDialogs(repo);
    final archivedCount = repo.dialogs.where((d) => d.archived).length;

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
            _buildFolderTabs(repo, colors, archivedCount),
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
                      indent: 78,
                      color: colors.subtleBorder.withValues(alpha: 0.6),
                    ),
                    itemBuilder: (context, index) {
                      final d = filtered[index];
                      repo.requestAvatarIfNeeded(d.peerId, d.avatarPath);
                      return _DialogRow(
                        dialog: d,
                        timeText: _formatTime(d.lastMessageDate),
                        colors: colors,
                        onTap: () => _openChat(d),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFolderTabs(
    TeleFastRepository repo,
    TeleFastColors colors,
    int archivedCount,
  ) {
    final theme = Theme.of(context);
    return Container(
      height: 44,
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
            selected: _selectedFolderId == null,
            onTap: () => setState(() => _selectedFolderId = null),
          ),
          for (final folder in repo.folders)
            _FolderChip(
              label: folder.emoticon != null && folder.emoticon!.isNotEmpty
                  ? '${folder.emoticon} ${folder.title}'
                  : folder.title,
              selected: _selectedFolderId == folder.id,
              onTap: () => setState(() => _selectedFolderId = folder.id),
            ),
          if (archivedCount > 0)
            _FolderChip(
              label: 'Archive ($archivedCount)',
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
    final isDark = repo.themeMode != TeleFastThemeMode.light;

    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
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
                      AvatarView(
                        peerId: acc?.id ?? 0,
                        title: acc?.displayName ?? 'TeleFast',
                        avatarPath: acc?.avatarPath,
                        radius: 28,
                      ),
                      IconButton(
                        tooltip: 'Toggle Light / Dark',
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
                  Text(
                    acc?.displayName ?? 'TeleFast Account',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (acc?.username != null && acc!.username!.isNotEmpty)
                    Text(
                      '@${acc.username}',
                      style: TextStyle(color: colors.secondaryText, fontSize: 13),
                    )
                  else if (acc?.phone != null && acc!.phone!.isNotEmpty)
                    Text(
                      '+${acc.phone}',
                      style: TextStyle(color: colors.secondaryText, fontSize: 13),
                    ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.bookmark_rounded),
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
              leading: const Icon(Icons.archive_rounded),
              title: const Text('Archived Chats'),
              onTap: () {
                Navigator.pop(context);
                setState(() => _selectedFolderId = -1);
              },
            ),
            ListTile(
              leading: const Icon(Icons.settings_rounded),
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
            const Spacer(),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'TeleFast Mobile v${repo.coreVersion} · Rust Core',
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
    required this.selected,
    required this.onTap,
  });

  final String label;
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
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected
                  ? theme.colorScheme.onPrimary
                  : theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _DialogRow extends StatelessWidget {
  const _DialogRow({
    required this.dialog,
    required this.timeText,
    required this.colors,
    required this.onTap,
  });

  final DialogSummary dialog;
  final String timeText;
  final TeleFastColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            AvatarView(
              peerId: dialog.peerId,
              title: dialog.title,
              avatarPath: dialog.avatarPath,
              radius: 26,
              online: dialog.online,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (dialog.peerKind == PeerKind.group)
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
                          style: const TextStyle(
                            fontSize: 15.5,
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
                  const SizedBox(height: 4),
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
                            fontSize: 13.5,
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
                      if (dialog.unreadCount > 0)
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
