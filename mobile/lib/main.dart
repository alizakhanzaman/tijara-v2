import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'locator.dart';
import 'router.dart';
import 'theme/app_theme.dart';
import 'widgets/brand.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Fraunces + Inter ship in assets/fonts/, so never fetch fonts over the
  // network (shopkeepers on weak or no data still get the right type).
  GoogleFonts.config.allowRuntimeFetching = false;
  LicenseRegistry.addLicense(() async* {
    for (final f in const ['Fraunces', 'Inter']) {
      final text = await rootBundle.loadString('assets/fonts/OFL-$f.txt');
      yield LicenseEntryWithLineBreaks([f], text);
    }
  });
  setupLocator();
  runApp(const TijaraBoot());
}

/// Shows the branded splash while the SAME startup work as before runs
/// (restore the session so the router's first redirect is correct, then the
/// saved light/dark preference), and swaps to [TijaraApp] the moment it
/// completes. The splash never adds time of its own.
class TijaraBoot extends StatefulWidget {
  const TijaraBoot({super.key});

  @override
  State<TijaraBoot> createState() => _TijaraBootState();
}

class _TijaraBootState extends State<TijaraBoot> {
  late final Future<void> _startup = () async {
    await authController.bootstrap();
    await themeController.load();
  }();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _startup,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.done) {
          return const TijaraApp();
        }
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          home: const BrandSplash(),
        );
      },
    );
  }
}

class TijaraApp extends StatelessWidget {
  const TijaraApp({super.key});

  @override
  Widget build(BuildContext context) {
    final router = buildRouter();
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) => MaterialApp.router(
        title: 'Tijara',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: themeController.mode,
        routerConfig: router,
      ),
    );
  }
}
