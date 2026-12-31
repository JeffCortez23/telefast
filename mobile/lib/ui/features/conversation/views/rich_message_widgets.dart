import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../domain/models/telefast_models.dart';
import '../../../core/theme.dart';
import 'animated_sticker_widget.dart';

/// Renders official Telegram rich text entities (Bold, Italic, Underline, Strike,
/// Inline Code, Pre code block, clickable URL/TextUrl, @mentions, #hashtags,
/// /commands, and tap-to-reveal Spoilers) with exact UTF-16 alignment and optional
/// trailing spacer for inline timestamps.
class RichMessageText extends StatefulWidget {
  const RichMessageText({
    super.key,
    required this.text,
    required this.entities,
    required this.fontSize,
    required this.textColor,
    required this.outgoing,
    this.trailingSpacerWidth,
    this.onTapCommandOrMention,
    this.customEmojiLookup,
  });

  final String text;
  final List<TextEntity> entities;
  final double fontSize;
  final Color textColor;
  final bool outgoing;
  final double? trailingSpacerWidth;
  final void Function(String token)? onTapCommandOrMention;
  final CustomEmojiAsset? Function(int docId)? customEmojiLookup;

  @override
  State<RichMessageText> createState() => _RichMessageTextState();
}

class _RichMessageTextState extends State<RichMessageText> {
  bool _spoilersRevealed = false;
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  TapGestureRecognizer _newRecognizer(VoidCallback onTap) {
    final r = TapGestureRecognizer()..onTap = onTap;
    _recognizers.add(r);
    return r;
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();

    final theme = Theme.of(context);
    final baseStyle = TextStyle(
      fontSize: widget.fontSize,
      height: 1.3,
      color: widget.textColor,
    );
    final linkColor = widget.outgoing
        ? Colors.white.withValues(alpha: 0.96)
        : theme.colorScheme.primary;

    final len = widget.text.length;
    if (widget.entities.isEmpty || len == 0) {
      return Text.rich(
        TextSpan(
          children: [
            TextSpan(text: widget.text, style: baseStyle),
            if (widget.trailingSpacerWidth != null)
              WidgetSpan(
                child: SizedBox(width: widget.trailingSpacerWidth, height: 14),
              ),
          ],
        ),
      );
    }

    // Collect boundary points across all entities (UTF-16 indices match Dart String!)
    final cuts = <int>{0, len};
    for (final e in widget.entities) {
      final start = e.offset.clamp(0, len);
      final end = (e.offset + e.length).clamp(0, len);
      if (end > start) {
        cuts.add(start);
        cuts.add(end);
      }
    }
    final sorted = cuts.toList()..sort();

    final spans = <InlineSpan>[];
    for (var i = 0; i + 1 < sorted.length; i++) {
      final s = sorted[i];
      final e = sorted[i + 1];
      if (e <= s) continue;
      final seg = widget.text.substring(s, e);

      var style = baseStyle;
      String? urlToLaunch;
      bool isSpoiler = false;
      bool isCode = false;
      String? mentionOrCmd;
      int? customEmojiId;

      for (final ent in widget.entities) {
        final es = ent.offset.clamp(0, len);
        final ee = (ent.offset + ent.length).clamp(0, len);
        if (es <= s && ee >= e) {
          switch (ent.kind) {
            case 'CustomEmoji':
              customEmojiId = ent.customEmojiId;
            case 'Bold':
              style = style.copyWith(fontWeight: FontWeight.w700);
            case 'Italic':
              style = style.copyWith(fontStyle: FontStyle.italic);
            case 'Underline':
              style = style.copyWith(decoration: TextDecoration.underline);
            case 'Strike':
              style = style.copyWith(decoration: TextDecoration.lineThrough);
            case 'Code':
            case 'Pre':
              isCode = true;
              style = style.copyWith(
                fontFamily: 'monospace',
                fontSize: (widget.fontSize - 1).clamp(11, 18),
                backgroundColor: widget.outgoing
                    ? Colors.black.withValues(alpha: 0.16)
                    : theme.colorScheme.primary.withValues(alpha: 0.10),
              );
            case 'Spoiler':
              isSpoiler = true;
            case 'Url':
              urlToLaunch = widget.text.substring(es, ee);
              style = style.copyWith(
                color: linkColor,
                decoration: TextDecoration.underline,
                decorationColor: linkColor,
              );
            case 'TextUrl':
              urlToLaunch = ent.url;
              style = style.copyWith(
                color: linkColor,
                decoration: TextDecoration.underline,
                decorationColor: linkColor,
              );
            case 'Mention':
            case 'Hashtag':
            case 'BotCommand':
              mentionOrCmd = widget.text.substring(es, ee);
              style = style.copyWith(
                color: linkColor,
                fontWeight: FontWeight.w500,
              );
          }
        }
      }

      if (customEmojiId != null && (!isSpoiler || _spoilersRevealed)) {
        final asset = widget.customEmojiLookup?.call(customEmojiId);
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: CustomEmojiInlineWidget(
              fallbackText: seg,
              size: (widget.fontSize * 1.28).clamp(16.0, 26.0),
              textStyle: style,
              asset: asset,
            ),
          ),
        );
      } else if (isSpoiler && !_spoilersRevealed) {
        spans.add(
          TextSpan(
            text: seg,
            style: style.copyWith(
              color: Colors.transparent,
              backgroundColor: widget.textColor.withValues(alpha: 0.28),
            ),
            recognizer: _newRecognizer(() {
              HapticFeedback.selectionClick();
              setState(() => _spoilersRevealed = true);
            }),
          ),
        );
      } else if (urlToLaunch != null && urlToLaunch.isNotEmpty) {
        final rawUrl = urlToLaunch;
        spans.add(
          TextSpan(
            text: seg,
            style: style,
            recognizer: _newRecognizer(() {
              final uri = Uri.tryParse(
                rawUrl.contains('://') ? rawUrl : 'https://$rawUrl',
              );
              if (uri != null) {
                launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            }),
          ),
        );
      } else if (isCode) {
        spans.add(
          TextSpan(
            text: seg,
            style: style,
            recognizer: _newRecognizer(() {
              Clipboard.setData(ClipboardData(text: seg));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Code copied')),
              );
            }),
          ),
        );
      } else if (mentionOrCmd != null && widget.onTapCommandOrMention != null) {
        final tok = mentionOrCmd;
        spans.add(
          TextSpan(
            text: seg,
            style: style,
            recognizer: _newRecognizer(
              () => widget.onTapCommandOrMention!(tok),
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: seg, style: style));
      }
    }

