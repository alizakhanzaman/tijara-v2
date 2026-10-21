import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../theme/app_dimens.dart';

/// Progressively reveals a line's [spots] left-to-right for a one-shot chart
/// "draw-in". PURE PRESENTATION — given the full [spots] and a progress [t]
/// (0→1) plus the chart's global x-range ([minX]/[maxX]), it returns the subset
/// of spots up to the animated frontier (with an interpolated tip), so the line
/// appears to draw itself. The caller's underlying data is never modified.
///
/// Pass the CHART-WIDE [minX]/[maxX] (not each series' own range) so a
/// multi-series chart (e.g. history + forecast) sweeps as one continuous line:
/// a series returns `[]` until the frontier reaches it, then draws in.
///
/// Returns the full [spots] unchanged when `t >= 1`, when there are fewer than
/// two points, or when the range is degenerate.
List<FlSpot> revealLineSpots(
  List<FlSpot> spots,
  double t, {
  required double minX,
  required double maxX,
}) {
  if (t >= 1.0 || spots.length < 2 || maxX <= minX) return spots;
  final frontier = minX + (maxX - minX) * t;
  if (frontier < spots.first.x) return const <FlSpot>[];
  if (frontier >= spots.last.x) return spots;

  final out = <FlSpot>[];
  for (var i = 0; i < spots.length; i++) {
    final s = spots[i];
    if (s.x <= frontier) {
      out.add(s);
    } else {
      // Interpolate a tip so the line grows smoothly between data points.
      final prev = spots[i - 1];
      final span = s.x - prev.x;
      final f = span <= 0 ? 0.0 : ((frontier - prev.x) / span).clamp(0.0, 1.0);
      out.add(FlSpot(frontier, prev.y + (s.y - prev.y) * f));
      break;
    }
  }
  return out;
}

/// Drives a one-shot "draw-in" reveal for an fl_chart line chart, on FIRST paint
/// only. Wrap the chart and use the eased progress `t` (0→1) it passes to
/// [builder] together with [revealLineSpots] to grow the line in.
///
/// * Timing is [AppMotion.chart] (the chart-reveal token) with the
///   [AppMotion.standard] curve — consistent with the rest of the app.
/// * **Initial reveal only** — the controller runs once from
///   [didChangeDependencies] (the same lifecycle the [Entrance] primitive uses),
///   so parent rebuilds / scrolling / tab switches never re-trigger it.
/// * **Reduce-motion aware** — when animations are disabled it jumps straight to
///   `t = 1` (full chart, no draw-in).
///
/// While revealing (`t < 1`) the [builder] should give the `LineChart` a
/// `duration: Duration.zero` so fl_chart renders the per-frame spots verbatim
/// instead of tweening between them; restore [AppMotion.chart] once `t == 1` so
/// later data changes (e.g. a day/week toggle) still animate normally.
class ChartReveal extends StatefulWidget {
  const ChartReveal({super.key, required this.builder, this.duration});

  /// Builds the chart for the current eased progress `t` (0 → 1).
  final Widget Function(BuildContext context, double t) builder;

  /// Reveal duration; defaults to [AppMotion.chart] (≈600ms).
  final Duration? duration;

  @override
  State<ChartReveal> createState() => _ChartRevealState();
}

class _ChartRevealState extends State<ChartReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration ?? AppMotion.chart,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _c.value = 1;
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
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) =>
          widget.builder(context, AppMotion.standard.transform(_c.value)),
    );
  }
}
