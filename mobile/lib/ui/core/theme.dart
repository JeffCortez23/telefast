import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/models/telefast_models.dart';

class TeleFastColors extends ThemeExtension<TeleFastColors> {
  const TeleFastColors({
    required this.chatBackground,
    required this.chatWallpaperGradient,
    required this.bubbleIncoming,
    required this.bubbleOutgoing,
    required this.bubbleTextIncoming,
    required this.bubbleTextOutgoing,
    required this.servicePillBg,
    required this.secondaryText,
    required this.subtleBorder,
    required this.doodleTint,
    required this.iosGroupedBg,
    required this.iosCardBg,
    required this.iosBarBg,
    required this.iosSearchFill,
  });

  final Color chatBackground;
  final List<Color> chatWallpaperGradient;
  final Color bubbleIncoming;
  final Color bubbleOutgoing;
  final Color bubbleTextIncoming;
  final Color bubbleTextOutgoing;
  final Color servicePillBg;
  final Color secondaryText;
  final Color subtleBorder;
  final Color doodleTint;
  final Color iosGroupedBg;
  final Color iosCardBg;
  final Color iosBarBg;
  final Color iosSearchFill;

  @override
  TeleFastColors copyWith({
    Color? chatBackground,
    List<Color>? chatWallpaperGradient,
    Color? bubbleIncoming,
    Color? bubbleOutgoing,
    Color? bubbleTextIncoming,
    Color? bubbleTextOutgoing,
    Color? servicePillBg,
    Color? secondaryText,
    Color? subtleBorder,
    Color? doodleTint,
    Color? iosGroupedBg,
    Color? iosCardBg,
    Color? iosBarBg,
    Color? iosSearchFill,
  }) {
    return TeleFastColors(
      chatBackground: chatBackground ?? this.chatBackground,
      chatWallpaperGradient:
          chatWallpaperGradient ?? this.chatWallpaperGradient,
      bubbleIncoming: bubbleIncoming ?? this.bubbleIncoming,
      bubbleOutgoing: bubbleOutgoing ?? this.bubbleOutgoing,
      bubbleTextIncoming: bubbleTextIncoming ?? this.bubbleTextIncoming,
      bubbleTextOutgoing: bubbleTextOutgoing ?? this.bubbleTextOutgoing,
      servicePillBg: servicePillBg ?? this.servicePillBg,
      secondaryText: secondaryText ?? this.secondaryText,
      subtleBorder: subtleBorder ?? this.subtleBorder,
      doodleTint: doodleTint ?? this.doodleTint,
      iosGroupedBg: iosGroupedBg ?? this.iosGroupedBg,
      iosCardBg: iosCardBg ?? this.iosCardBg,
      iosBarBg: iosBarBg ?? this.iosBarBg,
      iosSearchFill: iosSearchFill ?? this.iosSearchFill,
    );
  }

  @override
  TeleFastColors lerp(ThemeExtension<TeleFastColors>? other, double t) {
    if (other is! TeleFastColors) return this;
    final len = math.min(
      chatWallpaperGradient.length,
      other.chatWallpaperGradient.length,
    );
    return TeleFastColors(
      chatBackground: Color.lerp(chatBackground, other.chatBackground, t)!,
      chatWallpaperGradient: [
        for (var i = 0; i < len; i++)
          Color.lerp(chatWallpaperGradient[i], other.chatWallpaperGradient[i], t)!,
      ],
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
      iosGroupedBg: Color.lerp(iosGroupedBg, other.iosGroupedBg, t)!,
      iosCardBg: Color.lerp(iosCardBg, other.iosCardBg, t)!,
      iosBarBg: Color.lerp(iosBarBg, other.iosBarBg, t)!,
      iosSearchFill: Color.lerp(iosSearchFill, other.iosSearchFill, t)!,
    );
  }
}

Color _onAccentFor(Color accent) =>
    accent.computeLuminance() > 0.58 ? const Color(0xFF111827) : Colors.white;

