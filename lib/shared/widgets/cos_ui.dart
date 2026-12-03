import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import 'mimi_mascot.dart';
import 'pixel_icon.dart';

class CosUi {
  static const radiusSm = AppTheme.radiusSm;
  static const radiusMd = AppTheme.radiusMd;
  static const radiusLg = AppTheme.radiusLg;
  static const radiusXl = AppTheme.radiusXl;

  static BoxShadow softShadow(Color color) {
    return BoxShadow(
      color: color.withValues(alpha: 0.72),
      blurRadius: 0,
      offset: const Offset(3, 3),
    );
  }
}

class CosLogoMark extends StatelessWidget {
  const CosLogoMark({super.key, this.size = 42, this.markOpacity = 1});

  final double size;
  final double markOpacity;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: Opacity(
        opacity: markOpacity,
        child: Image.asset(
          'assets/brand/coscircle-mark.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.none,
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}

class CosPageHeader extends StatelessWidget {
  const CosPageHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.leading,
    this.actions = const [],
  });

  final String title;
  final String subtitle;
  final Widget? leading;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const CosLogoMark(size: 32),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'CosCircle',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              ...actions,
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (leading != null) ...[
                SizedBox.square(
                  dimension: 32,
                  child: FittedBox(child: leading!),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                    fontSize: 24,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class CosCard extends StatelessWidget {
  const CosCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.selected = false,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool selected;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(CosUi.radiusLg);
    final borderColor = selected ? scheme.primary : scheme.outlineVariant;
    final content = AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? scheme.surfaceContainerLowest,
        borderRadius: radius,
        border: Border.all(color: borderColor, width: 2),
        boxShadow: [CosUi.softShadow(scheme.shadow)],
      ),
      child: child,
    );

    if (onTap == null) return content;
    return _CosCardTapSurface(radius: radius, onTap: onTap!, child: content);
  }
}

class _CosCardTapSurface extends StatefulWidget {
  const _CosCardTapSurface({
    required this.radius,
    required this.onTap,
    required this.child,
  });

  final BorderRadius radius;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_CosCardTapSurface> createState() => _CosCardTapSurfaceState();
}

class _CosCardTapSurfaceState extends State<_CosCardTapSurface> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedScale(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 110),
      curve: Curves.easeOutCubic,
      scale: _pressed ? 0.985 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: widget.radius,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          child: widget.child,
        ),
      ),
    );
  }
}

class CosReveal extends StatefulWidget {
  const CosReveal({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offset = Offset.zero,
  });

  final Widget child;
  final Duration delay;
  final Offset offset;

  @override
  State<CosReveal> createState() => _CosRevealState();
}

class _CosRevealState extends State<CosReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    final curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _opacity = Tween<double>(begin: 0, end: 1).animate(curve);
    _slide = Tween<Offset>(
      begin: widget.offset,
      end: Offset.zero,
    ).animate(curve);
    Future<void>.delayed(widget.delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context)) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}

class CosScannerOverlay extends StatefulWidget {
  const CosScannerOverlay({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.accentColor,
    this.statusIcon,
    this.statusLabel,
  });

  final IconData icon;
  final String title;
  final String message;
  final Color? accentColor;
  final IconData? statusIcon;
  final String? statusLabel;

  @override
  State<CosScannerOverlay> createState() => _CosScannerOverlayState();
}

