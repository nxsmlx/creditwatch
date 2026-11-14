import 'package:flutter/material.dart';

import 'app_theme.dart';

/// CREDITWATCH panel: raised surface, hairline border, corner ticks top-left
/// and bottom-right (drawn once in [CustomPaint], not stacked Containers).
class PulsePanel extends StatelessWidget {
  const PulsePanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.only(top: 14),
    this.color,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color ?? AppTheme.raised, AppTheme.surface],
        ),
        border: Border.all(color: AppTheme.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
    return CustomPaint(
      foregroundPainter: _CornerTicks(color ?? AppTheme.accent),
      child: onTap == null
          ? content
          : InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              child: content,
            ),
    );
  }
}

class _CornerTicks extends CustomPainter {
  const _CornerTicks(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: .4)
      ..strokeWidth = 1;
    const len = 10.0;
    canvas
      ..drawLine(Offset.zero, const Offset(len, 0), paint)
      ..drawLine(Offset.zero, const Offset(0, len), paint)
      ..drawLine(
        Offset(size.width, size.height),
        Offset(size.width - len, size.height),
        paint,
      )
      ..drawLine(
        Offset(size.width, size.height),
        Offset(size.width, size.height - len),
        paint,
      );
  }

  @override
  bool shouldRepaint(_CornerTicks old) => old.color != color;
}

/// Uppercase section header: accent bar + tracked label + right-aligned meta.
class PanelHeading extends StatelessWidget {
  const PanelHeading(this.label, {super.key, this.trailing});

  final String label;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        Container(
          width: 3,
          height: 11,
          decoration: BoxDecoration(
            color: AppTheme.accent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label.toUpperCase(),
            style: const TextStyle(
              fontSize: 10,
              letterSpacing: .22,
              color: AppTheme.muted,
            ),
          ),
        ),
        if (trailing != null)
          Text(
            trailing!.toUpperCase(),
            style: const TextStyle(
              fontSize: 9,
              letterSpacing: .14,
              color: AppTheme.dim,
            ),
          ),
      ],
    ),
  );
}

/// Faint engineering grid behind the dashboard content.
class EngineeringGrid extends StatelessWidget {
  const EngineeringGrid({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(foregroundPainter: _GridPainter(), child: child);
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTheme.accent.withValues(alpha: .035)
      ..strokeWidth = 1;
    const step = 28.0;
    // Fade out downwards by only painting the top 40% of the viewport.
    final maxY = size.height * .4;
    for (var x = 0.0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, maxY), paint);
    }
    for (var y = 0.0; y < maxY; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => false;
}

/// Meter with 10% tick divisions, matching the reference HTML.
class TickedMeter extends StatelessWidget {
  const TickedMeter({
    super.key,
    required this.value,
    required this.color,
    this.height = 12,
    this.showTicks = true,
  });

  final double? value;
  final Color color;
  final double height;
  final bool showTicks;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: const Color(0xFF0A120E),
      border: Border.all(color: AppTheme.border),
      borderRadius: BorderRadius.circular(999),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) => Stack(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: AnimatedFractionallySizedBox(
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              widthFactor: (value ?? 0).clamp(0.0, 1.0),
              child: Container(
                decoration: BoxDecoration(
                  gradient: color == AppTheme.accent
                      ? const LinearGradient(
                          colors: [AppTheme.accentDeep, AppTheme.accent],
                        )
                      : null,
                  color: color == AppTheme.accent ? null : color,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
          if (showTicks)
            Positioned.fill(
              child: Row(
                children: List.generate(
                  10,
                  (i) => Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        border: i == 9
                            ? null
                            : const Border(
                                right: BorderSide(
                                  color: AppTheme.background,
                                  width: 1,
                                ),
                              ),
                      ),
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

class AnimatedFractionallySizedBox extends StatelessWidget {
  const AnimatedFractionallySizedBox({
    super.key,
    required this.widthFactor,
    required this.child,
    required this.duration,
    required this.curve,
  });

  final double widthFactor;
  final Widget child;
  final Duration duration;
  final Curve curve;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: 0, end: widthFactor),
    duration: duration,
    curve: curve,
    builder: (context, value, _) =>
        FractionallySizedBox(widthFactor: value, child: child),
  );
}

/// Small uppercase badge (API / FREE / WEB, LIVE, etc).
class TerminalChip extends StatelessWidget {
  const TerminalChip(
    this.label, {
    super.key,
    this.color = AppTheme.muted,
    this.dot = false,
  });

  final String label;
  final Color color;
  final bool dot;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: dot ? color.withValues(alpha: .12) : AppTheme.surface,
      border: Border.all(color: color.withValues(alpha: .35)),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dot) ...[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
        ],
        Text(
          label.toUpperCase(),
          style: TextStyle(fontSize: 9, letterSpacing: .12, color: color),
        ),
      ],
    ),
  );
}
