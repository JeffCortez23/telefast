import 'dart:async';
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
/// backed by real Telegram MTProto `contacts.search` + `messages.searchGlobal`
/// and persisted Recent Searched Chats.
class GlobalSearchScreen extends StatefulWidget {
  const GlobalSearchScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  String _query = '';
  int _tab = 0;

  static const _tabs = [
    ('Chats', 'all'),
    ('Channels', 'channels'),
    ('Media', 'media'),
    ('Links', 'links'),
    ('Files', 'files'),
    ('Music', 'music'),
    ('Voice', 'voice'),
  ];

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _scheduleServerSearch({bool immediate = false}) {
    _debounce?.cancel();
    final filter = _tabs[_tab].$2;
    final q = _query.trim();
    if (immediate) {
      widget.repository.runGlobalSearch(q, filter);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      widget.repository.runGlobalSearch(q, filter);
    });
  }

  void _selectTab(int idx) {
    if (idx == _tab) return;
    setState(() => _tab = idx);
    _scheduleServerSearch(immediate: true);
  }

  void _openChat(DialogSummary dialog, {int? jumpToMessageId}) {
    widget.repository.recordRecentSearch(dialog);
    widget.repository.selectChat(dialog.peerId);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ConversationScreen(
          repository: widget.repository,
          chatId: dialog.peerId,
          initialJumpMessageId: jumpToMessageId,
        ),
      ),
    );
  }

  void _openChatById(int peerId, {String? fallbackTitle, int? jumpToMessageId}) {
    final existing = widget.repository.dialogById(peerId);
    final summary = existing ??
        DialogSummary(
          peerId: peerId,
          peerKind: PeerKind.user,
          title: fallbackTitle ?? 'Chat $peerId',
          lastMessageText: '',
          lastMessageId: jumpToMessageId ?? 0,
          lastMessageDate: 0,
          unreadCount: 0,
          pinned: false,
          archived: false,
          muted: false,
          isForum: false,
          isContact: false,
          isBot: false,
          isVerified: false,
          online: false,
        );
    _openChat(summary, jumpToMessageId: jumpToMessageId);
  }

  List<ChatMessage> _mergeMessages(
    List<ChatMessage> server,
    List<ChatMessage> local,
  ) {
    final byKey = <String, ChatMessage>{};
    for (final m in server) {
      byKey['${m.chatId}_${m.id}'] = m;
    }
    for (final m in local) {
      byKey.putIfAbsent('${m.chatId}_${m.id}', () => m);
    }
    final list = byKey.values.toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  List<ChatMessage> _allCachedMessages() {
    final out = <ChatMessage>[];
    for (final d in widget.repository.dialogs) {
      out.addAll(widget.repository.messagesFor(d.peerId));
    }
    return out;
  }

  String _formatBytes(int? bytes) {
    final b = bytes ?? 0;
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
    return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _formatDate(int unixSecs) {
    if (unixSecs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(unixSecs * 1000);
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    }
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${dt.day} ${months[dt.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final repo = widget.repository;
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;
        final q = _query.trim().toLowerCase();
        final activeFilter = _tabs[_tab].$2;
        final dialogs = repo.dialogs;

        final localMatchingChats = dialogs.where((d) {
          if (q.isEmpty) return true;
          return d.title.toLowerCase().contains(q) ||
              (d.username?.toLowerCase().contains(q) ?? false) ||
              d.lastMessageText.toLowerCase().contains(q);
        }).toList();

        final localIds = localMatchingChats.map((d) => d.peerId).toSet();
        final serverActive = repo.globalSearchFilter == activeFilter &&
            repo.globalSearchQuery.toLowerCase() == q;
        final globalPeers = serverActive
            ? repo.globalSearchPeers
                .where((p) => !localIds.contains(p.peerId))
                .toList()
            : const <DialogSummary>[];
        final serverMsgs = serverActive
            ? repo.globalSearchMessages
            : const <ChatMessage>[];
        final isLoading = serverActive && repo.globalSearchLoading;

        final localChannels = localMatchingChats
            .where((d) => d.peerKind == PeerKind.channel)
            .toList();
        final globalChannels = globalPeers
            .where((d) => d.peerKind == PeerKind.channel)
            .toList();

        final cachedMsgs = _allCachedMessages();
        final mediaMsgs = _mergeMessages(
          activeFilter == 'media' ? serverMsgs : const [],
          cachedMsgs
              .where(
                (m) =>
                    (m.media.isPhoto ||
                        m.media.isVideo ||
                        m.media.isImageDocument) &&
                    (q.isEmpty || m.text.toLowerCase().contains(q)),
              )
              .toList(),
        );
        final linkMsgs = _mergeMessages(
          activeFilter == 'links' ? serverMsgs : const [],
          cachedMsgs
              .where(
                (m) =>
                    (m.media.isWebPage ||
                        m.text.contains('http://') ||
                        m.text.contains('https://')) &&
                    (q.isEmpty ||
                        m.text.toLowerCase().contains(q) ||
                        (m.media.url?.toLowerCase().contains(q) ?? false)),
              )
              .toList(),
        );
        final fileMsgs = _mergeMessages(
          activeFilter == 'files' ? serverMsgs : const [],
          cachedMsgs
              .where(
                (m) =>
                    m.media.kind == 'Document' &&
                    !m.media.isImageDocument &&
                    (q.isEmpty ||
                        (m.media.fileName?.toLowerCase().contains(q) ?? false)),
              )
              .toList(),
        );
        final musicMsgs = _mergeMessages(
          activeFilter == 'music' ? serverMsgs : const [],
          cachedMsgs
              .where(
                (m) =>
                    m.media.isAudio &&
                    !m.media.isVoiceNote &&
                    (q.isEmpty ||
                        (m.media.title?.toLowerCase().contains(q) ?? false) ||
                        (m.media.fileName?.toLowerCase().contains(q) ?? false)),
              )
              .toList(),
        );
        final voiceMsgs = _mergeMessages(
          activeFilter == 'voice' ? serverMsgs : const [],
          cachedMsgs
              .where(
                (m) =>
                    m.media.isVoiceNote &&
                    (q.isEmpty || m.senderName.toLowerCase().contains(q)),
              )
              .toList(),
        );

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
                            textInputAction: TextInputAction.search,
                            onChanged: (v) {
                              setState(() => _query = v);
                              _scheduleServerSearch();
                            },
                            onSubmitted: (_) =>
                                _scheduleServerSearch(immediate: true),
                            style: const TextStyle(fontSize: 15.5),
                            decoration: InputDecoration(
                              hintText: 'Search chats, @usernames, messages',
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
                                        _scheduleServerSearch(immediate: true);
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
                        onTap: () => _selectTab(i),
                        child: Padding(
                          padding: const EdgeInsets.only(right: 20),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                _tabs[i].$1,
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
                if (isLoading)
                  const LinearProgressIndicator(minHeight: 2)
                else
                  Divider(height: 0.5, color: colors.subtleBorder),

                // Tab Body
                Expanded(
                  child: switch (_tab) {
                    0 => _buildChatsTab(
                        repo: repo,
                        query: q,
                        localMatches: localMatchingChats,
                        globalPeers: globalPeers,
                        globalMessages: serverMsgs,
                        loading: isLoading,
                        colors: colors,
                        theme: theme,
                      ),
                    1 => _buildChannelsTab(
                        localChannels: localChannels,
                        globalChannels: globalChannels,
                        loading: isLoading,
                        colors: colors,
                        theme: theme,
                      ),
                    2 => _buildMediaGrid(mediaMsgs, isLoading, colors),
                    3 => _buildLinksTab(linkMsgs, isLoading, colors, theme),
                    4 => _buildFilesTab(fileMsgs, isLoading, colors, theme),
                    5 => _buildAudioTab(
                        musicMsgs,
                        isLoading,
                        colors,
                        theme,
                        isVoice: false,
                      ),
                    _ => _buildAudioTab(
                        voiceMsgs,
                        isLoading,
                        colors,
                        theme,
                        isVoice: true,
                      ),
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sectionHeader(
    String title,
    TeleFastColors colors, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: colors.secondaryText,
            ),
          ),
          if (actionLabel != null && onAction != null)
            GestureDetector(
              onTap: onAction,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  actionLabel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildChatsTab({
    required TeleFastRepository repo,
    required String query,
    required List<DialogSummary> localMatches,
    required List<DialogSummary> globalPeers,
    required List<ChatMessage> globalMessages,
    required bool loading,
    required TeleFastColors colors,
    required ThemeData theme,
  }) {
    // Empty query -> Show horizontal quick-peers strip + persisted Recent Searched Chats!
    if (query.isEmpty) {
      final recents = repo.recentSearchedChats;
      final strip = recents.isNotEmpty
          ? recents.take(10).toList()
          : repo.dialogs.where((d) => !d.archived).take(10).toList();

      return ListView(
        children: [
          if (strip.isNotEmpty) ...[
            SizedBox(
              height: 92,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                itemCount: strip.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, i) {
                  final d = strip[i];
                  repo.requestAvatarIfNeeded(d.peerId, d.avatarPath);
                  return GestureDetector(
                    onTap: () => _openChat(d),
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
          if (recents.isNotEmpty) ...[
            _sectionHeader(
              'Recent',
              colors,
              actionLabel: 'Clear All',
              onAction: repo.clearRecentSearches,
            ),
            for (final d in recents)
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
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                subtitle: Text(
                  d.username != null && d.username!.isNotEmpty
                      ? '@${d.username}'
                      : (d.peerKind == PeerKind.channel
                          ? 'Channel'
                          : d.peerKind == PeerKind.group
                              ? 'Group'
                              : 'Chat'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: colors.secondaryText),
                ),
                trailing: IconButton(
                  tooltip: 'Remove from recent',
                  icon: Icon(
                    CupertinoIcons.xmark,
                    size: 16,
                    color: colors.secondaryText,
                  ),
                  onPressed: () => repo.removeRecentSearch(d.peerId),
                ),
                onTap: () => _openChat(d),
              ),
          ] else
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 36, 28, 24),
              child: Column(
                children: [
                  Icon(
                    CupertinoIcons.search,
                    size: 40,
                    color: colors.secondaryText.withValues(alpha: 0.55),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Search chats, public @usernames, channels, or messages',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: colors.secondaryText),
                  ),
                ],
              ),
            ),
        ],
      );
    }

    // Active query -> Local Chats + Telegram Global Search Peers + Global Messages
    final hasAny = localMatches.isNotEmpty ||
        globalPeers.isNotEmpty ||
        globalMessages.isNotEmpty;

    if (!hasAny && !loading) {
      return Center(
        child: Text(
          'No results for "$query"',
          style: TextStyle(color: colors.secondaryText),
        ),
      );
    }

    return ListView(
      children: [
        if (localMatches.isNotEmpty) ...[
          _sectionHeader('Chats and Contacts', colors),
          for (final d in localMatches.take(15)) _buildPeerTile(d, repo, colors),
        ],
        if (globalPeers.isNotEmpty) ...[
          _sectionHeader('Global Search', colors),
          for (final p in globalPeers) _buildPeerTile(p, repo, colors),
        ],
        if (globalMessages.isNotEmpty) ...[
          _sectionHeader('Messages', colors),
          for (final m in globalMessages)
            Builder(
              builder: (_) {
                final dlg = repo.dialogById(m.chatId);
                final chatTitle = dlg?.title ?? m.senderName;
                return ListTile(
                  leading: AvatarView(
                    peerId: m.chatId,
                    title: chatTitle,
                    avatarPath: dlg?.avatarPath,
                    radius: 22,
                  ),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          chatTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      Text(
                        _formatDate(m.date),
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.secondaryText,
                        ),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    m.text.isNotEmpty
                        ? m.text.replaceAll('\n', ' ')
                        : '[${m.media.kind}]',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, color: colors.secondaryText),
                  ),
                  onTap: () => _openChatById(
                    m.chatId,
                    fallbackTitle: chatTitle,
                    jumpToMessageId: m.id,
                  ),
                );
              },
            ),
        ],
      ],
    );
  }

  Widget _buildPeerTile(
    DialogSummary d,
    TeleFastRepository repo,
    TeleFastColors colors,
  ) {
    repo.requestAvatarIfNeeded(d.peerId, d.avatarPath);
    final subtitle = d.username != null && d.username!.isNotEmpty
        ? '@${d.username}${d.membersCount != null ? ' · ${d.membersCount} subscribers' : ''}'
        : (d.membersCount != null
            ? '${d.membersCount} members'
            : d.lastMessageText);
    return ListTile(
      leading: AvatarView(
        peerId: d.peerId,
        title: d.title,
        avatarPath: d.avatarPath,
        radius: 22,
        online: d.online,
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              d.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            ),
          ),
          if (d.isVerified)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Icon(
                CupertinoIcons.checkmark_seal_fill,
                size: 15,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
        ],
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13, color: colors.secondaryText),
      ),
      onTap: () => _openChat(d),
    );
  }

  Widget _buildChannelsTab({
    required List<DialogSummary> localChannels,
    required List<DialogSummary> globalChannels,
    required bool loading,
    required TeleFastColors colors,
    required ThemeData theme,
  }) {
    if (localChannels.isEmpty && globalChannels.isEmpty && !loading) {
      return Center(
        child: Text(
          'No matching channels',
          style: TextStyle(color: colors.secondaryText),
        ),
      );
    }
    return ListView(
      children: [
        if (localChannels.isNotEmpty) ...[
          _sectionHeader('Your Channels', colors),
          for (final c in localChannels)
            _buildPeerTile(c, widget.repository, colors),
        ],
        if (globalChannels.isNotEmpty) ...[
          _sectionHeader('Global Channels', colors),
          for (final c in globalChannels)
            _buildPeerTile(c, widget.repository, colors),
        ],
      ],
    );
  }

  Widget _buildMediaGrid(
    List<ChatMessage> items,
    bool loading,
    TeleFastColors colors,
  ) {
    if (items.isEmpty && !loading) {
      return Center(
        child: Text(
          'No matching photos or videos found',
          style: TextStyle(color: colors.secondaryText),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(2),
      scrollCacheExtent: const ScrollCacheExtent.pixels(600),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 2,
        crossAxisSpacing: 2,
      ),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final m = items[i];
        widget.repository.requestMediaPreviewIfNeeded(m.chatId, m.id, m.media);
        final p = m.media.localPath ?? m.media.thumbPath;
        final exists = FileExistenceCache.exists(p);
        return GestureDetector(
          onTap: () {
            if (m.media.isVideo && FileExistenceCache.exists(m.media.localPath)) {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => VideoPlayerLightbox(
                    filePath: m.media.localPath!,
                    caption: m.text,
                  ),
                ),
              );
            } else {
              _openChatById(
                m.chatId,
                fallbackTitle: m.senderName,
                jumpToMessageId: m.id,
              );
            }
          },
          child: Container(
            color: colors.iosCardBg,
            child: exists
                ? Image.file(
                    File(p!),
                    fit: BoxFit.cover,
                    cacheWidth: 320,
                  )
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
    bool loading,
    TeleFastColors colors,
    ThemeData theme,
  ) {
    if (items.isEmpty && !loading) {
      return Center(
        child: Text(
          'No matching links found',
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
    bool loading,
    TeleFastColors colors,
    ThemeData theme,
  ) {
    if (items.isEmpty && !loading) {
      return Center(
        child: Text(
          'No matching files found',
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
            if (FileExistenceCache.exists(p)) {
              OpenFilex.open(p!);
            } else {
              _openChatById(
                m.chatId,
                fallbackTitle: m.senderName,
                jumpToMessageId: m.id,
              );
            }
          },
        );
      },
    );
  }

  Widget _buildAudioTab(
    List<ChatMessage> items,
    bool loading,
    TeleFastColors colors,
    ThemeData theme, {
    required bool isVoice,
  }) {
    if (items.isEmpty && !loading) {
      return Center(
        child: Text(
          isVoice ? 'No matching voice notes found' : 'No matching music found',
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
          onTap: () => _openChatById(
            m.chatId,
            fallbackTitle: m.senderName,
            jumpToMessageId: m.id,
          ),
        );
      },
    );
  }
}
