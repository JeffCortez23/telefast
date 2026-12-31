import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../core/theme.dart';

/// Shows an iOS/Liquid Glass date & time picker sheet and returns a Unix
/// timestamp (seconds) in the future, or `null` if cancelled.
Future<int?> showScheduleDateTimePicker(BuildContext context) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final now = DateTime.now();
  var selected = DateTime(
    now.year,
    now.month,
    now.day,
    now.hour,
    now.minute,
  ).add(const Duration(minutes: 15));

  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bg = isDark ? const Color(0xFF1C1C1E) : Colors.white;
          final fg = isDark ? Colors.white : const Color(0xFF111111);
          final accent = Theme.of(ctx).colorScheme.primary;
          return SafeArea(
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: fg.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Schedule Message',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Quick preset chips
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _presetChip(
                          label: 'In 30 min',
                          accent: accent,
                          onTap: () => setSheetState(
                            () => selected = DateTime.now().add(
                              const Duration(minutes: 30),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _presetChip(
                          label: 'In 1 hour',
                          accent: accent,
                          onTap: () => setSheetState(
                            () => selected = DateTime.now().add(
                              const Duration(hours: 1),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _presetChip(
                          label: 'Tomorrow 9:00',
                          accent: accent,
                          onTap: () {
                            final t = DateTime.now().add(const Duration(days: 1));
                            setSheetState(
                              () => selected = DateTime(t.year, t.month, t.day, 9, 0),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 186,
                    child: CupertinoTheme(
                      data: CupertinoThemeData(
                        brightness: isDark ? Brightness.dark : Brightness.light,
                      ),
                      child: CupertinoDatePicker(
                        mode: CupertinoDatePickerMode.dateAndTime,
                        use24hFormat: true,
                        minimumDate: DateTime.now().add(
                          const Duration(minutes: 1),
                        ),
                        maximumDate: DateTime.now().add(
                          const Duration(days: 365),
                        ),
                        initialDateTime: selected,
                        onDateTimeChanged: (dt) {
                          setSheetState(() => selected = dt);
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        Navigator.of(ctx).pop(
                          selected.millisecondsSinceEpoch ~/ 1000,
                        );
                      },
                      child: Text(
                        'Send ${_formatScheduleSummary(selected)}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

Widget _presetChip({
  required String label,
  required Color accent,
  required VoidCallback onTap,
}) {
  return ActionChip(
    label: Text(
      label,
      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: accent),
    ),
    backgroundColor: accent.withValues(alpha: 0.12),
    side: BorderSide.none,
    shape: const StadiumBorder(),
    onPressed: onTap,
  );
}

String _formatScheduleSummary(DateTime dt) {
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  final now = DateTime.now();
  if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
    return 'Today at $hh:$mm';
  }
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${months[dt.month - 1]} ${dt.day} at $hh:$mm';
}

/// Dedicated view listing all scheduled messages queued in a chat with
/// Send Now (`messages.sendScheduledMessages`) and Delete actions.
class ScheduledMessagesScreen extends StatefulWidget {
  const ScheduledMessagesScreen({
    super.key,
    required this.repository,
    required this.chatId,
    required this.chatTitle,
  });

  final TeleFastRepository repository;
  final int chatId;
  final String chatTitle;

  @override
  State<ScheduledMessagesScreen> createState() =>
      _ScheduledMessagesScreenState();
}

class _ScheduledMessagesScreenState extends State<ScheduledMessagesScreen> {
  @override
  void initState() {
    super.initState();
    widget.repository.loadScheduledMessages(widget.chatId);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colors = theme.extension<TeleFastColors>()!;
    final accent = theme.colorScheme.primary;

    return Scaffold(
      backgroundColor: colors.iosGroupedBg,
      appBar: AppBar(
        backgroundColor: colors.iosGroupedBg,
        surfaceTintColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Scheduled Messages',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            Text(
              widget.chatTitle,
              style: TextStyle(fontSize: 12, color: colors.secondaryText),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(CupertinoIcons.refresh, size: 20),
            onPressed: () =>
                widget.repository.loadScheduledMessages(widget.chatId),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: widget.repository,
        builder: (context, _) {
          final scheduled =
              widget.repository.scheduledMessagesFor(widget.chatId);
          if (scheduled.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    CupertinoIcons.calendar_today,
                    size: 46,
                    color: colors.secondaryText.withValues(alpha: 0.55),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No scheduled messages',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Long-press the Send button to schedule a message',
                    style: TextStyle(
                      fontSize: 13,
                      color: colors.secondaryText,
                    ),
                  ),
                ],
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            itemCount: scheduled.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, idx) {
              final msg = scheduled[idx];
              final dt = DateTime.fromMillisecondsSinceEpoch(msg.date * 1000);
              final label = msg.text.isNotEmpty
                  ? msg.text
                  : switch (msg.media.kind) {
                      'Photo' => '📷 Photo',
                      'Video' => '🎥 Video',
                      'Sticker' => '${msg.media.emoji ?? '😊'} Sticker',
                      'Document' => '📎 ${msg.media.fileName ?? 'Document'}',
                      _ => 'Scheduled Message',
                    };
              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.06),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          CupertinoIcons.clock_fill,
                          size: 14,
                          color: accent,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _formatScheduleSummary(dt),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: accent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 15,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton.icon(
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            widget.repository.deleteScheduledMessages(
                              widget.chatId,
                              [msg.id],
                            );
                          },
                          icon: const Icon(
                            CupertinoIcons.trash,
                            size: 16,
                            color: Color(0xFFFF3B30),
                          ),
                          label: const Text(
                            'Delete',
                            style: TextStyle(color: Color(0xFFFF3B30)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            shape: const StadiumBorder(),
                          ),
                          onPressed: () {
                            HapticFeedback.mediumImpact();
                            widget.repository.sendScheduledNow(
                              widget.chatId,
                              [msg.id],
                            );
                          },
                          icon: const Icon(
                            CupertinoIcons.paperplane_fill,
                            size: 14,
                            color: Colors.white,
                          ),
                          label: const Text(
                            'Send Now',
                            style: TextStyle(color: Colors.white, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
