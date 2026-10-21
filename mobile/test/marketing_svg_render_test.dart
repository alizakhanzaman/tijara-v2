import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

/// Verifies that `flutter_svg` actually renders the promotional SVGs the Module 7
/// backend produces — i.e. the marketing image shows up as a real image, not a
/// broken-image icon. This rasterizes the *actual* backend SVG through the same
/// render pipeline the app uses (SvgPicture) and writes a golden PNG we can eye.
///
/// A real font is loaded so the SVG `<text>` elements render with true glyphs
/// (the default flutter_test font would draw boxes). Run with:
///   flutter test --update-goldens test/marketing_svg_render_test.dart
/// then open test/goldens/*.png to confirm the image looks right.
void main() {
  setUpAll(() async {
    // Register a real TTF for every family the SVG might request so flutter_svg
    // resolves glyphs instead of falling back to the test placeholder font.
    // If the font isn't present (non-Windows CI), the SVG still renders — text
    // just shows as the flutter_test box-glyph font, and the structural render
    // (gradient, banner, badge, layout) is still verified.
    final fontFile = File(r'C:\Windows\Fonts\arialbd.ttf');
    if (!fontFile.existsSync()) return;
    final bytes = fontFile.readAsBytesSync();
    ByteData toByteData() =>
        ByteData.view(Uint8List.fromList(bytes).buffer);
    // Register under each individual family AND the full comma-joined string,
    // since flutter_svg can treat the whole `font-family` value as one name.
    for (final family in [
      'Segoe UI',
      'Arial',
      'sans-serif',
      'Segoe UI, Arial, sans-serif',
    ]) {
      final loader = FontLoader(family)..addFont(Future.value(toByteData()));
      await loader.load();
    }
  });

  Future<void> renderGolden(
      WidgetTester tester, String assetPath, String golden) async {
    final svg = File(assetPath).readAsStringSync();
    expect(svg.contains('<svg'), isTrue, reason: 'asset is not an SVG');

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              child: SizedBox(
                width: 540,
                height: 540,
                child: SvgPicture.string(svg),
              ),
            ),
          ),
        ),
      ),
    );
    // Let flutter_svg finish decoding/painting the picture.
    await tester.pumpAndSettle(const Duration(seconds: 1));

    await expectLater(
      find.byType(RepaintBoundary).first,
      matchesGoldenFile(golden),
    );
  }

  testWidgets('renders variant 0 promotional SVG', (tester) async {
    await renderGolden(
        tester, 'test/assets/promo_v0.svg', 'goldens/promo_v0.png');
  });

  testWidgets('renders variant 1 promotional SVG', (tester) async {
    await renderGolden(
        tester, 'test/assets/promo_v1.svg', 'goldens/promo_v1.png');
  });
}
