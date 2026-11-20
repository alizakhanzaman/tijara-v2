import 'package:flutter/material.dart';

/// The Tijara mark ("Tarazu-T"): the crossbar of a T is the beam of a balance
/// scale (tarazu, fair trade). The left pan is a classic bowl, the right pan a
/// chat bubble: the AI agent, and the mark's ONE accent.
///
/// Drawn in code on the 64-unit grid used by `assets/brand/logo_mark.svg` and
/// `tool/brand/generate_icons.py`, so it is crisp at any size and recolours
/// for light, dark and on-green placements.
class TijaraMark extends StatelessWidget {
  const TijaraMark({
    super.key,
    this.size = 48,
    required this.color,
    this.accent,
  });

  final double size;

  /// Body colour (bottle green on bone, bone on green).
  final Color color;

  /// Chat-bubble colour. Defaults to [color] (single-colour mark).
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Tijara',
      image: true,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _MarkPainter(color: color, accent: accent ?? color),
        ),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter({required this.color, required this.accent});

  final Color color;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 64;
    canvas.save();
    canvas.scale(s);
    final fill = Paint()..color = color;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;

    RRect rr(double x, double y, double w, double h, double r) =>
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r));

    canvas.drawCircle(const Offset(32, 8), 3.5, fill); // finial
    canvas.drawRRect(rr(7, 12, 50, 6, 3), fill); // beam
    canvas.drawRRect(rr(28.5, 15, 7, 36, 2), fill); // stem
    canvas.drawRRect(rr(19, 49, 26, 6, 3), fill); // base

    // Strings.
    for (final l in const [
      [12.0, 18.0, 6.0, 34.0],
      [12.0, 18.0, 18.0, 34.0],
      [52.0, 18.0, 46.0, 31.0],
      [52.0, 18.0, 58.0, 31.0],
    ]) {
      canvas.drawLine(Offset(l[0], l[1]), Offset(l[2], l[3]), stroke);
    }

    // Left pan: lower half-disc.
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(12, 34), radius: 8),
      0,
      3.14159265,
      true,
      fill,
    );

    // Right pan: chat bubble with a tail.
    final bubble = Path()
      ..addRRect(rr(44, 31, 16, 11, 4))
      ..moveTo(48, 41)
      ..lineTo(46.5, 46)
      ..lineTo(52, 41.5)
      ..close();
    canvas.drawPath(bubble, Paint()..color = accent);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.color != color || old.accent != accent;
}
