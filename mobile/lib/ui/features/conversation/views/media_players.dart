import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../../../domain/models/telefast_models.dart';
import '../../../core/liquid_glass.dart';
import '../../../core/theme.dart';

enum AttachmentAction {
  cameraPhoto,
  cameraVideo,
  galleryMedia,
  videoNote,
  fileDocument,
  voiceNote,
}

/// Telegram iOS 26 Liquid Glass Attachment Sheet:
/// Camera Photo, Camera Video, Gallery, Circular Video Note, Document File, Voice Note.
Future<AttachmentAction?> showLiquidAttachmentSheet(
  BuildContext context, {
  required bool glassEnabled,
}) {
  final theme = Theme.of(context);
  final colors = theme.extension<TeleFastColors>()!;
  return showModalBottomSheet<AttachmentAction>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: LiquidGlassSurface(
          enabled: glassEnabled,
          borderRadius: BorderRadius.circular(28),
          blurSigma: 30,
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.secondaryText.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 18),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 16,
                crossAxisSpacing: 12,
                childAspectRatio: 1.05,
                children: [
                  _AttachmentTile(
                    icon: CupertinoIcons.camera_fill,
                    color: const Color(0xFF007AFF),
                    label: 'Camera',
                    onTap: () => Navigator.pop(ctx, AttachmentAction.cameraPhoto),
                  ),
                  _AttachmentTile(
                    icon: CupertinoIcons.photo_on_rectangle,
                    color: const Color(0xFF34C759),
                    label: 'Gallery',
                    onTap: () =>
                        Navigator.pop(ctx, AttachmentAction.galleryMedia),
                  ),
                  _AttachmentTile(
                    icon: CupertinoIcons.videocam_fill,
                    color: const Color(0xFFFF375F),
                    label: 'Video',
                    onTap: () => Navigator.pop(ctx, AttachmentAction.cameraVideo),
                  ),
                  _AttachmentTile(
                    icon: CupertinoIcons.video_camera_solid,
                    color: const Color(0xFFAF52DE),
                    label: 'Video Note',
                    onTap: () => Navigator.pop(ctx, AttachmentAction.videoNote),
                  ),
                  _AttachmentTile(
                    icon: CupertinoIcons.mic_fill,
                    color: const Color(0xFFFF9500),
                    label: 'Voice Note',
                    onTap: () => Navigator.pop(ctx, AttachmentAction.voiceNote),
                  ),
                  _AttachmentTile(
                    icon: CupertinoIcons.doc_fill,
                    color: const Color(0xFF32ADE6),
                    label: 'File',
                    onTap: () =>
                        Navigator.pop(ctx, AttachmentAction.fileDocument),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(color, Colors.white, 0.20)!,
                  color,
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.30),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 25),
          ),
          const SizedBox(height: 7),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

/// Interactive Telegram Voice Note / Audio bubble with native `audioplayers`
/// playback, play/pause orb, animated waveform bars, and live timer.
class VoiceNoteBubble extends StatefulWidget {
  const VoiceNoteBubble({
    super.key,
    required this.media,
    required this.outgoing,
    required this.textColor,
    required this.onDownload,
  });

  final MessageMedia media;
  final bool outgoing;
  final Color textColor;
  final VoidCallback onDownload;

  @override
  State<VoiceNoteBubble> createState() => _VoiceNoteBubbleState();
}

class _VoiceNoteBubbleState extends State<VoiceNoteBubble> {
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;

  bool _playing = false;
  bool _pendingPlayAfterDownload = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  static const _waveform = <double>[
    0.28, 0.52, 0.85, 0.44, 0.92, 0.66, 0.35, 0.78, 0.96, 0.58,
    0.42, 0.88, 0.72, 0.30, 0.62, 0.90, 0.54, 0.38, 0.76, 0.48,
    0.84, 0.60, 0.32, 0.46,
  ];

  @override
  void initState() {
    super.initState();
    _duration = Duration(seconds: widget.media.durationSecs ?? 0);
  }

