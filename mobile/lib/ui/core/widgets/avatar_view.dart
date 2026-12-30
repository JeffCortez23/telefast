import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

const List<Color> _avatarPalette = [
  Color(0xFFE17076),
  Color(0xFFEEA34E),
  Color(0xFF7BC862),
  Color(0xFF65AADD),
  Color(0xFF6EC9CB),
  Color(0xFFA695E7),
  Color(0xFFEE7AAE),
];

Color avatarColorForPeer(int peerId) {
  final idx = peerId.abs() % _avatarPalette.length;
  return _avatarPalette[idx];
}

String avatarInitials(String title) {
  final parts = title
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty && RegExp(r'[A-Za-z0-9\u00C0-\u024F]').hasMatch(p))
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) {
    final runes = parts[0].runes.take(2).toList();
    return String.fromCharCodes(runes).toUpperCase();
  }
  final first = String.fromCharCode(parts[0].runes.first);
  final second = String.fromCharCode(parts[1].runes.first);
  return '$first$second'.toUpperCase();
}

/// Lightweight in-memory cache of verified on-disk file paths so scrolling
/// `ListView.builder` frames never block the UI thread with repeated `stat()` syscalls.
class FileExistenceCache {
  static final Map<String, bool> _cache = {};

  static bool exists(String? path) {
    if (path == null || path.isEmpty) return false;
    final cached = _cache[path];
    if (cached != null) return cached;
    final ok = File(path).existsSync();
    if (_cache.length > 4000) _cache.clear();
    _cache[path] = ok;
    return ok;
  }

  static void markExists(String? path) {
    if (path == null || path.isEmpty) return;
    _cache[path] = true;
  }

  static void clear() => _cache.clear();
}

class AvatarView extends StatelessWidget {
  const AvatarView({
    super.key,
    required this.peerId,
    required this.title,
    this.avatarPath,
    this.radius = 24,
    this.online = false,
  });

  final int peerId;
  final String title;
  final String? avatarPath;
  final double radius;
  final bool online;

  @override
  Widget build(BuildContext context) {
    if (title.trim().toLowerCase() == 'saved messages') {
      return Container(
        width: radius * 2,
        height: radius * 2,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF42B5FF), Color(0xFF1D8BFF)],
          ),
        ),
        child: Icon(
          CupertinoIcons.bookmark_fill,
          color: Colors.white,
          size: radius * 0.92,
        ),
      );
    }

    final hasFile = FileExistenceCache.exists(avatarPath);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final decodePx = (radius * 2 * dpr).clamp(64, 240).round();

    final circle = CircleAvatar(
      radius: radius,
      backgroundColor: avatarColorForPeer(peerId),
      backgroundImage: hasFile
          ? ResizeImage(FileImage(File(avatarPath!)), width: decodePx)
          : null,
      child: hasFile
          ? null
          : Text(
              avatarInitials(title),
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: radius * 0.72,
              ),
            ),
    );

    if (!online) return circle;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        circle,
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: radius * 0.52,
            height: radius * 0.52,
            decoration: BoxDecoration(
              color: const Color(0xFF22C55E),
              shape: BoxShape.circle,
              border: Border.all(
                color: Theme.of(context).scaffoldBackgroundColor,
                width: 2,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