class _CosScannerOverlayState extends State<CosScannerOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
    _pulse = CurvedAnimation(parent: _controller, curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final accent = widget.accentColor ?? scheme.secondary;
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          final compact =
              height < 560 || MediaQuery.textScalerOf(context).scale(1) > 1.4;
          final footerHeight = compact ? 104.0 : 184.0;
          final scanSize = math
              .min(
                (width - 48).clamp(0.0, 340.0),
                (height - 72 - footerHeight - 24).clamp(0.0, 340.0),
              )
              .toDouble();
          final top =
              72.0 + math.max(0.0, (height - 72 - footerHeight - scanSize) / 2);
          final bottomCardWidth = (width - 48).clamp(0.0, 440.0);
          final statusLabel = widget.statusLabel;
          return Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _ScannerMaskPainter(
                    Rect.fromLTWH(
                      (width - scanSize) / 2,
                      top,
                      scanSize,
                      scanSize,
                    ),
                  ),
                ),
              ),
              if (statusLabel != null)
                Positioned(
                  left: 24,
                  right: 24,
                  top: 18,
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLowest.withValues(
                          alpha: 0.88,
                        ),
                        borderRadius: BorderRadius.circular(CosUi.radiusLg),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.28),
                        ),
                        boxShadow: [CosUi.softShadow(Colors.black)],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PixelIcon(
                              widget.statusIcon ?? Icons.center_focus_strong,
                              color: accent,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              statusLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(fontWeight: FontWeight.w900),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: (width - scanSize) / 2,
                top: top,
                width: scanSize,
                height: scanSize,
                child: AnimatedBuilder(
                  key: const ValueKey('qr-scan-window'),
                  animation: _pulse,
                  builder: (context, child) {
                    final glow = reduceMotion
                        ? 0.65
                        : 0.44 + _pulse.value * 0.28;
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(CosUi.radiusXl),
                        border: Border.all(
                          color: accent.withValues(alpha: glow),
                          width: 2,
                        ),
                      ),
                      child: child,
                    );
                  },
                  child: Stack(
                    children: [
                      for (final corner in _ScannerCornerAlignment.values)
                        _ScannerCorner(
                          alignment: corner.alignment,
                          color: accent,
                        ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: (width - bottomCardWidth) / 2,
                width: bottomCardWidth,
                bottom: 24,
                child: CosCard(
                  child: Row(
                    children: [
                      CosIconBubble(icon: widget.icon, color: accent),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!compact)
                              CosBadge(
                                label: 'CosCircle 掃描',
                                icon: Icons.center_focus_strong_outlined,
                                color: accent,
                                highlighted: true,
                              ),
                            if (!compact) const SizedBox(height: 8),
                            Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w900),
                            ),
                            if (!compact) const SizedBox(height: 3),
                            if (!compact)
                              Text(
                                widget.message,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ScannerMaskPainter extends CustomPainter {
  const _ScannerMaskPainter(this.window);
  final Rect window;
  @override
  void paint(Canvas canvas, Size size) {
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(
        RRect.fromRectAndRadius(window, const Radius.circular(CosUi.radiusXl)),
      );
    canvas.drawPath(
      mask,
      Paint()..color = Colors.black.withValues(alpha: 0.56),
    );
  }

  @override
  bool shouldRepaint(_ScannerMaskPainter oldDelegate) =>
      oldDelegate.window != window;
}

enum _ScannerCornerAlignment {
  topLeft(Alignment.topLeft),
  topRight(Alignment.topRight),
  bottomLeft(Alignment.bottomLeft),
  bottomRight(Alignment.bottomRight);

  const _ScannerCornerAlignment(this.alignment);

  final Alignment alignment;
}

class _ScannerCorner extends StatelessWidget {
  const _ScannerCorner({required this.alignment, required this.color});

  final Alignment alignment;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: PixelIcon(
          Icons.crop_free_rounded,
          color: color.withValues(alpha: 0.9),
          size: 24,
        ),
      ),
    );
  }
}

class CosGradientPanel extends StatelessWidget {
  const CosGradientPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.icon,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(CosUi.radiusXl),
        color: scheme.secondaryContainer,
        border: Border.all(color: scheme.outlineVariant, width: 2),
        boxShadow: [CosUi.softShadow(scheme.shadow)],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(CosUi.radiusXl),
        child: Stack(
          children: [Padding(padding: padding, child: child)],
        ),
      ),
    );
  }
}

class CosSectionHeader extends StatelessWidget {
  const CosSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            trailing != null &&
            (constraints.maxWidth < 340 ||
                MediaQuery.textScalerOf(context).scale(14) > 18);
        final header = Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (icon != null) ...[
              CosIconBubble(icon: icon!, size: 36),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null && !stacked) ...[
              const SizedBox(width: 10),
              Flexible(child: trailing!),
            ],
          ],
        );
        return stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [header, const SizedBox(height: 8), trailing!],
              )
            : header;
      },
    );
  }
}

