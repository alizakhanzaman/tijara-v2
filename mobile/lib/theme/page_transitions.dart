import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'app_dimens.dart';

/// App-wide screen transition patterns, applied by navigation *type* (not
/// per-screen) via go_router's [CustomTransitionPage].
///
/// Three patterns:
///  - [drillDownPage] — list → detail / secondary push: a short slide-in from
///    the right + fade, with the outgoing screen easing back a touch (parallax).
///    Its reverse is the natural back transition.
///  - [modalPage] — "create"/entry flows (new product, new bundle, manual
///    order…): a slide-up from the bottom + fade + subtle scale, so the screen
///    reads as a modal rising over the current one.
///  - [fadePage] — auth/root swaps where a directional slide would be wrong.
///
/// All sit in the 220–320ms band with premium easing (easeOutCubic in,
/// easeInCubic out), and collapse to no-op transitions under "reduce motion".
class AppTransitions {
  AppTransitions._();

  static const _forwardCurve = Curves.easeOutCubic;
  static const _reverseCurve = Curves.easeInCubic;

  static bool _reduce(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// list → detail, and secondary pushes over the shell.
  static CustomTransitionPage<T> drillDown<T>(
    GoRouterState state,
    Widget child,
  ) {
    return CustomTransitionPage<T>(
      key: state.pageKey,
      transitionDuration: AppMotion.slow, // 320ms
      reverseTransitionDuration: AppMotion.medium, // 260ms
      child: child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (_reduce(context)) return child;
        final enter = CurvedAnimation(
          parent: animation,
          curve: _forwardCurve,
          reverseCurve: _reverseCurve,
        );
        final leave = CurvedAnimation(
          parent: secondaryAnimation,
          curve: _forwardCurve,
          reverseCurve: _reverseCurve,
        );
        // Slide only — no full-page FadeTransition. A page-wide opacity layer
        // forces a saveLayer over the whole screen every frame (expensive);
        // SlideTransition is a cheap transform, so pushes stay smooth.
        return SlideTransition(
          // Incoming page slides in from the right.
          position: Tween<Offset>(
            begin: const Offset(0.08, 0),
            end: Offset.zero,
          ).animate(enter),
          child: SlideTransition(
            // Outgoing page eases left a touch as it's covered (parallax).
            position: Tween<Offset>(
              begin: Offset.zero,
              end: const Offset(-0.04, 0),
            ).animate(leave),
            child: child,
          ),
        );
      },
    );
  }

  /// "create"/entry flows — rises from the bottom like a modal.
  static CustomTransitionPage<T> modal<T>(GoRouterState state, Widget child) {
    return CustomTransitionPage<T>(
      key: state.pageKey,
      transitionDuration: AppMotion.slow,
      reverseTransitionDuration: AppMotion.medium,
      child: child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (_reduce(context)) return child;
        final enter = CurvedAnimation(
          parent: animation,
          curve: _forwardCurve,
          reverseCurve: _reverseCurve,
        );
        // Slide up only — no page-wide opacity/scale layer (avoids a full-screen
        // saveLayer each frame). The page rises opaquely like a sheet.
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.10),
            end: Offset.zero,
          ).animate(enter),
          child: child,
        );
      },
    );
  }

  /// Plain crossfade — auth/root swaps.
  static CustomTransitionPage<T> fade<T>(GoRouterState state, Widget child) {
    return CustomTransitionPage<T>(
      key: state.pageKey,
      transitionDuration: AppMotion.base, // 220ms
      reverseTransitionDuration: AppMotion.base,
      child: child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (_reduce(context)) return child;
        return FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: AppMotion.standard,
          ),
          child: child,
        );
      },
    );
  }
}
