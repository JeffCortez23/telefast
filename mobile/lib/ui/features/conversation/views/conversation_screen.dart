import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/emoji_catalog.dart';
import '../../../core/liquid_glass.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';
import '../../calls/views/call_screen.dart';
import '../../camera/views/in_app_camera_screen.dart';
import '../../secret/views/secret_chat_screen.dart';
import 'animated_sticker_widget.dart';
import 'chat_info_screen.dart';
import 'emoji_sticker_picker.dart';
import 'media_album_bubble.dart';
import 'media_players.dart';
import 'media_viewer_screen.dart';
import 'pinned_messages_screen.dart';
import 'rich_message_widgets.dart';
import 'scheduled_messages_screen.dart';

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({
    super.key,
    required this.repository,
    required this.chatId,
    this.topicId,
    this.topicTitle,
    this.initialJumpMessageId,
  });

  final TeleFastRepository repository;
  final int chatId;
  final int? topicId;
  final String? topicTitle;
  final int? initialJumpMessageId;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final _composerController = TextEditingController();
  final _composerFocus = FocusNode();
  final _scrollController = ScrollController();
  final _inChatSearchController = TextEditingController();
  final _imagePicker = ImagePicker();
  AudioRecorder? _voiceRecorder;

  ChatMessage? _replyingTo;
  ChatMessage? _editingMessage;
  bool _loadingOlder = false;
  bool _showScrollToBottom = false;
  bool _showPicker = false;
  bool _inChatSearching = false;
  String _inChatQuery = '';
  bool _selectMode = false;
  final Set<int> _selectedMessageIds = {};
  List<(String, String)> _keywordSuggestions = const [];
  int _keywordColonIndex = -1;

  bool _videoNoteMode = false;
  bool _recordingVoice = false;
  int _voiceRecordSecs = 0;
  Timer? _voiceTimer;
  final Map<int, String> _translationsByMsgId = {};
  final Map<int, GlobalKey> _messageKeys = {};
  int? _highlightedMessageId;
  Timer? _highlightTimer;
  StreamSubscription<JumpToMessageNotice>? _jumpSub;
  StreamSubscription<BotCallbackNotice>? _botCallbackSub;
  int _lastKnownMsgCount = 0;
  int _pinnedCycleIndex = 0;

  @override
  void initState() {
    super.initState();
    final existingDraft = widget.repository.draftFor(widget.chatId);
    if (existingDraft.isNotEmpty) {
      _composerController.text = existingDraft;
    }
    _scrollController.addListener(_onScroll);
    _composerFocus.addListener(() {
      if (_composerFocus.hasFocus && _showPicker) {
        setState(() => _showPicker = false);
      }
    });
    _jumpSub = widget.repository.jumpToMessage.listen((notice) {
      if (!mounted) return;
      if (notice.chatId == widget.chatId && notice.topicId == widget.topicId) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scrollToLoadedMessage(notice.messageId);
        });
      }
    });
    _botCallbackSub = widget.repository.botCallbacks.listen((cb) {
      if (!mounted) return;
      if (cb.url != null && cb.url!.isNotEmpty) {
        final uri = Uri.tryParse(cb.url!);
        if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      if (cb.message != null && cb.message!.isNotEmpty) {
        if (cb.alert) {
          showCupertinoDialog<void>(
            context: context,
            builder: (ctx) => CupertinoAlertDialog(
              content: Text(cb.message!),
              actions: [
                CupertinoDialogAction(
                  isDefaultAction: true,
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('OK'),
                ),
              ],
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(cb.message!)),
          );
        }
      }
    });
    if (widget.initialJumpMessageId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _jumpToMessage(widget.initialJumpMessageId!);
      });
    }
  }

  void _pulseHighlight(int msgId) {
    _highlightTimer?.cancel();
    setState(() => _highlightedMessageId = msgId);
    _highlightTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted && _highlightedMessageId == msgId) {
        setState(() => _highlightedMessageId = null);
      }
    });
  }

  void _scrollToLoadedMessage(int targetId) {
    final messages =
        widget.repository.messagesFor(widget.chatId, topicId: widget.topicId);
    final idx = messages.indexWhere((m) => m.id == targetId);
    if (idx < 0) return;

    _pulseHighlight(targetId);
    final keyCtx = _messageKeys[targetId]?.currentContext;
    if (keyCtx != null) {
      Scrollable.ensureVisible(
        keyCtx,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        alignment: 0.45,
      );
      return;
    }

    if (!_scrollController.hasClients) return;
    final revIndex = messages.length - 1 - idx;
    final maxExtent = _scrollController.position.maxScrollExtent;
    final fraction = messages.length <= 1
        ? 0.0
        : (revIndex / (messages.length - 1)).clamp(0.0, 1.0);
    final approxOffset = (maxExtent * fraction).clamp(0.0, maxExtent);
    _scrollController
        .animateTo(
          approxOffset,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        )
        .then((_) {
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _messageKeys[targetId]?.currentContext;
        if (ctx != null && mounted) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: 0.45,
          );
        }
      });
    });
  }

  void _jumpToMessage(int targetId) {
    HapticFeedback.selectionClick();
    final messages =
        widget.repository.messagesFor(widget.chatId, topicId: widget.topicId);
    if (messages.any((m) => m.id == targetId)) {
      _scrollToLoadedMessage(targetId);
      return;
    }
    widget.repository.loadAroundMessage(
      widget.chatId,
      targetId,
      topicId: widget.topicId,
    );
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final px = _scrollController.position.pixels;
    final shouldShowFab = px > 260;
    if (shouldShowFab != _showScrollToBottom) {
      setState(() => _showScrollToBottom = shouldShowFab);
    }

    if (px >= _scrollController.position.maxScrollExtent - 900 &&
        !_loadingOlder &&
        widget.repository
            .hasMoreMessages(widget.chatId, topicId: widget.topicId)) {
      _loadingOlder = true;
      widget.repository
          .loadMoreMessages(widget.chatId, topicId: widget.topicId);
      Future<void>.delayed(const Duration(milliseconds: 1200), () {
        if (mounted) _loadingOlder = false;
      });
    }
  }

  @override
  void dispose() {
    _jumpSub?.cancel();
    _botCallbackSub?.cancel();
    _highlightTimer?.cancel();
    _voiceTimer?.cancel();
    _voiceRecorder?.dispose();
    if (_editingMessage == null) {
      final draftText = _composerController.text;
      widget.repository.setDraft(widget.chatId, draftText);
      widget.repository.saveCloudDraft(
        widget.chatId,
        draftText.trim(),
        replyTo: _replyingTo?.id,
      );
    }
    widget.repository.clearActiveChat();
    _composerController.dispose();
    _composerFocus.dispose();
    _scrollController.dispose();
    _inChatSearchController.dispose();
    super.dispose();
  }

  void _onComposerChanged(String value) {
    final settings = widget.repository.settings;
    if (_editingMessage == null) {
      widget.repository.setDraft(widget.chatId, value);
    }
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
    if (_editingMessage == null) {
      widget.repository.setDraft(widget.chatId, next);
    }
  }

  void _send({bool silent = false, int? scheduleDate}) {
    final text = _composerController.text.trim();
    if (text.isEmpty) return;
    HapticFeedback.lightImpact();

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
      silent: silent,
      scheduleDate: scheduleDate,
    );
    _composerController.clear();
    setState(() {
      _replyingTo = null;
      _keywordSuggestions = const [];
    });
  }

  Future<void> _showSendOptionsMenu() async {
    if (_editingMessage != null) return;
    HapticFeedback.mediumImpact();
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Send Options'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _send(silent: true);
            },
            child: const Text('Send Without Sound'),
          ),
          CupertinoActionSheetAction(
            onPressed: () async {
              Navigator.pop(ctx);
              final ts = await showScheduleDateTimePicker(context);
              if (ts != null && mounted) {
                _send(scheduleDate: ts);
              }
            },
            child: const Text('Schedule Message'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  void _openScheduledMessages(String chatTitle) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ScheduledMessagesScreen(
          repository: widget.repository,
          chatId: widget.chatId,
          chatTitle: chatTitle,
        ),
      ),
    );
  }

  void _showCloudChatThemePicker() {
    const presets = <(String?, String)>[
      (null, 'Default Theme'),
      ('❤️', '❤️ Love'),
      ('🥑', '🥑 Avocado'),
      ('❄️', '❄️ Frost'),
      ('🔮', '🔮 Mystic'),
      ('🌈', '🌈 Rainbow'),
      ('🎃', '🎃 Pumpkin'),
      ('🦆', '🦆 Duck'),
    ];
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Chat Theme (Cloud Synced)'),
        message: const Text(
          'Applies to both participants across all Telegram clients.',
        ),
        actions: [
          for (final (em, label) in presets)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(ctx);
                widget.repository.setChatTheme(widget.chatId, em);
              },
              child: Text(label),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  Future<void> _handleStickerSend(StickerItem sticker) async {
    if (widget.repository.tweaks.confirmBeforeSendingSticker) {
      final confirmed = await showCupertinoDialog<bool>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: const Text('Send Sticker?'),
          content: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: sticker.localPath != null &&
                    File(sticker.localPath!).existsSync()
                ? Image.file(
                    File(sticker.localPath!),
                    width: 110,
                    height: 110,
                    fit: BoxFit.contain,
                  )
                : Text(sticker.emoji, style: const TextStyle(fontSize: 44)),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Send'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    widget.repository.sendSticker(
      widget.chatId,
      sticker,
      replyTo: _replyingTo?.id,
      topicId: widget.topicId,
    );
    if (_replyingTo != null) {
      setState(() => _replyingTo = null);
    }
  }

  Future<void> _pickAndSendAttachment() async {
    _composerFocus.unfocus();
    final action = await showLiquidAttachmentSheet(
      context,
      glassEnabled: widget.repository.tweaks.transparentBars,
    );
    if (action == null || !mounted) return;

    switch (action) {
      case AttachmentAction.cameraPhoto:
        await _captureCameraPhoto();
      case AttachmentAction.cameraVideo:
        await _captureCameraVideo(roundMessage: false);
      case AttachmentAction.galleryMedia:
        await _pickGalleryMedia();
      case AttachmentAction.videoNote:
        await _captureCameraVideo(roundMessage: true);
      case AttachmentAction.voiceNote:
        await _startVoiceRecording();
      case AttachmentAction.fileDocument:
        await _pickRawFile();
    }
  }

  Future<void> _pickRawFile() async {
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

  Future<void> _openInAppCamera(InAppCameraMode mode) async {
    final result = await InAppCameraScreen.open(
      context,
      initialMode: mode,
      onPickFromGallery: _pickGalleryMedia,
    );
    if (result == null || !mounted) return;

    final caption = result.caption.isNotEmpty
        ? result.caption
        : _composerController.text.trim();
    if (result.isVideo) {
      widget.repository.sendVideoNote(
        widget.chatId,
        result.path,
        durationSecs: result.durationSecs < 1 ? 1 : result.durationSecs,
        roundMessage: result.roundMessage,
        caption: result.roundMessage ? '' : caption,
        replyTo: _replyingTo?.id,
        topicId: widget.topicId,
      );
    } else {
      widget.repository.sendAttachment(
        widget.chatId,
        result.path,
        caption: caption,
        replyTo: _replyingTo?.id,
        topicId: widget.topicId,
      );
    }
    if (!result.roundMessage) _composerController.clear();
    if (_replyingTo != null) setState(() => _replyingTo = null);
  }

  Future<void> _captureCameraPhoto() => _openInAppCamera(InAppCameraMode.photo);

  Future<void> _captureCameraVideo({required bool roundMessage}) =>
      _openInAppCamera(
        roundMessage ? InAppCameraMode.videoNote : InAppCameraMode.video,
      );

  Future<void> _pickGalleryMedia() async {
    try {
      final picked = await _imagePicker.pickMedia();
      if (picked == null || !mounted) return;
      final lower = picked.path.toLowerCase();
      final isVideo = lower.endsWith('.mp4') ||
          lower.endsWith('.mov') ||
          lower.endsWith('.m4v') ||
          lower.endsWith('.webm') ||
          lower.endsWith('.mkv');
      final caption = _composerController.text.trim();
      if (isVideo) {
        widget.repository.sendVideoNote(
          widget.chatId,
          picked.path,
          roundMessage: false,
          caption: caption,
          replyTo: _replyingTo?.id,
          topicId: widget.topicId,
        );
      } else {
        widget.repository.sendAttachment(
          widget.chatId,
          picked.path,
          caption: caption,
          replyTo: _replyingTo?.id,
          topicId: widget.topicId,
        );
      }
      _composerController.clear();
      if (_replyingTo != null) setState(() => _replyingTo = null);
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gallery picker failed: $err')),
        );
      }
    }
  }

  Future<void> _startVoiceRecording() async {
    try {
      _voiceRecorder ??= AudioRecorder();
      final allowed = await _voiceRecorder!.hasPermission();
      if (!allowed) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Microphone permission is required for voice notes'),
            ),
          );
        }
        return;
      }
      final tmp = await getTemporaryDirectory();
      final outPath =
          '${tmp.path}/telefast_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _voiceRecorder!.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 64000,
          sampleRate: 44100,
        ),
        path: outPath,
      );
      HapticFeedback.mediumImpact();
      _voiceTimer?.cancel();
      setState(() {
        _recordingVoice = true;
        _voiceRecordSecs = 0;
        _showPicker = false;
      });
      _voiceTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _recordingVoice) {
          setState(() => _voiceRecordSecs += 1);
        }
      });
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not start recording: $err')),
        );
      }
    }
  }

  Future<void> _cancelVoiceRecording() async {
    _voiceTimer?.cancel();
    HapticFeedback.lightImpact();
    try {
      final path = await _voiceRecorder?.stop();
      if (path != null && File(path).existsSync()) {
        File(path).deleteSync();
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _recordingVoice = false;
        _voiceRecordSecs = 0;
      });
    }
  }

  Future<void> _finishAndSendVoiceRecording() async {
    _voiceTimer?.cancel();
    final dur = _voiceRecordSecs < 1 ? 1 : _voiceRecordSecs;
    HapticFeedback.mediumImpact();
    String? path;
    try {
      path = await _voiceRecorder?.stop();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _recordingVoice = false;
        _voiceRecordSecs = 0;
      });
    }
    if (path != null && path.isNotEmpty && File(path).existsSync()) {
      widget.repository.sendVoiceNote(
        widget.chatId,
        path,
        durationSecs: dur,
        replyTo: _replyingTo?.id,
        topicId: widget.topicId,
      );
      if (_replyingTo != null && mounted) {
        setState(() => _replyingTo = null);
      }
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

  String _formatClock(int unixSecs, bool use24h, bool showSeconds) {
    if (unixSecs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(unixSecs * 1000);
    final sec = showSeconds ? ':${dt.second.toString().padLeft(2, '0')}' : '';
    if (use24h) {
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}$sec';
    }
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final suffix = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h:${dt.minute.toString().padLeft(2, '0')}$sec $suffix';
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
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    if (dt.year == now.year) {
      return '${months[dt.month - 1]} ${dt.day}';
    }
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  bool _sameCalendarDay(int aSecs, int bSecs) {
    final a = DateTime.fromMillisecondsSinceEpoch(aSecs * 1000);
    final b = DateTime.fromMillisecondsSinceEpoch(bSecs * 1000);
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  void _handleDoubleTap(ChatMessage msg) {
    final action = widget.repository.tweaks.doubleTapAction;
    if (action == MessageDoubleTapAction.none) return;
    HapticFeedback.lightImpact();

    switch (action) {
      case MessageDoubleTapAction.reaction:
        widget.repository.sendReaction(
          widget.chatId,
          msg.id,
          widget.repository.settings.quickReaction,
        );
      case MessageDoubleTapAction.reply:
        setState(() {
          _editingMessage = null;
          _replyingTo = msg;
        });
        _composerFocus.requestFocus();
      case MessageDoubleTapAction.copy:
        if (msg.text.isNotEmpty) {
          Clipboard.setData(ClipboardData(text: msg.text));
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Copied message')),
          );
        }
      case MessageDoubleTapAction.edit:
        if (msg.outgoing && msg.text.isNotEmpty) {
          setState(() {
            _replyingTo = null;
            _editingMessage = msg;
          });
          _composerController.text = msg.text;
          _composerFocus.requestFocus();
        }
      case MessageDoubleTapAction.forward:
        _showForwardSheet([msg.id]);
      case MessageDoubleTapAction.none:
        break;
    }
  }

  void _showForwardSheet(List<int> messageIds, {ChatMessage? noQuoteMessage}) {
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
                      hintText:
                          'Forward ${messageIds.length > 1 ? "${messageIds.length} messages" : ""} to...',
                      prefixIcon: const Icon(CupertinoIcons.search, size: 18),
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
                          if (noQuoteMessage != null) {
                            widget.repository
                                .sendWithoutQuote(d.peerId, noQuoteMessage);
                          } else {
                            widget.repository.forwardMessages(
                              widget.chatId,
                              d.peerId,
                              messageIds,
                            );
                          }
                          setState(() {
                            _selectMode = false;
                            _selectedMessageIds.clear();
                          });
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                noQuoteMessage != null
                                    ? 'Sent to ${d.title} without quote'
                                    : 'Forwarded to ${d.title}',
                              ),
                            ),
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

  Future<void> _confirmAndDelete(List<int> msgIds) async {
    if (!widget.repository.settings.confirmDeleteMessage) {
      widget.repository.deleteMessages(widget.chatId, msgIds);
      setState(() {
        _selectMode = false;
        _selectedMessageIds.clear();
      });
      return;
    }
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(
          msgIds.length == 1
              ? 'Delete Message?'
              : 'Delete ${msgIds.length} Messages?',
        ),
        content: const Text('This action cannot be undone.'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      widget.repository.deleteMessages(widget.chatId, msgIds);
      setState(() {
        _selectMode = false;
        _selectedMessageIds.clear();
      });
    }
  }

  Future<void> _translateMessage(ChatMessage msg) async {
    if (_translationsByMsgId.containsKey(msg.id)) {
      setState(() => _translationsByMsgId.remove(msg.id));
      return;
    }
    final translated = await widget.repository.translateText(msg.text);
    if (!mounted) return;
    if (translated == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not translate message right now')),
      );
      return;
    }
    setState(() => _translationsByMsgId[msg.id] = translated);
  }

  void _showMessageDetailsSheet(ChatMessage msg) {
    final colors = Theme.of(context).extension<TeleFastColors>()!;
    final dt = DateTime.fromMillisecondsSinceEpoch(msg.date * 1000);
    final rows = <(String, String)>[
      ('Message ID', '${msg.id}'),
      ('Chat ID', '${widget.chatId}'),
      if (msg.senderId != null) ('Sender ID', '${msg.senderId}'),
      if (msg.senderName.isNotEmpty) ('Sender', msg.senderName),
      ('Date (ISO)', dt.toIso8601String()),
      ('Unix Timestamp', '${msg.date}'),
      ('Media Type', msg.media.kind),
      if (msg.media.fileName != null) ('File Name', msg.media.fileName!),
      if (msg.media.mimeType != null) ('MIME Type', msg.media.mimeType!),
      if (msg.media.width != null && msg.media.height != null)
        ('Resolution', '${msg.media.width} × ${msg.media.height}'),
      if (msg.media.sizeBytes != null)
        ('Size', '${msg.media.sizeBytes} bytes'),
      if (msg.edited) ('Edited', 'Yes'),
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: LiquidGlassSurface(
            enabled: widget.repository.tweaks.transparentBars,
            borderRadius: BorderRadius.circular(24),
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Message Details',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 0.5,
                      color: colors.subtleBorder.withValues(alpha: 0.5),
                    ),
                    itemBuilder: (_, i) {
                      final (k, v) = rows[i];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          k,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.secondaryText,
                          ),
                        ),
                        subtitle: Text(
                          v,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        trailing: Icon(
                          CupertinoIcons.doc_on_doc,
                          size: 16,
                          color: colors.secondaryText,
                        ),
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: v));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Copied $k')),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Authentic Telegram iOS Blurred Context Menu (floating reactions + preview + iOS rounded menu).
  void _showIosContextMenu(ChatMessage msg) {
    HapticFeedback.mediumImpact();
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    final tweaks = widget.repository.tweaks;
    final showIds = tweaks.showIds;

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black.withValues(alpha: 0.42),
      transitionDuration: const Duration(milliseconds: 170),
      pageBuilder: (ctx, _, _) {
        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: msg.outgoing
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  children: [
                    // 1. Floating iOS 26 Liquid Glass Quick Reactions Bar
                    LiquidGlassSurface(
                      borderRadius: BorderRadius.circular(28),
                      blurSigma: 26,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final emoji in quickReactions.take(7))
                            GestureDetector(
                              onTap: () {
                                Navigator.pop(ctx);
                                widget.repository.sendReaction(
                                  widget.chatId,
                                  msg.id,
                                  emoji,
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: Text(
                                  emoji,
                                  style: const TextStyle(fontSize: 24),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // 2. Highlighted message snippet + ID chip
                    Material(
                      color: Colors.transparent,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 300),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: msg.outgoing
                              ? colors.bubbleOutgoing
                              : colors.bubbleIncoming,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              msg.text.isNotEmpty
                                  ? msg.text
                                  : '[${msg.media.kind}]',
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                color: msg.outgoing
                                    ? colors.bubbleTextOutgoing
                                    : colors.bubbleTextIncoming,
                              ),
                            ),
                            if (showIds) ...[
                              const SizedBox(height: 5),
                              Text(
                                'Msg #${msg.id}${msg.senderId != null ? " · User ${msg.senderId}" : ""}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: colors.secondaryText,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // 3. Elevated Clean Action Menu Card matching reference `#18`
                    Material(
                      color: colors.iosCardBg,
                      elevation: 10,
                      shadowColor: Colors.black.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(18),
                      clipBehavior: Clip.antiAlias,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: 248,
                          maxHeight: 410,
                        ),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                            _IosContextAction(
                              label: 'Reply',
                              icon: CupertinoIcons.reply,
                              onTap: () {
                                Navigator.pop(ctx);
                                setState(() {
                                  _editingMessage = null;
                                  _replyingTo = msg;
                                });
                                _composerFocus.requestFocus();
                              },
                            ),
                            if (msg.text.isNotEmpty)
                              _IosContextAction(
                                label: 'Copy',
                                icon: CupertinoIcons.doc_on_doc,
                                onTap: () {
                                  Navigator.pop(ctx);
                                  Clipboard.setData(
                                    ClipboardData(text: msg.text),
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Copied to clipboard'),
                                    ),
                                  );
                                },
                              ),
                            if (tweaks.showTranslate && msg.text.isNotEmpty)
                              _IosContextAction(
                                label: _translationsByMsgId.containsKey(msg.id)
                                    ? 'Hide Translation'
                                    : 'Translate',
                                icon: CupertinoIcons.globe,
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _translateMessage(msg);
                                },
                              ),
                            if (msg.outgoing && msg.text.isNotEmpty)
                              _IosContextAction(
                                label: 'Edit',
                                icon: CupertinoIcons.pencil,
                                onTap: () {
                                  Navigator.pop(ctx);
                                  setState(() {
                                    _replyingTo = null;
                                    _editingMessage = msg;
                                  });
                                  _composerController.text = msg.text;
                                  _composerController.selection =
                                      TextSelection.collapsed(
                                    offset: msg.text.length,
                                  );
                                  _composerFocus.requestFocus();
                                },
                              ),
                            _IosContextAction(
                              label: 'Forward',
                              icon: CupertinoIcons.arrowshape_turn_up_right,
                              onTap: () {
                                Navigator.pop(ctx);
                                _showForwardSheet([msg.id]);
                              },
                            ),
                            if (tweaks.showNoQuoteForward &&
                                (msg.text.isNotEmpty ||
                                    msg.media.localPath != null))
                              _IosContextAction(
                                label: 'Forward (No Quote)',
                                icon: CupertinoIcons.paperplane,
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _showForwardSheet(
                                    [msg.id],
                                    noQuoteMessage: msg,
                                  );
                                },
                              ),
                            if (tweaks.showSaveToSaved &&
                                widget.repository.account != null)
                              _IosContextAction(
                                label: 'Save to Saved',
                                icon: CupertinoIcons.bookmark,
                                onTap: () {
                                  Navigator.pop(ctx);
                                  widget.repository.forwardMessage(
                                    widget.chatId,
                                    widget.repository.account!.id,
                                    msg.id,
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Saved to Saved Messages'),
                                    ),
                                  );
                                },
                              ),
                            if (tweaks.showRepeatMessage &&
                                msg.text.isNotEmpty)
                              _IosContextAction(
                                label: 'Repeat (+1)',
                                icon: CupertinoIcons.repeat,
                                onTap: () {
                                  Navigator.pop(ctx);
                                  widget.repository.sendText(
                                    widget.chatId,
                                    msg.text,
                                    topicId: widget.topicId,
                                  );
                                },
                              ),
                            _IosContextAction(
                              label: msg.pinned ? 'Unpin' : 'Pin',
                              icon: msg.pinned
                                  ? CupertinoIcons.pin_slash
                                  : CupertinoIcons.pin,
                              onTap: () {
                                Navigator.pop(ctx);
                                if (msg.pinned) {
                                  widget.repository
                                      .unpinMessage(widget.chatId, msg.id);
                                } else {
                                  widget.repository
                                      .pinMessage(widget.chatId, msg.id);
                                }
                              },
                            ),
                            if (tweaks.showMessageDetails)
                              _IosContextAction(
                                label: 'Details',
                                icon: CupertinoIcons.info_circle,
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _showMessageDetailsSheet(msg);
                                },
                              ),
                            _IosContextAction(
                              label: 'Select',
                              icon: CupertinoIcons.checkmark_circle,
                              onTap: () {
                                Navigator.pop(ctx);
                                setState(() {
                                  _selectMode = true;
                                  _selectedMessageIds.add(msg.id);
                                });
                              },
                            ),
                            _IosContextAction(
                              label: 'Delete',
                              icon: CupertinoIcons.trash,
                              destructive: true,
                              onTap: () {
                                Navigator.pop(ctx);
                                _confirmAndDelete([msg.id]);
                              },
                            ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _openMediaViewer(ChatMessage msg) {
    InAppMediaViewer.open(
      context,
      repository: widget.repository,
      chatId: widget.chatId,
      topicId: widget.topicId,
      initialMessageId: msg.id,
      fallbackItems: [msg],
      onJumpToMessage: _jumpToMessage,
    );
  }

  void _openPinnedList(String chatTitle) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PinnedMessagesScreen(
          repository: widget.repository,
          chatId: widget.chatId,
          chatTitle: chatTitle,
          onJumpToMessage: _jumpToMessage,
        ),
      ),
    );
  }

  void _openChatInfo() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatInfoScreen(
          repository: widget.repository,
          chatId: widget.chatId,
          onStartSearch: () {
            Navigator.of(context).pop();
            setState(() => _inChatSearching = true);
          },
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
        final tweaks = repo.tweaks;
        final dialog = repo.dialogById(widget.chatId);
        final allMessages =
            repo.messagesFor(widget.chatId, topicId: widget.topicId);
        if (allMessages.length != _lastKnownMsgCount) {
          _lastKnownMsgCount = allMessages.length;
          _loadingOlder = false;
        }
        final messages = _inChatSearching && _inChatQuery.trim().isNotEmpty
            ? allMessages
                .where(
                  (m) => m.text
                      .toLowerCase()
                      .contains(_inChatQuery.trim().toLowerCase()),
                )
                .toList()
            : allMessages;

        final pinnedList = repo.pinnedMessagesFor(widget.chatId);
        final pinned = pinnedList.isNotEmpty
            ? pinnedList[_pinnedCycleIndex % pinnedList.length]
            : null;
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;
        final totalUnread = repo.totalUnreadBadgeCount;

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
                            : 'last seen recently';

        final topInset = MediaQuery.of(context).padding.top;
        final bottomInset = MediaQuery.of(context).padding.bottom;
        final glass = tweaks.transparentBars;
        final hasPinned = pinned != null && widget.topicId == null;
        final listTopPadding = topInset + 64 + (hasPinned ? 48 : 0);
        final listBottomPadding =
            (_showPicker ? 72.0 : bottomInset + 78.0) +
                (_replyingTo != null || _editingMessage != null ? 54.0 : 0.0);

        return Scaffold(
          backgroundColor: colors.chatBackground,
          body: Stack(
            children: [
              // Luminous Telegram iOS 26 multi-stop gradient wallpaper so floating Liquid Glass refracts real color & depth
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: colors.chatWallpaperGradient,
                      ),
                    ),
                  ),
                ),
              ),
              if (settings.showWallpaper)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: DoodleWallpaperPainter(
                          tint: colors.doodleTint,
                        ),
                      ),
                    ),
                  ),
                ),

              // Full-bleed messages list scrolling directly behind floating Liquid Glass top & bottom capsules
              Positioned.fill(
                child: Column(
                  children: [
                    Expanded(
                      child: Stack(
                        children: [
                          messages.isEmpty
                              ? Center(
                                  child: _inChatSearching
                                      ? Text(
                                          'No matching messages',
                                          style: TextStyle(
                                            color: colors.secondaryText,
                                          ),
                                        )
                                      : const CupertinoActivityIndicator(
                                          radius: 13,
                                        ),
                                )
                              : Builder(
                                  builder: (context) {
                                    // Collapse consecutive photo/video messages sharing a non-null groupedId
                                    // into single Telegram-style media album mosaic entries.
                                    final timeline = <List<ChatMessage>>[];
                                    for (final m in messages) {
                                      final isAlbumCandidate =
                                          !m.isService &&
                                          m.groupedId != null &&
                                          (m.media.isPhoto || m.media.isVideo);
                                      if (isAlbumCandidate &&
                                          timeline.isNotEmpty &&
                                          timeline.last.first.groupedId ==
                                              m.groupedId &&
                                          timeline.last.first.outgoing ==
                                              m.outgoing &&
                                          timeline.last.length < 10) {
                                        timeline.last.add(m);
                                      } else {
                                        timeline.add([m]);
                                      }
                                    }

                                    return ListView.builder(
                                      controller: _scrollController,
                                      reverse: true,
                                      scrollCacheExtent:
                                          const ScrollCacheExtent.pixels(700),
                                      keyboardDismissBehavior:
                                          tweaks.hideKeyboardOnScroll
                                              ? ScrollViewKeyboardDismissBehavior
                                                  .onDrag
                                              : ScrollViewKeyboardDismissBehavior
                                                  .manual,
                                      padding: EdgeInsets.fromLTRB(
                                        8,
                                        listTopPadding,
                                        8,
                                        listBottomPadding,
                                      ),
                                      itemCount: timeline.length,
                                      itemBuilder: (context, revIndex) {
                                        final idx =
                                            timeline.length - 1 - revIndex;
                                        final group = timeline[idx];
                                        final msg = group.first;
                                        final prevMsg = idx > 0
                                            ? timeline[idx - 1].last
                                            : null;
                                        final nextMsg = idx + 1 < timeline.length
                                            ? timeline[idx + 1].first
                                            : null;
                                        final needsDateHeader =
                                            prevMsg == null ||
                                            !_sameCalendarDay(
                                              prevMsg.date,
                                              msg.date,
                                            );
                                        final isLastInGroup = nextMsg == null ||
                                            nextMsg.isService ||
                                            nextMsg.outgoing != msg.outgoing ||
                                            nextMsg.senderId != msg.senderId ||
                                            !_sameCalendarDay(
                                              msg.date,
                                              nextMsg.date,
                                            );

                                        final isSelected =
                                            _selectedMessageIds.contains(msg.id);
                                        final isHighlighted = group.any(
                                          (m) => m.id == _highlightedMessageId,
                                        );
                                        final msgKey = _messageKeys.putIfAbsent(
                                          msg.id,
                                          GlobalKey.new,
                                        );

                                        for (final gm in group) {
                                          if (!gm.isService &&
                                              !gm.media.isNone) {
                                            repo.requestMediaPreviewIfNeeded(
                                              widget.chatId,
                                              gm.id,
                                              gm.media,
                                            );
                                          }
                                          final ceIds = gm.entities
                                              .where(
                                                (e) =>
                                                    e.customEmojiId != null,
                                              )
                                              .map((e) => e.customEmojiId!);
                                          if (ceIds.isNotEmpty) {
                                            repo.requestCustomEmojis(ceIds);
                                          }
                                        }

                                        Widget rowWidget;
                                        if (group.length > 1) {
                                          final outgoing = msg.outgoing;
                                          final bubbleColor = outgoing
                                              ? colors.bubbleOutgoing
                                              : colors.bubbleIncoming;
                                          final textColor = outgoing
                                              ? colors.bubbleTextOutgoing
                                              : colors.bubbleTextIncoming;
                                          rowWidget = KeyedSubtree(
                                            key: msgKey,
                                            child: RepaintBoundary(
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 3,
                                                ),
                                                child: Align(
                                                  alignment: outgoing
                                                      ? Alignment.centerRight
                                                      : Alignment.centerLeft,
                                                  child: MediaAlbumBubble(
                                                    messages: group,
                                                    outgoing: outgoing,
                                                    bubbleColor: bubbleColor,
                                                    textColor: textColor,
                                                    cornerRadius: settings
                                                        .bubbleCornerRadius,
                                                    fontSize:
                                                        settings.messageFontSize,
                                                    timeLabel: _formatClock(
                                                      group.last.date,
                                                      settings.use24hTime,
                                                      tweaks.showSecondsInTime,
                                                    ),
                                                    isDark:
                                                        theme.brightness ==
                                                        Brightness.dark,
                                                    onTapItem: _openMediaViewer,
                                                    onLongPress: () =>
                                                        _showIosContextMenu(
                                                      group.first,
                                                    ),
                                                    onRequestMedia: (m) => repo
                                                        .requestMediaPreviewIfNeeded(
                                                      widget.chatId,
                                                      m.id,
                                                      m.media,
                                                    ),
                                                    customEmojiLookup:
                                                        repo.customEmojiFor,
                                                    onTapCommandOrMention:
                                                        (tok) {
                                                      if (tok.startsWith('/')) {
                                                        repo.sendText(
                                                          widget.chatId,
                                                          tok,
                                                          topicId:
                                                              widget.topicId,
                                                        );
                                                      }
                                                    },
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        } else {
                                          rowWidget = KeyedSubtree(
                                            key: msgKey,
                                            child: RepaintBoundary(
                                              child: msg.isService
                                                  ? _ServicePill(
                                                      text: msg.text,
                                                      colors: colors,
                                                      glassEnabled: glass,
                                                    )
                                                  : _IosMessageRow(
                                                      message: msg,
                                                      showSender: !msg.outgoing &&
                                                          dialog?.peerKind !=
                                                              PeerKind.user &&
                                                          msg.senderName
                                                              .isNotEmpty &&
                                                          (prevMsg == null ||
                                                              prevMsg.senderId !=
                                                                  msg.senderId ||
                                                              prevMsg
                                                                  .isService ||
                                                              needsDateHeader),
                                                      showTail: isLastInGroup &&
                                                          !tweaks
                                                              .disableBubbleTails,
                                                      selectMode: _selectMode,
                                                      selected: isSelected,
                                                      highlighted:
                                                          isHighlighted,
                                                      timeText: _formatClock(
                                                        msg.date,
                                                        settings.use24hTime,
                                                        tweaks
                                                            .showSecondsInTime,
                                                      ),
                                                      fontSize: settings
                                                          .messageFontSize,
                                                      cornerRadius: settings
                                                          .bubbleCornerRadius,
                                                      allowJumbo:
                                                          settings.largeEmoji,
                                                      stickerSize:
                                                          tweaks.stickerSize,
                                                      hideTimeOnSticker: tweaks
                                                          .hideTimeOnSticker,
                                                      translatedText:
                                                          _translationsByMsgId[
                                                              msg.id],
                                                      colors: colors,
                                                      customEmojiLookup:
                                                          repo.customEmojiFor,
                                                      onTap: _selectMode
                                                          ? () {
                                                              setState(() {
                                                                if (!_selectedMessageIds
                                                                    .add(
                                                                        msg.id)) {
                                                                  _selectedMessageIds
                                                                      .remove(
                                                                          msg.id);
                                                                }
                                                              });
                                                            }
                                                          : null,
                                                      onTapReply:
                                                          msg.replyToId != null
                                                              ? () =>
                                                                  _jumpToMessage(
                                                                    msg.replyToId!,
                                                                  )
                                                              : null,
                                                      onLongPress: () =>
                                                          _showIosContextMenu(
                                                              msg),
                                                      onDoubleTap: () =>
                                                          _handleDoubleTap(msg),
                                                      onOpenMedia: () =>
                                                          _openMediaViewer(msg),
                                                      onDownloadMedia: () =>
                                                          repo.downloadMedia(
                                                            widget.chatId,
                                                            msg.id,
                                                          ),
                                                      onVotePoll: (opts) =>
                                                          repo.votePoll(
                                                            widget.chatId,
                                                            msg.id,
                                                            opts,
                                                          ),
                                                      onPressInlineButton:
                                                          (data) => repo
                                                              .pressInlineButton(
                                                                widget.chatId,
                                                                msg.id,
                                                                data,
                                                              ),
                                                      onOpenWebApp: (url) {
                                                        final isDark =
                                                            theme.brightness ==
                                                            Brightness.dark;
                                                        repo.openBotWebApp(
                                                          botPeerId:
                                                              msg.senderId ??
                                                              widget.chatId,
                                                          chatPeerId:
                                                              widget.chatId,
                                                          url: url,
                                                          isDark: isDark,
                                                        );
                                                      },
                                                      onTapCommand: (tok) {
                                                        if (tok
                                                            .startsWith('/')) {
                                                          repo.sendText(
                                                            widget.chatId,
                                                            tok,
                                                            topicId:
                                                                widget.topicId,
                                                          );
                                                        } else if (tok
                                                            .startsWith('@')) {
                                                          Clipboard.setData(
                                                            ClipboardData(
                                                              text: tok,
                                                            ),
                                                          );
                                                          ScaffoldMessenger.of(
                                                            context,
                                                          ).showSnackBar(
                                                            SnackBar(
                                                              content: Text(
                                                                'Copied $tok',
                                                              ),
                                                            ),
                                                          );
                                                        }
                                                      },
                                                    ),
                                            ),
                                          );
                                        }

                                        if (!msg.isService &&
                                            !_selectMode &&
                                            tweaks.swipeToReply) {
                                          rowWidget = Dismissible(
                                            key: ValueKey(
                                              'msg-swipe-${msg.id}',
                                            ),
                                            direction:
                                                DismissDirection.endToStart,
                                            background: const SizedBox.shrink(),
                                            secondaryBackground: Align(
                                              alignment: Alignment.centerRight,
                                              child: Padding(
                                                padding: const EdgeInsets.only(
                                                  right: 18,
                                                ),
                                                child: LiquidGlassSurface(
                                                  enabled: glass,
                                                  borderRadius:
                                                      BorderRadius.circular(18),
                                                  padding:
                                                      const EdgeInsets.all(8),
                                                  child: const Icon(
                                                    CupertinoIcons.reply,
                                                    size: 16,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            confirmDismiss: (_) async {
                                              HapticFeedback.selectionClick();
                                              setState(() {
                                                _editingMessage = null;
                                                _replyingTo = msg;
                                              });
                                              _composerFocus.requestFocus();
                                              return false;
                                            },
                                            child: rowWidget,
                                          );
                                        }

                                        if (!needsDateHeader) return rowWidget;
                                        return Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            _ServicePill(
                                              text: _formatDatePill(msg.date),
                                              colors: colors,
                                              glassEnabled: glass,
                                            ),
                                            rowWidget,
                                          ],
                                        );
                                      },
                                    );
                                  },
                                ),
                          if (_showScrollToBottom)
                            Positioned(
                              right: 14,
                              bottom: listBottomPadding + 6,
                              child: LiquidGlassButton(
                                enabled: glass,
                                height: 42,
                                minWidth: 42,
                                padding: EdgeInsets.zero,
                                onTap: _scrollToBottom,
                                child: const Icon(
                                  CupertinoIcons.chevron_down,
                                  size: 20,
                                ),
                              ),
                            ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: _selectMode
                                ? _buildMultiSelectBar(
                                    theme,
                                    colors,
                                    allMessages,
                                  )
                                : _buildIosComposer(theme, colors, glass),
                          ),
                        ],
                      ),
                    ),
                    if (_showPicker && !_selectMode)
                      EmojiStickerPicker(
                        repository: repo,
                        onEmojiSelected: _insertEmoji,
                        onStickerSelected: _handleStickerSend,
                      ),
                  ],
                ),
              ),

              // Floating iOS 26 Liquid Glass Header + Pinned Banner
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            if (_selectMode)
                              LiquidGlassButton(
                                enabled: glass,
                                height: 42,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                onTap: () {
                                  setState(() {
                                    _selectMode = false;
                                    _selectedMessageIds.clear();
                                  });
                                },
                                child: Text(
                                  'Cancel',
                                  style: TextStyle(
                                    color: theme.colorScheme.primary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              )
                            else
                              LiquidGlassButton(
                                enabled: glass,
                                height: 42,
                                minWidth: 42,
                                padding: EdgeInsets.symmetric(
                                  horizontal: totalUnread > 0 ? 11 : 0,
                                ),
                                onTap: () => Navigator.of(context).pop(),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      CupertinoIcons.back,
                                      color: theme.colorScheme.onSurface,
                                      size: 20,
                                    ),
                                    if (totalUnread > 0) ...[
                                      const SizedBox(width: 2),
                                      Text(
                                        totalUnread > 99
                                            ? '99+'
                                            : '$totalUnread',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: theme.colorScheme.onSurface,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _inChatSearching
                                  ? LiquidGlassSurface(
                                      enabled: glass,
                                      borderRadius: BorderRadius.circular(21),
                                      blurSigma: 24,
                                      child: SizedBox(
                                        height: 42,
                                        child: TextField(
                                          controller: _inChatSearchController,
                                          autofocus: true,
                                          onChanged: (v) =>
                                              setState(() => _inChatQuery = v),
                                          style: const TextStyle(fontSize: 14.5),
                                          decoration: InputDecoration(
                                            hintText: 'Search in chat...',
                                            hintStyle: TextStyle(
                                              color: colors.secondaryText,
                                              fontSize: 14,
                                            ),
                                            prefixIcon: Icon(
                                              CupertinoIcons.search,
                                              size: 16,
                                              color: colors.secondaryText,
                                            ),
                                            prefixIconConstraints:
                                                const BoxConstraints(
                                              minWidth: 34,
                                            ),
                                            border: InputBorder.none,
                                            isDense: true,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                              vertical: 11,
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                  : LiquidGlassSurface(
                                      enabled: glass,
                                      borderRadius: BorderRadius.circular(22),
                                      blurSigma: 28,
                                      child: Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(22),
                                          onTap: _openChatInfo,
                                          child: SizedBox(
                                            height: 44,
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                5,
                                                4,
                                                14,
                                                4,
                                              ),
                                              child: Row(
                                                children: [
                                                  AvatarView(
                                                    peerId: widget.chatId,
                                                    title:
                                                        dialog?.title ?? 'Chat',
                                                    avatarPath:
                                                        dialog?.avatarPath,
                                                    radius: 17,
                                                    online:
                                                        dialog?.online ?? false,
                                                  ),
                                                  const SizedBox(width: 9),
                                                  Expanded(
                                                    child: Column(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      mainAxisAlignment:
                                                          MainAxisAlignment
                                                              .center,
                                                      children: [
                                                        Text(
                                                          _selectMode
                                                              ? '${_selectedMessageIds.length} Selected'
                                                              : headerTitle,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 14.5,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            height: 1.15,
                                                          ),
                                                        ),
                                                        if (!_selectMode &&
                                                            subtitle.isNotEmpty)
                                                          Text(
                                                            subtitle,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              fontSize: 11.5,
                                                              height: 1.15,
                                                              color: dialog
                                                                          ?.online ==
                                                                      true
                                                                  ? theme
                                                                      .colorScheme
                                                                      .primary
                                                                  : colors
                                                                      .secondaryText,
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
                                      ),
                                    ),
                            ),
                            const SizedBox(width: 8),
                            if (_inChatSearching)
                              LiquidGlassButton(
                                enabled: glass,
                                height: 42,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                onTap: () {
                                  _inChatSearchController.clear();
                                  setState(() {
                                    _inChatSearching = false;
                                    _inChatQuery = '';
                                  });
                                },
                                child: Text(
                                  'Done',
                                  style: TextStyle(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              )
                            else
                              LiquidGlassSurface(
                                enabled: glass,
                                borderRadius: BorderRadius.circular(21),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                child: SizedBox(
                                  height: 42,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (dialog?.peerKind == PeerKind.user &&
                                          dialog?.peerId != repo.account?.id)
                                        IconButton(
                                          tooltip: 'Voice Call',
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 36,
                                            minHeight: 38,
                                          ),
                                          icon: Icon(
                                            CupertinoIcons.phone_fill,
                                            size: 18.5,
                                            color: theme.colorScheme.onSurface,
                                          ),
                                          onPressed: () => CallScreen.launch(
                                            context,
                                            repository: repo,
                                            peerId: widget.chatId,
                                            peerTitle: dialog?.title ?? 'Chat',
                                            video: false,
                                            avatarPath: dialog?.avatarPath,
                                          ),
                                        )
                                      else
                                        IconButton(
                                          tooltip: 'Search in chat',
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 36,
                                            minHeight: 38,
                                          ),
                                          icon: Icon(
                                            CupertinoIcons.search,
                                            size: 18.5,
                                            color: theme.colorScheme.onSurface,
                                          ),
                                          onPressed: () => setState(
                                            () => _inChatSearching = true,
                                          ),
                                        ),
                                      PopupMenuButton<String>(
                                        padding: EdgeInsets.zero,
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(18),
                                        ),
                                        color: colors.iosCardBg,
                                        icon: Icon(
                                          CupertinoIcons.ellipsis_vertical,
                                          size: 18.5,
                                          color: theme.colorScheme.onSurface,
                                        ),
                                        onSelected: (v) {
                                          switch (v) {
                                            case 'mute':
                                              if (dialog != null) {
                                                repo.toggleMuteDialog(
                                                  dialog.peerId,
                                                  !dialog.muted,
                                                );
                                              }
                                            case 'search':
                                              setState(
                                                () => _inChatSearching = true,
                                              );
                                            case 'pinned_list':
                                              _openPinnedList(headerTitle);
                                            case 'scheduled':
                                              _openScheduledMessages(
                                                headerTitle,
                                              );
                                            case 'chat_theme':
                                              _showCloudChatThemePicker();
                                            case 'secret_chat':
                                              repo.startSecretChat(
                                                widget.chatId,
                                              );
                                              Navigator.of(context).push(
                                                MaterialPageRoute<void>(
                                                  builder: (_) =>
                                                      SecretChatsListScreen(
                                                    repository: repo,
                                                  ),
                                                ),
                                              );
                                            case 'mini_app':
                                              repo.openBotWebApp(
                                                botPeerId: widget.chatId,
                                                chatPeerId: widget.chatId,
                                                isDark: theme.brightness ==
                                                    Brightness.dark,
                                              );
                                            case 'video_call':
                                              CallScreen.launch(
                                                context,
                                                repository: repo,
                                                peerId: widget.chatId,
                                                peerTitle:
                                                    dialog?.title ?? 'Chat',
                                                video: true,
                                                avatarPath: dialog?.avatarPath,
                                              );
                                            case 'info':
                                              _openChatInfo();
                                          }
                                        },
                                        itemBuilder: (_) => [
                                          PopupMenuItem(
                                            value: 'mute',
                                            child: Row(
                                              children: [
                                                Icon(
                                                  dialog?.muted == true
                                                      ? CupertinoIcons.bell
                                                      : CupertinoIcons
                                                          .bell_slash,
                                                  size: 18,
                                                ),
                                                const SizedBox(width: 10),
                                                Text(
                                                  dialog?.muted == true
                                                      ? 'Unmute'
                                                      : 'Mute',
                                                ),
                                              ],
                                            ),
                                          ),
                                          const PopupMenuItem(
                                            value: 'search',
                                            child: Row(
                                              children: [
                                                Icon(
                                                  CupertinoIcons.search,
                                                  size: 18,
                                                ),
                                                SizedBox(width: 10),
                                                Text('Search'),
                                              ],
                                            ),
                                          ),
                                          const PopupMenuItem(
                                            value: 'pinned_list',
                                            child: Row(
                                              children: [
                                                Icon(
                                                  CupertinoIcons.pin,
                                                  size: 18,
                                                ),
                                                SizedBox(width: 10),
                                                Text('Pinned Messages'),
                                              ],
                                            ),
                                          ),
                                          const PopupMenuItem(
                                            value: 'scheduled',
                                            child: Row(
                                              children: [
                                                Icon(
                                                  CupertinoIcons.calendar_today,
                                                  size: 18,
                                                ),
                                                SizedBox(width: 10),
                                                Text('Scheduled Messages'),
                                              ],
                                            ),
                                          ),
                                          const PopupMenuItem(
                                            value: 'chat_theme',
                                            child: Row(
                                              children: [
                                                Icon(
                                                  CupertinoIcons.paintbrush,
                                                  size: 18,
                                                ),
                                                SizedBox(width: 10),
                                                Text('Chat Theme'),
                                              ],
                                            ),
                                          ),
                                          if (dialog?.peerKind ==
                                                  PeerKind.user &&
                                              dialog?.isBot != true &&
                                              dialog?.peerId !=
                                                  repo.account?.id)
                                            const PopupMenuItem(
                                              value: 'secret_chat',
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    CupertinoIcons.lock_fill,
                                                    size: 18,
                                                    color: Color(0xFF34C759),
                                                  ),
                                                  SizedBox(width: 10),
                                                  Text('Start Secret Chat'),
                                                ],
                                              ),
                                            ),
                                          if (dialog?.isBot == true)
                                            const PopupMenuItem(
                                              value: 'mini_app',
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    CupertinoIcons.app_badge,
                                                    size: 18,
                                                  ),
                                                  SizedBox(width: 10),
                                                  Text('Open Mini App'),
                                                ],
                                              ),
                                            ),
                                          if (dialog?.peerKind ==
                                                  PeerKind.user &&
                                              dialog?.peerId !=
                                                  repo.account?.id)
                                            const PopupMenuItem(
                                              value: 'video_call',
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    CupertinoIcons.videocam,
                                                    size: 18,
                                                  ),
                                                  SizedBox(width: 10),
                                                  Text('Video Call'),
                                                ],
                                              ),
                                            ),
                                          const PopupMenuItem(
                                            value: 'info',
                                            child: Row(
                                              children: [
                                                Icon(
                                                  CupertinoIcons.info_circle,
                                                  size: 18,
                                                ),
                                                SizedBox(width: 10),
                                                Text('View Profile'),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (hasPinned) ...[
                          const SizedBox(height: 8),
                          LiquidGlassSurface(
                            enabled: glass,
                            borderRadius: BorderRadius.circular(18),
                            child: Material(
                              color: Colors.transparent,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: InkWell(
                                      borderRadius: const BorderRadius.horizontal(
                                        left: Radius.circular(18),
                                      ),
                                      onTap: () {
                                        _jumpToMessage(pinned.id);
                                        if (pinnedList.length > 1) {
                                          setState(() {
                                            _pinnedCycleIndex =
                                                (_pinnedCycleIndex + 1) %
                                                    pinnedList.length;
                                          });
                                        }
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          12,
                                          6,
                                          8,
                                          6,
                                        ),
                                        child: Row(
                                          children: [
                                            // Segmented vertical progress bar when multiple pinned messages exist!
                                            Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                for (var seg = 0;
                                                    seg <
                                                        pinnedList.length
                                                            .clamp(1, 4);
                                                    seg++)
                                                  Container(
                                                    width: 2.6,
                                                    height: pinnedList.length > 1
                                                        ? (24 /
                                                                pinnedList.length
                                                                    .clamp(1, 4)) -
                                                            1.5
                                                        : 24,
                                                    margin: EdgeInsets.only(
                                                      bottom: seg + 1 <
                                                              pinnedList.length
                                                                  .clamp(1, 4)
                                                          ? 1.5
                                                          : 0,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: seg ==
                                                              (_pinnedCycleIndex %
                                                                  pinnedList
                                                                      .length
                                                                      .clamp(
                                                                        1,
                                                                        4,
                                                                      ))
                                                          ? theme
                                                              .colorScheme
                                                              .primary
                                                          : theme
                                                              .colorScheme
                                                              .primary
                                                              .withValues(
                                                                alpha: 0.28,
                                                              ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        2,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(width: 9),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    pinnedList.length > 1
                                                        ? 'Pinned Message #${pinnedList.length - (_pinnedCycleIndex % pinnedList.length)} (${pinnedList.length})'
                                                        : 'Pinned Message',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: theme
                                                          .colorScheme.primary,
                                                    ),
                                                  ),
                                                  Text(
                                                    pinned.text.isNotEmpty
                                                        ? pinned.text
                                                            .replaceAll(
                                                              '\n',
                                                              ' ',
                                                            )
                                                        : '[${pinned.media.kind}]',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      color:
                                                          colors.secondaryText,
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
                                  IconButton(
                                    tooltip: 'All pinned messages',
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    constraints: const BoxConstraints(
                                      minWidth: 36,
                                      minHeight: 36,
                                    ),
                                    icon: Icon(
                                      pinnedList.length > 1
                                          ? CupertinoIcons.list_bullet
                                          : CupertinoIcons.pin,
                                      size: 17.5,
                                      color: colors.secondaryText,
                                    ),
                                    onPressed: () =>
                                        _openPinnedList(headerTitle),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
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

  Widget _buildMultiSelectBar(
    ThemeData theme,
    TeleFastColors colors,
    List<ChatMessage> allMessages,
  ) {
    final ids = _selectedMessageIds.toList();
    return SafeArea(
      top: false,
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: colors.iosBarBg,
          border: Border(
            top: BorderSide(color: colors.subtleBorder, width: 0.5),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              tooltip: 'Delete selected',
              icon: const Icon(
                CupertinoIcons.trash,
                color: Color(0xFFFF3B30),
              ),
              onPressed: ids.isEmpty ? null : () => _confirmAndDelete(ids),
            ),
            TextButton.icon(
              icon: const Icon(CupertinoIcons.doc_on_doc, size: 18),
              label: const Text('Copy'),
              onPressed: ids.isEmpty
                  ? null
                  : () {
                      final joined = allMessages
                          .where(
                            (m) =>
                                _selectedMessageIds.contains(m.id) &&
                                m.text.isNotEmpty,
                          )
                          .map((m) => m.text)
                          .join('\n');
                      if (joined.isNotEmpty) {
                        Clipboard.setData(ClipboardData(text: joined));
                      }
                      setState(() {
                        _selectMode = false;
                        _selectedMessageIds.clear();
                      });
                    },
            ),
            IconButton(
              tooltip: 'Forward selected',
              icon: Icon(
                CupertinoIcons.arrowshape_turn_up_right,
                color: theme.colorScheme.primary,
              ),
              onPressed: ids.isEmpty ? null : () => _showForwardSheet(ids),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIosComposer(
    ThemeData theme,
    TeleFastColors colors,
    bool transparentBars,
  ) {
    final hasText = _composerController.text.trim().isNotEmpty;
    return SafeArea(
      top: false,
      bottom: !_showPicker,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_keywordSuggestions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    itemCount: _keywordSuggestions.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, i) {
                      final (emoji, kw) = _keywordSuggestions[i];
                      return LiquidGlassButton(
                        enabled: transparentBars,
                        height: 32,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        onTap: () => _applyKeywordSuggestion(emoji),
                        child: Text(
                          '$emoji :$kw',
                          style: const TextStyle(fontSize: 13),
                        ),
                      );
                    },
                  ),
                ),
              ),
            if (_replyingTo != null || _editingMessage != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: LiquidGlassSurface(
                  enabled: transparentBars,
                  borderRadius: BorderRadius.circular(18),
                  blurSigma: 24,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _editingMessage != null
                            ? CupertinoIcons.pencil
                            : CupertinoIcons.reply,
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
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            Text(
                              (_editingMessage ?? _replyingTo)!.text.isNotEmpty
                                  ? (_editingMessage ?? _replyingTo)!.text
                                  : '[${(_editingMessage ?? _replyingTo)!.media.kind}]',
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
                        child: Icon(
                          CupertinoIcons.clear_circled_solid,
                          size: 18,
                          color: colors.secondaryText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (_recordingVoice)
              Row(
                children: [
                  LiquidGlassButton(
                    enabled: transparentBars,
                    height: 42,
                    minWidth: 42,
                    padding: EdgeInsets.zero,
                    onTap: _cancelVoiceRecording,
                    child: const Icon(
                      CupertinoIcons.trash,
                      color: Color(0xFFFF3B30),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: LiquidGlassSurface(
                      enabled: transparentBars,
                      borderRadius: BorderRadius.circular(22),
                      blurSigma: 28,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 9,
                            height: 9,
                            decoration: const BoxDecoration(
                              color: Color(0xFFFF3B30),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Text(
                            '${_voiceRecordSecs ~/ 60}:${(_voiceRecordSecs % 60).toString().padLeft(2, '0')}',
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Recording voice note…',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: colors.secondaryText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  LiquidGlassButton(
                    enabled: transparentBars,
                    height: 42,
                    minWidth: 42,
                    padding: EdgeInsets.zero,
                    tintColor: theme.colorScheme.primary.withValues(alpha: 0.94),
                    onTap: _finishAndSendVoiceRecording,
                    child: Icon(
                      CupertinoIcons.arrow_up,
                      color: theme.colorScheme.onPrimary,
                      size: 20,
                    ),
                  ),
                ],
              )
            else
              // Unified Floating Glass Composer Pill (`[😊 Message 📎 (🔵🎤/↑)]` matching `#12/#18`)
              LiquidGlassSurface(
                enabled: transparentBars,
                borderRadius: BorderRadius.circular(25),
                blurSigma: 10,
                useBackdrop: true,
                padding: const EdgeInsets.fromLTRB(4, 3, 4, 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: 'Emoji & Stickers',
                      padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
                      constraints: const BoxConstraints(),
                      icon: Icon(
                        _showPicker
                            ? CupertinoIcons.keyboard
                            : CupertinoIcons.smiley,
                        size: 22.5,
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
                    Expanded(
                      child: TextField(
                        controller: _composerController,
                        focusNode: _composerFocus,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (v) {
                          _onComposerChanged(v);
                          setState(() {});
                        },
                        style: const TextStyle(fontSize: 15.5),
                        decoration: InputDecoration(
                          hintText: _editingMessage != null
                              ? 'Edit message...'
                              : 'Message',
                          hintStyle: TextStyle(
                            color: colors.secondaryText,
                            fontSize: 15.5,
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.fromLTRB(
                            6,
                            9.5,
                            4,
                            9.5,
                          ),
                          border: InputBorder.none,
                        ),
                        onSubmitted: (_) => _send(),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Attach media or file',
                      padding: const EdgeInsets.fromLTRB(4, 8, 6, 8),
                      constraints: const BoxConstraints(),
                      icon: Icon(
                        CupertinoIcons.paperclip,
                        color: colors.secondaryText,
                        size: 21,
                      ),
                      onPressed: _pickAndSendAttachment,
                    ),
                    GestureDetector(
                      onLongPress: hasText
                          ? _showSendOptionsMenu
                          : () {
                              HapticFeedback.selectionClick();
                              setState(() => _videoNoteMode = !_videoNoteMode);
                            },
                      child: Material(
                        color: theme.colorScheme.primary,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: hasText
                              ? _send
                              : () {
                                  if (_videoNoteMode) {
                                    _captureCameraVideo(roundMessage: true);
                                  } else {
                                    _startVoiceRecording();
                                  }
                                },
                          child: SizedBox(
                            width: 38,
                            height: 38,
                            child: Icon(
                              _editingMessage != null
                                  ? CupertinoIcons.checkmark_alt
                                  : (hasText
                                      ? CupertinoIcons.arrow_up
                                      : (_videoNoteMode
                                          ? CupertinoIcons.video_camera_solid
                                          : CupertinoIcons.mic_fill)),
                              color: theme.colorScheme.onPrimary,
                              size: 19.5,
                            ),
                          ),
                        ),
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

class _IosContextAction extends StatelessWidget {
  const _IosContextAction({
    required this.label,
    required this.icon,
    required this.onTap,
    this.destructive = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive
        ? const Color(0xFFFF3B30)
        : Theme.of(context).colorScheme.onSurface;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11.5),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15.5,
                  color: color,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServicePill extends StatelessWidget {
  const _ServicePill({
    required this.text,
    required this.colors,
    this.glassEnabled = true,
  });

  final String text;
  final TeleFastColors colors;
  final bool glassEnabled;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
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
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _IosMessageRow extends StatelessWidget {
  const _IosMessageRow({
    required this.message,
    required this.showSender,
    required this.showTail,
    required this.selectMode,
    required this.selected,
    this.highlighted = false,
    required this.timeText,
    required this.fontSize,
    required this.cornerRadius,
    required this.allowJumbo,
    this.stickerSize = 160.0,
    this.hideTimeOnSticker = false,
    this.translatedText,
    required this.colors,
    this.customEmojiLookup,
    this.onTap,
    this.onTapReply,
    required this.onLongPress,
    required this.onDoubleTap,
    required this.onOpenMedia,
    required this.onDownloadMedia,
    required this.onVotePoll,
    required this.onPressInlineButton,
    this.onOpenWebApp,
    this.onTapCommand,
  });

  final ChatMessage message;
  final bool showSender;
  final bool showTail;
  final bool selectMode;
  final bool selected;
  final bool highlighted;
  final String timeText;
  final double fontSize;
  final double cornerRadius;
  final bool allowJumbo;
  final double stickerSize;
  final bool hideTimeOnSticker;
  final String? translatedText;
  final TeleFastColors colors;
  final CustomEmojiAsset? Function(int docId)? customEmojiLookup;
  final VoidCallback? onTap;
  final VoidCallback? onTapReply;
  final VoidCallback onLongPress;
  final VoidCallback onDoubleTap;
  final VoidCallback onOpenMedia;
  final VoidCallback onDownloadMedia;
  final void Function(List<String> optionsB64) onVotePoll;
  final void Function(String dataB64) onPressInlineButton;
  final void Function(String url)? onOpenWebApp;
  final void Function(String token)? onTapCommand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final outgoing = message.outgoing;
    final bubbleColor = outgoing ? colors.bubbleOutgoing : colors.bubbleIncoming;
    final textColor =
        outgoing ? colors.bubbleTextOutgoing : colors.bubbleTextIncoming;
    final maxWidth = MediaQuery.of(context).size.width * 0.78;
    final mediaPath = message.media.localPath;
    final hasLocalMedia = FileExistenceCache.exists(mediaPath);
    final thumbPath = message.media.thumbPath;
    final hasThumb = FileExistenceCache.exists(thumbPath);

    String formatBytes(int? bytes) {
      final b = bytes ?? 0;
      if (b < 1024) return '$b B';
      if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
      return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
    }

    String formatDuration(int? secs) {
      final s = secs ?? 0;
      final m = s ~/ 60;
      final rem = s % 60;
      return '$m:${rem.toString().padLeft(2, '0')}';
    }

    double previewAspect() {
      final w = (message.media.width ?? 16).toDouble();
      final h = (message.media.height ?? 9).toDouble();
      if (w <= 0 || h <= 0) return 16 / 9;
      return (w / h).clamp(0.55, 1.9);
    }

    Widget bubble;

    if (message.media.isSticker &&
        (hasLocalMedia || FileExistenceCache.exists(message.media.animPath))) {
      bubble = Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
        child: Column(
          crossAxisAlignment:
              outgoing ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            AnimatedStickerWidget(
              size: stickerSize,
              emoji: message.media.emoji ?? '😊',
              pngPath: mediaPath,
              animPath: message.media.animPath,
              isAnimated: message.media.isAnimated,
              isVideo: message.media.isVideoSticker,
            ),
            if (!hideTimeOnSticker)
              Container(
                margin: const EdgeInsets.only(top: 2),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.servicePillBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  timeText,
                  style: const TextStyle(fontSize: 10.5, color: Colors.white),
                ),
              ),
          ],
        ),
      );
    } else if (allowJumbo &&
        message.media.isNone &&
        message.replyPreview == null &&
        message.forwardedFrom == null &&
        isJumboEmojiMessage(message.text)) {
      bubble = Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
        child: Column(
          crossAxisAlignment:
              outgoing ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Text(
              message.text.trim(),
              style: const TextStyle(fontSize: 44, height: 1.1),
            ),
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: colors.servicePillBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                timeText,
                style: const TextStyle(fontSize: 10.5, color: Colors.white),
              ),
            ),
          ],
        ),
      );
    } else {
      final isVisualMediaOnly =
          ((message.media.isPhoto && hasLocalMedia) ||
              message.media.isVideo ||
              (message.media.isImageDocument && (hasLocalMedia || hasThumb))) &&
          message.text.isEmpty &&
          !showSender &&
          message.replyPreview == null &&
          message.forwardedFrom == null;
      final isCompactPhotoOnly = isVisualMediaOnly;

      final tailInset = showTail ? 6.0 : 0.0;
      final isLightIncoming =
          !outgoing && theme.brightness == Brightness.light;
      final canInlineTimestamp = !isCompactPhotoOnly &&
          message.text.isNotEmpty &&
          message.reactions.isEmpty &&
          (translatedText == null || translatedText!.isEmpty);
      final metaWidth = (timeText.length * 5.8) +
          (message.edited ? 36.0 : 0.0) +
          (outgoing ? 17.0 : 0.0) +
          8.0;

      bubble = CustomPaint(
        painter: IosBubblePainter(
          color: bubbleColor,
          outgoing: outgoing,
          radius: cornerRadius,
          showTail: showTail && !isCompactPhotoOnly,
          elevated: isLightIncoming,
        ),
        child: Container(
          constraints: BoxConstraints(maxWidth: maxWidth),
          padding: isCompactPhotoOnly
              ? const EdgeInsets.all(2.5)
              : EdgeInsets.fromLTRB(
                  12 + (outgoing ? 0 : tailInset),
                  7.5,
                  12 + (outgoing ? tailInset : 0),
                  7,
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
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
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
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              if (message.replyPreview != null)
                GestureDetector(
                  onTap: onTapReply,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 5),
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                    decoration: BoxDecoration(
                      color: outgoing
                          ? Colors.white.withValues(alpha: 0.14)
                          : theme.colorScheme.primary.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(8),
                      border: Border(
                        left: BorderSide(
                          color: outgoing
                              ? Colors.white.withValues(alpha: 0.85)
                              : theme.colorScheme.primary,
                          width: 2.5,
                        ),
                      ),
                    ),
                    child: Text(
                      message.replyPreview!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: textColor.withValues(alpha: 0.88),
                      ),
                    ),
                  ),
                ),
              if (message.media.isPhoto) ...[
                if (hasLocalMedia && mediaPath != null)
                  GestureDetector(
                    onTap: onOpenMedia,
                    child: Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(
                            (cornerRadius - 3).clamp(6, 16),
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxHeight: 320,
                              maxWidth: 272,
                            ),
                            child: Image.file(
                              File(mediaPath),
                              fit: BoxFit.cover,
                              cacheWidth: 720,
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
                  GestureDetector(
                    onTap: () {
                      onDownloadMedia();
                      onOpenMedia();
                    },
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(
                        (cornerRadius - 3).clamp(6, 16),
                      ),
                      child: SizedBox(
                        width: 240,
                        child: AspectRatio(
                          aspectRatio: previewAspect(),
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.28),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const CupertinoActivityIndicator(radius: 12),
                                const SizedBox(height: 8),
                                Text(
                                  'Loading photo…',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: textColor.withValues(alpha: 0.75),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (message.text.isNotEmpty) const SizedBox(height: 6),
              ] else if (message.media.isRoundVideo) ...[
                CircularVideoNoteBubble(
                  media: message.media,
                  onDownload: onDownloadMedia,
                ),
              ] else if (message.media.isVideo) ...[
                GestureDetector(
                  onTap: onOpenMedia,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      (cornerRadius - 3).clamp(6, 16),
                    ),
                    child: SizedBox(
                      width: 264,
                      child: AspectRatio(
                        aspectRatio: previewAspect(),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (hasThumb)
                              Image.file(
                                File(thumbPath!),
                                fit: BoxFit.cover,
                                cacheWidth: 640,
                              )
                            else
                              Container(
                                color: Colors.black.withValues(alpha: 0.38),
                              ),
                            // Centered Telegram iOS circular Play button
                            Center(
                              child: Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.56),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  hasLocalMedia
                                      ? CupertinoIcons.play_fill
                                      : CupertinoIcons.play_arrow_solid,
                                  color: Colors.white,
                                  size: 24,
                                ),
                              ),
                            ),
                            // Top-left duration + file size pill
                            Positioned(
                              left: 8,
                              top: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.58),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  hasLocalMedia
                                      ? '${formatDuration(message.media.durationSecs)} · Ready'
                                      : '${formatDuration(message.media.durationSecs)} · ${formatBytes(message.media.sizeBytes)}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white,
                                  ),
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
                      ),
                    ),
                  ),
                ),
                if (message.text.isNotEmpty) const SizedBox(height: 6),
              ] else if (message.media.isImageDocument &&
                  (hasLocalMedia || hasThumb)) ...[
                GestureDetector(
                  onTap: onOpenMedia,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      (cornerRadius - 3).clamp(6, 16),
                    ),
                    child: Stack(
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxHeight: 300,
                            maxWidth: 268,
                          ),
                          child: Image.file(
                            File(hasLocalMedia ? mediaPath! : thumbPath!),
                            fit: BoxFit.cover,
                            cacheWidth: 720,
                          ),
                        ),
                        Positioned(
                          left: 8,
                          top: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.56),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${message.media.fileName ?? "Image"} · ${formatBytes(message.media.sizeBytes)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: Colors.white,
                              ),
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
                  ),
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
                      color: theme.colorScheme.primary.withValues(alpha: 0.12),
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
                              fontWeight: FontWeight.w600,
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
              ] else if (message.media.isPoll) ...[
                PollBubbleWidget(
                  media: message.media,
                  outgoing: outgoing,
                  textColor: textColor,
                  onVote: onVotePoll,
                ),
              ] else if (message.media.isContact) ...[
                ContactCardWidget(
                  media: message.media,
                  outgoing: outgoing,
                  textColor: textColor,
                ),
              ] else if (message.media.isGeo) ...[
                GeoCardWidget(
                  media: message.media,
                  outgoing: outgoing,
                  textColor: textColor,
                ),
              ] else if (message.media.isDice) ...[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      message.media.diceEmoticon ?? '🎲',
                      style: const TextStyle(fontSize: 42),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: textColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${message.media.diceValue ?? 1}',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: textColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ] else if (message.media.isAudio) ...[
                VoiceNoteBubble(
                  media: message.media,
                  outgoing: outgoing,
                  textColor: textColor,
                  onDownload: onDownloadMedia,
                ),
                if (message.text.isNotEmpty) const SizedBox(height: 6),
              ] else if (!message.media.isNone && !message.media.isSticker) ...[
                GestureDetector(
                  onTap: () {
                    if (hasLocalMedia) {
                      OpenFilex.open(mediaPath!);
                    } else {
                      onDownloadMedia();
                    }
                  },
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: outgoing
                                ? Colors.white
                                : theme.colorScheme.primary
                                    .withValues(alpha: 0.16),
                          ),
                          child: Icon(
                            hasLocalMedia
                                ? CupertinoIcons.doc_fill
                                : CupertinoIcons.arrow_down_to_line,
                            size: 19,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                message.media.fileName ?? message.media.kind,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: textColor,
                                ),
                              ),
                              Text(
                                hasLocalMedia
                                    ? '${formatBytes(message.media.sizeBytes)} · Tap to open'
                                    : '${formatBytes(message.media.sizeBytes)} · Tap to download',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: textColor.withValues(alpha: 0.70),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (message.text.isNotEmpty)
                canInlineTimestamp
                    ? Stack(
                        children: [
                          RichMessageText(
                            text: message.text,
                            entities: message.entities,
                            fontSize: fontSize,
                            textColor: textColor,
                            outgoing: outgoing,
                            trailingSpacerWidth: metaWidth,
                            customEmojiLookup: customEmojiLookup,
                            onTapCommandOrMention: onTapCommand,
                          ),
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (message.edited)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: Text(
                                      'edited',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: outgoing
                                            ? textColor.withValues(alpha: 0.72)
                                            : colors.secondaryText,
                                      ),
                                    ),
                                  ),
                                Text(
                                  timeText,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: outgoing
                                        ? textColor.withValues(alpha: 0.75)
                                        : colors.secondaryText,
                                  ),
                                ),
                                if (outgoing) ...[
                                  const SizedBox(width: 3),
                                  Icon(
                                    Icons.done_all_rounded,
                                    size: 14,
                                    color: textColor.withValues(alpha: 0.88),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      )
                    : RichMessageText(
                        text: message.text,
                        entities: message.entities,
                        fontSize: fontSize,
                        textColor: textColor,
                        outgoing: outgoing,
                        customEmojiLookup: customEmojiLookup,
                        onTapCommandOrMention: onTapCommand,
                      ),
              if (translatedText != null && translatedText!.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Divider(
                    height: 0.5,
                    color: textColor.withValues(alpha: 0.22),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      CupertinoIcons.globe,
                      size: 12,
                      color: textColor.withValues(alpha: 0.65),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Translated',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: textColor.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  translatedText!,
                  style: TextStyle(
                    fontSize: fontSize,
                    height: 1.3,
                    color: textColor,
                  ),
                ),
              ],
              if (!isCompactPhotoOnly && !canInlineTimestamp) ...[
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
                                    .withValues(alpha: 0.32)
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
                            color: outgoing
                                ? textColor.withValues(alpha: 0.7)
                                : colors.secondaryText,
                          ),
                        ),
                      ),
                    Text(
                      timeText,
                      style: TextStyle(
                        fontSize: 11,
                        color: outgoing
                            ? textColor.withValues(alpha: 0.72)
                            : colors.secondaryText,
                      ),
                    ),
                    if (outgoing) ...[
                      const SizedBox(width: 3),
                      Icon(
                        Icons.done_all_rounded,
                        size: 14,
                        color: textColor.withValues(alpha: 0.85),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      );
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      color: selected || highlighted
          ? theme.colorScheme.primary.withValues(alpha: highlighted ? 0.24 : 0.18)
          : Colors.transparent,
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (selectMode)
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 8),
              child: Icon(
                selected
                    ? CupertinoIcons.check_mark_circled_solid
                    : CupertinoIcons.circle,
                color: selected
                    ? theme.colorScheme.primary
                    : colors.secondaryText,
                size: 22,
              ),
            ),
          Expanded(
            child: Align(
              alignment:
                  outgoing ? Alignment.centerRight : Alignment.centerLeft,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: outgoing
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: onTap,
                    onLongPress: onLongPress,
                    onDoubleTap: selectMode ? null : onDoubleTap,
                    child: bubble,
                  ),
                  if (message.inlineKeyboard.isNotEmpty)
                    InlineKeyboardWidget(
                      rows: message.inlineKeyboard,
                      maxWidth: maxWidth,
                      onPressCallback: onPressInlineButton,
                      onOpenWebApp: onOpenWebApp,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