class CosInfoTile extends StatelessWidget {
  const CosInfoTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.color,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = color ?? scheme.primary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(CosUi.radiusMd),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.34),
          borderRadius: BorderRadius.circular(CosUi.radiusMd),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CosIconBubble(icon: icon, color: accent, size: 34),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CosMetricTile extends StatelessWidget {
  const CosMetricTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = color ?? scheme.primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(CosUi.radiusMd),
        border: Border.all(color: accent.withValues(alpha: 0.6), width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: [
            PixelIcon(icon, color: accent, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CosBadge extends StatelessWidget {
  const CosBadge({
    super.key,
    required this.label,
    this.icon,
    this.highlighted = false,
    this.filled = false,
    this.color,
  });

  final String label;
  final IconData? icon;
  final bool highlighted;
  final bool filled;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = color ?? (highlighted ? scheme.secondary : scheme.primary);
    final foreground = filled
        ? (accent.computeLuminance() > 0.4 ? AppTheme.ink : Colors.white)
        : scheme.brightness == Brightness.light &&
              accent.computeLuminance() > 0.5
        ? scheme.onTertiaryContainer
        : accent;
    return Container(
      constraints: const BoxConstraints(minHeight: 28),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: filled
            ? accent
            : accent.withValues(alpha: highlighted ? 0.18 : 0.1),
        borderRadius: BorderRadius.circular(CosUi.radiusMd),
        border: Border.all(color: accent.withValues(alpha: 0.7), width: 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            PixelIcon(icon!, size: 14, color: foreground),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: highlighted || filled
                    ? foreground
                    : scheme.onSurfaceVariant,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CosChoicePill extends StatefulWidget {
  const CosChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.color,
    this.enabled = true,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? color;
  final bool enabled;

  @override
  State<CosChoicePill> createState() => _CosChoicePillState();
}

class _CosChoicePillState extends State<CosChoicePill> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final accent = widget.color ?? scheme.primary;
    final enabled = widget.enabled;
    return AnimatedScale(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 110),
      curve: Curves.easeOutCubic,
      scale: _pressed ? 0.97 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(CosUi.radiusMd),
          onTap: enabled ? widget.onTap : null,
          onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
          onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
          onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
          child: AnimatedContainer(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 170),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: widget.selected
                  ? accent.withValues(alpha: 0.14)
                  : scheme.surfaceContainerHighest.withValues(alpha: 0.38),
              borderRadius: BorderRadius.circular(CosUi.radiusMd),
              border: Border.all(
                color: widget.selected ? accent : scheme.outlineVariant,
                width: 2,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PixelIcon(
                  widget.selected
                      ? Icons.check_circle_outline
                      : (widget.icon ?? Icons.radio_button_unchecked),
                  size: 16,
                  color: enabled
                      ? (widget.selected ? accent : scheme.onSurfaceVariant)
                      : scheme.onSurfaceVariant.withValues(alpha: 0.5),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    widget.label,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: enabled
                          ? (widget.selected ? accent : scheme.onSurface)
                          : scheme.onSurfaceVariant.withValues(alpha: 0.6),
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CosLoadingPulse extends StatefulWidget {
  const CosLoadingPulse({
    super.key,
    this.color,
    this.size = 22,
    this.dotCount = 3,
  });

  final Color? color;
  final double size;
  final int dotCount;

  @override
  State<CosLoadingPulse> createState() => _CosLoadingPulseState();
}

class _CosLoadingPulseState extends State<CosLoadingPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 920),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final accent = widget.color ?? scheme.primary;
    final count = widget.dotCount.clamp(2, 5);
    final dotSize = widget.size * 0.22;

    if (reduceMotion) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(CosUi.radiusSm),
            ),
            child: SizedBox.square(dimension: dotSize),
          ),
        ),
      );
    }

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var index = 0; index < count; index += 1) ...[
                Transform.translate(
                  offset: Offset(
                    0,
                    -math.sin((_controller.value * math.pi * 2) + index) *
                        widget.size *
                        0.08,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: accent.withValues(
                        alpha: 0.36 + (index + 1) / count * 0.46,
                      ),
                      borderRadius: BorderRadius.circular(CosUi.radiusSm),
                    ),
                    child: SizedBox.square(dimension: dotSize),
                  ),
                ),
                if (index != count - 1) SizedBox(width: dotSize * 0.62),
              ],
            ],
          );
        },
      ),
    );
  }
}

class CosSafetyConfirmDialog extends StatelessWidget {
  const CosSafetyConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    required this.actionLabel,
    this.icon = Icons.shield_outlined,
    this.cancelLabel = '返回',
    this.destructive = false,
  });

  final String title;
  final String message;
  final String actionLabel;
  final IconData icon;
  final String cancelLabel;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = destructive ? scheme.error : scheme.primary;
    return Dialog(
      insetPadding: const EdgeInsets.all(22),
      child: CosGradientPanel(
        icon: icon,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CosIconBubble(icon: icon, color: accent, size: 52),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                      height: 1.08,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(message, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text(cancelLabel),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    style: destructive
                        ? FilledButton.styleFrom(
                            backgroundColor: scheme.error,
                            foregroundColor: scheme.onError,
                          )
                        : null,
                    onPressed: () => Navigator.of(context).pop(true),
                    icon: PixelIcon(icon),
                    label: Text(actionLabel),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class CosIconBubble extends StatelessWidget {
  const CosIconBubble({
    super.key,
    required this.icon,
    this.color,
    this.size = 42,
  });

  final IconData icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = color ?? scheme.primary;
    final lightAccent =
        ThemeData.estimateBrightnessForColor(accent) == Brightness.light;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: lightAccent ? accent : accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(CosUi.radiusMd),
        border: Border.all(color: accent, width: 2),
      ),
      child: PixelIcon(
        icon,
        color: lightAccent ? AppTheme.ink : accent,
        size: size * 0.52,
      ),
    );
  }
}

class CosAvatarStack extends StatelessWidget {
  const CosAvatarStack({
    super.key,
    required this.avatars,
    this.names = const [],
    this.maxVisible = 8,
    this.radius = 13,
  });

  final List<ImageProvider?> avatars;
  final List<String> names;
  final int maxVisible;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final visible = avatars.take(maxVisible).toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final step = radius * 1.55;
    return SizedBox(
      height: radius * 2 + 4,
      width: radius * 2 + math.max(0, visible.length - 1) * step + 4,
      child: Stack(
        children: [
          for (final entry in visible.indexed)
            Positioned(
              left: entry.$1 * step,
              child: Tooltip(
                message: entry.$1 < names.length ? names[entry.$1] : '',
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(CosUi.radiusMd),
                  ),
                  child: MimiAvatar(
                    image: entry.$2,
                    radius: radius,
                    label: entry.$1 < names.length ? names[entry.$1] : null,
                    backgroundColor: scheme.surfaceContainerHigh,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
