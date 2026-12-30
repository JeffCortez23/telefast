import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../../core/liquid_glass.dart';

enum InAppCameraMode { photo, video, videoNote }

class CameraCaptureResult {
  const CameraCaptureResult({
    required this.path,
    required this.isVideo,
    required this.roundMessage,
    this.caption = '',
    this.durationSecs = 0,
  });

  final String path;
  final bool isVideo;
  final bool roundMessage;
  final String caption;
  final int durationSecs;
}

/// Full-featured Telegram-style In-App Camera with live viewfinder, flash control,
/// front/rear lens switching, pinch-to-zoom, tap-to-focus, Photo / Video / Circular Video Note
/// capture modes, and an in-app preview + caption editor before sending.
class InAppCameraScreen extends StatefulWidget {
  const InAppCameraScreen({
    super.key,
    this.initialMode = InAppCameraMode.photo,
    this.onPickFromGallery,
  });

  final InAppCameraMode initialMode;
  final VoidCallback? onPickFromGallery;

  static Future<CameraCaptureResult?> open(
    BuildContext context, {
    InAppCameraMode initialMode = InAppCameraMode.photo,
    VoidCallback? onPickFromGallery,
  }) {
    return Navigator.of(context).push<CameraCaptureResult>(
      MaterialPageRoute<CameraCaptureResult>(
        fullscreenDialog: true,
        builder: (_) => InAppCameraScreen(
          initialMode: initialMode,
          onPickFromGallery: onPickFromGallery,
        ),
      ),
    );
  }

  @override
  State<InAppCameraScreen> createState() => _InAppCameraScreenState();
}

