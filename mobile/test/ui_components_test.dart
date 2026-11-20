// Layout safety for the shared redesign widgets: a small 360dp phone with
// system text scale 1.3, in light and dark. Any RenderFlex overflow surfaces as
// a test exception, so a passing run means no overflow stripes.
//   flutter test test/ui_components_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tijara_mobile/theme/app_theme.dart';
import 'package:tijara_mobile/widgets/ui.dart';

Widget _host(ThemeData theme, Widget child) => MaterialApp(
  theme: theme,
  home: MediaQuery(
    data: const MediaQueryData(
      size: Size(360, 720),
      textScaler: TextScaler.linear(1.3),
    ),
    child: child,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Fonts load from the network in the app; tests fall back to the default.
  GoogleFonts.config.allowRuntimeFetching = false;

  for (final entry in <String, ThemeData Function()>{
    'light': () => AppTheme.light,
    'dark': () => AppTheme.dark,
  }.entries) {
    group('${entry.key} @360dp ×1.3', () {
      testWidgets('SummaryHeaderCard with long title + 4 facts', (t) async {
        t.view.physicalSize = const Size(360, 720);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          _host(
            entry.value(),
            const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(16),
                child: SummaryHeaderCard(
                  eyebrow: 'Product',
                  title:
                      'Premium Long-Grain Basmati Rice Extra Long Name (Blue / Medium)',
                  leading: SizedBox(width: 56, height: 56),
                  status: StatusPill('Deactivated', tone: PillTone.warning),
                  facts: [
                    SummaryFact('Price', 'Rs. 1,450,000'),
                    SummaryFact('In stock', '12', tone: PillTone.danger),
                    SummaryFact('Unit', '5 kg bag'),
                    SummaryFact('Discount', '25% OFF', tone: PillTone.success),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(t.takeException(), isNull);
      });

      testWidgets('StickyActionBar with primary + secondary', (t) async {
        t.view.physicalSize = const Size(360, 720);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          _host(
            entry.value(),
            Scaffold(
              body: const SizedBox(),
              bottomNavigationBar: StickyActionBar(
                secondary: AppButton(
                  label: 'Marketing content',
                  kind: AppButtonKind.secondary,
                  icon: Icons.auto_awesome_rounded,
                  onPressed: () {},
                ),
                primary: AppButton(
                  label: 'Create product + variants',
                  icon: Icons.add_rounded,
                  onPressed: () {},
                ),
              ),
            ),
          ),
        );
        expect(t.takeException(), isNull);
      });

      testWidgets('CollapsibleSection toggles without overflow', (t) async {
        t.view.physicalSize = const Size(360, 720);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          _host(
            entry.value(),
            const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(16),
                child: CollapsibleSection(
                  icon: Icons.straighten_rounded,
                  title: 'Unit & packaging for this very long product name',
                  hint: 'How one stock item is measured and packed for orders',
                  trailing: StatusPill('5 kg'),
                  initiallyExpanded: false,
                  child: Text('Body'),
                ),
              ),
            ),
          ),
        );
        expect(find.text('Body'), findsNothing);
        await t.tap(find.textContaining('Unit & packaging'));
        await t.pumpAndSettle();
        expect(find.text('Body'), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('StepProgress with a long title', (t) async {
        t.view.physicalSize = const Size(360, 720);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          _host(
            entry.value(),
            const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(16),
                child: StepProgress(
                  current: 2,
                  total: 5,
                  title: 'Stock and variants for every colour and size',
                ),
              ),
            ),
          ),
        );
        expect(t.takeException(), isNull);
      });

      testWidgets('TabbedDetailScaffold switches tab + action bar', (t) async {
        t.view.physicalSize = const Size(360, 720);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          _host(
            entry.value(),
            TabbedDetailScaffold(
              appBar: AppBar(title: const Text('Product')),
              header: const SummaryHeaderCard(title: 'Sugar 1kg'),
              tabs: [
                DetailTab(
                  label: 'Details',
                  children: [for (var i = 0; i < 30; i++) Text('Row $i')],
                  actionBar: StickyActionBar(
                    primary: AppButton(label: 'Save changes', onPressed: () {}),
                  ),
                ),
                const DetailTab(label: 'Stock', children: [Text('Stock body')]),
                const DetailTab(
                  label: 'Marketing',
                  children: [Text('Marketing body')],
                ),
              ],
            ),
          ),
        );
        expect(find.text('Save changes'), findsOneWidget);
        await t.tap(find.text('Stock'));
        await t.pumpAndSettle();
        expect(find.text('Stock body'), findsOneWidget);
        expect(find.text('Save changes'), findsNothing);
        expect(t.takeException(), isNull);
      });
    });
  }
}
