import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/constants/feature_flags.dart';
import 'package:flettra_mobile/src/constants/plans.dart';
import 'package:flettra_mobile/src/screens/plans_screen.dart';
import 'package:flettra_mobile/src/screens/profile_screen.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/plan_limit_sheet.dart';

/// The hidden plans screen, the limit sheet, and the Settings row that is the
/// only way in. Real DM Sans is loaded so the overflow check measures the
/// widths a phone would.
Future<void> _loadDmSans() async {
  final loader = FontLoader('DMSans');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/DMSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  ThemeData? theme,
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: theme ?? AppTheme.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: home,
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadDmSans);

  group('catalogue', () {
    test('yearly per-month figures are derived and rounded', () {
      expect(rideProPlan.yearlyPerMonthInr, 83);
      expect(ridePremiumPlan.yearlyPerMonthInr, 167);
      expect(freePlan.yearlyPerMonthInr, isNull);
      expect(yearlySavingPercent, 44);
      expect(planCatalogue.map((p) => p.id),
          ['free', 'ride_pro', 'ride_premium']);
    });

    test('rupees use Indian grouping', () {
      expect(formatInr(1999), '₹1,999');
      expect(formatInr(150000), '₹1,50,000');
    });

    test('the flag is off unless the build defines it', () {
      expect(plansEnabled, isFalse);
    });
  });

  group('plans screen', () {
    testWidgets('shows the three plans at monthly prices by default',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, const PlansScreen(), size: const Size(390, 1600));
      expect(find.text('Free'), findsOneWidget);
      expect(find.text('Ride Pro'), findsOneWidget);
      expect(find.text('Ride Premium'), findsOneWidget);
      expect(find.text('₹149'), findsOneWidget);
      expect(find.text('₹299'), findsOneWidget);
      expect(find.textContaining('billed yearly'), findsNothing);
      expect(
          tester.getSemantics(find.bySemanticsLabel('Monthly')),
          matchesSemantics(
            isButton: true,
            isSelected: true,
            hasSelectedState: true,
            isInMutuallyExclusiveGroup: true,
            hasTapAction: true,
            label: 'Monthly',
          ));
      semantics.dispose();
    });

    testWidgets('the yearly segment shows per-month and yearly totals',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, const PlansScreen(), size: const Size(390, 1600));
      await tester.tap(find.text('Yearly, save 44%'));
      await tester.pumpAndSettle();
      expect(find.text('₹83'), findsOneWidget);
      expect(find.text('₹167'), findsOneWidget);
      expect(find.text('₹999 billed yearly'), findsOneWidget);
      expect(find.text('₹1,999 billed yearly'), findsOneWidget);
      expect(find.text('₹149'), findsNothing);
      expect(
          tester.getSemantics(find.bySemanticsLabel('Get Ride Pro')),
          matchesSemantics(
              isButton: true, hasTapAction: true, label: 'Get Ride Pro'));
      semantics.dispose();
    });

    testWidgets('Get Ride Pro says it is not open and goes nowhere',
        (tester) async {
      final observer = _PushCounter();
      tester.view.physicalSize = const Size(390, 1600) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        navigatorObservers: [observer],
        home: const PlansScreen(),
      ));
      await tester.pumpAndSettle();
      final pushesBefore = observer.pushes;

      await tester.tap(find.text('Get Ride Pro'));
      await tester.pump();
      expect(find.text("Ride Pro isn't open yet."), findsOneWidget);
      expect(observer.pushes, pushesBefore);
      expect(find.byType(PlansScreen), findsOneWidget);

      await tester.tap(find.text('Get Ride Premium'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text("Ride Premium isn't open yet."), findsOneWidget);
      expect(observer.pushes, pushesBefore);
    });

    testWidgets('no overflow at text scale 1.3 on a small phone',
        (tester) async {
      for (final yearly in [false, true]) {
        await _pump(tester, PlansScreen(key: UniqueKey()),
            size: const Size(360, 740), textScale: 1.3);
        if (yearly) {
          await tester.tap(find.textContaining('Yearly'));
          await tester.pumpAndSettle();
        }
        // Scroll the whole list through so every card lays out.
        await tester.drag(find.byType(ListView), const Offset(0, -3000));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Get Ride Premium'), findsOneWidget);
      }
    });

    testWidgets('pumps in light and dark without exceptions', (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await _pump(tester, PlansScreen(key: UniqueKey()),
            theme: theme, size: const Size(390, 1600));
        await tester.tap(find.textContaining('Yearly'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('limit sheet', () {
    Widget opener() => Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showPlanLimitSheet(
                  context,
                  title: "You've used this month's 3 plans",
                  body: 'Ride Pro gives you 3 plans a day, and itineraries '
                      'you can rewrite.',
                  resetNote: 'Free plans come back on 1 January.',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );

    testWidgets('shows title, body and the Ride Pro price', (tester) async {
      await _pump(tester, opener());
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text("You've used this month's 3 plans"), findsOneWidget);
      expect(find.textContaining('Ride Pro gives you'), findsOneWidget);
      expect(find.text('Ride Pro'), findsOneWidget);
      expect(find.text('from ₹83 a month'), findsOneWidget);
      expect(find.text('Free plans come back on 1 January.'), findsOneWidget);
    });

    testWidgets('the note is left out when not given', (tester) async {
      await _pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  showPlanLimitSheet(context, title: 'T', body: 'B'),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(PlanLimitSheet), findsOneWidget);
      expect(find.textContaining('come back'), findsNothing);
    });

    testWidgets('Not now closes it', (tester) async {
      await _pump(tester, opener());
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.byType(PlanLimitSheet), findsNothing);
      expect(find.byType(PlansScreen), findsNothing);
    });

    testWidgets('See plans closes it and opens the plans screen',
        (tester) async {
      await _pump(tester, opener());
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('See plans'));
      await tester.pumpAndSettle();
      expect(find.byType(PlanLimitSheet), findsNothing);
      expect(find.byType(PlansScreen), findsOneWidget);
      expect(find.text('Pick how you ride'), findsOneWidget);
    });

    testWidgets('fits at text scale 1.3 in dark', (tester) async {
      await _pump(tester, opener(),
          theme: AppTheme.dark, size: const Size(360, 740), textScale: 1.3);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('settings row', () {
    Widget sheet({required bool enabled}) => Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                ...plansSettingsRows(
                  context,
                  enabled: enabled,
                  onOpen: () => Navigator.push(context,
                      MaterialPageRoute<void>(builder: (_) => const PlansScreen())),
                ),
              ],
            ),
          ),
        );

    testWidgets('absent when the flag is off', (tester) async {
      await _pump(tester, sheet(enabled: false));
      expect(find.text('Plans'), findsNothing);
      expect(find.byType(ListTile), findsNothing);
    });

    testWidgets('present when the flag is on, and opens the screen',
        (tester) async {
      await _pump(tester, sheet(enabled: true));
      expect(find.text('Plans'), findsOneWidget);
      await tester.tap(find.text('Plans'));
      await tester.pumpAndSettle();
      expect(find.byType(PlansScreen), findsOneWidget);
    });
  });
}

class _PushCounter extends NavigatorObserver {
  int pushes = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => pushes++;
}
