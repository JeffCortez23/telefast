import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Clean, crisp frosted Liquid Glass surface matching modern Telegram Android/iOS:
/// - Pure bright frosted white in Light mode (never muddy/grey)
/// - Deep sleek smoked glass in Dark mode
/// - Subtle hairline rim + soft natural elevation shadow
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(28)),
    this.padding,
    this.blurSigma = 10,
    this.tintColor,
    this.enabled = true,
    this.elevated = true,
    this.useBackdrop = false,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final double blurSigma;
  final Color? tintColor;
  final bool enabled;
  final bool elevated;
  final bool useBackdrop;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (!enabled) {
      return Container(
        padding: padding,
        decoration: BoxDecoration(
          color: tintColor ??
              (isDark ? const Color(0xFF1C1E24) : Colors.white),
          borderRadius: borderRadius,
          border: Border.all(
            color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
            width: 0.6,
          ),
        ),
        child: child,
      );
    }

    final baseTint = tintColor ??
        (useBackdrop
            ? (isDark ? const Color(0xDB1A1C22) : const Color(0xE8FFFFFF))
            : (isDark ? const Color(0xEE1A1C22) : const Color(0xF5FFFFFF)));
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.07);

    final shadows = elevated
        ? [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.08),
              blurRadius: isDark ? 14 : 11,
              offset: const Offset(0, 3),
              spreadRadius: -1,
            ),
          ]
        : null;

    if (!useBackdrop) {
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          color: baseTint,
          border: Border.all(color: borderColor, width: 0.7),
          boxShadow: shadows,
        ),
        child: padding != null
            ? Padding(padding: padding!, child: child)
            : child,
      );
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadows,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              color: baseTint,
              border: Border.all(color: borderColor, width: 0.7),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Interactive floating Liquid Glass circular or pill button.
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
      blurSigma: 22,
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
    this.customIcon,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final int badgeCount;
  final Widget? customIcon;
}

/// Sleek floating Liquid Glass Bottom 4-Tab Bar (`Chats · Contacts · Settings · Profile`)
/// matching modern Telegram Android/iOS floating pill geometry and crisp contrast.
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
        : const Color(0xFF535B64);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: LiquidGlassSurface(
          borderRadius: BorderRadius.circular(31),
          blurSigma: 12,
          enabled: glassEnabled,
          useBackdrop: true,
          padding: const EdgeInsets.all(4),
          child: SizedBox(
            height: 54,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth = constraints.maxWidth / tabs.length;
                return Stack(
                  children: [
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      left: currentIndex * itemWidth,
                      top: 0,
                      bottom: 0,
                      width: itemWidth,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(27),
                          color: isDark
                              ? primary.withValues(alpha: 0.16)
                              : primary.withValues(alpha: 0.11),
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
                                      if (tabs[i].customIcon != null)
                                        tabs[i].customIcon!
                                      else
                                        Icon(
                                          i == currentIndex
                                              ? tabs[i].activeIcon
                                              : tabs[i].icon,
                                          size: 23,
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
                                              horizontal: 5,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: primary,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: Text(
                                              tabs[i].badgeCount > 99
                                                  ? '99+'
                                                  : '${tabs[i].badgeCount}',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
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
