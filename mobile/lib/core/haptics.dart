import 'package:flutter/services.dart';

/// A deliberately tiny haptic vocabulary, used at only a FEW genuinely
/// meaningful moments (order confirmed, a committed change, a promotion
/// apply/end) — never on ordinary button taps, so haptics read as premium
/// rather than gimmicky.
///
/// Backed by Flutter's built-in [HapticFeedback] (zero dependency, always
/// available). Centralizing here keeps the set small and intentional and makes
/// the backing implementation a one-file swap if we ever move to a richer plugin
/// (e.g. `haptic_feedback` for iOS-style semantic success/warning patterns).
///
/// Fire-and-forget: the platform respects the device's own system haptic
/// setting, so there's nothing extra to gate here.
class AppHaptics {
  AppHaptics._();

  /// The single celebratory beat — paired with the order-confirmed celebration.
  static void success() {
    HapticFeedback.heavyImpact();
  }

  /// A committed change landed (stock adjusted, promotion applied).
  static void confirm() {
    HapticFeedback.mediumImpact();
  }

  /// A softer "reverted / undone" tap (promotion ended).
  static void revert() {
    HapticFeedback.lightImpact();
  }
}
