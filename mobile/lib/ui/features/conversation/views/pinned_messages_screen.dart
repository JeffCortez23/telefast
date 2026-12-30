import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../core/liquid_glass.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';
import 'media_viewer_screen.dart';

/// Full list of ALL pinned messages in a chat or group (matching Telegram's Pinned Messages view).
/// Tapping any pinned message jumps straight to it in the conversation; supports unpinning.
class PinnedMessagesScreen extends StatefulWidget {
  const PinnedMessagesScreen({
    super.key,
    required this.repository,
    required this.chatId,
    required this.chatTitle,
    required this.onJumpToMessage,
  });

  final TeleFastRepository repository;
  final int chatId;
  final String chatTitle;
  final void Function(int messageId) onJumpToMessage;

  @override
  State<PinnedMessagesScreen> createState() => _PinnedMessagesScreenState();
}

class _PinnedMessagesScreenState extends State<PinnedMessagesScreen> {
  @override
  void initState() {
    super.initState();
    widget.repository.loadPinnedMessages(widget.chatId);
  }

  String _formatDate(int unixSecs) {
    if (unixSecs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(unixSecs * 1000);
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day} ${months[dt.month - 1]} · $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;
        final glass = widget.repository.tweaks.transparentBars;
        final topInset = MediaQuery.of(context).padding.top;
        final pinned = widget.repository.pinnedMessagesFor(widget.chatId);

        return Scaffold(
          backgroundColor: colors.iosGroupedBg,
          body: Stack(
            children: [
              if (pinned.isEmpty)
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.pin_slash,
                        size: 44,
                        color: colors.secondaryText.withValues(alpha: 0.6),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'No pinned messages',
                        style: TextStyle(
                          fontSize: 15.5,
                          color: colors.secondaryText,
                        ),
                      ),
                    ],
                  ),
                )
              else
                ListView.separated(
                  padding: EdgeInsets.fromLTRB(14, topInset + 68, 14, 32),
                  itemCount: pinned.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final msg = pinned[i];
                    final isVisual = msg.media.isPhoto ||
                        msg.media.isVideo ||
                        msg.media.isImageDocument;
                    final thumb = msg.media.localPath ?? msg.media.thumbPath;
                    final hasThumb = FileExistenceCache.exists(thumb);

                    return Material(
                      color: colors.iosCardBg,
                      borderRadius: BorderRadius.circular(18),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () {
                          Navigator.of(context).pop();
                          widget.onJumpToMessage(msg.id);
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  AvatarView(
                                    peerId: msg.senderId ?? widget.chatId,
                                    title: msg.senderName.isEmpty
                                        ? widget.chatTitle
                                        : msg.senderName,
                                    radius: 17,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          msg.senderName.isEmpty
                                              ? widget.chatTitle
                                              : msg.senderName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          _formatDate(msg.date),
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: colors.secondaryText,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.primary
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '#${pinned.length - i}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (isVisual) ...[
                                const SizedBox(height: 10),
                                GestureDetector(
                                  onTap: () => InAppMediaViewer.open(
                                    context,
                                    repository: widget.repository,
                                    chatId: widget.chatId,
                                    initialMessageId: msg.id,
                                    fallbackItems: [msg],
                                    onJumpToMessage: (id) {
                                      Navigator.of(context).pop();
                                      widget.onJumpToMessage(id);
                                    },
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: SizedBox(
                                      height: 140,
                                      width: double.infinity,
                                      child: hasThumb
                                          ? Image.file(
                                              File(thumb!),
                                              fit: BoxFit.cover,
                                              cacheWidth: 640,
                                            )
                                          : Container(
                                              color: colors.iosSearchFill,
                                              alignment: Alignment.center,
                                              child: Icon(
                                                msg.media.isVideo
                                                    ? CupertinoIcons.play_circle
                                                    : CupertinoIcons.photo,
                                                size: 32,
                                                color: colors.secondaryText,
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                              ],
                              if (msg.text.trim().isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  msg.text,
                                  maxLines: 5,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    height: 1.32,
                                  ),
                                ),
                              ] else if (!isVisual) ...[
                                const SizedBox(height: 8),
                                Text(
                                  '[${msg.media.kind}]',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: colors.secondaryText,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    icon: const Icon(
                                      CupertinoIcons.arrow_up_right_square,
                                      size: 16,
                                    ),
                                    label: const Text('Go to Message'),
                                    onPressed: () {
                                      Navigator.of(context).pop();
                                      widget.onJumpToMessage(msg.id);
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      foregroundColor: const Color(0xFFFF3B30),
                                    ),
                                    icon: const Icon(
                                      CupertinoIcons.pin_slash,
                                      size: 16,
                                    ),
                                    label: const Text('Unpin'),
                                    onPressed: () {
                                      widget.repository
                                          .unpinMessage(widget.chatId, msg.id);
                                      Future<void>.delayed(
                                        const Duration(milliseconds: 450),
                                        () {
                                          if (mounted) {
                                            widget.repository
                                                .loadPinnedMessages(
                                                    widget.chatId);
                                          }
                                        },
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),

              // Floating Liquid Glass Top Header
              Positioned(
                top: topInset + 8,
                left: 14,
                right: 14,
                child: Row(
                  children: [
                    LiquidGlassButton(
                      enabled: glass,
                      height: 40,
                      minWidth: 40,
                      padding: EdgeInsets.zero,
                      onTap: () => Navigator.of(context).pop(),
                      child: Icon(
                        CupertinoIcons.back,
                        size: 20,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: LiquidGlassSurface(
                        enabled: glass,
                        borderRadius: BorderRadius.circular(20),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 9,
                        ),
                        child: Text(
                          pinned.length > 1
                              ? '${pinned.length} Pinned Messages'
                              : 'Pinned Messages',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    LiquidGlassButton(
                      enabled: glass,
                      height: 40,
                      minWidth: 40,
                      padding: EdgeInsets.zero,
                      onTap: () =>
                          widget.repository.loadPinnedMessages(widget.chatId),
                      child: Icon(
                        CupertinoIcons.refresh,
                        size: 18.5,
                        color: theme.colorScheme.onSurface,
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
