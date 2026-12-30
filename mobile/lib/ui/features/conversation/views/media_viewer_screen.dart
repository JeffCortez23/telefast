import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:video_player/video_player.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/liquid_glass.dart';
import '../../../core/widgets/avatar_view.dart';

/// Unified Telegram-style In-App Image & Video Gallery Viewer:
/// - Horizontal swipe (`PageView`) across all photos & videos in a chat
/// - Pinch-to-zoom & double-tap zoom for photos (auto-upgrades from thumb to full-res!)
/// - Full in-app native `VideoPlayer` with auto-download, scrub bar, play/pause & mute
/// - Floating chrome (sender, timestamp, `3 / 14` index, jump-to-message, open external)
class InAppMediaViewer extends StatefulWidget {
  const InAppMediaViewer({
    super.key,
    required this.repository,
    required this.chatId,
    required this.initialMessageId,
    this.topicId,
    this.fallbackItems,
    this.onJumpToMessage,
  });

  final TeleFastRepository repository;
  final int chatId;
  final int initialMessageId;
  final int? topicId;
  final List<ChatMessage>? fallbackItems;
  final void Function(int messageId)? onJumpToMessage;

  static Future<void> open(
    BuildContext context, {
    required TeleFastRepository repository,
    required int chatId,
    required int initialMessageId,
    int? topicId,
    List<ChatMessage>? fallbackItems,
    void Function(int messageId)? onJumpToMessage,
  }) {
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.black,
        pageBuilder: (_, _, _) => InAppMediaViewer(
          repository: repository,
          chatId: chatId,
          initialMessageId: initialMessageId,
          topicId: topicId,
          fallbackItems: fallbackItems,
          onJumpToMessage: onJumpToMessage,
        ),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  State<InAppMediaViewer> createState() => _InAppMediaViewerState();
}

class _InAppMediaViewerState extends State<InAppMediaViewer> {
  late PageController _pageController;
  int _currentIndex = 0;
  bool _showChrome = true;
  bool _initializedIndex = false;

  List<ChatMessage> _visualItems() {
    final fromChat = widget.repository
        .messagesFor(widget.chatId, topicId: widget.topicId)
        .where(
          (m) =>
              !m.isService &&
              (m.media.isPhoto || m.media.isVideo || m.media.isImageDocument),
        )
        .toList();
    if (fromChat.isNotEmpty &&
        fromChat.any((m) => m.id == widget.initialMessageId)) {
      return fromChat;
    }
    if (widget.fallbackItems != null && widget.fallbackItems!.isNotEmpty) {
      return widget.fallbackItems!;
    }
    return fromChat;
  }

