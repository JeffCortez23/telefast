import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../core/liquid_glass.dart';
import '../../../core/widgets/avatar_view.dart';

/// Full-screen Telegram Liquid Glass E2EE Voice & Video Call screen backed by
/// real MTProto 2048-bit DH `phone.requestCall` / `phone.acceptCall` /
/// `phone.confirmCall` / `phone.discardCall` / `phone.setCallRating` signaling,
/// 4-emoji E2EE verification, live CameraX video preview, and WebRTC relay metadata.
class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.repository,
    required this.peerId,
    required this.peerTitle,
    required this.video,
    this.avatarPath,
    this.incoming = false,
  });

  final TeleFastRepository repository;
  final int peerId;
  final String peerTitle;
  final bool video;
  final String? avatarPath;
  final bool incoming;

  static Future<void> launch(
    BuildContext context, {
    required TeleFastRepository repository,
    required int peerId,
    required String peerTitle,
    required bool video,
    String? avatarPath,
    bool incoming = false,
  }) {
    if (!incoming) {
      repository.startCall(peerId, video: video);
    }
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => CallScreen(
          repository: repository,
          peerId: peerId,
          peerTitle: peerTitle,
          video: video,
          avatarPath: avatarPath,
          incoming: incoming,
        ),
      ),
    );
  }

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  bool _muted = false;
  bool _speaker = false;
  late bool _videoEnabled = widget.video;
  int _elapsedSecs = 0;
  Timer? _timer;
  CameraController? _cameraController;
  List<CameraDescription> _cameras = const [];
  int _cameraIndex = 0;

  @override
  void initState() {
    super.initState();
    _speaker = widget.video;
    if (_videoEnabled) {
      _initCamera();
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final call = widget.repository.activeCall;
      if (call != null && !call.isEnded && !call.isIncomingRinging && mounted) {
        setState(() => _elapsedSecs += 1);
      }
    });
  }

  Future<void> _initCamera() async {
    try {
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
      }
      if (_cameras.isEmpty) return;
      final frontIdx = _cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      _cameraIndex = frontIdx >= 0 ? frontIdx : 0;
      await _startCamera(_cameras[_cameraIndex]);
    } catch (_) {
      // Camera permission denied or unavailable; stay cleanly in audio-visual hero mode.
    }
  }

  Future<void> _startCamera(CameraDescription desc) async {
    final prev = _cameraController;
    _cameraController = null;
    await prev?.dispose();
    final ctrl = CameraController(
      desc,
      ResolutionPreset.medium,
      enableAudio: false,
    );
    try {
      await ctrl.initialize();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() => _cameraController = ctrl);
    } catch (_) {
      await ctrl.dispose();
    }
  }

  Future<void> _flipCamera() async {
    if (_cameras.length < 2) return;
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    await _startCamera(_cameras[_cameraIndex]);
  }

  Future<void> _toggleVideo() async {
    final next = !_videoEnabled;
    setState(() => _videoEnabled = next);
    if (next) {
      await _initCamera();
    } else {
      final prev = _cameraController;
      _cameraController = null;
      await prev?.dispose();
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _cameraController?.dispose();
    super.dispose();
  }

  Future<void> _hangUp() async {
    HapticFeedback.mediumImpact();
    final active = widget.repository.activeCall;
    final wasConnected = active != null && active.phase == 'Connected';
    final callId = active?.callId ?? 0;
    final accessHash = active?.accessHash ?? 0;
    widget.repository.discardCall(durationSecs: _elapsedSecs);
    if (!mounted) return;
    if (wasConnected && callId != 0) {
      await _promptCallRating(callId, accessHash);
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _promptCallRating(int callId, int accessHash) async {
    var selectedStars = 5;
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => CupertinoAlertDialog(
          title: const Text('Rate Call Quality'),
          content: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var s = 1; s <= 5; s++)
                  GestureDetector(
                    onTap: () => setDlgState(() => selectedStars = s),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(
                        s <= selectedStars
                            ? CupertinoIcons.star_fill
                            : CupertinoIcons.star,
                        size: 26,
                        color: const Color(0xFFFFCC00),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Skip'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () {
                widget.repository.rateCall(callId, accessHash, selectedStars);
                Navigator.pop(ctx);
              },
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
  }

  String _formatElapsed(int s) =>
      '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final call = widget.repository.activeCall;
        final phase = call?.phase ?? (widget.incoming ? 'Incoming' : 'Requesting');
        final detail = call?.detail;
        final emojis = call?.emojis ?? const <String>[];
        final isIncomingRinging = call?.isIncomingRinging ?? false;
        final hasAvatar = FileExistenceCache.exists(widget.avatarPath);
        final baseColor = avatarColorForPeer(widget.peerId);
        final topInset = MediaQuery.of(context).padding.top;
        final bottomInset = MediaQuery.of(context).padding.bottom;
        final cam = _cameraController;
        final camReady = _videoEnabled && cam != null && cam.value.isInitialized;

        return Scaffold(
          backgroundColor: const Color(0xFF0A0F1A),
          body: Stack(
            fit: StackFit.expand,
            children: [
              // Live CameraX preview for Video Calls, or atmospheric blurred hero background
              if (camReady)
                FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: cam.value.previewSize?.height ?? 720,
                    height: cam.value.previewSize?.width ?? 1280,
                    child: CameraPreview(cam),
                  ),
                )
              else if (hasAvatar)
                ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 38, sigmaY: 38),
                  child: Image.file(
                    File(widget.avatarPath!),
                    fit: BoxFit.cover,
                    color: Colors.black.withValues(alpha: 0.45),
                    colorBlendMode: BlendMode.darken,
                  ),
                )
              else
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color.lerp(baseColor, const Color(0xFF0B1222), 0.52)!,
                        const Color(0xFF0E172A),
                        Color.lerp(baseColor, Colors.black, 0.72)!,
                      ],
                    ),
                  ),
                ),

              // Top Navigation & E2EE 4-Emoji Key Verification Pill
              Positioned(
                top: topInset + 10,
                left: 16,
                right: 16,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    LiquidGlassButton(
                      height: 38,
                      minWidth: 38,
                      padding: EdgeInsets.zero,
                      tintColor: Colors.black.withValues(alpha: 0.30),
                      onTap: () => Navigator.of(context).pop(),
                      child: const Icon(
                        CupertinoIcons.chevron_down,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    GestureDetector(
                      onTap: emojis.isEmpty
                          ? null
                          : () {
                              showCupertinoDialog<void>(
                                context: context,
                                builder: (ctx) => CupertinoAlertDialog(
                                  title: Text(emojis.join('  ')),
                                  content: const Text(
                                    'If these 4 emojis match on both devices, this call is 100% end-to-end encrypted.',
                                  ),
                                  actions: [
                                    CupertinoDialogAction(
                                      onPressed: () => Navigator.pop(ctx),
                                      child: const Text('OK'),
                                    ),
                                  ],
                                ),
                              );
                            },
                      child: LiquidGlassSurface(
                        borderRadius: BorderRadius.circular(18),
                        tintColor: Colors.black.withValues(alpha: 0.34),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: emojis.isNotEmpty
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    CupertinoIcons.lock_fill,
                                    size: 13,
                                    color: Color(0xFF34C759),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    emojis.join(' '),
                                    style: const TextStyle(fontSize: 16),
                                  ),
                                ],
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _videoEnabled
                                        ? CupertinoIcons.videocam_fill
                                        : CupertinoIcons.lock_fill,
                                    size: 13,
                                    color: const Color(0xFF34C759),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _videoEnabled
                                        ? 'Telegram Video Call'
                                        : 'Telegram Voice Call',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                    if (camReady && _cameras.length > 1)
                      LiquidGlassButton(
                        height: 38,
                        minWidth: 38,
                        padding: EdgeInsets.zero,
                        tintColor: Colors.black.withValues(alpha: 0.30),
                        onTap: _flipCamera,
                        child: const Icon(
                          CupertinoIcons.camera_rotate,
                          color: Colors.white,
                          size: 19,
                        ),
                      )
                    else
                      const SizedBox(width: 38),
                  ],
                ),
              ),

              // Center Peer Identity & Live MTProto Phase
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 72),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!camReady) ...[
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.28),
                              width: 2,
                            ),
                          ),
                          child: AvatarView(
                            peerId: widget.peerId,
                            title: widget.peerTitle,
                            avatarPath: widget.avatarPath,
                            radius: 62,
                          ),
                        ),
                        const SizedBox(height: 22),
                      ],
                      Text(
                        widget.peerTitle,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          shadows: [
                            Shadow(color: Colors.black54, blurRadius: 8),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        phase == 'Ringing'
                            ? 'Ringing… · ${_formatElapsed(_elapsedSecs)}'
                            : phase == 'Connected'
                                ? _formatElapsed(_elapsedSecs)
                                : phase,
                        style: TextStyle(
                          color: phase == 'Failed'
                              ? const Color(0xFFFF6961)
                              : Colors.white.withValues(alpha: 0.88),
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (detail != null && detail.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Text(
                            detail,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // Bottom Floating Liquid Glass Call Controls Dock (Accept/Decline for Incoming!)
              Positioned(
                left: 20,
                right: 20,
                bottom: bottomInset + 26,
                child: LiquidGlassSurface(
                  borderRadius: BorderRadius.circular(36),
                  blurSigma: 32,
                  tintColor: Colors.black.withValues(alpha: 0.36),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 16,
                  ),
                  child: isIncomingRinging
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _CallControlButton(
                              icon: CupertinoIcons.phone_down_fill,
                              label: 'Decline',
                              danger: true,
                              onTap: _hangUp,
                            ),
                            _CallControlButton(
                              icon: widget.video
                                  ? CupertinoIcons.videocam_fill
                                  : CupertinoIcons.phone_fill,
                              label: 'Accept',
                              accept: true,
                              onTap: () {
                                HapticFeedback.mediumImpact();
                                widget.repository.acceptCall();
                              },
                            ),
                          ],
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _CallControlButton(
                              icon: _speaker
                                  ? CupertinoIcons.speaker_3_fill
                                  : CupertinoIcons.speaker_1_fill,
                              label: 'Speaker',
                              active: _speaker,
                              onTap: () => setState(() => _speaker = !_speaker),
                            ),
                            _CallControlButton(
                              icon: _videoEnabled
                                  ? CupertinoIcons.videocam_fill
                                  : CupertinoIcons.videocam,
                              label: 'Video',
                              active: _videoEnabled,
                              onTap: _toggleVideo,
                            ),
                            _CallControlButton(
                              icon: _muted
                                  ? CupertinoIcons.mic_slash_fill
                                  : CupertinoIcons.mic_fill,
                              label: 'Mute',
                              active: _muted,
                              onTap: () => setState(() => _muted = !_muted),
                            ),
                            _CallControlButton(
                              icon: CupertinoIcons.phone_down_fill,
                              label: call?.isEnded == true ? 'Close' : 'End',
                              danger: true,
                              onTap: _hangUp,
                            ),
                          ],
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

class _CallControlButton extends StatelessWidget {
  const _CallControlButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.danger = false,
    this.accept = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool danger;
  final bool accept;

  @override
  Widget build(BuildContext context) {
    final bg = danger
        ? const Color(0xFFFF3B30)
        : accept
            ? const Color(0xFF34C759)
            : active
                ? Colors.white
                : Colors.white.withValues(alpha: 0.16);
    final fg = danger || accept
        ? Colors.white
        : active
            ? Colors.black
            : Colors.white;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
            child: Icon(icon, color: fg, size: 24),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
