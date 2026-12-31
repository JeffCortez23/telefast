import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/widgets/avatar_view.dart';

/// Compact horizontal Telegram-style Stories ring strip shown at the top of Chats
/// whenever contacts or channels have active stories.
class StoriesStrip extends StatelessWidget {
  const StoriesStrip({
    super.key,
    required this.stories,
    required this.onTapStory,
  });

  final List<PeerStoriesSummary> stories;
  final void Function(int peerIndex) onTapStory;

  @override
  Widget build(BuildContext context) {
    if (stories.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return SizedBox(
      height: 88,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        itemCount: stories.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final group = stories[index];
          return GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              onTapStory(index);
            },
            child: SizedBox(
              width: 64,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(2.4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: group.hasUnread
                          ? const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0xFF0098EA),
                                Color(0xFF34C759),
                                Color(0xFF5856D6),
                              ],
                            )
                          : null,
                      border: group.hasUnread
                          ? null
                          : Border.all(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.24)
                                  : Colors.black.withValues(alpha: 0.16),
                              width: 1.6,
                            ),
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: theme.scaffoldBackgroundColor,
                      ),
                      child: AvatarView(
                        peerId: group.peerId,
                        title: group.title,
                        avatarPath: group.avatarPath,
                        radius: 25,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    group.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight:
                          group.hasUnread ? FontWeight.w600 : FontWeight.w400,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Full-screen immersive Telegram Story Viewer supporting photo & video stories,
/// multi-segment progress bar, tap prev/next, hold-to-pause, quick reactions,
/// and automatic `stories.readStories` tracking.
class InAppStoryViewer extends StatefulWidget {
  const InAppStoryViewer({
    super.key,
    required this.repository,
    required this.initialPeerIndex,
  });

  final TeleFastRepository repository;
  final int initialPeerIndex;

  @override
  State<InAppStoryViewer> createState() => _InAppStoryViewerState();
}

class _InAppStoryViewerState extends State<InAppStoryViewer>
    with SingleTickerProviderStateMixin {
  late int _peerIdx;
  int _storyIdx = 0;
  late AnimationController _progress;
  VideoPlayerController? _videoController;
  String? _loadedVideoPath;
  bool _paused = false;

  static const _quickReactions = ['❤️', '🔥', '👍', '😂', '😮'];

  @override
  void initState() {
    super.initState();
    final totalPeers = widget.repository.stories.length;
    _peerIdx = widget.initialPeerIndex.clamp(0, (totalPeers - 1).clamp(0, 999));
    _progress = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          _nextStory();
        }
      });

    widget.repository.addListener(_onRepoChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _activateCurrentStory();
    });
  }

  @override
  void dispose() {
    widget.repository.removeListener(_onRepoChanged);
    _progress.dispose();
    _videoController?.dispose();
    super.dispose();
  }

  PeerStoriesSummary? get _currentPeer {
    final list = widget.repository.stories;
    if (list.isEmpty || _peerIdx < 0 || _peerIdx >= list.length) return null;
    return list[_peerIdx];
  }

  StoryItem? get _currentStory {
    final peer = _currentPeer;
    if (peer == null || peer.stories.isEmpty) return null;
    final safeIdx = _storyIdx.clamp(0, peer.stories.length - 1);
    return peer.stories[safeIdx];
  }

  void _onRepoChanged() {
    if (!mounted) return;
    final story = _currentStory;
    if (story != null &&
        story.isVideo &&
        FileExistenceCache.exists(story.mediaPath) &&
        _loadedVideoPath != story.mediaPath) {
      _initVideo(story.mediaPath!);
    }
    setState(() {});
  }

  void _activateCurrentStory() {
    final peer = _currentPeer;
    final story = _currentStory;
    if (peer == null || story == null) return;

    _disposeVideo();
    _progress.stop();
    _progress.value = 0;

    final secs = story.isVideo
        ? (story.durationSecs > 0 ? story.durationSecs : 10)
        : 6;
    _progress.duration = Duration(seconds: secs.clamp(4, 30));

    widget.repository.readStories(peer.peerId, story.id);

    if (!FileExistenceCache.exists(story.mediaPath)) {
      widget.repository.downloadStoryMedia(peer.peerId, story.id);
    } else if (story.isVideo) {
      _initVideo(story.mediaPath!);
    }

    if (!_paused) {
      _progress.forward();
    }
  }

  Future<void> _initVideo(String path) async {
    _disposeVideo();
    _loadedVideoPath = path;
    final ctrl = VideoPlayerController.file(File(path));
    _videoController = ctrl;
    try {
      await ctrl.initialize();
      if (!mounted || _videoController != ctrl) return;
      final dur = ctrl.value.duration;
      if (dur.inSeconds >= 2) {
        _progress.duration = dur;
      }
      await ctrl.play();
      if (!_paused && mounted) {
        _progress.forward(from: 0);
      }
      setState(() {});
    } catch (_) {}
  }

  void _disposeVideo() {
    _loadedVideoPath = null;
    final c = _videoController;
    _videoController = null;
    c?.dispose();
  }

  void _nextStory() {
    final peers = widget.repository.stories;
    final peer = _currentPeer;
    if (peer == null) {
      Navigator.of(context).pop();
      return;
    }
    if (_storyIdx + 1 < peer.stories.length) {
      setState(() => _storyIdx += 1);
      _activateCurrentStory();
    } else if (_peerIdx + 1 < peers.length) {
      setState(() {
        _peerIdx += 1;
        _storyIdx = 0;
      });
      _activateCurrentStory();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _prevStory() {
    if (_storyIdx > 0) {
      setState(() => _storyIdx -= 1);
      _activateCurrentStory();
    } else if (_peerIdx > 0) {
      final prevPeer = widget.repository.stories[_peerIdx - 1];
      setState(() {
        _peerIdx -= 1;
        _storyIdx = (prevPeer.stories.length - 1).clamp(0, 999);
      });
      _activateCurrentStory();
    } else {
      _progress.forward(from: 0);
    }
  }

  void _setPaused(bool pause) {
    _paused = pause;
    if (pause) {
      _progress.stop();
      _videoController?.pause();
    } else {
      _progress.forward();
      _videoController?.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    final peer = _currentPeer;
    final story = _currentStory;
    if (peer == null || story == null) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CupertinoActivityIndicator(color: Colors.white)),
      );
    }

    final hasMedia = FileExistenceCache.exists(story.mediaPath);
    final videoCtrl = _videoController;
    final videoReady =
        story.isVideo && videoCtrl != null && videoCtrl.value.isInitialized;

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onLongPressStart: (_) => _setPaused(true),
        onLongPressEnd: (_) => _setPaused(false),
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 250) {
            Navigator.of(context).pop();
          }
        },
        onTapUp: (details) {
          final w = MediaQuery.of(context).size.width;
          if (details.globalPosition.dx < w * 0.34) {
            _prevStory();
          } else {
            _nextStory();
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Media surface
            Center(
              child: videoReady
                  ? AspectRatio(
                      aspectRatio: videoCtrl.value.aspectRatio > 0
                          ? videoCtrl.value.aspectRatio
                          : 9 / 16,
                      child: VideoPlayer(videoCtrl),
                    )
                  : hasMedia && !story.isVideo
                      ? Image.file(
                          File(story.mediaPath!),
                          fit: BoxFit.contain,
                          width: double.infinity,
                          height: double.infinity,
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: const [
                            CupertinoActivityIndicator(
                              color: Colors.white,
                              radius: 14,
                            ),
                            SizedBox(height: 10),
                            Text(
                              'Loading story…',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
            ),

            // Top gradient & progress + author bar
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.65),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Segmented progress bar
                        AnimatedBuilder(
                          animation: _progress,
                          builder: (_, _) => Row(
                            children: [
                              for (var i = 0; i < peer.stories.length; i++) ...[
                                if (i > 0) const SizedBox(width: 4),
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(2),
                                    child: LinearProgressIndicator(
                                      minHeight: 2.6,
                                      backgroundColor:
                                          Colors.white.withValues(alpha: 0.30),
                                      valueColor:
                                          const AlwaysStoppedAnimation<Color>(
                                        Colors.white,
                                      ),
                                      value: i < _storyIdx
                                          ? 1.0
                                          : i == _storyIdx
                                              ? _progress.value
                                              : 0.0,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            AvatarView(
                              peerId: peer.peerId,
                              title: peer.title,
                              avatarPath: peer.avatarPath,
                              radius: 17,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    peer.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    _relativeTime(story.date),
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.72),
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(
                                CupertinoIcons.xmark,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Bottom caption + quick reactions bar
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.72),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (story.caption.trim().isNotEmpty) ...[
                          Text(
                            story.caption,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14.5,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        Row(
                          children: [
                            if (story.viewsCount > 0) ...[
                              const Icon(
                                CupertinoIcons.eye,
                                color: Colors.white70,
                                size: 15,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '${story.viewsCount}',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12.5,
                                ),
                              ),
                              const Spacer(),
                            ] else
                              const Spacer(),
                            for (final em in _quickReactions)
                              Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: GestureDetector(
                                  onTap: () {
                                    HapticFeedback.lightImpact();
                                    final next =
                                        story.myReaction == em ? null : em;
                                    widget.repository.reactStory(
                                      peer.peerId,
                                      story.id,
                                      next,
                                    );
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: story.myReaction == em
                                          ? const Color(0xFF007AFF)
                                              .withValues(alpha: 0.82)
                                          : Colors.white.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      em,
                                      style: const TextStyle(fontSize: 17),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _relativeTime(int unixSecs) {
    final diff = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(unixSecs * 1000),
    );
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }
}
