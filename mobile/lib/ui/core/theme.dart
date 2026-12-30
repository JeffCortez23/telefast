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
  });

  final Color chatBackground;
  final Color bubbleIncoming;
  final Color bubbleOutgoing;
  final Color bubbleTextIncoming;
  final Color bubbleTextOutgoing;
  final Color servicePillBg;
  final Color secondaryText;
  final Color subtleBorder;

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
    );
  }

  @override
  TeleFastColors lerp(ThemeExtension<TeleFastColors>? other, double t) {
    if (other is! TeleFastColors) return this;
    return TeleFastColors(
      chatBackground: Color.lerp(chatBackground, other.chatBackground, t)!,
      bubbleIncoming: Color.lerp(bubbleIncoming, other.bubbleIncoming, t)!,
      bubbleOutgoing: Color.lerp(bubbleOutgoing, other.bubbleOutgoing, t)!,
      bubbleTextIncoming: Color.lerp(bubbleTextIncoming, other.bubbleTextIncoming, t)!,
      bubbleTextOutgoing: Color.lerp(bubbleTextOutgoing, other.bubbleTextOutgoing, t)!,
      servicePillBg: Color.lerp(servicePillBg, other.servicePillBg, t)!,
      secondaryText: Color.lerp(secondaryText, other.secondaryText, t)!,
      subtleBorder: Color.lerp(subtleBorder, other.subtleBorder, t)!,
    );
  }
}

ThemeData buildTeleFastTheme(TeleFastThemeMode mode) {
  switch (mode) {
    case TeleFastThemeMode.zapFastDark:
      const accent = Color(0xFFF59E0B);
      const bg = Color(0xFF0E1116);
      const surface = Color(0xFF161B22);
      return ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: const ColorScheme.dark(
          primary: accent,
          onPrimary: Color(0xFF121212),
          secondary: Color(0xFFFBBF24),
          surface: surface,
          onSurface: Color(0xFFF0F4F8),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: surface,
          foregroundColor: Color(0xFFF0F4F8),
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        extensions: const [
          TeleFastColors(
            chatBackground: Color(0xFF0B0E13),
            bubbleIncoming: Color(0xFF1C222B),
            bubbleOutgoing: Color(0xFF3A2E14),
            bubbleTextIncoming: Color(0xFFF0F4F8),
            bubbleTextOutgoing: Color(0xFFFFF8EB),
            servicePillBg: Color(0xB3161B22),
            secondaryText: Color(0xFF8B949E),
            subtleBorder: Color(0xFF262D37),
          ),
        ],
      );

    case TeleFastThemeMode.telegramNight:
      const accent = Color(0xFF5288C1);
      const bg = Color(0xFF0E1621);
      const surface = Color(0xFF17212B);
      return ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: const ColorScheme.dark(
          primary: accent,
          onPrimary: Colors.white,
          secondary: Color(0xFF64A9F0),
          surface: surface,
          onSurface: Color(0xFFF5F5F5),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: surface,
          foregroundColor: Color(0xFFF5F5F5),
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        extensions: const [
          TeleFastColors(
            chatBackground: Color(0xFF0E1621),
            bubbleIncoming: Color(0xFF182533),
            bubbleOutgoing: Color(0xFF2B5278),
            bubbleTextIncoming: Color(0xFFF5F5F5),
            bubbleTextOutgoing: Color(0xFFFFFFFF),
            servicePillBg: Color(0xB317212B),
            secondaryText: Color(0xFF7F91A4),
            subtleBorder: Color(0xFF202B36),
          ),
        ],
      );

    case TeleFastThemeMode.light:
      const accent = Color(0xFF3390EC);
      return ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: Colors.white,
        colorScheme: const ColorScheme.light(
          primary: accent,
          onPrimary: Colors.white,
          surface: Color(0xFFF7F8FA),
          onSurface: Color(0xFF111827),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Color(0xFF111827),
          elevation: 0,
          scrolledUnderElevation: 0.5,
        ),
        extensions: const [
          TeleFastColors(
            chatBackground: Color(0xFFE7EBF0),
            bubbleIncoming: Colors.white,
            bubbleOutgoing: Color(0xFFEEFFDE),
            bubbleTextIncoming: Color(0xFF111827),
            bubbleTextOutgoing: Color(0xFF111827),
            servicePillBg: Color(0xB3D3DCE6),
            secondaryText: Color(0xFF6B7280),
            subtleBorder: Color(0xFFE5E7EB),
          ),
        ],
      );
  }
}
