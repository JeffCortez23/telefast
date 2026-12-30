import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Refined Telegram iOS 26 Liquid Glass surface matching official Dark & Light
/// mockups: crystal-clean translucent fill (never muddy/grey in Light mode),
/// soft optical Gaussian blur, whisper-thin Fresnel specular rim, and gentle
/// ambient elevation.
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(28)),
    this.padding,
    this.blurSigma = 28,
    this.tintColor,
    this.enabled = true,
    this.elevated = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final double blurSigma;
  final Color? tintColor;
  final bool enabled;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (!enabled) {
      return Container(
        padding: padding,
        decoration: BoxDecoration(
          color: tintColor ?? Theme.of(context).colorScheme.surface,
          borderRadius: borderRadius,
          border: Border.all(
            color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.10),
            width: 0.6,
          ),
        ),
        child: child,
      );
    }

    final baseTint = tintColor ??
        (isDark
            ? const Color(0xB81E1F24)
            : const Color(0xD9FFFFFF));

    final sheenTop = isDark
        ? Colors.white.withValues(alpha: 0.11)
        : Colors.white.withValues(alpha: 0.55);
    final sheenBottom = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : Colors.white.withValues(alpha: 0.15);

    return Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.075),
                  blurRadius: isDark ? 20 : 14,
                  offset: const Offset(0, 5),
                  spreadRadius: -2,
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: CustomPaint(
            foregroundPainter: _LiquidSpecularRimPainter(
              borderRadius: borderRadius,
              isDark: isDark,
            ),
            child: Container(
              padding: padding,
              decoration: BoxDecoration(
                borderRadius: borderRadius,
                color: baseTint,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [sheenTop, Colors.transparent, sheenBottom],
                  stops: const [0.0, 0.5, 1.0],
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _LiquidSpecularRimPainter extends CustomPainter {
  const _LiquidSpecularRimPainter({
    required this.borderRadius,
    required this.isDark,
  });

  final BorderRadius borderRadius;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect.deflate(0.45));
    final shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: isDark
          ? [
              Colors.white.withValues(alpha: 0.28),
              Colors.white.withValues(alpha: 0.09),
              Colors.white.withValues(alpha: 0.05),
              Colors.white.withValues(alpha: 0.16),
            ]
          : [
              Colors.white.withValues(alpha: 0.95),
              Colors.black.withValues(alpha: 0.06),
              Colors.black.withValues(alpha: 0.05),
              Colors.white.withValues(alpha: 0.80),
            ],
      stops: const [0.0, 0.35, 0.72, 1.0],
    ).createShader(rect);

    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidSpecularRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius || oldDelegate.isDark != isDark;
}

/// Interactive floating Liquid Glass circular or pill button (iOS 26 navigation).
class LiquidGlassButton extends StatelessWidget {
  const LiquidGlassButton({
    super.key,
    required this.child,
    required this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    this.height = 40,
    this.minWidth = 40,
    this.tintColor,
    this.enabled = true,
    this.elevated = true,
  });

  final Widget child;
  final VoidCallback onTap;
  final EdgeInsetsGeometry padding;
  final double height;
  final double minWidth;
  final Color? tintColor;
  final bool enabled;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSurface(
      borderRadius: BorderRadius.circular(height / 2),
      tintColor: tintColor,
      enabled: enabled,
      elevated: elevated,
      blurSigma: 26,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(height / 2),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: minWidth, minHeight: height),
            child: Padding(
              padding: padding,
              child: Center(child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class LiquidGlassTabSpec {
  const LiquidGlassTabSpec({
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.badgeCount = 0,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final int badgeCount;
}

/// Apple iOS 26 Floating Liquid Glass Bottom Tab Bar matching Telegram's
/// sleek dark/light floating glass pill with soft active lens highlight.
class LiquidGlassTabBar extends StatelessWidget {
  const LiquidGlassTabBar({
    super.key,
    required this.tabs,
    required this.currentIndex,
    required this.onTap,
    this.glassEnabled = true,
  });

  final List<LiquidGlassTabSpec> tabs;
  final int currentIndex;
  final ValueChanged<int> onTap;
  final bool glassEnabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    final inactive = isDark
        ? Colors.white.withValues(alpha: 0.78)
        : const Color(0xFF3A3A3C);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: LiquidGlassSurface(
          borderRadius: BorderRadius.circular(32),
          blurSigma: 30,
          enabled: glassEnabled,
          padding: const EdgeInsets.all(4.5),
          child: SizedBox(
            height: 56,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth = constraints.maxWidth / tabs.length;
                return Stack(
                  children: [
                    // Soft iOS 26 morphing active glass lens (zero harsh borders)
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      left: currentIndex * itemWidth,
                      top: 0,
                      bottom: 0,
                      width: itemWidth,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.13)
                              : const Color(0xFFEAEAEF).withValues(alpha: 0.85),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < tabs.length; i++)
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => onTap(i),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Icon(
                                        i == currentIndex
                                            ? tabs[i].activeIcon
                                            : tabs[i].icon,
                                        size: 24,
                                        color: i == currentIndex
                                            ? primary
                                            : inactive,
                                      ),
                                      if (tabs[i].badgeCount > 0)
                                        Positioned(
                                          right: -13,
                                          top: -5,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5.5,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFF3B30),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: Text(
                                              tabs[i].badgeCount > 99
                                                  ? '99+'
                                                  : '${tabs[i].badgeCount}',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2.5),
                                  Text(
                                    tabs[i].label,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: i == currentIndex
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: i == currentIndex
                                          ? primary
                                          : inactive,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
