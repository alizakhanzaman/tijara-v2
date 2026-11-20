import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../theme/app_colors_x.dart';

/// "Modern Bazaar" decor — the reusable motif widgets, so the jaali lattice,
/// awning edge, line art and ledger grain are used consistently rather than
/// ad hoc. All of them are static paint (no animation, no saveLayer) and are
/// wrapped in a RepaintBoundary so scrolling never repaints them.

// ── Jaali ──────────────────────────────────────────────────────────────────

/// A Mughal eight-point jaali lattice painted over [child]'s background —
/// use it on green hero areas at 4–8% opacity (MOYA's leaf line-art, our way).
class JaaliBackground extends StatelessWidget {
  const JaaliBackground({
    super.key,
    required this.color,
    this.child,
    this.patternColor,
    this.opacity = 0.08,
    this.cell = 44,
    this.borderRadius,
  });

  /// The fill under the pattern (usually the brand green).
  final Color color;
  final Widget? child;

  /// Line colour of the lattice; defaults to bone.
  final Color? patternColor;
  final double opacity;
  final double cell;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final line = (patternColor ?? const Color(0xFFF5F0E6)).withValues(
      alpha: opacity,
    );
    Widget box = DecoratedBox(
      decoration: BoxDecoration(color: color, borderRadius: borderRadius),
      child: CustomPaint(painter: _JaaliPainter(line, cell), child: child),
    );
    if (borderRadius != null) {
      box = ClipRRect(borderRadius: borderRadius!, child: box);
    }
    return RepaintBoundary(child: box);
  }
}

class _JaaliPainter extends CustomPainter {
  _JaaliPainter(this.color, this.cell);
  final Color color;
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    final half = cell * 0.18;
    final r = half * math.sqrt2;
    final path = Path();
    for (double x = 0; x < size.width + cell; x += cell) {
      for (double y = 0; y < size.height + cell; y += cell) {
        final cx = x + cell / 2, cy = y + cell / 2;
        path
          ..addRect(
            Rect.fromCenter(
              center: Offset(cx, cy),
              width: half * 2,
              height: half * 2,
            ),
          )
          ..moveTo(cx, cy - r)
          ..lineTo(cx + r, cy)
          ..lineTo(cx, cy + r)
          ..lineTo(cx - r, cy)
          ..close()
          ..moveTo(cx, cy - r)
          ..lineTo(cx, y)
          ..moveTo(cx, cy + r)
          ..lineTo(cx, y + cell)
          ..moveTo(cx - r, cy)
          ..lineTo(x, cy)
          ..moveTo(cx + r, cy)
          ..lineTo(x + cell, cy);
      }
    }
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(_JaaliPainter old) =>
      old.color != color || old.cell != cell;
}

// ── Awning edge ────────────────────────────────────────────────────────────

/// A shop-awning scalloped edge: a row of half-circles in [color] hanging
/// down from the top. Place it directly under a hero of the same colour so the
/// hero ends in an awning instead of a straight line.
class AwningEdge extends StatelessWidget {
  const AwningEdge({
    super.key,
    required this.color,
    this.height = 14,
    this.scallopWidth = 28,
  });

  final Color color;
  final double height;

  /// Target width of one scallop; the count is fitted to the available width.
  final double scallopWidth;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _AwningPainter(color, scallopWidth)),
    ),
  );
}

class _AwningPainter extends CustomPainter {
  _AwningPainter(this.color, this.target);
  final Color color;
  final double target;

  @override
  void paint(Canvas canvas, Size size) {
    final n = math.max(1, (size.width / target).round());
    final w = size.width / n;
    final band = size.height * 0.18; // a thin solid band before the scallops
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, band);
    for (var i = n - 1; i >= 0; i--) {
      final x0 = i * w;
      path.arcToPoint(
        Offset(x0, band),
        radius: Radius.elliptical(w / 2, size.height - band),
        clockwise: true,
      );
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_AwningPainter old) =>
      old.color != color || old.target != target;
}

// ── Line art ───────────────────────────────────────────────────────────────

/// The brand line-art set (assets/brand/*.svg). Single stroke weight, tinted
/// with [color] (bottle green on bone by default, bone on green heroes); the
/// tiny vermillion spark is part of the artwork.
enum BrandArtKind {
  shopfront('shopfront'),
  bagParcel('bag_parcel'),
  aiChat('ai_chat'),
  chart('chart'),
  crate('crate'),
  parcel('parcel'),
  ledger('ledger'),
  sprig('sprig');

  const BrandArtKind(this.file);
  final String file;
  String get asset => 'assets/brand/$file.svg';
}

class BrandArt extends StatelessWidget {
  const BrandArt(
    this.kind, {
    super.key,
    this.width,
    this.height,
    this.color,
    this.semanticLabel,
  });

  final BrandArtKind kind;
  final double? width;
  final double? height;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      kind.asset,
      width: width,
      height: height,
      theme: SvgTheme(currentColor: color ?? context.colors.brand),
      semanticsLabel: semanticLabel,
      excludeFromSemantics: semanticLabel == null,
    );
  }
}

// ── Ledger grain ───────────────────────────────────────────────────────────

/// A barely-there paper grain (the khata/ledger page) over [child]. Static,
/// seeded noise behind a RepaintBoundary, so it costs one paint. Use it on
/// brand surfaces (auth, welcome), NOT behind every scaffold: a full-screen
/// translucent layer behind scrolling lists was a measured perf regression.
class PaperGrain extends StatelessWidget {
  const PaperGrain({super.key, required this.child, this.opacity = 0.05});

  final Widget child;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final ink = context.colors.isDark
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF5A4A2A);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _GrainPainter(ink.withValues(alpha: opacity)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _GrainPainter extends CustomPainter {
  _GrainPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(7); // fixed seed → identical grain every paint
    final count = (size.width * size.height / 90).clamp(0, 12000).toInt();
    final pts = <Offset>[
      for (var i = 0; i < count; i++)
        Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height),
    ];
    canvas.drawPoints(
      PointMode.points,
      pts,
      Paint()
        ..color = color
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_GrainPainter old) => old.color != color;
}

/// Soft translucent circles floating in a hero (the ice-cream reference's
/// depth trick). Purely decorative.
class FloatingCircle extends StatelessWidget {
  const FloatingCircle({super.key, required this.size, this.opacity = 0.08});
  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFFF5F0E6).withValues(alpha: opacity),
      ),
    ),
  );
}
