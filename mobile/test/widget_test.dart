// Basic smoke test: the app boots and shows the login screen when logged out.
import 'package:flutter_test/flutter_test.dart';
import 'package:tijara_mobile/locator.dart';
import 'package:tijara_mobile/main.dart';

void main() {
  testWidgets('App boots to login when unauthenticated', (tester) async {
    setupLocator();
    await tester.pumpWidget(const TijaraApp());
    await tester.pumpAndSettle();
    expect(find.text('Log in'), findsWidgets);
  });
}
