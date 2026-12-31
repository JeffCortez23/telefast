import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/telefast_models.dart';
import '../../../core/widgets/avatar_view.dart';
import 'rich_message_widgets.dart';

/// Official Telegram-style grouped media album (`grouped_id`) mosaic bubble.
///
/// Supports 2–10 photos/videos seamlessly arranged in balanced rows with crisp
/// 2px inner seams, rounded outer corners, video duration pills, shared caption,
/// single inline timestamp badge, and tap-to-open-viewer at the tapped tile.
class MediaAlbumBubble extends StatelessWidget {
  const MediaAlbumBubble({
    super.key,
    required this.messages,
    required this.outgoing,
    required this.bubbleColor,
    required this.textColor,
    required this.cornerRadius,
    required this.fontSize,
    required this.timeLabel,
    required this.isDark,
    required this.onTapItem,
    required this.onLongPress,
    required this.onRequestMedia,
    this.customEmojiLookup,
    this.onTapCommandOrMention,
  });

  final List<ChatMessage> messages;
  final bool outgoing;
  final Color bubbleColor;
  final Color textColor;
  final double cornerRadius;
  final double fontSize;
  final String timeLabel;
  final bool isDark;
  final void Function(ChatMessage tapped) onTapItem;
  final VoidCallback onLongPress;
  final void Function(ChatMessage msg) onRequestMedia;
  final CustomEmojiAsset? Function(int docId)? customEmojiLookup;
  final void Function(String token)? onTapCommandOrMention;

  @override
  Widget build(BuildContext context) {
    final maxW = (MediaQuery.of(context).size.width * 0.76).clamp(240.0, 320.0);
    final captionMsg = messages.cast<ChatMessage?>().firstWhere(
          (m) => m != null && m.text.trim().isNotEmpty,
          orElse: () => null,
        );
    final hasCaption = captionMsg != null;
    final outerRadius = BorderRadius.circular(cornerRadius.clamp(12.0, 20.0));

    return GestureDetector(
      onLongPress: onLongPress,
      child: Container(
        width: maxW,
        decoration: BoxDecoration(
          color: bubbleColor,
          borderRadius: outerRadius,
          boxShadow: !isDark && !outgoing
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 6,
                    offset: const Offset(0, 1.5),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: outerRadius,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                children: [
                  _buildMosaic(maxW),
                  if (!hasCaption)
                    Positioned(
                      right: 8,
                      bottom: 7,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.54),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              timeLabel,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            if (outgoing) ...[
                              const SizedBox(width: 3),
                              const Icon(
                                CupertinoIcons.checkmark_alt,
                                size: 12.5,
                                color: Colors.white,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              if (hasCaption)
                Padding(
                  padding: const EdgeInsets.fromLTRB(11, 7, 11, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: RichMessageText(
                          text: captionMsg.text,
                          entities: captionMsg.entities,
                          fontSize: fontSize,
                          textColor: textColor,
                          outgoing: outgoing,
                          customEmojiLookup: customEmojiLookup,
                          onTapCommandOrMention: onTapCommandOrMention,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            timeLabel,
                            style: TextStyle(
                              fontSize: 11,
                              color: textColor.withValues(alpha: 0.62),
                            ),
                          ),
                          if (outgoing) ...[
                            const SizedBox(width: 3),
                            Icon(
                              CupertinoIcons.checkmark_alt,
                              size: 13,
                              color: textColor.withValues(alpha: 0.72),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMosaic(double width) {
    const gap = 2.0;
    final items = messages;
    final count = items.length;

    if (count == 2) {
      final h = width * 0.62;
      return SizedBox(
        width: width,
        height: h,
        child: Row(
          children: [
            Expanded(child: _tile(items[0], h)),
            const SizedBox(width: gap),
            Expanded(child: _tile(items[1], h)),
          ],
        ),
      );
    }

    if (count == 3) {
      final totalH = width * 0.78;
      final rightTileH = (totalH - gap) / 2;
      return SizedBox(
        width: width,
        height: totalH,
        child: Row(
          children: [
            Expanded(flex: 6, child: _tile(items[0], totalH)),
            const SizedBox(width: gap),
            Expanded(
              flex: 4,
              child: Column(
                children: [
                  SizedBox(height: rightTileH, child: _tile(items[1], rightTileH)),
                  const SizedBox(height: gap),
                  SizedBox(height: rightTileH, child: _tile(items[2], rightTileH)),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (count == 4) {
      final rowH = width * 0.44;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: rowH,
            child: Row(
              children: [
                Expanded(child: _tile(items[0], rowH)),
                const SizedBox(width: gap),
                Expanded(child: _tile(items[1], rowH)),
              ],
            ),
          ),
          const SizedBox(height: gap),
          SizedBox(
            height: rowH,
            child: Row(
              children: [
                Expanded(child: _tile(items[2], rowH)),
                const SizedBox(width: gap),
                Expanded(child: _tile(items[3], rowH)),
              ],
            ),
          ),
        ],
      );
    }

    // 5..10 items: top row of 2 larger tiles, then rows of 3 tiles below.
    final topRowH = width * 0.45;
    final subRowH = width * 0.31;
    final rest = items.sublist(2);
    final rows = <Widget>[
      SizedBox(
        height: topRowH,
        child: Row(
          children: [
            Expanded(child: _tile(items[0], topRowH)),
            const SizedBox(width: gap),
            Expanded(child: _tile(items[1], topRowH)),
          ],
        ),
      ),
    ];

    for (var i = 0; i < rest.length; i += 3) {
      final slice = rest.sublist(i, (i + 3).clamp(0, rest.length));
      rows.add(const SizedBox(height: gap));
      rows.add(
        SizedBox(
          height: subRowH,
          child: Row(
            children: [
              for (var j = 0; j < slice.length; j++) ...[
                if (j > 0) const SizedBox(width: gap),
                Expanded(child: _tile(slice[j], subRowH)),
              ],
            ],
          ),
        ),
      );
    }

    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }

  Widget _tile(ChatMessage msg, double height) {
    final media = msg.media;
    final path = media.isVideo ? media.thumbPath : media.localPath;
    final hasFile = FileExistenceCache.exists(path);
    if (!hasFile) {
      onRequestMedia(msg);
    }

    return GestureDetector(
      onTap: () => onTapItem(msg),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasFile)
            Image.file(
              File(path!),
              fit: BoxFit.cover,
              cacheWidth: 480,
              errorBuilder: (_, _, _) => _placeholder(media.isVideo),
            )
          else
            _placeholder(media.isVideo),
          if (media.isVideo) ...[
            Center(
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.52),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  CupertinoIcons.play_fill,
                  color: Colors.white,
                  size: 18,
                ),
              ),
            ),
            if (media.durationSecs != null && media.durationSecs! > 0)
              Positioned(
                left: 6,
                top: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _fmtDuration(media.durationSecs!),
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _placeholder(bool isVideo) {
    return Container(
      color: isDark ? const Color(0xFF23252A) : const Color(0xFFE6EAF0),
      child: Center(
        child: Icon(
          isVideo ? CupertinoIcons.videocam_fill : CupertinoIcons.photo,
          size: 26,
          color: isDark ? Colors.white38 : Colors.black26,
        ),
      ),
    );
  }

  String _fmtDuration(int secs) {
    final m = secs ~/ 60;
    final s = secs % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}
