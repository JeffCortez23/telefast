import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/models/telefast_models.dart';

class TeleFastColors extends ThemeExtension<TeleFastColors> {
  const TeleFastColors({
    required this.chatBackground,
    required this.bubbleIncoming,
    required this.bubbleOutgoing,
    required this.bubbleTextIncoming,
    required this.bubbleTextOutgoing,
    required this.servicePillBg,
    required this.secondaryText,
    required this.subtleBorder,
    required this.doodleTint,
  });

  final Color chatBackground;
  final Color bubbleIncoming;
  final Color bubbleOutgoing;
  final Color bubbleTextIncoming;
  final Color bubbleTextOutgoing;
  final Color servicePillBg;
  final Color secondaryText;
  final Color subtleBorder;
  final Color doodleTint;

  @override
  TeleFastColors copyWith({
    Color? chatBackground,
    Color? bubbleIncoming,
    Color? bubbleOutgoing,
    Color? bubbleTextIncoming,
    Color? bubbleTextOutgoing,
    Color? servicePillBg,
    Color? secondaryText,
    Color? subtleBorder,
    Color? doodleTint,
  }) {
    return TeleFastColors(
      chatBackground: chatBackground ?? this.chatBackground,
      bubbleIncoming: bubbleIncoming ?? this.bubbleIncoming,
      bubbleOutgoing: bubbleOutgoing ?? this.bubbleOutgoing,
      bubbleTextIncoming: bubbleTextIncoming ?? this.bubbleTextIncoming,
      bubbleTextOutgoing: bubbleTextOutgoing ?? this.bubbleTextOutgoing,
      servicePillBg: servicePillBg ?? this.servicePillBg,
      secondaryText: secondaryText ?? this.secondaryText,
      subtleBorder: subtleBorder ?? this.subtleBorder,
      doodleTint: doodleTint ?? this.doodleTint,
    );
  }

  @override
  TeleFastColors lerp(ThemeExtension<TeleFastColors>? other, double t) {
    if (other is! TeleFastColors) return this;
    return TeleFastColors(
      chatBackground: Color.lerp(chatBackground, other.chatBackground, t)!,
      bubbleIncoming: Color.lerp(bubbleIncoming, other.bubbleIncoming, t)!,
      bubbleOutgoing: Color.lerp(bubbleOutgoing, other.bubbleOutgoing, t)!,
      bubbleTextIncoming: Color.lerp(
        bubbleTextIncoming,
        other.bubbleTextIncoming,
        t,
      )!,
      bubbleTextOutgoing: Color.lerp(
        bubbleTextOutgoing,
        other.bubbleTextOutgoing,
        t,
      )!,
      servicePillBg: Color.lerp(servicePillBg, other.servicePillBg, t)!,
      secondaryText: Color.lerp(secondaryText, other.secondaryText, t)!,
      subtleBorder: Color.lerp(subtleBorder, other.subtleBorder, t)!,
      doodleTint: Color.lerp(doodleTint, other.doodleTint, t)!,
    );
  }
}

Color _onAccentFor(Color accent) =>
    accent.computeLuminance() > 0.45 ? const Color(0xFF111827) : Colors.white;

