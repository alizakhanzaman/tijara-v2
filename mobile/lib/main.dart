import 'package:flutter/material.dart';

import 'locator.dart';
import 'router.dart';
import 'theme/app_theme.dart';
import 'widgets/brand.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
