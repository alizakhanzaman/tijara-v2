import 'package:flutter/material.dart';

import 'locator.dart';
import 'router.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  setupLocator();
  // Restore any existing session before the first frame so redirect is correct.
  await authController.bootstrap();
  // Restore the saved light/dark preference before the first frame.
  await themeController.load();
  runApp(const TijaraApp());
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