ThemeData buildTeleFastTheme(
  TeleFastThemeMode mode, {
  AccentOverrideChoice accentOverride = AccentOverrideChoice.themeDefault,
  Brightness platformBrightness = Brightness.dark,
}) {
  final effectiveMode = mode == TeleFastThemeMode.followSystem
      ? (platformBrightness == Brightness.light
          ? TeleFastThemeMode.light
          : TeleFastThemeMode.iosOled)
      : mode;

  final overrideColor =
      accentOverride.argb != null ? Color(accentOverride.argb!) : null;

  switch (effectiveMode) {
    // Authentic Telegram iOS Night (OLED Black + iOS Elevated Surfaces + Frosted Bars)
    case TeleFastThemeMode.iosOled:
    case TeleFastThemeMode.followSystem:
      final accent = overrideColor ?? const Color(0xFF0A84FF);
      const bg = Color(0xFF000000);
      const surface = Color(0xFF1C1C1E);
      final outgoing = overrideColor == null
          ? const Color(0xFF2B5278)
          : Color.lerp(const Color(0xFF1C1C1E), accent, 0.42)!;
      return ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: ColorScheme.dark(
          primary: accent,
          onPrimary: _onAccentFor(accent),
          secondary: accent,
          surface: surface,
          onSurface: Colors.white,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xCC121214),
          foregroundColor: Colors.white,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: true,
        ),
        extensions: [
          TeleFastColors(
            chatBackground: const Color(0xFF060910),
            chatWallpaperGradient: const [
              Color(0xFF060A14),
              Color(0xFF0E1A2E),
              Color(0xFF0A1426),
              Color(0xFF05070D),
            ],
            bubbleIncoming: const Color(0xFF1F2229),
            bubbleOutgoing: outgoing,
            bubbleTextIncoming: Colors.white,
            bubbleTextOutgoing: Colors.white,
            servicePillBg: const Color(0xB31C1C1E),
            secondaryText: const Color(0xFF8E8E93),
            subtleBorder: const Color(0xFF2C2C2E),
            doodleTint: Colors.white.withValues(alpha: 0.055),
            iosGroupedBg: const Color(0xFF000000),
            iosCardBg: const Color(0xFF1C1C1E),
            iosBarBg: const Color(0xCC161618),
            iosSearchFill: const Color(0xFF1C1C1E),
          ),
        ],
      );

    // Authentic Telegram iOS Dark Blue ("Night Blue")
    case TeleFastThemeMode.telegramNight:
      final accent = overrideColor ?? const Color(0xFF5EB5F7);
      const bg = Color(0xFF131B26);
      const surface = Color(0xFF1C2733);
      final outgoing = overrideColor == null
          ? const Color(0xFF2B5278)
          : Color.lerp(const Color(0xFF1C2733), accent, 0.38)!;
      return ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: ColorScheme.dark(
          primary: accent,
          onPrimary: _onAccentFor(accent),
          secondary: accent,
          surface: surface,
          onSurface: const Color(0xFFF5F7FA),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xCC18222D),
          foregroundColor: Color(0xFFF5F7FA),
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: true,
        ),
        extensions: [
          TeleFastColors(
            chatBackground: const Color(0xFF0E1621),
            chatWallpaperGradient: const [
              Color(0xFF0D1B2A),
              Color(0xFF162C46),
              Color(0xFF102236),
              Color(0xFF0C1726),
            ],
            bubbleIncoming: const Color(0xFF182533),
            bubbleOutgoing: outgoing,
            bubbleTextIncoming: const Color(0xFFF5F7FA),
            bubbleTextOutgoing: Colors.white,
            servicePillBg: const Color(0xB81C2733),
            secondaryText: const Color(0xFF7F91A4),
            subtleBorder: const Color(0xFF24303F),
            doodleTint: Colors.white.withValues(alpha: 0.055),
            iosGroupedBg: const Color(0xFF131B26),
            iosCardBg: const Color(0xFF1C2733),
            iosBarBg: const Color(0xCC18222D),
            iosSearchFill: const Color(0xFF24303F),
          ),
        ],
      );

    // Authentic TeleFast Day (Crisp White + Vibrant Azure Outgoing Bubbles + Liquid Glass)
    case TeleFastThemeMode.light:
      final accent = overrideColor ?? const Color(0xFF2AABEE);
      final outgoing = overrideColor ?? const Color(0xFF3390EC);
      return ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: Colors.white,
        colorScheme: ColorScheme.light(
          primary: accent,
          onPrimary: _onAccentFor(accent),
          surface: const Color(0xFFF5F7FA),
          onSurface: const Color(0xFF111827),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xD9FFFFFF),
          foregroundColor: Color(0xFF111827),
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: true,
        ),
        extensions: [
          TeleFastColors(
            chatBackground: const Color(0xFFD6E4F0),
            chatWallpaperGradient: const [
              Color(0xFFCDE1F2),
              Color(0xFFDCEBF7),
              Color(0xFFD2E5F3),
              Color(0xFFE3EEF8),
            ],
            bubbleIncoming: Colors.white,
            bubbleOutgoing: outgoing,
            bubbleTextIncoming: const Color(0xFF111827),
            bubbleTextOutgoing: Colors.white,
            servicePillBg: const Color(0x99738DA6),
            secondaryText: const Color(0xFF7B8794),
            subtleBorder: const Color(0xFFE2E8F0),
            doodleTint: const Color(0xFF47739E).withValues(alpha: 0.11),
            iosGroupedBg: const Color(0xFFF2F4F7),
            iosCardBg: Colors.white,
            iosBarBg: const Color(0xD9FFFFFF),
            iosSearchFill: const Color(0xFFF0F2F5),
          ),
        ],
      );
  }
}

