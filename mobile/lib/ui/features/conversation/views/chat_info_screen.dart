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
  });

  final TeleFastRepository repository;
  final int chatId;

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

        return Scaffold(
          appBar: AppBar(title: const Text('Chat Info')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: Column(
                  children: [
                    AvatarView(
                      peerId: widget.chatId,
                      title: d?.title ?? 'Chat',
                      avatarPath: d?.avatarPath,
                      radius: 42,
                      online: d?.online ?? false,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      d?.title ?? 'Chat',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (d?.username != null && d!.username!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      GestureDetector(
                        onTap: () {
                          Clipboard.setData(
                            ClipboardData(text: '@${d.username}'),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Username copied')),
                          );
                        },
                        child: Text(
                          '@${d.username}',
                          style: TextStyle(color: theme.colorScheme.primary),
                        ),
                      ),
                    ],
                    if (d?.membersCount != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${d!.membersCount} members',
                        style: TextStyle(color: colors.secondaryText),
                      ),
                    ],
                  ],
                ),
              ),
              if (d != null) ...[
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: Icon(
                          d.muted
                              ? Icons.notifications_active_rounded
                              : Icons.notifications_off_rounded,
                          size: 18,
                        ),
                        label: Text(d.muted ? 'Unmute' : 'Mute'),
                        onPressed: () =>
                            widget.repository.toggleMuteDialog(d.peerId, !d.muted),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: Icon(
                          d.pinned
                              ? Icons.push_pin_outlined
                              : Icons.push_pin_rounded,
                          size: 18,
                        ),
                        label: Text(d.pinned ? 'Unpin' : 'Pin'),
                        onPressed: () =>
                            widget.repository.togglePinDialog(d.peerId, !d.pinned),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: Icon(
                          d.archived
                              ? Icons.unarchive_rounded
                              : Icons.archive_rounded,
                          size: 18,
                        ),
                        label: Text(d.archived ? 'Unarchive' : 'Archive'),
                        onPressed: () => widget.repository
                            .toggleArchiveDialog(d.peerId, !d.archived),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 22),
              Text(
                'Shared Links (${links.length})',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              if (links.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'No shared links found in this chat.',
                    style: TextStyle(color: colors.secondaryText),
                  ),
                )
              else
                for (final link in links)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: Icon(
                        Icons.link_rounded,
                        color: theme.colorScheme.primary,
                      ),
                      title: Text(
                        link.url,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: theme.colorScheme.primary,
                          fontSize: 13.5,
                        ),
                      ),
                      subtitle: link.snippet.isNotEmpty
                          ? Text(
                              link.snippet,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.secondaryText,
                                fontSize: 12,
                              ),
                            )
                          : null,
                      onTap: () => _openUrl(link.url),
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}
