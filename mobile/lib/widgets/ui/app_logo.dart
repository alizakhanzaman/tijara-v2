import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_typography.dart';
import '../brand/tijara_mark.dart';

/// Urdu name shown under the wordmark. Single constant so the spelling can be
/// switched in one place (the brief wrote تجارہ; the common spelling of the
/// word is تجارت).
const kTijaraUrdu = 'تجارہ';

/// How the logo is composed.
enum AppLogoVariant {
  /// The Tarazu-T mark only.
  mark,

  /// The "tijara" wordmark only.
  wordmark,

  /// Mark beside the wordmark (headers).
  horizontal,

  /// Mark above the wordmark (+ optional Urdu): splash, welcome, auth.
  stacked,
}

/// The Tijara logo (Tarazu-T mark + Fraunces "tijara" wordmark).
///
/// [onDark] switches to bone ink with a soft vermillion bubble, for green or
/// dark backgrounds. By default it follows the theme: bottle green on bone in
/// light mode, bone on the dark ground in dark mode.
class AppLogo extends StatelessWidget {
  const AppLogo({
    super.key,
    this.size = 56,
    this.showWordmark = false,
    this.variant,
    this.onDark,
    this.showUrdu = false,
  });

  /// Height of the mark in logical pixels (the wordmark scales with it).
  final double size;

  /// Legacy flag: true = [AppLogoVariant.horizontal], false = mark only.
  final bool showWordmark;
  final AppLogoVariant? variant;

  /// Force the on-dark (bone) treatment; null = follow the theme.
  final bool? onDark;
  final bool showUrdu;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = onDark ?? c.isDark;
    final ink = dark ? AppColors.neutral50 : c.brand;
    final accent = dark ? AppColors.accent300 : AppColors.accent600;
    final v =
        variant ??
        (showWordmark ? AppLogoVariant.horizontal : AppLogoVariant.mark);

    final mark = TijaraMark(size: size, color: ink, accent: accent);
    Widget word(double fontSize) => Text(
      'tijara',
      style: AppTypography.display(
        fontSize,
        color: ink,
      ).copyWith(letterSpacing: fontSize * 0.02, height: 1),
    );
    final urdu = Text(
      kTijaraUrdu,
      textDirection: TextDirection.rtl,
      style: TextStyle(
        fontSize: size * 0.24,
        height: 1.6,
        color: ink.withValues(alpha: 0.85),
      ),
    );

    switch (v) {
      case AppLogoVariant.mark:
        return mark;
      case AppLogoVariant.wordmark:
        return word(size * 0.6);
      case AppLogoVariant.horizontal:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            mark,
            SizedBox(width: size * 0.22),
            Flexible(child: word(size * 0.62)),
          ],
        );
      case AppLogoVariant.stacked:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            mark,
            SizedBox(height: size * 0.12),
            word(size * 0.62),
            if (showUrdu) urdu,
          ],
        );
    }
  }
}
