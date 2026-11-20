import 'package:flutter/widgets.dart';


/// Tijara design system — spacing, radius, elevation and motion tokens.
///
/// Spacing is an 8pt scale (with a 4pt half-step for tight cases). Reference
/// these constants instead of magic numbers so rhythm stays consistent across
/// every screen.
class AppSpacing {
  AppSpacing._();

  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;

  /// Standard screen edge padding.
  static const EdgeInsets screen = EdgeInsets.all(lg);
  static const EdgeInsets screenH = EdgeInsets.symmetric(horizontal: lg);
  static const EdgeInsets card = EdgeInsets.all(lg);
}

/// Corner-radius scale. Cards use [lg], inputs/buttons [md], sheets [xl]
/// (top corners), badges/chips [pill].
class AppRadius {
  AppRadius._();

  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double pill = 999;

  static const Radius rSm = Radius.circular(sm);
  static const Radius rMd = Radius.circular(md);
  static const Radius rLg = Radius.circular(lg);
  static const Radius rXl = Radius.circular(xl);

  static const BorderRadius smAll = BorderRadius.all(rSm);
  static const BorderRadius mdAll = BorderRadius.all(rMd);
  static const BorderRadius lgAll = BorderRadius.all(rLg);
  static const BorderRadius xlAll = BorderRadius.all(rXl);
  static const BorderRadius pillAll = BorderRadius.all(Radius.circular(pill));

  /// Sheet: rounded top corners only.
  static const BorderRadius sheetTop = BorderRadius.only(
    topLeft: rXl,
    topRight: rXl,
  );
}

/// Soft, layered shadows — light-touch depth rather than heavy Material
/// elevation. level1 = cards, level2 = raised/hover, level3 = sheets/modals.
/// Tinted WARM (an umber, like shade on a ledger page), never grey/black.
class AppElevation {
  AppElevation._();

  static const Color _warm = Color(0xFF5A4326);

  static List<BoxShadow> get level1 => [
    BoxShadow(
      color: _warm.withValues(alpha: 0.08),
      blurRadius: 18,
      offset: const Offset(0, 6),
    ),
    BoxShadow(
      color: _warm.withValues(alpha: 0.04),
      blurRadius: 2,
      offset: const Offset(0, 1),
    ),
  ];

  static List<BoxShadow> get level2 => [
    BoxShadow(
      color: _warm.withValues(alpha: 0.12),
      blurRadius: 18,
      offset: const Offset(0, 6),
    ),
  ];

  static List<BoxShadow> get level3 => [
    BoxShadow(
      color: _warm.withValues(alpha: 0.18),
      blurRadius: 32,
      offset: const Offset(0, 12),
    ),
  ];
}

/// Motion tokens. Micro-interactions live in the 150–320ms band and use an
/// ease-out curve so they feel fast and settle cleanly. Respect the platform
/// "reduce motion" setting at call sites for non-essential animation.
class AppMotion {
  AppMotion._();

  static const Duration fast = Duration(milliseconds: 150); // press feedback
  static const Duration base = Duration(milliseconds: 220); // toasts, fades
  static const Duration medium = Duration(milliseconds: 260); // list entrance
  static const Duration slow = Duration(
    milliseconds: 320,
  ); // screen transitions
  static const Duration chart = Duration(milliseconds: 600); // chart reveal
  static const Duration shimmer = Duration(milliseconds: 1200); // skeleton loop

  static const Curve standard = Curves.easeOutCubic;
  static const Curve emphasized = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve enter = Curves.easeOut;
  static const Curve exit = Curves.easeIn;

  /// Per-item delay for staggered list entrances.
  static const Duration listStagger = Duration(milliseconds: 30);
  static const double pressScale = 0.97;
}
