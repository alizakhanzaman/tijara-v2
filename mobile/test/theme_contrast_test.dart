// WCAG contrast check for the Tijara palette (bottle green · bone · vermillion).
//
// Body text must reach 4.5:1 and large text / icons / UI fills 3:1 against the
// colour they sit on, in BOTH light and dark themes. Run:
//   flutter test test/theme_contrast_test.dart
// The printed table is the record of the current values.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tijara_mobile/theme/app_colors_x.dart';
import 'package:tijara_mobile/theme/app_theme.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

const _text = 4.5; // normal-size body text
const _large = 3.0; // large text, icons, non-text UI

class _Pair {
  const _Pair(this.name, this.fg, this.bg, this.min);
  final String name;
  final Color fg, bg;
  final double min;
}

List<_Pair> _pairs(AppColorsX c) => [
  _Pair('textPrimary / background', c.textPrimary, c.background, _text),
  _Pair('textPrimary / surface', c.textPrimary, c.surface, _text),
  _Pair('textSecondary / background', c.textSecondary, c.background, _text),
  _Pair('textSecondary / surface', c.textSecondary, c.surface, _text),
  _Pair('textTertiary / surface (captions)', c.textTertiary, c.surface, _text),
  _Pair('textTertiary / background', c.textTertiary, c.background, _text),
  _Pair('brand / background (links, labels)', c.brand, c.background, _text),
  _Pair('brand / surface', c.brand, c.surface, _text),
  _Pair('onBrand / brand (primary button)', c.onBrand, c.brand, _text),
  _Pair('appBarFg / appBarBg', AppTheme.appBarFg(c), AppTheme.appBarBg(c), _text),
  _Pair('nav label (selected) / nav bar', AppTheme.navInk, AppTheme.navBg(c), _text),
  _Pair('nav label (unselected 72%) / nav bar', Color.alphaBlend(AppTheme.navInk.withValues(alpha: .72), AppTheme.navBg(c)), AppTheme.navBg(c), _text),
  _Pair('onBrandSurface / brandSurface', c.onBrandSurface, c.brandSurface, _text),
  _Pair('onAccent / accent (accent button)', c.onAccent, c.accent, _text),
  _Pair('accent / background (highlight)', c.accent, c.background, _large),
  _Pair('onAccentSurface / accentSurface', c.onAccentSurface, c.accentSurface, _text),
  _Pair('danger / background', c.danger, c.background, _text),
  _Pair('danger / surface', c.danger, c.surface, _text),
  _Pair('onDangerSurface / dangerSurface', c.onDangerSurface, c.dangerSurface, _text),
  _Pair('warning / background', c.warning, c.background, _text),
  _Pair('onWarningSurface / warningSurface', c.onWarningSurface, c.warningSurface, _text),
  _Pair('success / background', c.success, c.background, _text),
  _Pair('onSuccessSurface / successSurface', c.onSuccessSurface, c.successSurface, _text),
  _Pair('info / background', c.info, c.background, _text),
  _Pair('onInfoSurface / infoSurface', c.onInfoSurface, c.infoSurface, _text),
  _Pair('onColor(danger) / danger (snack, swipe)', AppColorsX.onColor(c.danger), c.danger, _text),
  _Pair('onColor(success) / success', AppColorsX.onColor(c.success), c.success, _text),
  _Pair('borderStrong / surface (input outline)', c.borderStrong, c.surface, 1.3),
  _Pair('chartPrimary / surface', c.chartPrimary, c.surface, _large),
  _Pair('chartHighlight / surface', c.chartHighlight, c.surface, _large),
];

void main() {
  for (final entry in {
    'light': AppColorsX.light,
    'dark': AppColorsX.dark,
  }.entries) {
    test('palette contrast — ${entry.key}', () {
      final failures = <String>[];
      final buf = StringBuffer('\n${entry.key.toUpperCase()} theme\n');
      for (final p in _pairs(entry.value)) {
        final r = contrast(p.fg, p.bg);
        final ok = r >= p.min;
        buf.writeln(
          '  ${ok ? 'PASS' : 'FAIL'}  ${r.toStringAsFixed(2).padLeft(5)}:1'
          '  (min ${p.min})  ${p.name}',
        );
        if (!ok) failures.add('${p.name}: ${r.toStringAsFixed(2)}');
      }
      // ignore: avoid_print
      print(buf);
      expect(failures, isEmpty, reason: failures.join('\n'));
    });
  }

  test('error is clearly distinct from the vermillion accent', () {
    // Hue distance keeps "error" from reading as "highlight".
    final e = HSLColor.fromColor(AppColorsX.light.danger);
    final a = HSLColor.fromColor(AppColorsX.light.accent);
    var d = (e.hue - a.hue).abs();
    if (d > 180) d = 360 - d;
    expect(d, greaterThan(10));
  });
}