  @override
  void didUpdateWidget(covariant VoiceNoteBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pendingPlayAfterDownload && _hasLocalFile) {
      _pendingPlayAfterDownload = false;
      _togglePlay();
    }
  }

  bool get _hasLocalFile =>
      widget.media.localPath != null &&
      widget.media.localPath!.isNotEmpty &&
      File(widget.media.localPath!).existsSync();

  Future<void> _togglePlay() async {
    if (!_hasLocalFile) {
      setState(() => _pendingPlayAfterDownload = true);
      widget.onDownload();
      return;
    }
    _player ??= AudioPlayer();
    _stateSub ??= _player!.onPlayerStateChanged.listen((s) {
      if (!mounted) return;
      setState(() {
        _playing = s == PlayerState.playing;
        if (s == PlayerState.completed) {
          _position = Duration.zero;
        }
      });
    });
    _posSub ??= _player!.onPositionChanged.listen((p) {
      if (mounted) setState(() => _position = p);
    });
    _durSub ??= _player!.onDurationChanged.listen((d) {
      if (mounted && d.inMilliseconds > 0) setState(() => _duration = d);
    });

    if (_playing) {
      await _player!.pause();
    } else {
      await _player!.play(DeviceFileSource(widget.media.localPath!));
    }
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _player?.dispose();
    super.dispose();
  }

  String _fmt(Duration d) {
    final s = d.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = widget.outgoing
        ? (theme.brightness == Brightness.dark
            ? Colors.white
            : const Color(0xFF34C759))
        : theme.colorScheme.primary;
    final totalMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds
        : ((widget.media.durationSecs ?? 1) * 1000);
    final progress = (_position.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final label = widget.media.isVoiceNote
        ? (_playing ? _fmt(_position) : _fmt(Duration(seconds: widget.media.durationSecs ?? _duration.inSeconds)))
        : (widget.media.title ?? widget.media.fileName ?? 'Audio');

    return SizedBox(
      width: 224,
      child: Row(
        children: [
          GestureDetector(
            onTap: _togglePlay,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent,
              ),
              child: _pendingPlayAfterDownload
                  ? Padding(
                      padding: const EdgeInsets.all(10),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: widget.outgoing &&
                                theme.brightness == Brightness.dark
                            ? const Color(0xFF1F2229)
                            : Colors.white,
                      ),
                    )
                  : Icon(
                      _playing
                          ? CupertinoIcons.pause_fill
                          : (_hasLocalFile
                              ? CupertinoIcons.play_fill
                              : CupertinoIcons.arrow_down_to_line),
                      size: 19,
                      color: widget.outgoing &&
                              theme.brightness == Brightness.dark
                          ? const Color(0xFF1F2229)
                          : Colors.white,
                    ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 22,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (var i = 0; i < _waveform.length; i++)
                        Container(
                          width: 2.6,
                          height: 5 + _waveform[i] * 16,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(2),
                            color: (i / _waveform.length) <= progress
                                ? accent
                                : widget.textColor.withValues(alpha: 0.30),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: widget.textColor.withValues(alpha: 0.72),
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

/// Telegram Circular Video Note (Videomensaje redondo) with inline playback!
class CircularVideoNoteBubble extends StatefulWidget {
  const CircularVideoNoteBubble({
    super.key,
    required this.media,
    required this.onDownload,
  });

  final MessageMedia media;
  final VoidCallback onDownload;

  @override
  State<CircularVideoNoteBubble> createState() =>
      _CircularVideoNoteBubbleState();
}

class _CircularVideoNoteBubbleState extends State<CircularVideoNoteBubble> {
  VideoPlayerController? _controller;
  bool _loading = false;
  bool _playing = false;

  bool get _hasLocalVideo =>
      widget.media.localPath != null &&
      widget.media.localPath!.isNotEmpty &&
      File(widget.media.localPath!).existsSync();

  bool get _hasThumb =>
      widget.media.thumbPath != null &&
      widget.media.thumbPath!.isNotEmpty &&
      File(widget.media.thumbPath!).existsSync();

  Future<void> _onTap() async {
    if (!_hasLocalVideo) {
      setState(() => _loading = true);
      widget.onDownload();
      return;
    }
    if (_controller == null) {
      setState(() => _loading = true);
      final ctrl = VideoPlayerController.file(File(widget.media.localPath!));
      await ctrl.initialize();
      await ctrl.setLooping(true);
      await ctrl.play();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _controller = ctrl;
        _loading = false;
        _playing = true;
      });
      return;
    }
    if (_playing) {
      await _controller!.pause();
      setState(() => _playing = false);
    } else {
      await _controller!.play();
      setState(() => _playing = true);
    }
  }

  @override
  void didUpdateWidget(covariant CircularVideoNoteBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_loading && _hasLocalVideo && _controller == null) {
      _onTap();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final secs = widget.media.durationSecs ?? 0;
    final durLabel =
        '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';

    return GestureDetector(
      onTap: _onTap,
      child: Container(
        width: 214,
        height: 214,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.25),
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipOval(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_controller != null && _controller!.value.isInitialized)
                FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: _controller!.value.size.width,
                    height: _controller!.value.size.height,
                    child: VideoPlayer(_controller!),
                  ),
                )
              else if (_hasThumb)
                Image.file(File(widget.media.thumbPath!), fit: BoxFit.cover)
              else
                const ColoredBox(
                  color: Color(0xFF1C2733),
                  child: Icon(
                    CupertinoIcons.video_camera_solid,
                    color: Colors.white54,
                    size: 48,
                  ),
                ),
              if (!_playing)
                Center(
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    child: _loading
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            _hasLocalVideo
                                ? CupertinoIcons.play_fill
                                : CupertinoIcons.arrow_down_to_line,
                            color: Colors.white,
                            size: 24,
                          ),
                  ),
                ),
              Positioned(
                bottom: 10,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      durLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-screen native Video Player lightbox with Liquid Glass controls.
class VideoPlayerLightbox extends StatefulWidget {
  const VideoPlayerLightbox({
    super.key,
    required this.filePath,
    this.caption = '',
  });

  final String filePath;
  final String caption;

  @override
  State<VideoPlayerLightbox> createState() => _VideoPlayerLightboxState();
}

class _VideoPlayerLightboxState extends State<VideoPlayerLightbox> {
  late final VideoPlayerController _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(File(widget.filePath))
      ..initialize().then((_) {
        if (!mounted) return;
        setState(() => _ready = true);
        _controller.play();
      });
    _controller.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pos = _controller.value.position;
    final dur = _controller.value.duration;
    final maxMs = dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1.0;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Center(
            child: _ready
                ? GestureDetector(
                    onTap: () {
                      if (_controller.value.isPlaying) {
                        _controller.pause();
                      } else {
                        _controller.play();
                      }
                    },
                    child: AspectRatio(
                      aspectRatio: _controller.value.aspectRatio,
                      child: VideoPlayer(_controller),
                    ),
                  )
                : const CupertinoActivityIndicator(
                    radius: 15,
                    color: Colors.white,
                  ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 10,
            left: 14,
            child: LiquidGlassButton(
              height: 40,
              minWidth: 40,
              padding: EdgeInsets.zero,
              tintColor: Colors.black.withValues(alpha: 0.45),
              onTap: () => Navigator.of(context).pop(),
              child: const Icon(
                CupertinoIcons.xmark,
                color: Colors.white,
                size: 19,
              ),
            ),
          ),
          if (_ready)
            Positioned(
              left: 14,
              right: 14,
              bottom: MediaQuery.of(context).padding.bottom + 16,
              child: LiquidGlassSurface(
                borderRadius: BorderRadius.circular(24),
                tintColor: Colors.black.withValues(alpha: 0.50),
                padding: const EdgeInsets.fromLTRB(12, 8, 14, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.caption.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6, left: 4),
                        child: Text(
                          widget.caption,
                          maxLines: 2,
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
                          constraints: const BoxConstraints(),
                          icon: Icon(
                            _controller.value.isPlaying
                                ? CupertinoIcons.pause_fill
                                : CupertinoIcons.play_fill,
                            color: Colors.white,
                            size: 22,
                          ),
                          onPressed: () {
                            if (_controller.value.isPlaying) {
                              _controller.pause();
                            } else {
                              _controller.play();
                            }
                          },
                        ),
                        Expanded(
                          child: Slider(
                            value: pos.inMilliseconds
                                .toDouble()
                                .clamp(0, maxMs),
                            max: maxMs,
                            activeColor: Colors.white,
                            inactiveColor: Colors.white24,
                            onChanged: (v) => _controller.seekTo(
                              Duration(milliseconds: v.round()),
                            ),
                          ),
                        ),
                        Text(
                          '${pos.inMinutes}:${(pos.inSeconds % 60).toString().padLeft(2, '0')}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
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
    );
  }
}
