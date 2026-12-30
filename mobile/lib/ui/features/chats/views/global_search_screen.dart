import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';
import '../../conversation/views/conversation_screen.dart';
import '../../conversation/views/media_players.dart';

/// Multi-tab Global Search screen (`Chats | Channels | Media | Links | Files | Music | Voice`)
/// matching modern Telegram Android/iOS search architecture.
class GlobalSearchScreen extends StatefulWidget {
  const GlobalSearchScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  final _ctrl = TextEditingController();
  String _query = '';
  int _tab = 0;

  static const _tabs = [
    'Chats',
    'Channels',
    'Media',
    'Links',
    'Files',
    'Music',
    'Voice',
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  List<ChatMessage> _allCachedMessages() {
    final out = <ChatMessage>[];
    for (final d in widget.repository.dialogs) {
      out.addAll(widget.repository.messagesFor(d.peerId));
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }

  void _openChat(int peerId) {
    widget.repository.selectChat(peerId);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ConversationScreen(
          repository: widget.repository,
          chatId: peerId,
        ),
      ),
    );
  }

  String _formatBytes(int? bytes) {
    final b = bytes ?? 0;
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
    return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;
        final q = _query.trim().toLowerCase();
        final dialogs = widget.repository.dialogs;

        final matchingChats = dialogs.where((d) {
          if (q.isEmpty) return true;
          return d.title.toLowerCase().contains(q) ||
              (d.username?.toLowerCase().contains(q) ?? false) ||
              d.lastMessageText.toLowerCase().contains(q);
        }).toList();

        final channels = matchingChats
            .where((d) => d.peerKind == PeerKind.channel)
            .toList();

        final allMsgs = _allCachedMessages();
        final mediaMsgs = allMsgs
            .where(
              (m) =>
                  (m.media.isPhoto ||
                      m.media.isVideo ||
                      m.media.isImageDocument) &&
                  (q.isEmpty || m.text.toLowerCase().contains(q)),
            )
            .toList();
        final linkMsgs = allMsgs
            .where(
              (m) =>
                  (m.media.isWebPage ||
                      m.text.contains('http://') ||
                      m.text.contains('https://')) &&
                  (q.isEmpty ||
                      m.text.toLowerCase().contains(q) ||
                      (m.media.url?.toLowerCase().contains(q) ?? false)),
            )
            .toList();
        final fileMsgs = allMsgs
            .where(
              (m) =>
                  m.media.kind == 'Document' &&
                  !m.media.isImageDocument &&
                  (q.isEmpty ||
                      (m.media.fileName?.toLowerCase().contains(q) ?? false)),
            )
            .toList();
        final musicMsgs = allMsgs
            .where(
              (m) =>
                  m.media.isAudio &&
                  !m.media.isVoiceNote &&
                  (q.isEmpty ||
                      (m.media.title?.toLowerCase().contains(q) ?? false) ||
                      (m.media.fileName?.toLowerCase().contains(q) ?? false)),
            )
            .toList();
        final voiceMsgs = allMsgs
            .where(
              (m) =>
                  m.media.isVoiceNote &&
                  (q.isEmpty || m.senderName.toLowerCase().contains(q)),
            )
            .toList();

        return Scaffold(
          backgroundColor: theme.scaffoldBackgroundColor,
          body: SafeArea(
            child: Column(
              children: [
                // Top Search Input Bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 12, 6),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(CupertinoIcons.back, size: 22),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Expanded(
                        child: Container(
                          height: 40,
                          decoration: BoxDecoration(
                            color: colors.iosSearchFill,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: TextField(
                            controller: _ctrl,
                            autofocus: true,
                            onChanged: (v) => setState(() => _query = v),
                            style: const TextStyle(fontSize: 15.5),
                            decoration: InputDecoration(
                              hintText: 'Search Chats',
                              hintStyle: TextStyle(color: colors.secondaryText),
                              prefixIcon: Icon(
                                CupertinoIcons.search,
                                size: 17,
                                color: colors.secondaryText,
                              ),
                              suffixIcon: _query.isNotEmpty
                                  ? IconButton(
                                      icon: Icon(
                                        CupertinoIcons.xmark,
                                        size: 16,
                                        color: colors.secondaryText,
                                      ),
                                      onPressed: () {
                                        _ctrl.clear();
                                        setState(() => _query = '');
                                      },
                                    )
                                  : null,
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 10,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Horizontal Category Tabs (`Chats | Channels | Media | Links | Files | Music | Voice`)
                SizedBox(
                  height: 36,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    itemCount: _tabs.length,
                    itemBuilder: (_, i) {
                      final selected = _tab == i;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _tab = i),
                        child: Padding(
                          padding: const EdgeInsets.only(right: 20),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                _tabs[i],
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: selected
                                      ? theme.colorScheme.primary
                                      : colors.secondaryText,
                                ),
                              ),
                              const SizedBox(height: 6),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                height: 2.8,
                                width: selected ? 36 : 0,
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Divider(height: 0.5, color: colors.subtleBorder),

                // Tab Body
                Expanded(
                  child: switch (_tab) {
                    0 => _buildChatsTab(matchingChats, colors),
                    1 => _buildChannelsTab(channels, colors),
                    2 => _buildMediaGrid(mediaMsgs, colors),
                    3 => _buildLinksTab(linkMsgs, colors, theme),
                    4 => _buildFilesTab(fileMsgs, colors, theme),
                    5 => _buildAudioTab(musicMsgs, colors, theme, isVoice: false),
                    _ => _buildAudioTab(voiceMsgs, colors, theme, isVoice: true),
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildChatsTab(List<DialogSummary> list, TeleFastColors colors) {
    final recentTop = list.take(8).toList();
    return ListView(
      children: [
        if (recentTop.isNotEmpty) ...[
          SizedBox(
            height: 92,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              itemCount: recentTop.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (_, i) {
                final d = recentTop[i];
                return GestureDetector(
                  onTap: () => _openChat(d.peerId),
                  child: SizedBox(
                    width: 62,
                    child: Column(
                      children: [
                        AvatarView(
                          peerId: d.peerId,
                          title: d.title,
                          avatarPath: d.avatarPath,
                          radius: 24,
                          online: d.online,
                        ),
                        const SizedBox(height: 5),
                        Text(
                          d.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Divider(height: 0.5, color: colors.subtleBorder),
        ],
        for (final d in list)
          ListTile(
            leading: AvatarView(
              peerId: d.peerId,
              title: d.title,
              avatarPath: d.avatarPath,
              radius: 22,
              online: d.online,
            ),
            title: Text(
              d.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            ),
            subtitle: Text(
              d.username != null && d.username!.isNotEmpty
                  ? '@${d.username}'
                  : d.lastMessageText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: colors.secondaryText),
            ),
            onTap: () => _openChat(d.peerId),
          ),
      ],
    );
  }

  Widget _buildChannelsTab(List<DialogSummary> list, TeleFastColors colors) {
    if (list.isEmpty) {
      return Center(
        child: Text(
          'No matching channels',
          style: TextStyle(color: colors.secondaryText),
        ),
      );
    }
    return ListView.builder(
      itemCount: list.length,
      itemBuilder: (_, i) {
        final c = list[i];
        return ListTile(
          leading: AvatarView(
            peerId: c.peerId,
            title: c.title,
            avatarPath: c.avatarPath,
            radius: 22,
          ),
          title: Text(
            c.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
          subtitle: Text(
            c.membersCount != null
                ? '${c.membersCount} subscribers'
                : (c.username != null ? '@${c.username}' : 'Channel'),
            style: TextStyle(fontSize: 13, color: colors.secondaryText),
          ),
          onTap: () => _openChat(c.peerId),
        );
      },
    );
  }

  Widget _buildMediaGrid(List<ChatMessage> items, TeleFastColors colors) {
    if (items.isEmpty) {
      return Center(
        child: Text(
          'Open chats to index cached photos & videos',
          style: TextStyle(color: colors.secondaryText),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(2),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 2,
        crossAxisSpacing: 2,
      ),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final m = items[i];
        final p = m.media.localPath ?? m.media.thumbPath;
        final exists = p != null && p.isNotEmpty && File(p).existsSync();
        return GestureDetector(
          onTap: () {
            if (m.media.isVideo &&
                m.media.localPath != null &&
                File(m.media.localPath!).existsSync()) {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => VideoPlayerLightbox(
                    filePath: m.media.localPath!,
                    caption: m.text,
                  ),
                ),
              );
            } else {
              _openChat(m.chatId);
            }
          },
          child: Container(
            color: colors.iosCardBg,
            child: exists
                ? Image.file(File(p), fit: BoxFit.cover)
                : Center(
                    child: Icon(
                      m.media.isVideo
                          ? CupertinoIcons.play_circle
                          : CupertinoIcons.photo,
                      color: colors.secondaryText,
                    ),
                  ),
          ),
        );
      },
    );
  }

  Widget _buildLinksTab(
    List<ChatMessage> items,
    TeleFastColors colors,
    ThemeData theme,
  ) {
    if (items.isEmpty) {
      return Center(
        child: Text(
          'No cached links found',
          style: TextStyle(color: colors.secondaryText),
        ),
      );
    }
    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (_, _) =>
          Divider(height: 0.5, indent: 68, color: colors.subtleBorder),
      itemBuilder: (_, i) {
        final m = items[i];
        final url = m.media.url ?? m.text;
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.14),
            child: Icon(
              CupertinoIcons.link,
              color: theme.colorScheme.primary,
              size: 18,
            ),
          ),
          title: Text(
            m.media.title ?? url,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
          ),
          subtitle: Text(
            url,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: theme.colorScheme.primary),
          ),
          onTap: () {
            final uri = Uri.tryParse(
              url.startsWith('http') ? url : 'https://$url',
            );
            if (uri != null) {
              launchUrl(uri, mode: LaunchMode.externalApplication);
            }
          },
        );
      },
    );
  }

  Widget _buildFilesTab(
    List<ChatMessage> items,
    TeleFastColors colors,
    ThemeData theme,
  ) {
    if (items.isEmpty) {
      return Center(
        child: Text(
          'No cached files found',
          style: TextStyle(color: colors.secondaryText),
        ),
      );
    }
    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (_, _) =>
          Divider(height: 0.5, indent: 68, color: colors.subtleBorder),
      itemBuilder: (_, i) {
        final m = items[i];
        final ext = (m.media.fileName ?? 'FILE')
            .split('.')
            .last
            .toUpperCase();
        return ListTile(
          leading: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFF34C759),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              ext.length > 4 ? ext.substring(0, 4) : ext,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          title: Text(
            m.media.fileName ?? 'Document',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
          ),
          subtitle: Text(
            '${_formatBytes(m.media.sizeBytes)} · ${m.senderName}',
            style: TextStyle(fontSize: 12.5, color: colors.secondaryText),
          ),
          onTap: () {
            final p = m.media.localPath;
            if (p != null && File(p).existsSync()) {
              OpenFilex.open(p);
            } else {
              _openChat(m.chatId);
            }
          },
        );
      },
    );
  }

  Widget _buildAudioTab(
    List<ChatMessage> items,
    TeleFastColors colors,
    ThemeData theme, {
    required bool isVoice,
  }) {
    if (items.isEmpty) {
      return Center(
        child: Text(
          isVoice ? 'No cached voice notes found' : 'No cached music found',
          style: TextStyle(color: colors.secondaryText),
        ),
      );
    }
    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (_, _) =>
          Divider(height: 0.5, indent: 68, color: colors.subtleBorder),
      itemBuilder: (_, i) {
        final m = items[i];
        final dur = m.media.durationSecs ?? 0;
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: theme.colorScheme.primary,
            child: Icon(
              isVoice ? CupertinoIcons.mic_fill : CupertinoIcons.music_note,
              color: Colors.white,
              size: 18,
            ),
          ),
          title: Text(
            isVoice
                ? m.senderName
                : (m.media.title ?? m.media.fileName ?? 'Audio'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
          ),
          subtitle: Text(
            '${dur ~/ 60}:${(dur % 60).toString().padLeft(2, '0')} · ${m.senderName}',
            style: TextStyle(fontSize: 12.5, color: colors.secondaryText),
          ),
          onTap: () => _openChat(m.chatId),
        );
      },
    );
  }
}
