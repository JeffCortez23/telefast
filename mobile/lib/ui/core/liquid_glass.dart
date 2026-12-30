import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Authentic Apple iOS 26 / Telegram 26.2 Liquid Glass surface with high-sigma
/// optical Gaussian blur, crystalline translucent tint (so wallpapers and
/// scrolling bubbles genuinely refract through), dual-layer Fresnel specular
/// rim highlights, and soft floating ambient shadow.
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(28)),
    this.padding,
    this.blurSigma = 32,
    this.tintColor,
    this.enabled = true,
    this.elevated = true,
    this.highContrast = false,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final double blurSigma;
  final Color? tintColor;
  final bool enabled;
  final bool elevated;
  final bool highContrast;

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

    // True iOS 26 crystalline glass: keep base tint light and translucent so
    // underlying gradients, avatars, and message bubbles refract visibly!
    final baseTint = tintColor ??
        (isDark
            ? Color.fromRGBO(32, 36, 46, highContrast ? 0.56 : 0.40)
            : Color.fromRGBO(255, 255, 255, highContrast ? 0.76 : 0.62));

    final sheenTop = isDark
        ? Colors.white.withValues(alpha: 0.22)
        : Colors.white.withValues(alpha: 0.78);
    final sheenMid = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : Colors.white.withValues(alpha: 0.16);
    final sheenBottom = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.white.withValues(alpha: 0.44);

    return Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.11),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                  spreadRadius: -3,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.04),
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
            foregroundPainter: _LiquidFresnelRimPainter(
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
                  colors: [sheenTop, sheenMid, sheenBottom],
                  stops: const [0.0, 0.48, 1.0],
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

/// Dual-layer Fresnel rim highlight simulating curved physical iOS 26 glass
/// edges catching light at the top-left and bottom-right caustics.
class _LiquidFresnelRimPainter extends CustomPainter {
  const _LiquidFresnelRimPainter({
    required this.borderRadius,
    required this.isDark,
  });

  final BorderRadius borderRadius;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final outerRRect = borderRadius.toRRect(rect.deflate(0.55));
    final outerShader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: isDark
          ? [
              Colors.white.withValues(alpha: 0.52),
              Colors.white.withValues(alpha: 0.16),
              Colors.white.withValues(alpha: 0.08),
              Colors.white.withValues(alpha: 0.34),
            ]
          : [
              Colors.white.withValues(alpha: 0.98),
              Colors.white.withValues(alpha: 0.55),
              Colors.black.withValues(alpha: 0.07),
              Colors.white.withValues(alpha: 0.88),
            ],
      stops: const [0.0, 0.32, 0.68, 1.0],
    ).createShader(rect);

    canvas.drawRRect(
      outerRRect,
      Paint()
        ..shader = outerShader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15,
    );

    // Subtle inner bevel refraction ring
    final innerRRect = borderRadius.toRRect(rect.deflate(1.8));
    final innerShader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: isDark
          ? [
              Colors.white.withValues(alpha: 0.14),
              Colors.transparent,
              Colors.white.withValues(alpha: 0.05),
            ]
          : [
              Colors.white.withValues(alpha: 0.50),
              Colors.transparent,
              Colors.white.withValues(alpha: 0.25),
            ],
      stops: const [0.0, 0.45, 1.0],
    ).createShader(rect);

    canvas.drawRRect(
      innerRRect,
      Paint()
        ..shader = innerShader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75,
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidFresnelRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius || oldDelegate.isDark != isDark;
}

/// Interactive floating Liquid Glass circular or pill button (iOS 26 navigation).
class LiquidGlassButton extends StatelessWidget {
  const LiquidGlassButton({
    super.key,
    required this.child,
    required this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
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
      blurSigma: 28,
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

/// Grouped horizontal iOS 26 Liquid Glass action pill (e.g. top-right `[filter | compose]`).
class LiquidGlassGroupedPill extends StatelessWidget {
  const LiquidGlassGroupedPill({
    super.key,
    required this.children,
    this.height = 42,
    this.enabled = true,
  });

  final List<Widget> children;
  final double height;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSurface(
      borderRadius: BorderRadius.circular(height / 2),
      enabled: enabled,
      blurSigma: 28,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: SizedBox(
        height: height,
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class LiquidFolderTabSpec {
  const LiquidFolderTabSpec({
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
    this.badgeAccent = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;
  final bool badgeAccent;
}

/// Authentic Telegram iOS 26.2 unified Liquid Glass Folder Strip (`All | Groups 6 | Work 2`):
/// one continuous translucent glass track with an elevated glowing pill under the active tab.
class LiquidGlassFolderStrip extends StatelessWidget {
  const LiquidGlassFolderStrip({
    super.key,
    required this.tabs,
    this.glassEnabled = true,
  });

  final List<LiquidFolderTabSpec> tabs;
  final bool glassEnabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0A0A0A);
    final textSecondary = isDark
        ? Colors.white.withValues(alpha: 0.72)
        : Colors.black.withValues(alpha: 0.60);

    return LiquidGlassSurface(
      enabled: glassEnabled,
      borderRadius: BorderRadius.circular(22),
      blurSigma: 26,
      elevated: false,
      padding: const EdgeInsets.all(3),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final tab in tabs)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: tab.onTap,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 6.5,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    color: tab.selected
                        ? (isDark
                            ? Colors.white.withValues(alpha: 0.20)
                            : Colors.white.withValues(alpha: 0.92))
                        : Colors.transparent,
                    border: tab.selected
                        ? Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.30)
                                : Colors.white,
                            width: 0.85,
                          )
                        : null,
                    boxShadow: tab.selected
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isDark ? 0.24 : 0.08,
                              ),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tab.label,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight:
                              tab.selected ? FontWeight.w600 : FontWeight.w500,
                          color: tab.selected ? textPrimary : textSecondary,
                        ),
                      ),
                      if (tab.badgeCount > 0) ...[
                        const SizedBox(width: 5.5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5.5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: tab.badgeAccent
                                ? primary
                                : (isDark
                                    ? Colors.white.withValues(alpha: 0.18)
                                    : Colors.black.withValues(alpha: 0.10)),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            tab.badgeCount > 99 ? '99+' : '${tab.badgeCount}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: tab.badgeAccent
                                  ? Colors.white
                                  : (isDark
                                      ? Colors.white.withValues(alpha: 0.9)
                                      : Colors.black.withValues(alpha: 0.7)),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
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
/// refractive crystal glass lens gliding smoothly under the active tab.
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
        ? Colors.white.withValues(alpha: 0.72)
        : Colors.black.withValues(alpha: 0.62);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: LiquidGlassSurface(
          borderRadius: BorderRadius.circular(34),
          blurSigma: 34,
          enabled: glassEnabled,
          padding: const EdgeInsets.all(4.5),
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
                              ? Colors.white.withValues(alpha: 0.16)
                              : Colors.white.withValues(alpha: 0.84),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.30)
                                : Colors.white,
                            width: 0.9,
                          ),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: isDark
                                ? [
                                    Colors.white.withValues(alpha: 0.24),
                                    Colors.white.withValues(alpha: 0.08),
                                  ]
                                : [
                                    Colors.white.withValues(alpha: 0.96),
                                    Colors.white.withValues(alpha: 0.56),
                                  ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isDark ? 0.22 : 0.07,
                              ),
                              blurRadius: 10,
                              offset: const Offset(0, 2),
                            ),
                          ],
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
