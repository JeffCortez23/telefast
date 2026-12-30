import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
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

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: Row(
              children: [
                AvatarView(
                  peerId: widget.dialog.peerId,
                  title: widget.dialog.title,
                  avatarPath: widget.dialog.avatarPath,
                  radius: 19,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.dialog.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${topics.length} topics',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.secondaryText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'View all messages',
                icon: const Icon(Icons.forum_outlined),
                onPressed: () {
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
              ),
            ],
          ),
          body: topics.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(strokeWidth: 2.5),
                      const SizedBox(height: 12),
                      Text(
                        'Loading forum topics...',
                        style: TextStyle(color: colors.secondaryText),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  itemCount: topics.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    indent: 68,
                    color: colors.subtleBorder.withValues(alpha: 0.6),
                  ),
                  itemBuilder: (context, index) {
                    final topic = topics[index];
                    final badgeColor = Color(0xFF000000 | topic.iconColor);
                    return ListTile(
                      onTap: () => _openTopic(topic),
                      leading: CircleAvatar(
                        backgroundColor: badgeColor.withValues(alpha: 0.2),
                        foregroundColor: badgeColor,
                        child: Icon(
                          topic.closed ? Icons.lock_rounded : Icons.tag_rounded,
                          size: 20,
                        ),
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              topic.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (topic.pinned)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Icon(
                                Icons.push_pin_rounded,
                                size: 14,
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
                                  : topic.lastMessageText.replaceAll('\n', ' '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: colors.secondaryText),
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
                                borderRadius: BorderRadius.circular(10),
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
        );
      },
    );
  }
}