class _InAppCameraScreenState extends State<InAppCameraScreen>
    with WidgetsBindingObserver {
  List<CameraDescription> _cameras = const [];
  CameraController? _controller;
  int _cameraIndex = 0;
  late InAppCameraMode _mode;
  FlashMode _flashMode = FlashMode.off;

  bool _initializing = true;
  String? _error;
  bool _recording = false;
  int _recordSecs = 0;
  Timer? _recordTimer;
  double _minZoom = 1.0;
  double _maxZoom = 4.0;
  double _currentZoom = 1.0;
  double _baseZoom = 1.0;
  Offset? _focusPoint;

  // Captured preview state
  String? _capturedPath;
  bool _capturedIsVideo = false;
  int _capturedDuration = 0;
  VideoPlayerController? _previewVideoCtrl;
  final _captionCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _mode = widget.initialMode;
    _initCameras();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recordTimer?.cancel();
    _controller?.dispose();
    _previewVideoCtrl?.dispose();
    _captionCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      ctrl.dispose();
      _controller = null;
    } else if (state == AppLifecycleState.resumed && _capturedPath == null) {
      _startCamera(_cameraIndex);
    }
  }

  Future<void> _initCameras() async {
    try {
      final list = await availableCameras();
      if (!mounted) return;
      if (list.isEmpty) {
        setState(() {
          _initializing = false;
          _error = 'No cameras found on this device';
        });
        return;
      }
      _cameras = list;
      // Default to front camera for Video Note, rear camera for Photo / Video
      final desiredLens = _mode == InAppCameraMode.videoNote
          ? CameraLensDirection.front
          : CameraLensDirection.back;
      final preferredIdx =
          list.indexWhere((c) => c.lensDirection == desiredLens);
      _cameraIndex = preferredIdx >= 0 ? preferredIdx : 0;
      await _startCamera(_cameraIndex);
    } catch (err) {
      if (mounted) {
        setState(() {
          _initializing = false;
          _error = 'Camera permission or hardware unavailable: $err';
        });
      }
    }
  }

  Future<void> _startCamera(int index) async {
    if (_cameras.isEmpty) return;
    setState(() {
      _initializing = true;
      _error = null;
    });
    final prev = _controller;
    _controller = null;
    await prev?.dispose();

    final cam = _cameras[index % _cameras.length];
    final ctrl = CameraController(
      cam,
      _mode == InAppCameraMode.videoNote
          ? ResolutionPreset.medium
          : ResolutionPreset.high,
      enableAudio: true,
    );
    try {
      await ctrl.initialize();
      try {
        _minZoom = await ctrl.getMinZoomLevel();
        _maxZoom = (await ctrl.getMaxZoomLevel()).clamp(1.0, 8.0);
        _currentZoom = _minZoom;
      } catch (_) {}
      try {
        await ctrl.setFlashMode(_flashMode);
      } catch (_) {}
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _controller = ctrl;
        _initializing = false;
      });
    } catch (err) {
      await ctrl.dispose();
      if (mounted) {
        setState(() {
          _initializing = false;
          _error = 'Could not open camera: $err';
        });
      }
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _recording) return;
    HapticFeedback.selectionClick();
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    await _startCamera(_cameraIndex);
  }

  Future<void> _cycleFlash() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final next = switch (_flashMode) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.always,
      FlashMode.always => FlashMode.torch,
      FlashMode.torch => FlashMode.off,
    };
    try {
      await ctrl.setFlashMode(next);
      if (mounted) setState(() => _flashMode = next);
    } catch (_) {}
  }

  IconData _flashIcon() {
    return switch (_flashMode) {
      FlashMode.off => CupertinoIcons.bolt_slash_fill,
      FlashMode.auto => CupertinoIcons.bolt_badge_a_fill,
      FlashMode.always => CupertinoIcons.bolt_fill,
      FlashMode.torch => CupertinoIcons.sun_max_fill,
    };
  }

  Future<void> _onTapFocus(
    TapUpDetails details,
    BoxConstraints constraints,
  ) async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final dx = (details.localPosition.dx / constraints.maxWidth).clamp(0.0, 1.0);
    final dy =
        (details.localPosition.dy / constraints.maxHeight).clamp(0.0, 1.0);
    setState(() => _focusPoint = details.localPosition);
    try {
      await ctrl.setFocusPoint(Offset(dx, dy));
      await ctrl.setExposurePoint(Offset(dx, dy));
    } catch (_) {}
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _focusPoint = null);
    });
  }

  Future<void> _onShutterPressed() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;

    if (_mode == InAppCameraMode.photo) {
      HapticFeedback.mediumImpact();
      try {
        final shot = await ctrl.takePicture();
        if (!mounted) return;
        setState(() {
          _capturedPath = shot.path;
          _capturedIsVideo = false;
          _capturedDuration = 0;
        });
      } catch (err) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Capture failed: $err')),
          );
        }
      }
      return;
    }

    // Video or Circular Video Note toggle
    if (_recording) {
      await _stopVideoRecording();
    } else {
      await _startVideoRecording();
    }
  }

  Future<void> _startVideoRecording() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || _recording) return;
    try {
      HapticFeedback.mediumImpact();
      await ctrl.startVideoRecording();
      _recordTimer?.cancel();
      setState(() {
        _recording = true;
        _recordSecs = 0;
      });
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_recording) return;
        setState(() => _recordSecs += 1);
        if (_mode == InAppCameraMode.videoNote && _recordSecs >= 60) {
          _stopVideoRecording();
        }
      });
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Recording failed: $err')),
        );
      }
    }
  }

  Future<void> _stopVideoRecording() async {
    final ctrl = _controller;
    if (ctrl == null || !_recording) return;
    _recordTimer?.cancel();
    final dur = _recordSecs < 1 ? 1 : _recordSecs;
    try {
      final clip = await ctrl.stopVideoRecording();
      HapticFeedback.lightImpact();
      final player = VideoPlayerController.file(File(clip.path));
      await player.initialize();
      await player.setLooping(true);
      await player.play();
      if (!mounted) {
        await player.dispose();
        return;
      }
      setState(() {
        _recording = false;
        _capturedPath = clip.path;
        _capturedIsVideo = true;
        _capturedDuration = dur;
        _previewVideoCtrl = player;
      });
    } catch (err) {
      if (mounted) {
        setState(() => _recording = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save video: $err')),
        );
      }
    }
  }

  void _discardCapture() {
    _previewVideoCtrl?.dispose();
    _previewVideoCtrl = null;
    _captionCtrl.clear();
    setState(() {
      _capturedPath = null;
      _capturedIsVideo = false;
      _capturedDuration = 0;
    });
  }

  void _confirmSend() {
    final path = _capturedPath;
    if (path == null) return;
    Navigator.of(context).pop(
      CameraCaptureResult(
        path: path,
        isVideo: _capturedIsVideo,
        roundMessage: _mode == InAppCameraMode.videoNote,
        caption: _captionCtrl.text.trim(),
        durationSecs: _capturedDuration,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_capturedPath != null) {
      return _buildCapturePreview(context);
    }
    return _buildLiveViewfinder(context);
  }

  Widget _buildLiveViewfinder(BuildContext context) {
    final theme = Theme.of(context);
    final topPad = MediaQuery.of(context).padding.top;
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final ctrl = _controller;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Live Camera Viewfinder
          if (_error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      CupertinoIcons.camera,
                      size: 48,
                      color: Colors.white54,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ),
            )
          else if (_initializing || ctrl == null || !ctrl.value.isInitialized)
            const Center(
              child: CupertinoActivityIndicator(
                radius: 15,
                color: Colors.white,
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                return GestureDetector(
                  onTapUp: (d) => _onTapFocus(d, constraints),
                  onScaleStart: (_) => _baseZoom = _currentZoom,
                  onScaleUpdate: (d) {
                    final next = (_baseZoom * d.scale).clamp(_minZoom, _maxZoom);
                    if ((next - _currentZoom).abs() > 0.03) {
                      _currentZoom = next;
                      ctrl.setZoomLevel(next);
                    }
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_mode == InAppCameraMode.videoNote)
                        Center(
                          child: Container(
                            width: constraints.maxWidth * 0.78,
                            height: constraints.maxWidth * 0.78,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _recording
                                    ? const Color(0xFFFF3B30)
                                    : Colors.white.withValues(alpha: 0.75),
                                width: 3.5,
                              ),
                            ),
                            child: ClipOval(
                              child: FittedBox(
                                fit: BoxFit.cover,
                                child: SizedBox(
                                  width: ctrl.value.previewSize?.height ?? 720,
                                  height: ctrl.value.previewSize?.width ?? 1280,
                                  child: CameraPreview(ctrl),
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        FittedBox(
                          fit: BoxFit.cover,
                          child: SizedBox(
                            width: ctrl.value.previewSize?.height ?? 720,
                            height: ctrl.value.previewSize?.width ?? 1280,
                            child: CameraPreview(ctrl),
                          ),
                        ),
                      if (_focusPoint != null)
                        Positioned(
                          left: _focusPoint!.dx - 30,
                          top: _focusPoint!.dy - 30,
                          child: IgnorePointer(
                            child: Container(
                              width: 60,
                              height: 60,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFFFFD60A),
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),

          // Top Controls Row: Close (left), Recording Timer (center), Flash (right)
          Positioned(
            top: topPad + 10,
            left: 14,
            right: 14,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                LiquidGlassButton(
                  height: 40,
                  minWidth: 40,
                  padding: EdgeInsets.zero,
                  tintColor: Colors.black.withValues(alpha: 0.45),
                  onTap: () => Navigator.of(context).pop(),
                  child: const Icon(
                    CupertinoIcons.xmark,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                if (_recording)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF3B30),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${(_recordSecs ~/ 60).toString().padLeft(2, '0')}:${(_recordSecs % 60).toString().padLeft(2, '0')}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  const SizedBox.shrink(),
                LiquidGlassButton(
                  height: 40,
                  minWidth: 40,
                  padding: EdgeInsets.zero,
                  tintColor: Colors.black.withValues(alpha: 0.45),
                  onTap: _cycleFlash,
                  child: Icon(
                    _flashIcon(),
                    color: _flashMode == FlashMode.off
                        ? Colors.white70
                        : const Color(0xFFFFD60A),
                    size: 19,
                  ),
                ),
              ],
            ),
          ),

          // Bottom Camera Controls (Mode Selector + Shutter + Gallery / Switch Lens)
          Positioned(
            left: 0,
            right: 0,
            bottom: bottomPad + 18,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!_recording)
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.48),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _ModeChip(
                          label: 'Photo',
                          selected: _mode == InAppCameraMode.photo,
                          onTap: () =>
                              setState(() => _mode = InAppCameraMode.photo),
                        ),
                        _ModeChip(
                          label: 'Video',
                          selected: _mode == InAppCameraMode.video,
                          onTap: () =>
                              setState(() => _mode = InAppCameraMode.video),
                        ),
                        _ModeChip(
                          label: 'Video Note',
                          selected: _mode == InAppCameraMode.videoNote,
                          onTap: () {
                            setState(() => _mode = InAppCameraMode.videoNote);
                            final frontIdx = _cameras.indexWhere(
                              (c) =>
                                  c.lensDirection == CameraLensDirection.front,
                            );
                            if (frontIdx >= 0 && frontIdx != _cameraIndex) {
                              _cameraIndex = frontIdx;
                              _startCamera(frontIdx);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 18),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 34),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (widget.onPickFromGallery != null && !_recording)
                        LiquidGlassButton(
                          height: 46,
                          minWidth: 46,
                          padding: EdgeInsets.zero,
                          tintColor: Colors.black.withValues(alpha: 0.48),
                          onTap: () {
                            Navigator.of(context).pop();
                            widget.onPickFromGallery!();
                          },
                          child: const Icon(
                            CupertinoIcons.photo_on_rectangle,
                            color: Colors.white,
                            size: 22,
                          ),
                        )
                      else
                        const SizedBox(width: 46),

                      // Shutter Button
                      GestureDetector(
                        onTap: _onShutterPressed,
                        child: Container(
                          width: 76,
                          height: 76,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 4),
                          ),
                          alignment: Alignment.center,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: _recording ? 28 : 60,
                            height: _recording ? 28 : 60,
                            decoration: BoxDecoration(
                              color: _mode == InAppCameraMode.photo
                                  ? Colors.white
                                  : (_recording
                                      ? const Color(0xFFFF3B30)
                                      : theme.colorScheme.primary),
                              borderRadius: BorderRadius.circular(
                                _recording ? 8 : 30,
                              ),
                            ),
                          ),
                        ),
                      ),

                      LiquidGlassButton(
                        height: 46,
                        minWidth: 46,
                        padding: EdgeInsets.zero,
                        tintColor: Colors.black.withValues(alpha: 0.48),
                        onTap: _switchCamera,
                        child: const Icon(
                          CupertinoIcons.camera_rotate_fill,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCapturePreview(BuildContext context) {
    final theme = Theme.of(context);
    final topPad = MediaQuery.of(context).padding.top;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: _capturedIsVideo
                ? (_previewVideoCtrl != null &&
                        _previewVideoCtrl!.value.isInitialized
                    ? (_mode == InAppCameraMode.videoNote
                        ? ClipOval(
                            child: SizedBox(
                              width: 280,
                              height: 280,
                              child: FittedBox(
                                fit: BoxFit.cover,
                                child: SizedBox(
                                  width: _previewVideoCtrl!.value.size.width,
                                  height: _previewVideoCtrl!.value.size.height,
                                  child: VideoPlayer(_previewVideoCtrl!),
                                ),
                              ),
                            ),
                          )
                        : AspectRatio(
                            aspectRatio: _previewVideoCtrl!.value.aspectRatio,
                            child: VideoPlayer(_previewVideoCtrl!),
                          ))
                    : const CupertinoActivityIndicator(
                        radius: 15,
                        color: Colors.white,
                      ))
                : InteractiveViewer(
                    minScale: 1.0,
                    maxScale: 4.0,
                    child: Image.file(
                      File(_capturedPath!),
                      fit: BoxFit.contain,
                    ),
                  ),
          ),
          Positioned(
            top: topPad + 10,
            left: 14,
            child: LiquidGlassButton(
              height: 40,
              minWidth: 40,
              padding: EdgeInsets.zero,
              tintColor: Colors.black.withValues(alpha: 0.5),
              onTap: _discardCapture,
              child: const Icon(
                CupertinoIcons.back,
                color: Colors.white,
                size: 20,
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: bottomPad + 14,
            child: Row(
              children: [
                if (_mode != InAppCameraMode.videoNote)
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.62),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.16),
                        ),
                      ),
                      child: TextField(
                        controller: _captionCtrl,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                        ),
                        decoration: const InputDecoration(
                          hintText: 'Add a caption...',
                          hintStyle: TextStyle(color: Colors.white60),
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                  )
                else
                  const Spacer(),
                const SizedBox(width: 10),
                Material(
                  color: theme.colorScheme.primary,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _confirmSend,
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Icon(
                        CupertinoIcons.paperplane_fill,
                        color: theme.colorScheme.onPrimary,
                        size: 21,
                      ),
                    ),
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

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(17),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.black : Colors.white70,
          ),
        ),
      ),
    );
  }
}