    if (widget.trailingSpacerWidth != null) {
      spans.add(
        WidgetSpan(
          child: SizedBox(width: widget.trailingSpacerWidth, height: 14),
        ),
      );
    }

    return Text.rich(TextSpan(children: spans));
  }
}

/// Interactive Telegram Poll / Quiz bubble widget (`messages.sendVote`).
class PollBubbleWidget extends StatelessWidget {
  const PollBubbleWidget({
    super.key,
    required this.media,
    required this.outgoing,
    required this.textColor,
    required this.onVote,
  });

  final MessageMedia media;
  final bool outgoing;
  final Color textColor;
  final void Function(List<String> optionsB64) onVote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = outgoing ? Colors.white : theme.colorScheme.primary;
    final hasVoted = media.pollOptions.any((o) => o.chosen) || media.pollClosed;
    final total = media.pollTotalVoters;

    return SizedBox(
      width: 248,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            media.pollQuestion ?? 'Poll',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${media.pollQuiz ? 'Quiz' : 'Poll'}${media.pollClosed ? ' · Closed' : ''}',
            style: TextStyle(
              fontSize: 11.5,
              color: textColor.withValues(alpha: 0.68),
            ),
          ),
          const SizedBox(height: 8),
          for (final opt in media.pollOptions) ...[
            Builder(
              builder: (_) {
                final pct = total > 0 ? (opt.voters / total).clamp(0.0, 1.0) : 0.0;
                final pctInt = (pct * 100).round();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: media.pollClosed
                        ? null
                        : () {
                            HapticFeedback.lightImpact();
                            if (opt.chosen && !media.pollQuiz) {
                              onVote(const []); // Retract vote
                            } else {
                              onVote([opt.optionB64]);
                            }
                          },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: textColor.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                opt.chosen
                                    ? (media.pollQuiz && !opt.correct
                                        ? CupertinoIcons.xmark_circle_fill
                                        : CupertinoIcons.check_mark_circled_solid)
                                    : (opt.correct && hasVoted
                                        ? CupertinoIcons.check_mark_circled
                                        : CupertinoIcons.circle),
                                size: 17,
                                color: opt.correct && hasVoted
                                    ? const Color(0xFF34C759)
                                    : accent,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  opt.text,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: opt.chosen
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: textColor,
                                  ),
                                ),
                              ),
                              if (hasVoted)
                                Text(
                                  '$pctInt%',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: accent,
                                  ),
                                ),
                            ],
                          ),
                          if (hasVoted) ...[
                            const SizedBox(height: 5),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: pct,
                                minHeight: 4,
                                backgroundColor:
                                    textColor.withValues(alpha: 0.14),
                                valueColor: AlwaysStoppedAnimation(
                                  opt.correct
                                      ? const Color(0xFF34C759)
                                      : accent,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
          if (hasVoted &&
              media.pollSolution != null &&
              media.pollSolution!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              media.pollSolution!,
              style: TextStyle(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: textColor.withValues(alpha: 0.85),
              ),
            ),
          ],
          const SizedBox(height: 2),
          Text(
            total == 1 ? '1 vote' : '$total votes',
            style: TextStyle(
              fontSize: 11.5,
              color: textColor.withValues(alpha: 0.65),
            ),
          ),
        ],
      ),
    );
  }
}