/// Telegram message bubble painter with authentic curved bottom corner tail & soft elevation.
class IosBubblePainter extends CustomPainter {
  const IosBubblePainter({
    required this.color,
    required this.outgoing,
    required this.radius,
    required this.showTail,
    this.elevated = false,
  });

  final Color color;
  final bool outgoing;
  final double radius;
  final bool showTail;
  final bool elevated;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final r = radius
        .clamp(8.0, math.min(size.width / 2, size.height / 2))
        .toDouble();
    final w = size.width;
    final h = size.height;

    final Path path;
    if (!showTail) {
      path = Path()
        ..addRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), Radius.circular(r)),
        );
    } else {
      const tailW = 6.0;
      path = Path();
      if (outgoing) {
        final right = w - tailW;
        path.moveTo(r, 0);
        path.lineTo(right - r, 0);
        path.quadraticBezierTo(right, 0, right, r);
        path.lineTo(right, h - 10);
        path.quadraticBezierTo(right, h - 2, w, h);
        path.quadraticBezierTo(right - 4, h, right - 10, h - 2);
        path.quadraticBezierTo(right - 13, h, right - r, h);
        path.lineTo(r, h);
        path.quadraticBezierTo(0, h, 0, h - r);
        path.lineTo(0, r);
        path.quadraticBezierTo(0, 0, r, 0);
        path.close();
      } else {
        const left = tailW;
        path.moveTo(left + r, 0);
        path.lineTo(w - r, 0);
        path.quadraticBezierTo(w, 0, w, r);
        path.lineTo(w, h - r);
        path.quadraticBezierTo(w, h, w - r, h);
        path.lineTo(left + r, h);
        path.quadraticBezierTo(left + 13, h, left + 10, h - 2);
        path.quadraticBezierTo(left + 4, h, 0, h);
        path.quadraticBezierTo(left, h - 2, left, h - 10);
        path.lineTo(left, r);
        path.quadraticBezierTo(left, 0, left + r, 0);
        path.close();
      }
    }
    if (elevated) {
      canvas.drawShadow(path, Colors.black.withValues(alpha: 0.14), 2.5, false);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant IosBubblePainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.outgoing != outgoing ||
      oldDelegate.radius != radius ||
      oldDelegate.showTail != showTail ||
      oldDelegate.elevated != elevated;
}

/// Lightweight Telegram iOS vector doodle wallpaper painter (0 texture RAM).
class DoodleWallpaperPainter extends CustomPainter {
  const DoodleWallpaperPainter({required this.tint});

  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = tint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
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
        canvas.rotate(((r + c) % 3 - 1) * 0.24);

        switch (kind) {
          case 0:
            final plane = Path()
              ..moveTo(-10, 0)
              ..lineTo(10, -7)
              ..lineTo(4, 9)
              ..lineTo(-1, 2)
              ..close();
            canvas.drawPath(plane, paint);
          case 1:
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
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                const Rect.fromLTWH(-9, -6, 18, 12),
                const Radius.circular(5),
              ),
              paint,
            );
          default:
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
