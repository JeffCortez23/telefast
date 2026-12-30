import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({
    super.key,
    required this.repository,
    required this.chatId,
  });

  final TeleFastRepository repository;
  final int chatId;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final _composerController = TextEditingController();
  final _scrollController = ScrollController();
  ChatMessage? _replyingTo;
  bool _loadingOlder = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    // Reversed ListView: maxScrollExtent is the top (oldest loaded message).
    if (_scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 160 &&
        !_loadingOlder &&
        widget.repository.hasMoreMessages(widget.chatId)) {
      _loadingOlder = true;
      widget.repository.loadMoreMessages(widget.chatId);
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (mounted) _loadingOlder = false;
      });
    }
  }

  @override
  void dispose() {
    widget.repository.clearActiveChat();
    _composerController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _send() {
    final text = _composerController.text.trim();
    if (text.isEmpty) return;
    widget.repository.sendText(
      widget.chatId,
      text,
      replyTo: _replyingTo?.id,
    );
    _composerController.clear();
    if (_replyingTo != null) {
      setState(() => _replyingTo = null);
    }
  }

  String _formatClock(int unixSecs) {
    if (unixSecs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(unixSecs * 1000);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  void _showMessageActions(ChatMessage msg) {
    const quickReactions = ['❤️', '👍', '🔥', '😂', '😮', '😢'];
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final emoji in quickReactions)
                    InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () {
                        Navigator.pop(ctx);
                        widget.repository
                            .sendReaction(widget.chatId, msg.id, emoji);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Text(emoji, style: const TextStyle(fontSize: 24)),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.reply_rounded),
              title: const Text('Reply'),
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _replyingTo = msg);
              },
            ),
            if (msg.text.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Copy text'),
                onTap: () {
                  Navigator.pop(ctx);
                  Clipboard.setData(ClipboardData(text: msg.text));
                },
              ),
            ListTile(
              leading: const Icon(Icons.push_pin_rounded),
              title: Text(msg.pinned ? 'Unpin' : 'Pin message'),
              onTap: () {
                Navigator.pop(ctx);
                if (msg.pinned) {
                  widget.repository.unpinMessage(widget.chatId, msg.id);
                } else {
                  widget.repository.pinMessage(widget.chatId, msg.id);
                }
              },
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline_rounded,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                'Delete',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              onTap: () {
                Navigator.pop(ctx);
                widget.repository.deleteMessage(widget.chatId, msg.id);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _openLightbox(String filePath) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black54,
            foregroundColor: Colors.white,
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.0,
              child: Image.file(File(filePath), fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final repo = widget.repository;
        final dialog = repo.dialogById(widget.chatId);
        final messages = repo.messagesFor(widget.chatId);
        final pinned = repo.pinnedMessageFor(widget.chatId);
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;

        final subtitle = dialog == null
            ? ''
            : dialog.online
                ? 'online'
                : (dialog.username != null && dialog.username!.isNotEmpty)
                    ? '@${dialog.username}'
                    : dialog.membersCount != null
                        ? '${dialog.membersCount} members'
                        : '';

        return Scaffold(
          backgroundColor: colors.chatBackground,
          appBar: AppBar(
            titleSpacing: 0,
            title: Row(
              children: [
                AvatarView(
                  peerId: widget.chatId,
                  title: dialog?.title ?? 'Chat',
                  avatarPath: dialog?.avatarPath,
                  radius: 19,
                  online: dialog?.online ?? false,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dialog?.title ?? 'Chat',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: dialog?.online == true
                                ? theme.colorScheme.primary
                                : colors.secondaryText,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          body: Column(
            children: [
              if (pinned != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    border: Border(
                      bottom: BorderSide(color: colors.subtleBorder),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 3,
                        height: 28,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Pinned Message',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            Text(
                              pinned.text.isNotEmpty
                                  ? pinned.text.replaceAll('\n', ' ')
                                  : '[Media]',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: colors.secondaryText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: messages.isEmpty
                    ? Center(
                        child: Text(
                          'Loading messages...',
                          style: TextStyle(color: colors.secondaryText),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        reverse: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 12,
                        ),
                        itemCount: messages.length,
                        itemBuilder: (context, revIndex) {
                          final msg = messages[messages.length - 1 - revIndex];
                          if (msg.isService) {
                            return _ServicePill(
                              text: msg.text,
                              colors: colors,
                            );
                          }
                          return _MessageBubble(
                            message: msg,
                            showSender: !msg.outgoing &&
                                dialog?.peerKind != PeerKind.user &&
                                msg.senderName.isNotEmpty,
                            timeText: _formatClock(msg.date),
                            colors: colors,
                            onLongPress: () => _showMessageActions(msg),
                            onTapPhoto: _openLightbox,
                            onDownloadMedia: () =>
                                repo.downloadMedia(widget.chatId, msg.id),
                          );
                        },
                      ),
              ),
              _buildComposer(theme, colors),
            ],
          ),
        );
      },
    );
  }

  Widget _buildComposer(ThemeData theme, TeleFastColors colors) {
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(top: BorderSide(color: colors.subtleBorder)),
        ),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_replyingTo != null)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.reply_rounded,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _replyingTo!.text.isNotEmpty
                            ? _replyingTo!.text
                            : '[Media]',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _replyingTo = null),
                      child: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _composerController,
                    minLines: 1,
                    maxLines: 5,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: 'Message',
                      isDense: true,
                      filled: true,
                      fillColor: colors.chatBackground,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: theme.colorScheme.primary,
                  shape: const CircleBorder(),
                  child: IconButton(
                    icon: Icon(
                      Icons.send_rounded,
                      color: theme.colorScheme.onPrimary,
                      size: 20,
                    ),
                    onPressed: _send,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ServicePill extends StatelessWidget {
  const _ServicePill({required this.text, required this.colors});

  final String text;
  final TeleFastColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: colors.servicePillBg,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: colors.secondaryText),
          ),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.showSender,
    required this.timeText,
    required this.colors,
    required this.onLongPress,
    required this.onTapPhoto,
    required this.onDownloadMedia,
  });

  final ChatMessage message;
  final bool showSender;
  final String timeText;
  final TeleFastColors colors;
  final VoidCallback onLongPress;
  final void Function(String path) onTapPhoto;
  final VoidCallback onDownloadMedia;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final outgoing = message.outgoing;
    final bubbleColor = outgoing ? colors.bubbleOutgoing : colors.bubbleIncoming;
    final textColor =
        outgoing ? colors.bubbleTextOutgoing : colors.bubbleTextIncoming;

    final maxWidth = MediaQuery.of(context).size.width * 0.78;
    final mediaPath = message.media.localPath;
    final hasLocalMedia =
        mediaPath != null && mediaPath.isNotEmpty && File(mediaPath).existsSync();

    // Borderless sticker rendering
    if (message.media.isSticker && hasLocalMedia) {
      return Align(
        alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment:
                  outgoing ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                Image.file(
                  File(mediaPath),
                  width: 168,
                  height: 168,
                  fit: BoxFit.contain,
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 4),
                  child: Text(
                    timeText,
                    style: TextStyle(fontSize: 11, color: colors.secondaryText),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Align(
      alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Container(
          constraints: BoxConstraints(maxWidth: maxWidth),
          margin: const EdgeInsets.symmetric(vertical: 2.5),
          padding: const EdgeInsets.fromLTRB(11, 7, 11, 6),
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(outgoing ? 16 : 4),
              bottomRight: Radius.circular(outgoing ? 4 : 16),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showSender)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    message.senderName,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              if (message.forwardedFrom != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    'Forwarded from ${message.forwardedFrom}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontStyle: FontStyle.italic,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              if (message.replyPreview != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 5),
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border(
                      left: BorderSide(
                        color: theme.colorScheme.primary,
                        width: 2.5,
                      ),
                    ),
                  ),
                  child: Text(
                    message.replyPreview!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: textColor.withValues(alpha: 0.85),
                    ),
                  ),
                ),
              if (message.media.isPhoto) ...[
                if (hasLocalMedia)
                  GestureDetector(
                    onTap: () => onTapPhoto(mediaPath),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(11),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxHeight: 280,
                          maxWidth: 260,
                        ),
                        child: Image.file(File(mediaPath), fit: BoxFit.cover),
                      ),
                    ),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: onDownloadMedia,
                    icon: const Icon(Icons.download_rounded, size: 16),
                    label: const Text('Download photo'),
                  ),
                if (message.text.isNotEmpty) const SizedBox(height: 6),
              ] else if (!message.media.isNone && !message.media.isSticker) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.insert_drive_file_rounded, size: 18),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          message.media.fileName ?? message.media.kind,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: textColor),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (message.text.isNotEmpty)
                Text(
                  message.text,
                  style: TextStyle(
                    fontSize: 14.8,
                    height: 1.32,
                    color: textColor,
                  ),
                ),
              const SizedBox(height: 3),
              Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (message.reactions.isNotEmpty) ...[
                    for (final r in message.reactions.take(3))
                      Container(
                        margin: const EdgeInsets.only(right: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: r.chosen
                              ? theme.colorScheme.primary.withValues(alpha: 0.28)
                              : Colors.black.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${r.emoji} ${r.count}',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    const SizedBox(width: 4),
                  ],
                  if (message.edited)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Text(
                        'edited',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: colors.secondaryText,
                        ),
                      ),
                    ),
                  Text(
                    timeText,
                    style: TextStyle(fontSize: 11, color: colors.secondaryText),
                  ),
                  if (outgoing) ...[
                    const SizedBox(width: 3),
                    Icon(
                      Icons.done_all_rounded,
                      size: 14,
                      color: theme.colorScheme.primary,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
