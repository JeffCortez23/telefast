import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';

class ChatInfoScreen extends StatefulWidget {
  const ChatInfoScreen({
    super.key,
    required this.repository,
    required this.chatId,
    this.onStartSearch,
  });

  final TeleFastRepository repository;
  final int chatId;
  final VoidCallback? onStartSearch;

  @override
  State<ChatInfoScreen> createState() => _ChatInfoScreenState();
}

class _ChatInfoScreenState extends State<ChatInfoScreen> {
  @override
  void initState() {
    super.initState();
    widget.repository.loadPeerLinks(widget.chatId);
  }

  Future<void> _openUrl(String raw) async {
    final normalized = raw.startsWith('http://') || raw.startsWith('https://')
        ? raw
        : 'https://$raw';
    final uri = Uri.tryParse(normalized);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;
        final d = widget.repository.dialogById(widget.chatId);
        final links = widget.repository.sharedLinksFor(widget.chatId);
        final showIds = widget.repository.neko.showIds;

        return Scaffold(
          backgroundColor: colors.iosGroupedBg,
          appBar: AppBar(
            title: const Text(
              'Info',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Center(
                child: Column(
                  children: [
                    AvatarView(
                      peerId: widget.chatId,
                      title: d?.title ?? 'Chat',
                      avatarPath: d?.avatarPath,
                      radius: 46,
                      online: d?.online ?? false,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      d?.title ?? 'Chat',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      d?.online == true
                          ? 'online'
                          : d?.membersCount != null
                              ? '${d!.membersCount} members'
                              : (d?.username != null && d!.username!.isNotEmpty)
                                  ? '@${d.username}'
                                  : 'last seen recently',
                      style: TextStyle(
                        fontSize: 14,
                        color: d?.online == true
                            ? theme.colorScheme.primary
                            : colors.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Telegram iOS 4 Action Pills
              if (d != null)
                Row(
                  children: [
                    _IosActionPill(
                      icon: d.muted
                          ? CupertinoIcons.bell_fill
                          : CupertinoIcons.bell_slash_fill,
                      label: d.muted ? 'Unmute' : 'Mute',
                      onTap: () => widget.repository
                          .toggleMuteDialog(d.peerId, !d.muted),
                    ),
                    const SizedBox(width: 8),
                    _IosActionPill(
                      icon: CupertinoIcons.search,
                      label: 'Search',
                      onTap: widget.onStartSearch ?? () => Navigator.pop(context),
                    ),
                    const SizedBox(width: 8),
                    _IosActionPill(
                      icon: d.pinned
                          ? CupertinoIcons.pin_slash_fill
                          : CupertinoIcons.pin_fill,
                      label: d.pinned ? 'Unpin' : 'Pin',
                      onTap: () => widget.repository
                          .togglePinDialog(d.peerId, !d.pinned),
                    ),
                    const SizedBox(width: 8),
                    _IosActionPill(
                      icon: d.archived
                          ? CupertinoIcons.tray_arrow_up_fill
                          : CupertinoIcons.archivebox_fill,
                      label: d.archived ? 'Unarch' : 'Archive',
                      onTap: () => widget.repository
                          .toggleArchiveDialog(d.peerId, !d.archived),
                    ),
                  ],
                ),

              const SizedBox(height: 18),

              // iOS Grouped Metadata Card (Username & Nekogram Peer ID)
              if ((d?.username != null && d!.username!.isNotEmpty) || showIds)
                Container(
                  decoration: BoxDecoration(
                    color: colors.iosCardBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      if (d?.username != null && d!.username!.isNotEmpty)
                        ListTile(
                          title: Text(
                            '@${d.username}',
                            style: TextStyle(color: theme.colorScheme.primary),
                          ),
                          subtitle: Text(
                            'username',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.secondaryText,
                            ),
                          ),
                          onTap: () {
                            Clipboard.setData(
                              ClipboardData(text: '@${d.username}'),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Username copied')),
                            );
                          },
                        ),
                      if (d?.username != null &&
                          d!.username!.isNotEmpty &&
                          showIds)
                        Divider(
                          height: 0.5,
                          indent: 16,
                          color: colors.subtleBorder,
                        ),
                      if (showIds)
                        ListTile(
                          title: Text('${widget.chatId}'),
                          subtitle: Text(
                            'ID (Neko)',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.secondaryText,
                            ),
                          ),
                          trailing: Icon(
                            CupertinoIcons.doc_on_doc,
                            size: 17,
                            color: colors.secondaryText,
                          ),
                          onTap: () {
                            Clipboard.setData(
                              ClipboardData(text: '${widget.chatId}'),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Peer ID copied')),
                            );
                          },
                        ),
                    ],
                  ),
                ),

              const SizedBox(height: 22),
              Padding(
                padding: const EdgeInsets.only(left: 12, bottom: 6),
                child: Text(
                  'SHARED LINKS (${links.length})',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: colors.secondaryText,
                  ),
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: colors.iosCardBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: links.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(18),
                        child: Text(
                          'No shared links in this chat yet.',
                          style: TextStyle(color: colors.secondaryText),
                        ),
                      )
                    : Column(
                        children: [
                          for (var i = 0; i < links.length; i++) ...[
                            ListTile(
                              leading: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  CupertinoIcons.link,
                                  size: 17,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              title: Text(
                                links[i].url,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: theme.colorScheme.primary,
                                  fontSize: 14,
                                ),
                              ),
                              subtitle: links[i].snippet.isNotEmpty
                                  ? Text(
                                      links[i].snippet,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: colors.secondaryText,
                                        fontSize: 12,
                                      ),
                                    )
                                  : null,
                              onTap: () => _openUrl(links[i].url),
                            ),
                            if (i + 1 < links.length)
                              Divider(
                                height: 0.5,
                                indent: 60,
                                color: colors.subtleBorder,
                              ),
                          ],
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

class _IosActionPill extends StatelessWidget {
  const _IosActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: colors.iosCardBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              Icon(icon, size: 21, color: theme.colorScheme.primary),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