/// Telegram Inline Bot Keyboard rendered cleanly below the message bubble.
class InlineKeyboardWidget extends StatelessWidget {
  const InlineKeyboardWidget({
    super.key,
    required this.rows,
    required this.maxWidth,
    required this.onPressCallback,
    this.onOpenWebApp,
  });

  final List<List<InlineButton>> rows;
  final double maxWidth;
  final void Function(String dataB64) onPressCallback;
  final void Function(String url)? onOpenWebApp;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    for (var i = 0; i < row.length; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      Expanded(
                        child: Material(
                          color: isDark
                              ? const Color(0xCC252B36)
                              : const Color(0xD9657E99),
                          borderRadius: BorderRadius.circular(11),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              HapticFeedback.lightImpact();
                              final btn = row[i];
                              if (btn.isWebApp &&
                                  btn.url != null &&
                                  btn.url!.isNotEmpty &&
                                  onOpenWebApp != null) {
                                onOpenWebApp!(btn.url!);
                              } else if (btn.url != null &&
                                  btn.url!.isNotEmpty) {
                                final uri = Uri.tryParse(btn.url!);
                                if (uri != null) {
                                  launchUrl(
                                    uri,
                                    mode: LaunchMode.externalApplication,
                                  );
                                }
                              } else if (btn.callbackDataB64 != null) {
                                onPressCallback(btn.callbackDataB64!);
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 9,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      row[i].text,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (row[i].url != null) ...[
                                    const SizedBox(width: 4),
                                    const Icon(
                                      CupertinoIcons.arrow_up_right,
                                      size: 12,
                                      color: Colors.white70,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Telegram Contact Card inside a bubble.
class ContactCardWidget extends StatelessWidget {
  const ContactCardWidget({
    super.key,
    required this.media,
    required this.outgoing,
    required this.textColor,
  });

  final MessageMedia media;
  final bool outgoing;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final phone = media.contactPhone ?? '';
    return GestureDetector(
      onTap: phone.isEmpty
          ? null
          : () {
              final uri = Uri(scheme: 'tel', path: phone);
              launchUrl(uri);
            },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: outgoing
                ? Colors.white.withValues(alpha: 0.22)
                : theme.colorScheme.primary.withValues(alpha: 0.16),
            child: Icon(
              CupertinoIcons.person_fill,
              color: outgoing ? Colors.white : theme.colorScheme.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  media.contactName ?? 'Contact',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                  ),
                ),
                if (phone.isNotEmpty)
                  Text(
                    phone.startsWith('+') ? phone : '+$phone',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: textColor.withValues(alpha: 0.75),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Telegram Location / Venue Card inside a bubble (tap to open in Maps).
class GeoCardWidget extends StatelessWidget {
  const GeoCardWidget({
    super.key,
    required this.media,
    required this.outgoing,
    required this.textColor,
  });

  final MessageMedia media;
  final bool outgoing;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final lat = media.lat ?? 0.0;
    final lon = media.lon ?? 0.0;
    final colors = Theme.of(context).extension<TeleFastColors>()!;
    return GestureDetector(
      onTap: () {
        final uri = Uri.parse(
          'https://maps.google.com/?q=${lat.toStringAsFixed(6)},${lon.toStringAsFixed(6)}',
        );
        launchUrl(uri, mode: LaunchMode.externalApplication);
      },
      child: Container(
        width: 224,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: outgoing
              ? Colors.white.withValues(alpha: 0.14)
              : colors.iosSearchFill,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                color: Color(0xFFFF3B30),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                CupertinoIcons.location_solid,
                color: Colors.white,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    media.title ?? 'Location',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                  Text(
                    media.geoAddress ??
                        '${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: textColor.withValues(alpha: 0.72),
                    ),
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
