import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';

/// A circle that pops in and a checkmark that draws itself, for a brief,
/// satisfying "done" confirmation. Use inline, or via [showSuccessCheck] for a
/// transient centered overlay. Honors "reduce motion" (renders a static check).
class SuccessCheck extends StatefulWidget {
  const SuccessCheck({super.key, this.size = 64, this.color, this.onComplete});

  final double size;
  final Color? color;
  final VoidCallback? onComplete;

  @override
  State<SuccessCheck> createState() => _SuccessCheckState();
}

class _SuccessCheckState extends State<SuccessCheck>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 640),
  );

  late final Animation<double> _circle = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.0, 0.45, curve: Curves.easeOutBack),
  );
  late final Animation<double> _check = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.35, 1.0, curve: Curves.easeOutCubic),
  );

  @override
  void initState() {
    super.initState();
    if (widget.onComplete != null) {
      _c.addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onComplete!();
      });
    }
    final reduceMotion = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;
    if (reduceMotion) {
      _c.value = 1;
      widget.onComplete?.call();
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? context.colors.success;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _CheckPainter(
            circleT: _circle.value,
            checkT: _check.value,
            color: color,
          ),
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter({
    required this.circleT,
    required this.checkT,
    required this.color,
  });
  final double circleT;
  final double checkT;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;

    // Filled disc that scales in.
    final disc = Paint()..color = color.withValues(alpha: 0.14);
    canvas.drawCircle(center, radius * circleT, disc);

    // Ring.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.055
      ..strokeCap = StrokeCap.round
      ..color = color;
    if (circleT > 0) {
      canvas.drawCircle(center, radius * 0.92 * circleT, ring);
    }

    // The tick — two segments drawn progressively.
    if (checkT <= 0) return;
    final p1 = Offset(size.width * 0.30, size.height * 0.52);
    final p2 = Offset(size.width * 0.44, size.height * 0.66);
    final p3 = Offset(size.width * 0.72, size.height * 0.36);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.075
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;

    final path = Path()..moveTo(p1.dx, p1.dy);
    final firstLen = (p2 - p1).distance;
    final secondLen = (p3 - p2).distance;
    final total = firstLen + secondLen;
    final drawn = total * checkT;
    if (drawn <= firstLen) {
      final f = drawn / firstLen;
      path.lineTo(p1.dx + (p2.dx - p1.dx) * f, p1.dy + (p2.dy - p1.dy) * f);
    } else {
      path.lineTo(p2.dx, p2.dy);
      final f = ((drawn - firstLen) / secondLen).clamp(0.0, 1.0);
      path.lineTo(p2.dx + (p3.dx - p2.dx) * f, p2.dy + (p3.dy - p2.dy) * f);
    }
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(covariant _CheckPainter old) =>
      old.circleT != circleT || old.checkT != checkT || old.color != color;
}

/// Briefly shows a centered success card (checkmark + optional [message]) as a
/// non-blocking overlay, then fades it out. Use at the most meaningful success
/// moments (order confirmed, content saved, bundle approved, promotion applied).
void showSuccessCheck(BuildContext context, {String? message}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _SuccessOverlay(
      message: message,
      onDismiss: () {
        if (entry.mounted) entry.remove();
      },
    ),
  );
  overlay.insert(entry);
}

class _SuccessOverlay extends StatefulWidget {
  const _SuccessOverlay({this.message, required this.onDismiss});
  final String? message;
  final VoidCallback onDismiss;

  @override
  State<_SuccessOverlay> createState() => _SuccessOverlayState();
}

class _SuccessOverlayState extends State<_SuccessOverlay> {
  double _opacity = 1;

  void _scheduleFade() {
    Future.delayed(const Duration(milliseconds: 950), () {
      if (mounted) setState(() => _opacity = 0);
    });
  }

  @override
  void initState() {
    super.initState();
    _scheduleFade();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return IgnorePointer(
      child: Center(
        child: AnimatedOpacity(
          opacity: _opacity,
          duration: AppMotion.base,
          onEnd: () {
            if (_opacity == 0) widget.onDismiss();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.xl,
            ),
            constraints: const BoxConstraints(minWidth: 132, maxWidth: 260),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: AppRadius.xlAll,
              boxShadow: AppElevation.level3,
              border: Border.all(color: c.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SuccessCheck(size: 64),
                if (widget.message != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    widget.message!,
                    textAlign: TextAlign.center,
                    style: AppTypography.titleSmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
