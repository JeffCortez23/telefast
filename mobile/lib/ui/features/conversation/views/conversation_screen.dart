import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/emoji_catalog.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';
import 'chat_info_screen.dart';
import 'emoji_sticker_picker.dart';

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({
    super.key,
    required this.repository,
    required this.chatId,
    this.topicId,
    this.topicTitle,
  });

  final TeleFastRepository repository;
  final int chatId;
  final int? topicId;
  final String? topicTitle;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final _composerController = TextEditingController();
  final _composerFocus = FocusNode();
  final _scrollController = ScrollController();

  ChatMessage? _replyingTo;
  ChatMessage? _editingMessage;
  bool _loadingOlder = false;
  bool _showScrollToBottom = false;
  bool _showPicker = false;
  List<(String, String)> _keywordSuggestions = const [];
  int _keywordColonIndex = -1;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _composerFocus.addListener(() {
      if (_composerFocus.hasFocus && _showPicker) {
        setState(() => _showPicker = false);
      }
    });
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final px = _scrollController.position.pixels;
    final shouldShowFab = px > 240;
    if (shouldShowFab != _showScrollToBottom) {
      setState(() => _showScrollToBottom = shouldShowFab);
    }

    if (px >= _scrollController.position.maxScrollExtent - 160 &&
        !_loadingOlder &&
        widget.repository
            .hasMoreMessages(widget.chatId, topicId: widget.topicId)) {
      _loadingOlder = true;
      widget.repository
          .loadMoreMessages(widget.chatId, topicId: widget.topicId);
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (mounted) _loadingOlder = false;
      });
    }
  }

  @override
  void dispose() {
    widget.repository.clearActiveChat();
    _composerController.dispose();
    _composerFocus.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onComposerChanged(String value) {
    final settings = widget.repository.settings;
    if (value.isNotEmpty) {
      widget.repository.sendTypingThrottled(widget.chatId);
    }

    if (settings.replaceEmojiAutomatically) {
      final replaced = applyEmojiAutoReplace(value);
      if (replaced != null && replaced != value) {
        _composerController.value = TextEditingValue(
          text: replaced,
          selection: TextSelection.collapsed(offset: replaced.length),
        );
        setState(() => _keywordSuggestions = const []);
        return;
      }
    }

    if (settings.suggestEmojiByKeyword) {
      final match = extractEmojiKeywordQuery(value);
      if (match != null) {
        final hits = suggestEmojisForKeyword(match.$2);
        setState(() {
          _keywordColonIndex = match.$1;
          _keywordSuggestions = hits;
        });
        return;
      }
    }

    if (_keywordSuggestions.isNotEmpty) {
      setState(() => _keywordSuggestions = const []);
    }
  }

  void _applyKeywordSuggestion(String emoji) {
    final text = _composerController.text;
    if (_keywordColonIndex < 0 || _keywordColonIndex > text.length) return;
    final next = '${text.substring(0, _keywordColonIndex)}$emoji ';
    _composerController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    setState(() => _keywordSuggestions = const []);
  }

  void _insertEmoji(String emoji) {
    final sel = _composerController.selection;
    final text = _composerController.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final next = text.replaceRange(start, end, emoji);
    _composerController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  void _send() {
    final text = _composerController.text.trim();
    if (text.isEmpty) return;

    if (_editingMessage != null) {
      widget.repository.editMessage(widget.chatId, _editingMessage!.id, text);
      _composerController.clear();
      setState(() {
        _editingMessage = null;
        _keywordSuggestions = const [];
      });
      return;
    }

    widget.repository.sendText(
      widget.chatId,
      text,
      replyTo: _replyingTo?.id,
      topicId: widget.topicId,
    );
    _composerController.clear();
    setState(() {
      _replyingTo = null;
      _keywordSuggestions = const [];
    });
  }

  Future<void> _pickAndSendAttachment() async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    final path = files.first.path;
    if (path == null || path.isEmpty) return;

    final caption = _composerController.text.trim();
    widget.repository.sendAttachment(
      widget.chatId,
      path,
      caption: caption,
      replyTo: _replyingTo?.id,
      topicId: widget.topicId,
    );
    _composerController.clear();
    if (_replyingTo != null) {
      setState(() => _replyingTo = null);
    }
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  String _formatClock(int unixSecs, bool use24h) {
    if (unixSecs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(unixSecs * 1000);
    if (use24h) {
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    }
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final suffix = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h:${dt.minute.toString().padLeft(2, '0')} $suffix';
  }

  String _formatDatePill(int unixSecs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(unixSecs * 1000);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final msgDay = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(msgDay).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    if (dt.year == now.year) {
      return '${dt.day} ${months[dt.month - 1]}';
    }
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
  }

  bool _sameCalendarDay(int aSecs, int bSecs) {
    final a = DateTime.fromMillisecondsSinceEpoch(aSecs * 1000);
    final b = DateTime.fromMillisecondsSinceEpoch(bSecs * 1000);
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  void _showForwardSheet(ChatMessage msg) {
    var query = '';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final targets = widget.repository.dialogs.where((d) {
            if (query.trim().isEmpty) return true;
            return d.title.toLowerCase().contains(query.trim().toLowerCase());
          }).toList();
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.65,
            minChildSize: 0.4,
            maxChildSize: 0.9,
            builder: (ctx, scrollCtrl) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: 'Forward to...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onChanged: (v) => setSheetState(() => query = v),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    controller: scrollCtrl,
                    itemCount: targets.length,
                    itemBuilder: (ctx, i) {
                      final d = targets[i];
                      return ListTile(
                        leading: AvatarView(
                          peerId: d.peerId,
                          title: d.title,
                          avatarPath: d.avatarPath,
                          radius: 20,
                        ),
                        title: Text(d.title),
                        onTap: () {
                          Navigator.pop(ctx);
                          widget.repository
                              .forwardMessage(widget.chatId, d.peerId, msg.id);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Forwarded to ${d.title}')),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmAndDelete(ChatMessage msg) async {
    if (!widget.repository.settings.confirmDeleteMessage) {
      widget.repository.deleteMessage(widget.chatId, msg.id);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete message?'),
        content: const Text('This message will be deleted from this chat.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      widget.repository.deleteMessage(widget.chatId, msg.id);
    }
  }

  void _showMessageActions(ChatMessage msg) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final emoji in quickReactions.take(7))
                    InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () {
                        Navigator.pop(ctx);
                        widget.repository
                            .sendReaction(widget.chatId, msg.id, emoji);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Text(emoji, style: const TextStyle(fontSize: 23)),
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
                setState(() {
                  _editingMessage = null;
                  _replyingTo = msg;
                });
                _composerFocus.requestFocus();
              },
            ),
            if (msg.outgoing && msg.text.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.edit_rounded),
                title: const Text('Edit'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() {
                    _replyingTo = null;
                    _editingMessage = msg;
                  });
                  _composerController.text = msg.text;
                  _composerController.selection = TextSelection.collapsed(
                    offset: msg.text.length,
                  );
                  _composerFocus.requestFocus();
                },
              ),
            ListTile(
              leading: const Icon(Icons.forward_rounded),
              title: const Text('Forward'),
              onTap: () {
                Navigator.pop(ctx);
                _showForwardSheet(msg);
              },
            ),
            if (msg.text.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Copy text'),
                onTap: () {
                  Navigator.pop(ctx);
                  Clipboard.setData(ClipboardData(text: msg.text));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Copied to clipboard')),
                  );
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
                _confirmAndDelete(msg);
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
              maxScale: 4.5,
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
        final settings = repo.settings;
        final dialog = repo.dialogById(widget.chatId);
        final messages = repo.messagesFor(widget.chatId, topicId: widget.topicId);
        final pinned = repo.pinnedMessageFor(widget.chatId);
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;

        final headerTitle = widget.topicTitle != null
            ? '# ${widget.topicTitle}'
            : (dialog?.title ?? 'Chat');
        final subtitle = widget.topicTitle != null
            ? (dialog?.title ?? 'Forum Topic')
            : dialog == null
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
            title: InkWell(
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ChatInfoScreen(
                      repository: repo,
                      chatId: widget.chatId,
                    ),
                  ),
                );
              },
              child: Row(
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
                          headerTitle,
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
            actions: [
              IconButton(
                tooltip: 'Chat Info & Shared Links',
                icon: const Icon(Icons.info_outline_rounded),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ChatInfoScreen(
                        repository: repo,
                        chatId: widget.chatId,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          body: Stack(
            children: [
              if (settings.showWallpaper)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: DoodleWallpaperPainter(tint: colors.doodleTint),
                    ),
                  ),
                ),
              Column(
                children: [
                  if (pinned != null && widget.topicId == null)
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
                    child: Stack(
                      children: [
                        messages.isEmpty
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
                                  final idx = messages.length - 1 - revIndex;
                                  final msg = messages[idx];
                                  final prevMsg = idx > 0 ? messages[idx - 1] : null;
                                  final needsDateHeader = prevMsg == null ||
                                      !_sameCalendarDay(prevMsg.date, msg.date);

                                  final rowWidget = msg.isService
                                      ? _ServicePill(
                                          text: msg.text,
                                          colors: colors,
                                        )
                                      : _MessageBubble(
                                          message: msg,
                                          showSender: !msg.outgoing &&
                                              dialog?.peerKind != PeerKind.user &&
                                              msg.senderName.isNotEmpty &&
                                              (prevMsg == null ||
                                                  prevMsg.senderId !=
                                                      msg.senderId ||
                                                  prevMsg.isService ||
                                                  needsDateHeader),
                                          timeText: _formatClock(
                                            msg.date,
                                            settings.use24hTime,
                                          ),
                                          fontSize: settings.messageFontSize,
                                          cornerRadius:
                                              settings.bubbleCornerRadius,
                                          allowJumbo: settings.largeEmoji,
                                          colors: colors,
                                          onLongPress: () =>
                                              _showMessageActions(msg),
                                          onDoubleTap: () => repo.sendReaction(
                                            widget.chatId,
                                            msg.id,
                                            settings.quickReaction,
                                          ),
                                          onTapPhoto: _openLightbox,
                                          onDownloadMedia: () => repo
                                              .downloadMedia(widget.chatId, msg.id),
                                        );

                                  if (!needsDateHeader) return rowWidget;
                                  return Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _ServicePill(
                                        text: _formatDatePill(msg.date),
                                        colors: colors,
                                      ),
                                      rowWidget,
                                    ],
                                  );
                                },
                              ),
                        if (_showScrollToBottom)
                          Positioned(
                            right: 14,
                            bottom: 14,
                            child: FloatingActionButton.small(
                              heroTag: 'scroll-bottom',
                              onPressed: _scrollToBottom,
                              child: const Icon(
                                Icons.keyboard_arrow_down_rounded,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  _buildComposer(theme, colors),
                  if (_showPicker)
                    EmojiStickerPicker(
                      repository: repo,
                      onEmojiSelected: _insertEmoji,
                      onStickerSelected: (sticker) {
                        repo.sendSticker(
                          widget.chatId,
                          sticker,
                          replyTo: _replyingTo?.id,
                          topicId: widget.topicId,
                        );
                        if (_replyingTo != null) {
                          setState(() => _replyingTo = null);
                        }
                      },
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildComposer(ThemeData theme, TeleFastColors colors) {
    return SafeArea(
      top: false,
      bottom: !_showPicker,
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(top: BorderSide(color: colors.subtleBorder)),
        ),
        padding: const EdgeInsets.fromLTRB(6, 6, 8, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_keywordSuggestions.isNotEmpty)
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  itemCount: _keywordSuggestions.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, i) {
                    final (emoji, kw) = _keywordSuggestions[i];
                    return ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text('$emoji :$kw'),
                      onPressed: () => _applyKeywordSuggestion(emoji),
                    );
                  },
                ),
              ),
            if (_replyingTo != null || _editingMessage != null)
              Container(
                margin: const EdgeInsets.fromLTRB(6, 2, 4, 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      _editingMessage != null
                          ? Icons.edit_rounded
                          : Icons.reply_rounded,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _editingMessage != null
                                ? 'Editing message'
                                : 'Reply to ${_replyingTo!.senderName.isEmpty ? "message" : _replyingTo!.senderName}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          Text(
                            (_editingMessage ?? _replyingTo)!.text.isNotEmpty
                                ? (_editingMessage ?? _replyingTo)!.text
                                : '[Media]',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: () {
                        setState(() {
                          _replyingTo = null;
                          if (_editingMessage != null) {
                            _editingMessage = null;
                            _composerController.clear();
                          }
                        });
                      },
                      child: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Emoji & Stickers',
                  icon: Icon(
                    _showPicker
                        ? Icons.keyboard_rounded
                        : Icons.emoji_emotions_outlined,
                    color: _showPicker
                        ? theme.colorScheme.primary
                        : colors.secondaryText,
                  ),
                  onPressed: () {
                    if (_showPicker) {
                      setState(() => _showPicker = false);
                      _composerFocus.requestFocus();
                    } else {
                      _composerFocus.unfocus();
                      setState(() => _showPicker = true);
                    }
                  },
                ),
                IconButton(
                  tooltip: 'Attach file or photo',
                  icon: Icon(
                    Icons.attach_file_rounded,
                    color: colors.secondaryText,
                  ),
                  onPressed: _pickAndSendAttachment,
                ),
                Expanded(
                  child: TextField(
                    controller: _composerController,
                    focusNode: _composerFocus,
                    minLines: 1,
                    maxLines: 5,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: _onComposerChanged,
                    decoration: InputDecoration(
                      hintText: _editingMessage != null
                          ? 'Edit message...'
                          : 'Message',
                      isDense: true,
                      filled: true,
                      fillColor: colors.chatBackground,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 6),
                Material(
                  color: theme.colorScheme.primary,
                  shape: const CircleBorder(),
                  child: IconButton(
                    icon: Icon(
                      _editingMessage != null
                          ? Icons.check_rounded
                          : Icons.send_rounded,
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
    required this.fontSize,
    required this.cornerRadius,
    required this.allowJumbo,
    required this.colors,
    required this.onLongPress,
    required this.onDoubleTap,
    required this.onTapPhoto,
    required this.onDownloadMedia,
  });

  final ChatMessage message;
  final bool showSender;
  final String timeText;
  final double fontSize;
  final double cornerRadius;
  final bool allowJumbo;
  final TeleFastColors colors;
  final VoidCallback onLongPress;
  final VoidCallback onDoubleTap;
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
          onDoubleTap: onDoubleTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment:
                  outgoing ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                Image.file(
                  File(mediaPath),
                  width: 172,
                  height: 172,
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

    // Borderless jumbo emoji rendering (1..3 pure emojis)
    if (allowJumbo &&
        message.media.isNone &&
        message.replyPreview == null &&
        message.forwardedFrom == null &&
        isJumboEmojiMessage(message.text)) {
      return Align(
        alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(
          onLongPress: onLongPress,
          onDoubleTap: onDoubleTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
            child: Column(
              crossAxisAlignment:
                  outgoing ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                Text(
                  message.text.trim(),
                  style: const TextStyle(fontSize: 42, height: 1.1),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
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

    final isCompactPhotoOnly =
        message.media.isPhoto &&
        hasLocalMedia &&
        message.text.isEmpty &&
        !showSender &&
        message.replyPreview == null &&
        message.forwardedFrom == null;

    return Align(
      alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: onLongPress,
        onDoubleTap: onDoubleTap,
        child: Container(
          constraints: BoxConstraints(maxWidth: maxWidth),
          margin: const EdgeInsets.symmetric(vertical: 2.5),
          padding: isCompactPhotoOnly
              ? const EdgeInsets.all(3)
              : const EdgeInsets.fromLTRB(11, 7, 11, 6),
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(cornerRadius),
              topRight: Radius.circular(cornerRadius),
              bottomLeft: Radius.circular(outgoing ? cornerRadius : 4),
              bottomRight: Radius.circular(outgoing ? 4 : cornerRadius),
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
                    child: Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(
                            (cornerRadius - 3).clamp(6, 16),
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxHeight: 300,
                              maxWidth: 270,
                            ),
                            child: Image.file(
                              File(mediaPath),
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        if (isCompactPhotoOnly)
                          Positioned(
                            right: 6,
                            bottom: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.58),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    timeText,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.white,
                                    ),
                                  ),
                                  if (outgoing) ...[
                                    const SizedBox(width: 3),
                                    const Icon(
                                      Icons.done_all_rounded,
                                      size: 13,
                                      color: Colors.white,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: onDownloadMedia,
                    icon: const Icon(Icons.download_rounded, size: 16),
                    label: const Text('Download photo'),
                  ),
                if (message.text.isNotEmpty) const SizedBox(height: 6),
              ] else if (message.media.isWebPage &&
                  message.media.url != null) ...[
                InkWell(
                  onTap: () {
                    final uri = Uri.tryParse(message.media.url!);
                    if (uri != null) {
                      launchUrl(uri, mode: LaunchMode.externalApplication);
                    }
                  },
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 5),
                    padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(8),
                      border: Border(
                        left: BorderSide(
                          color: theme.colorScheme.primary,
                          width: 2.5,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (message.media.title != null &&
                            message.media.title!.isNotEmpty)
                          Text(
                            message.media.title!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        Text(
                          message.media.url!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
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
                    fontSize: fontSize,
                    height: 1.32,
                    color: textColor,
                  ),
                ),
              if (!isCompactPhotoOnly) ...[
                const SizedBox(height: 3),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (message.reactions.isNotEmpty) ...[
                      for (final r in message.reactions.take(4))
                        Container(
                          margin: const EdgeInsets.only(right: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: r.chosen
                                ? theme.colorScheme.primary
                                    .withValues(alpha: 0.28)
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
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.secondaryText,
                      ),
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
            ],
          ),
        ),
      ),
    );
  }
}
