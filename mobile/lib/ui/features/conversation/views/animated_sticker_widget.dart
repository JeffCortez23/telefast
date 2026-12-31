import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../../../domain/models/telefast_models.dart';
import '../../../core/widgets/avatar_view.dart';

/// Unified native sticker renderer supporting:
/// 1. Decompressed `.tgs` Lottie `.json` animations at 60fps via `lottie`.
/// 2. `.webm` video stickers via muted looping `VideoPlayer` with PNG fallback.
/// 3. Static WebP/PNG stickers and emoji fallback while downloading.
class AnimatedStickerWidget extends StatelessWidget {
  const AnimatedStickerWidget({
    super.key,
    required this.size,
    required this.emoji,
    this.pngPath,
    this.animPath,
    this.isAnimated = false,
    this.isVideo = false,
    this.animate = true,
  });

  final double size;
  final String emoji;
  final String? pngPath;
  final String? animPath;
  final bool isAnimated;
  final bool isVideo;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final hasAnim = animate && FileExistenceCache.exists(animPath);
    final hasPng = FileExistenceCache.exists(pngPath);

    if (hasAnim && animPath!.endsWith('.json')) {
      return RepaintBoundary(
        child: Lottie.file(
          File(animPath!),
          width: size,
          height: size,
          fit: BoxFit.contain,
          repeat: true,
          animate: true,
          errorBuilder: (_, _, _) => _staticFallback(hasPng),
        ),
      );
    }

    if (hasAnim && isVideo && animPath!.endsWith('.webm')) {
      return _VideoStickerPlayer(
        videoPath: animPath!,
        size: size,
        fallback: _staticFallback(hasPng),
      );
    }

    return _staticFallback(hasPng);
  }

  Widget _staticFallback(bool hasPng) {
    if (hasPng) {
      return Image.file(
        File(pngPath!),
        width: size,
        height: size,
        fit: BoxFit.contain,
        cacheWidth: (size * 2).round().clamp(64, 512),
        errorBuilder: (_, _, _) => _emojiPlaceholder(),
      );
    }
    return _emojiPlaceholder();
  }

  Widget _emojiPlaceholder() {
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Text(
          emoji.isEmpty ? '😊' : emoji,
          style: TextStyle(fontSize: (size * 0.42).clamp(16.0, 64.0)),
        ),
      ),
    );
  }
}

class _VideoStickerPlayer extends StatefulWidget {
  const _VideoStickerPlayer({
    required this.videoPath,
    required this.size,
    required this.fallback,
  });

  final String videoPath;
  final double size;
  final Widget fallback;

  @override
  State<_VideoStickerPlayer> createState() => _VideoStickerPlayerState();
}

class _VideoStickerPlayerState extends State<_VideoStickerPlayer> {
  VideoPlayerController? _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _initController();
  }

  @override
  void didUpdateWidget(covariant _VideoStickerPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoPath != widget.videoPath) {
      _disposeController();
      _initController();
    }
  }

  Future<void> _initController() async {
    final ctrl = VideoPlayerController.file(
      File(widget.videoPath),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _controller = ctrl;
    try {
      await ctrl.initialize();
      if (!mounted || _controller != ctrl) return;
      await ctrl.setLooping(true);
      await ctrl.setVolume(0.0);
      await ctrl.play();
      if (mounted && _controller == ctrl) {
        setState(() => _ready = true);
      }
    } catch (_) {
      // Gracefully keep PNG fallback when codec/device doesn't support alpha webm.
    }
  }

  void _disposeController() {
    _ready = false;
    final ctrl = _controller;
    _controller = null;
    ctrl?.dispose();
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    if (!_ready || ctrl == null || !ctrl.value.isInitialized) {
      return widget.fallback;
    }
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: ctrl.value.size.width > 0 ? ctrl.value.size.width : widget.size,
              height: ctrl.value.size.height > 0 ? ctrl.value.size.height : widget.size,
              child: VideoPlayer(ctrl),
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders an inline Telegram Custom Emoji inside `RichMessageText` (`WidgetSpan`).
class CustomEmojiInlineWidget extends StatelessWidget {
  const CustomEmojiInlineWidget({
    super.key,
    required this.fallbackText,
    required this.size,
    required this.textStyle,
    this.asset,
  });

  final String fallbackText;
  final double size;
  final TextStyle textStyle;
  final CustomEmojiAsset? asset;

  @override
  Widget build(BuildContext context) {
    final a = asset;
    if (a == null) {
      return Text(fallbackText, style: textStyle);
    }
    if (a.isAnimated &&
        FileExistenceCache.exists(a.animPath) &&
        a.animPath!.endsWith('.json')) {
      return SizedBox(
        width: size,
        height: size,
        child: Lottie.file(
          File(a.animPath!),
          width: size,
          height: size,
          fit: BoxFit.contain,
          repeat: true,
          errorBuilder: (_, _, _) => _pngOrText(a),
        ),
      );
    }
    return _pngOrText(a);
  }

  Widget _pngOrText(CustomEmojiAsset a) {
    if (FileExistenceCache.exists(a.pngPath)) {
      return Image.file(
        File(a.pngPath!),
        width: size,
        height: size,
        fit: BoxFit.contain,
        cacheWidth: (size * 2).round().clamp(32, 96),
        errorBuilder: (_, _, _) => Text(fallbackText, style: textStyle),
      );
    }
    return Text(fallbackText, style: textStyle);
  }
}
