# Lottie animations

Drop Lottie `.json` files here (they're auto-bundled via `pubspec.yaml` → `flutter: assets: - assets/lottie/`).

## order_confirmed.json (order-confirmation celebration)
Used by `widgets/motion/celebration.dart` → `showOrderCelebration()`.

- Pick a short (~1–2s), one-shot celebration (confetti / check burst) from
  https://lottiefiles.com (filter to the free/"Lottie Simple License" set) and
  save it here as **order_confirmed.json**.
- Keep it small and simple — this plays as a transient overlay, so a heavy
  animation costs frames. A lightweight burst is ideal.
- Until this file exists, the celebration gracefully falls back to the built-in
  drawn `SuccessCheck` (no asset required, reduce-motion aware).

Licensing: prefer CC0 / Lottie Simple License assets and keep attribution if the
asset requires it.
