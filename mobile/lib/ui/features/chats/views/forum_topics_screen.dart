import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/liquid_glass.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';
import '../../conversation/views/conversation_screen.dart';

class ForumTopicsScreen extends StatefulWidget {
  const ForumTopicsScreen({
    super.key,
    required this.repository,
    required this.dialog,
  });

  final TeleFastRepository repository;
  final DialogSummary dialog;

  @override
  State<ForumTopicsScreen> createState() => _ForumTopicsScreenState();
}

class _ForumTopicsScreenState extends State<ForumTopicsScreen> {
  @override
  void initState() {
    super.initState();
    widget.repository.loadForumTopics(widget.dialog.peerId);
  }

  void _openTopic(ForumTopic topic) {
    widget.repository.selectChat(widget.dialog.peerId, topicId: topic.id);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ConversationScreen(
          repository: widget.repository,
          chatId: widget.dialog.peerId,
          topicId: topic.id,
          topicTitle: topic.title,
        ),
      ),
    );
  }

  String _formatDate(int unixSecs, bool use24h) {
    if (unixSecs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(unixSecs * 1000);
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      if (use24h) {
        return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      }
      final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final suffix = dt.hour >= 12 ? 'PM' : 'AM';
      return '$h:${dt.minute.toString().padLeft(2, '0')} $suffix';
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
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;
        final topics = widget.repository.topicsFor(widget.dialog.peerId);
        final use24h = widget.repository.settings.use24hTime;
        final glass = widget.repository.tweaks.transparentBars;
        final topInset = MediaQuery.of(context).padding.top;

        return Scaffold(
          backgroundColor: theme.scaffoldBackgroundColor,
          body: Stack(
            children: [
              topics.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CupertinoActivityIndicator(radius: 13),
                          const SizedBox(height: 12),
                          Text(
                            'Loading forum topics...',
                            style: TextStyle(color: colors.secondaryText),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(0, topInset + 66, 0, 28),
                      itemCount: topics.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 0.5,
                        indent: 72,
                        color: colors.subtleBorder.withValues(alpha: 0.45),
                      ),
                      itemBuilder: (context, index) {
                        final topic = topics[index];
                        final badgeColor = Color(0xFF000000 | topic.iconColor);
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          onTap: () => _openTopic(topic),
                          leading: CircleAvatar(
                            radius: 22,
                            backgroundColor: badgeColor.withValues(alpha: 0.16),
                            foregroundColor: badgeColor,
                            child: Icon(
                              topic.closed
                                  ? CupertinoIcons.lock_fill
                                  : CupertinoIcons.number,
                              size: 19,
                            ),
                          ),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  topic.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15.5,
                                  ),
                                ),
                              ),
                              if (topic.pinned)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: Icon(
                                    CupertinoIcons.pin_fill,
                                    size: 13,
                                    color: colors.secondaryText,
                                  ),
                                ),
                              Text(
                                _formatDate(topic.lastMessageDate, use24h),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.secondaryText,
                                ),
                              ),
                            ],
                          ),
                          subtitle: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  topic.lastMessageText.isEmpty
                                      ? 'No messages'
                                      : topic.lastMessageText
                                          .replaceAll('\n', ' '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: colors.secondaryText,
                                  ),
                                ),
                              ),
                              if (topic.unreadCount > 0)
                                Container(
                                  margin: const EdgeInsets.only(left: 8),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primary,
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: Text(
                                    '${topic.unreadCount}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: theme.colorScheme.onPrimary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),

              // Floating Liquid Glass Forum Header (`#14`)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                    child: Row(
                      children: [
                        LiquidGlassButton(
                          enabled: glass,
                          height: 42,
                          minWidth: 42,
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
                            borderRadius: BorderRadius.circular(22),
                            padding: const EdgeInsets.fromLTRB(6, 4, 14, 4),
                            child: SizedBox(
                              height: 36,
                              child: Row(
                                children: [
                                  AvatarView(
                                    peerId: widget.dialog.peerId,
                                    title: widget.dialog.title,
                                    avatarPath: widget.dialog.avatarPath,
                                    radius: 17,
                                  ),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          widget.dialog.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            height: 1.15,
                                          ),
                                        ),
                                        Text(
                                          '${topics.length} topics',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            height: 1.15,
                                            color: colors.secondaryText,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        LiquidGlassButton(
                          enabled: glass,
                          height: 42,
                          minWidth: 42,
                          padding: EdgeInsets.zero,
                          onTap: () {
                            widget.repository.selectChat(widget.dialog.peerId);
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ConversationScreen(
                                  repository: widget.repository,
                                  chatId: widget.dialog.peerId,
                                ),
                              ),
                            );
                          },
                          child: Icon(
                            CupertinoIcons.chat_bubble_2,
                            size: 19,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