  @override
  void initState() {
    super.initState();
    final items = _visualItems();
    final idx = items.indexWhere((m) => m.id == widget.initialMessageId);
    _currentIndex = idx >= 0 ? idx : 0;
    _initializedIndex = true;
    _pageController = PageController(initialPage: _currentIndex);
    if (items.isNotEmpty) {
      _ensureMediaDownloaded(items[_currentIndex]);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _ensureMediaDownloaded(ChatMessage msg) {
    if (!FileExistenceCache.exists(msg.media.localPath)) {
      widget.repository.downloadMedia(msg.chatId, msg.id);
    }
  }

  String _formatDateTime(int unixSecs) {
    if (unixSecs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(unixSecs * 1000);
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day} ${months[dt.month - 1]}, $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final items = _visualItems();
        if (items.isEmpty) {
          return Scaffold(
            backgroundColor: Colors.black,
            body: Center(
              child: IconButton(
                icon: const Icon(CupertinoIcons.xmark, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          );
        }
        if (!_initializedIndex) {
          _initializedIndex = true;
        }
        final safeIdx = _currentIndex.clamp(0, items.length - 1);
        final current = items[safeIdx];
        final topPad = MediaQuery.of(context).padding.top;
        final bottomPad = MediaQuery.of(context).padding.bottom;

        return Scaffold(
          backgroundColor: Colors.black,
          body: GestureDetector(
            onVerticalDragEnd: (details) {
              if ((details.primaryVelocity ?? 0) > 480) {
                Navigator.of(context).pop();
              }
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                PageView.builder(
                  controller: _pageController,
                  itemCount: items.length,
                  onPageChanged: (i) {
                    setState(() => _currentIndex = i);
                    _ensureMediaDownloaded(items[i]);
                  },
                  itemBuilder: (_, i) {
                    final msg = items[i];
                    if (msg.media.isVideo) {
                      return _InAppVideoPage(
                        key: ValueKey('vid-${msg.chatId}-${msg.id}'),
                        message: msg,
                        active: i == safeIdx,
                        showChrome: _showChrome,
                        onToggleChrome: () =>
                            setState(() => _showChrome = !_showChrome),
                        onDownload: () =>
                            widget.repository.downloadMedia(msg.chatId, msg.id),
                      );
                    }
                    return _InAppPhotoPage(
                      key: ValueKey('img-${msg.chatId}-${msg.id}'),
                      message: msg,
                      onToggleChrome: () =>
                          setState(() => _showChrome = !_showChrome),
                    );
                  },
                ),

                // Top Floating Liquid Glass Bar
                if (_showChrome)
                  Positioned(
                    top: topPad + 8,
                    left: 12,
                    right: 12,
                    child: Row(
                      children: [
                        LiquidGlassButton(
                          height: 40,
                          minWidth: 40,
                          padding: EdgeInsets.zero,
                          tintColor: Colors.black.withValues(alpha: 0.55),
                          onTap: () => Navigator.of(context).pop(),
                          child: const Icon(
                            CupertinoIcons.back,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: LiquidGlassSurface(
                            borderRadius: BorderRadius.circular(20),
                            tintColor: Colors.black.withValues(alpha: 0.55),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  current.senderName.isEmpty
                                      ? 'Media'
                                      : current.senderName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '${_formatDateTime(current.date)} · ${safeIdx + 1} of ${items.length}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        LiquidGlassSurface(
                          borderRadius: BorderRadius.circular(20),
                          tintColor: Colors.black.withValues(alpha: 0.55),
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: SizedBox(
                            height: 40,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.onJumpToMessage != null)
                                  IconButton(
                                    tooltip: 'Show in chat',
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 36,
                                      minHeight: 36,
                                    ),
                                    icon: const Icon(
                                      CupertinoIcons.chat_bubble_text,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                                    onPressed: () {
                                      Navigator.of(context).pop();
                                      widget.onJumpToMessage!(current.id);
                                    },
                                  ),
                                IconButton(
                                  tooltip: 'Open / Share externally',
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 36,
                                    minHeight: 36,
                                  ),
                                  icon: const Icon(
                                    CupertinoIcons.share,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                  onPressed: () {
                                    final p = current.media.localPath;
                                    if (FileExistenceCache.exists(p)) {
                                      OpenFilex.open(p!);
                                    } else {
                                      widget.repository.downloadMedia(
                                        current.chatId,
                                        current.id,
                                      );
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text('Downloading media…'),
                                        ),
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Caption Pill for Photos (Videos render caption inside their control overlay)
                if (_showChrome &&
                    !current.media.isVideo &&
                    current.text.trim().isNotEmpty)
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: bottomPad + 18,
                    child: LiquidGlassSurface(
                      borderRadius: BorderRadius.circular(18),
                      tintColor: Colors.black.withValues(alpha: 0.62),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Text(
                        current.text,
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          height: 1.3,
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
  }
}

class _InAppPhotoPage extends StatefulWidget {
  const _InAppPhotoPage({
    super.key,
    required this.message,
    required this.onToggleChrome,
  });

  final ChatMessage message;
  final VoidCallback onToggleChrome;

  @override
  State<_InAppPhotoPage> createState() => _InAppPhotoPageState();
}

class _InAppPhotoPageState extends State<_InAppPhotoPage> {
  final _transform = TransformationController();
  bool _zoomed = false;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _onDoubleTap() {
    if (_zoomed) {
      _transform.value = Matrix4.identity();
      _zoomed = false;
    } else {
      _transform.value = Matrix4.diagonal3Values(2.3, 2.3, 1.0);
      _zoomed = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final fullPath = widget.message.media.localPath;
    final thumbPath = widget.message.media.thumbPath;
    final hasFull = FileExistenceCache.exists(fullPath);
    final hasThumb = FileExistenceCache.exists(thumbPath);

    return GestureDetector(
      onTap: widget.onToggleChrome,
      onDoubleTap: _onDoubleTap,
      child: Center(
        child: InteractiveViewer(
          transformationController: _transform,
          minScale: 1.0,
          maxScale: 4.5,
          child: hasFull
              ? Image.file(File(fullPath!), fit: BoxFit.contain)
              : (hasThumb
                  ? Stack(
                      alignment: Alignment.center,
                      children: [
                        Image.file(File(thumbPath!), fit: BoxFit.contain),
                        const CupertinoActivityIndicator(
                          radius: 14,
                          color: Colors.white,
                        ),
                      ],
                    )
                  : const CupertinoActivityIndicator(
                      radius: 15,
                      color: Colors.white,
                    )),
        ),
      ),
    );
  }
}

class _InAppVideoPage extends StatefulWidget {
  const _InAppVideoPage({
    super.key,
    required this.message,
    required this.active,
    required this.showChrome,
    required this.onToggleChrome,
    required this.onDownload,
  });

  final ChatMessage message;
  final bool active;
  final bool showChrome;
  final VoidCallback onToggleChrome;
  final VoidCallback onDownload;

  @override
  State<_InAppVideoPage> createState() => _InAppVideoPageState();
}

class _InAppVideoPageState extends State<_InAppVideoPage> {
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _muted = false;
  bool _downloading = false;

  bool get _hasLocalVideo =>
      FileExistenceCache.exists(widget.message.media.localPath);

  @override
  void initState() {
    super.initState();
    if (_hasLocalVideo) {
      _initVideo(widget.message.media.localPath!);
    } else if (widget.active) {
      _downloading = true;
      widget.onDownload();
    }
  }

  @override
  void didUpdateWidget(covariant _InAppVideoPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller == null && _hasLocalVideo) {
      _downloading = false;
      _initVideo(widget.message.media.localPath!);
    } else if (_controller != null && _ready) {
      if (!widget.active && _controller!.value.isPlaying) {
        _controller!.pause();
      } else if (widget.active &&
          !oldWidget.active &&
          !_controller!.value.isPlaying) {
        _controller!.play();
      }
    }
  }

  Future<void> _initVideo(String path) async {
    final ctrl = VideoPlayerController.file(File(path));
    await ctrl.initialize();
    await ctrl.setLooping(true);
    ctrl.addListener(() {
      if (mounted) setState(() {});
    });
    if (!mounted) {
      await ctrl.dispose();
      return;
    }
    setState(() {
      _controller = ctrl;
      _ready = true;
      _downloading = false;
    });
    if (widget.active) {
      await ctrl.play();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  String _fmt(Duration d) {
    final s = d.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final thumbPath = widget.message.media.thumbPath;
    final hasThumb = FileExistenceCache.exists(thumbPath);
    final bottomPad = MediaQuery.of(context).padding.bottom;

    if (!_ready || _controller == null) {
      return GestureDetector(
        onTap: () {
          if (!_downloading) {
            setState(() => _downloading = true);
            widget.onDownload();
          } else {
            widget.onToggleChrome();
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasThumb)
              Center(
                child: Image.file(File(thumbPath!), fit: BoxFit.contain),
              ),
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_downloading)
                      const CupertinoActivityIndicator(
                        radius: 11,
                        color: Colors.white,
                      )
                    else
                      const Icon(
                        CupertinoIcons.play_arrow_solid,
                        color: Colors.white,
                        size: 20,
                      ),
                    const SizedBox(width: 10),
                    Text(
                      _downloading ? 'Downloading video…' : 'Download & Play',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final pos = _controller!.value.position;
    final dur = _controller!.value.duration;
    final maxMs = dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1.0;

    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          onTap: widget.onToggleChrome,
          child: Center(
            child: AspectRatio(
              aspectRatio: _controller!.value.aspectRatio,
              child: VideoPlayer(_controller!),
            ),
          ),
        ),
        if (widget.showChrome)
          Positioned(
            left: 12,
            right: 12,
            bottom: bottomPad + 14,
            child: LiquidGlassSurface(
              borderRadius: BorderRadius.circular(22),
              tintColor: Colors.black.withValues(alpha: 0.62),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.message.text.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6, left: 4),
                      child: Text(
                        widget.message.text,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 34,
                          minHeight: 34,
                        ),
                        icon: Icon(
                          _controller!.value.isPlaying
                              ? CupertinoIcons.pause_fill
                              : CupertinoIcons.play_fill,
                          color: Colors.white,
                          size: 21,
                        ),
                        onPressed: () {
                          if (_controller!.value.isPlaying) {
                            _controller!.pause();
                          } else {
                            _controller!.play();
                          }
                        },
                      ),
                      Text(
                        _fmt(pos),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11.5,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          value:
                              pos.inMilliseconds.toDouble().clamp(0.0, maxMs),
                          max: maxMs,
                          activeColor: Colors.white,
                          inactiveColor: Colors.white24,
                          onChanged: (v) => _controller!.seekTo(
                            Duration(milliseconds: v.round()),
                          ),
                        ),
                      ),
                      Text(
                        _fmt(dur),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11.5,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 34,
                          minHeight: 34,
                        ),
                        icon: Icon(
                          _muted
                              ? CupertinoIcons.volume_off
                              : CupertinoIcons.volume_up,
                          color: Colors.white,
                          size: 19,
                        ),
                        onPressed: () {
                          setState(() => _muted = !_muted);
                          _controller!.setVolume(_muted ? 0.0 : 1.0);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
