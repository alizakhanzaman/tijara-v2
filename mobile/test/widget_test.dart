// Basic smoke test: logged out, the app lands on the Welcome screen, and its
// "Sign in" button reaches the (unchanged) login screen.
import 'package:flutter_test/flutter_test.dart';
import 'package:tijara_mobile/locator.dart';
import 'package:tijara_mobile/main.dart';

void main() {
  testWidgets('Logged out: Welcome → Sign in → Log in', (tester) async {
    setupLocator();
    await tester.pumpWidget(const TijaraApp());
    await tester.pumpAndSettle();
    expect(find.text('Your shop, smarter.'), findsOneWidget);
    expect(find.text('Create an account'), findsOneWidget);

    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Log in'), findsWidgets);
    expect(find.text('Forgot password?'), findsOneWidget);
  });
}
