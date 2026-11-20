# Bundled fonts

Fraunces (display) and Inter (body), the exact static files `google_fonts`
would otherwise download at runtime (names match its `Family-Weight.ttf`
convention and each file's SHA-256 matches the hash in the package). Bundled so
type renders correctly offline / on weak data from the very first launch;
runtime fetching is disabled in `main.dart`.

Both are licensed under the SIL Open Font License 1.1 (OFL-*.txt), registered
with Flutter's LicenseRegistry so they appear in the app's licence page.
