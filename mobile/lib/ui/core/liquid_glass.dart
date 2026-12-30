import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Authentic iOS 26 Liquid Glass container with optical Gaussian refraction,
/// multi-stop luminous glass sheen, sculpted specular rim highlight, and soft
/// floating elevation shadow.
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
            color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.12),
            width: 0.7,
          ),
        ),
        child: child,
      );
    }

    final baseTint = tintColor ??
        (isDark
            ? const Color(0xFF1C1C20).withValues(alpha: 0.62)
            : Colors.white.withValues(alpha: 0.72));

    final sheenTop = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.white.withValues(alpha: 0.62);
    final sheenBottom = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : Colors.white.withValues(alpha: 0.18);

    return Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.12),
                  blurRadius: 22,
                  offset: const Offset(0, 8),
                  spreadRadius: -2,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.20 : 0.05),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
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
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    sheenTop,
                    Colors.transparent,
                    sheenBottom,
                  ],
                  stops: const [0.0, 0.45, 1.0],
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
    final rrect = borderRadius.toRRect(rect.deflate(0.55));
    final shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: isDark
          ? [
              Colors.white.withValues(alpha: 0.40),
              Colors.white.withValues(alpha: 0.12),
              Colors.white.withValues(alpha: 0.06),
              Colors.white.withValues(alpha: 0.22),
            ]
          : [
              Colors.white.withValues(alpha: 0.95),
              Colors.white.withValues(alpha: 0.45),
              Colors.black.withValues(alpha: 0.08),
              Colors.white.withValues(alpha: 0.72),
            ],
      stops: const [0.0, 0.35, 0.70, 1.0],
    ).createShader(rect);

    final paint = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.05;

    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _LiquidSpecularRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius || oldDelegate.isDark != isDark;
}

/// Interactive floating Liquid Glass circular or pill button (iOS 26 navigation controls).
class LiquidGlassButton extends StatelessWidget {
  const LiquidGlassButton({
    super.key,
    required this.child,
    required this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
    this.height = 42,
    this.minWidth = 42,
    this.tintColor,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback onTap;
  final EdgeInsetsGeometry padding;
  final double height;
  final double minWidth;
  final Color? tintColor;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSurface(
      borderRadius: BorderRadius.circular(height / 2),
      tintColor: tintColor,
      enabled: enabled,
      blurSigma: 24,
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

/// Apple iOS 26 Floating Liquid Glass Bottom Tab Bar with an animated
/// refractive glass lens gliding smoothly under the active tab.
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
        ? Colors.white.withValues(alpha: 0.68)
        : Colors.black.withValues(alpha: 0.60);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: LiquidGlassSurface(
          borderRadius: BorderRadius.circular(34),
          blurSigma: 30,
          enabled: glassEnabled,
          padding: const EdgeInsets.all(5),
          child: SizedBox(
            height: 56,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth = constraints.maxWidth / tabs.length;
                return Stack(
                  children: [
                    // Morphing iOS 26 active Liquid Glass lens
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      left: currentIndex * itemWidth,
                      top: 0,
                      bottom: 0,
                      width: itemWidth,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.14)
                              : Colors.black.withValues(alpha: 0.07),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.24)
                                : Colors.white.withValues(alpha: 0.85),
                            width: 0.8,
                          ),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: isDark
                                ? [
                                    Colors.white.withValues(alpha: 0.20),
                                    Colors.white.withValues(alpha: 0.07),
                                  ]
                                : [
                                    Colors.white.withValues(alpha: 0.85),
                                    Colors.white.withValues(alpha: 0.40),
                                  ],
                          ),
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
