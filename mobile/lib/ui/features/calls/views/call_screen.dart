import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../core/liquid_glass.dart';
import '../../../core/widgets/avatar_view.dart';

/// Full-screen Telegram iOS 26 Liquid Glass Voice & Video Call screen backed by
/// real MTProto `phone.requestCall` / `phone.discardCall` signaling.
class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.repository,
    required this.peerId,
    required this.peerTitle,
    required this.video,
    this.avatarPath,
  });

  final TeleFastRepository repository;
  final int peerId;
  final String peerTitle;
  final bool video;
  final String? avatarPath;

  static Future<void> launch(
    BuildContext context, {
    required TeleFastRepository repository,
    required int peerId,
    required String peerTitle,
    required bool video,
    String? avatarPath,
  }) {
    repository.startCall(peerId, video: video);
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => CallScreen(
          repository: repository,
          peerId: peerId,
          peerTitle: peerTitle,
          video: video,
          avatarPath: avatarPath,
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

  @override
  void initState() {
    super.initState();
    _speaker = widget.video;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final call = widget.repository.activeCall;
      if (call != null && !call.isEnded && mounted) {
        setState(() => _elapsedSecs += 1);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _hangUp() {
    HapticFeedback.mediumImpact();
    widget.repository.discardCall(durationSecs: _elapsedSecs);
    if (mounted) Navigator.of(context).pop();
  }

  String _formatElapsed(int s) =>
      '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final call = widget.repository.activeCall;
        final phase = call?.phase ?? 'Requesting';
        final detail = call?.detail;
        final hasAvatar = widget.avatarPath != null &&
            widget.avatarPath!.isNotEmpty &&
            File(widget.avatarPath!).existsSync();
        final baseColor = avatarColorForPeer(widget.peerId);
        final topInset = MediaQuery.of(context).padding.top;
        final bottomInset = MediaQuery.of(context).padding.bottom;

        return Scaffold(
          backgroundColor: const Color(0xFF0A0F1A),
          body: Stack(
            fit: StackFit.expand,
            children: [
              // Atmospheric Blurred Full-Bleed Hero Background
              if (hasAvatar)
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

              // Top Navigation & Encryption Badge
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
                    LiquidGlassSurface(
                      borderRadius: BorderRadius.circular(18),
                      tintColor: Colors.black.withValues(alpha: 0.30),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Row(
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
                      Text(
                        widget.peerTitle,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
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
                              : Colors.white.withValues(alpha: 0.85),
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
                              color: Colors.white.withValues(alpha: 0.62),
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // Bottom Floating Liquid Glass Call Controls Dock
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
                  child: Row(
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
                        onTap: () =>
                            setState(() => _videoEnabled = !_videoEnabled),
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
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final bg = danger
        ? const Color(0xFFFF3B30)
        : active
            ? Colors.white
            : Colors.white.withValues(alpha: 0.16);
    final fg = danger
        ? Colors.white
        : active
            ? const Color(0xFF0A0F1A)
            : Colors.white;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(shape: BoxShape.circle, color: bg),
            child: Icon(icon, color: fg, size: 24),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.88),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