ThemeData buildTeleFastTheme(
  TeleFastThemeMode mode, {
  AccentOverrideChoice accentOverride = AccentOverrideChoice.themeDefault,
  Brightness platformBrightness = Brightness.dark,
}) {
  final effectiveMode = mode == TeleFastThemeMode.followSystem
      ? (platformBrightness == Brightness.light
          ? TeleFastThemeMode.light
          : TeleFastThemeMode.zapFastDark)
      : mode;

  final overrideColor =
      accentOverride.argb != null ? Color(accentOverride.argb!) : null;

  switch (effectiveMode) {
    case TeleFastThemeMode.zapFastDark:
    case TeleFastThemeMode.followSystem:
      final accent = overrideColor ?? const Color(0xFFF59E0B);
      const bg = Color(0xFF0E1116);
      const surface = Color(0xFF161B22);
      final outgoing = Color.lerp(const Color(0xFF161B22), accent, 0.24)!;
      return ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: ColorScheme.dark(
          primary: accent,
          onPrimary: _onAccentFor(accent),
          secondary: accent,
          surface: surface,
          onSurface: const Color(0xFFF0F4F8),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: surface,
          foregroundColor: Color(0xFFF0F4F8),
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        extensions: [
          TeleFastColors(
            chatBackground: const Color(0xFF0B0E13),
            bubbleIncoming: const Color(0xFF1C222B),
            bubbleOutgoing: outgoing,
            bubbleTextIncoming: const Color(0xFFF0F4F8),
            bubbleTextOutgoing: const Color(0xFFFFFBF2),
            servicePillBg: const Color(0xB8161B22),
            secondaryText: const Color(0xFF8B949E),
            subtleBorder: const Color(0xFF262D37),
            doodleTint: Colors.white.withValues(alpha: 0.035),
          ),
        ],
      );

    case TeleFastThemeMode.telegramNight:
      final accent = overrideColor ?? const Color(0xFF5288C1);
      const bg = Color(0xFF0E1621);
      const surface = Color(0xFF17212B);
      final outgoing = Color.lerp(const Color(0xFF17212B), accent, 0.34)!;
      return ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: ColorScheme.dark(
          primary: accent,
          onPrimary: _onAccentFor(accent),
          secondary: accent,
          surface: surface,
          onSurface: const Color(0xFFF5F5F5),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: surface,
          foregroundColor: Color(0xFFF5F5F5),
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        extensions: [
          TeleFastColors(
            chatBackground: const Color(0xFF0E1621),
            bubbleIncoming: const Color(0xFF182533),
            bubbleOutgoing: outgoing,
            bubbleTextIncoming: const Color(0xFFF5F5F5),
            bubbleTextOutgoing: Colors.white,
            servicePillBg: const Color(0xB817212B),
            secondaryText: const Color(0xFF7F91A4),
            subtleBorder: const Color(0xFF202B36),
            doodleTint: Colors.white.withValues(alpha: 0.038),
          ),
        ],
      );

    case TeleFastThemeMode.light:
      final accent = overrideColor ?? const Color(0xFF3390EC);
      final outgoing = overrideColor == null
          ? const Color(0xFFEEFFDE)
          : Color.lerp(Colors.white, accent, 0.16)!;
      return ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: Colors.white,
        colorScheme: ColorScheme.light(
          primary: accent,
          onPrimary: _onAccentFor(accent),
          surface: const Color(0xFFF7F8FA),
          onSurface: const Color(0xFF111827),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Color(0xFF111827),
          elevation: 0,
          scrolledUnderElevation: 0.5,
        ),
        extensions: [
          TeleFastColors(
            chatBackground: const Color(0xFFE7EBF0),
            bubbleIncoming: Colors.white,
            bubbleOutgoing: outgoing,
            bubbleTextIncoming: const Color(0xFF111827),
            bubbleTextOutgoing: const Color(0xFF111827),
            servicePillBg: const Color(0xC0D3DCE6),
            secondaryText: const Color(0xFF6B7280),
            subtleBorder: const Color(0xFFE5E7EB),
            doodleTint: Colors.black.withValues(alpha: 0.045),
          ),
        ],
      );
  }
}

/// Lightweight ZapFast/Telegram vector doodle wallpaper painter (0 texture RAM).
class DoodleWallpaperPainter extends CustomPainter {
  const DoodleWallpaperPainter({required this.tint});

  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = tint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    const cell = 76.0;
    final cols = (size.width / cell).ceil() + 1;
    final rows = (size.height / cell).ceil() + 1;

    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final cx = c * cell + (r.isOdd ? cell * 0.5 : 0);
        final cy = r * cell + cell * 0.5;
        final kind = (r * 3 + c * 5) % 4;

        canvas.save();
        canvas.translate(cx, cy);
        canvas.rotate(((r + c) % 3 - 1) * 0.25);

        switch (kind) {
          case 0:
            // Tiny paper plane
            final plane = Path()
              ..moveTo(-10, 0)
              ..lineTo(10, -7)
              ..lineTo(4, 9)
              ..lineTo(-1, 2)
              ..close();
            canvas.drawPath(plane, paint);
          case 1:
            // Tiny lightning bolt
            final bolt = Path()
              ..moveTo(2, -10)
              ..lineTo(-5, 1)
              ..lineTo(1, 1)
              ..lineTo(-2, 10)
              ..lineTo(6, -1)
              ..lineTo(0, -1)
              ..close();
            canvas.drawPath(bolt, paint);
          case 2:
            // Rounded chat bubble outline
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                const Rect.fromLTWH(-9, -6, 18, 12),
                const Radius.circular(5),
              ),
              paint,
            );
          default:
            // 4-point sparkle
            final star = Path();
            for (var i = 0; i < 4; i++) {
              final a = i * math.pi / 2;
              star.moveTo(0, 0);
              star.lineTo(math.cos(a) * 6, math.sin(a) * 6);
            }
            canvas.drawPath(star, paint);
        }
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant DoodleWallpaperPainter oldDelegate) =>
      oldDelegate.tint != tint;
}
