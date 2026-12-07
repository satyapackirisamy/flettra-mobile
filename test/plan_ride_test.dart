import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/ride_plan_screen.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/ride_plan.dart';
import 'package:flettra_mobile/src/widgets/plan_ride_box.dart';

/// "Plan it for me" on a new ride, and the plan screen it opens.
class _FakePlanner extends PlannerApi {
  _FakePlanner({
    this.available = true,
    this.remaining = 3,
    this.failure,
    this.statusFails = false,
  });

  final bool available;
  int remaining;
  final String? failure;
  final bool statusFails;
  final List<String> asked = [];
  Completer<void>? hold;

  @override
  Future<PlannerStatus> status() async {
    if (statusFails) throw Exception('offline');
    return PlannerStatus(available: available, remaining: remaining);
  }

  @override
  Future<PlannerAnswer> plan(String prompt) async {
    asked.add(prompt);
    await hold?.future;
    if (failure != null) throw PlannerFailure(failure!);
    remaining -= 1;
    return PlannerAnswer(plan: _plan, remaining: remaining);
  }
}

final RidePlan _plan = RidePlan.from({
  'title': 'Chennai to Munnar',
  'origin': 'Chennai',
  'destination': 'Munnar',
  'transportMode': 'bike',
  'riders': 6,
  'distanceKm': 1180,
  'perHeadInr': 4200,
  'startDate': '',
  'dayPlans': [
    {
      'title': 'Chennai to Dindigul',
      'distanceKm': 420,
      'notes': [
        {'time': '5:00 am', 'text': 'Leave before the Tambaram traffic'},
        {'time': '', 'text': 'Night halt in Dindigul'},
      ],
    },
    {
      'title': 'Dindigul to Munnar',
      'distanceKm': 170,
      'notes': [
        {'time': '', 'text': 'Bodimettu ghat, slow hairpins, fog after 4 pm'},
      ],
    },
  ],
  'tips': ['Carry rain liners and a puncture kit'],
})!;

void main() {
  Future<void> show(
    WidgetTester tester,
    Widget child, {
    ThemeData? theme,
    double textScale = 1,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: app!,
      ),
      home: child,
    ));
    await tester.pumpAndSettle();
  }

  Widget pill(_FakePlanner api, {ValueChanged<RidePlan>? onPlan}) => Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: PlanRidePill(api: api, onPlan: onPlan ?? (_) {}),
        ),
      );

  const pillText = 'Plan it for me in one sentence';

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.text(pillText));
    await tester.pumpAndSettle();
  }

  group('PlanRidePill', () {
    testWidgets('is not drawn when the server has planning off',
        (tester) async {
      await show(tester, pill(_FakePlanner(available: false)));
      expect(find.text(pillText), findsNothing);
    });

    testWidgets('is not drawn when the server cannot be asked', (tester) async {
      await show(tester, pill(_FakePlanner(statusFails: true)));
      expect(find.text(pillText), findsNothing);
    });

    for (final entry
        in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
      testWidgets(
          'is one line, and opens a sheet that says what is left today '
          '(${entry.key})', (tester) async {
        await show(tester, pill(_FakePlanner()), theme: entry.value);
        expect(tester.takeException(), isNull);
        expect(find.text(pillText), findsOneWidget);
        // The sentence field is in the sheet, not on the form.
        expect(find.byType(TextField), findsNothing);
        expect(tester.getSize(find.byType(PlanRidePill)).height,
            lessThanOrEqualTo(60));

        await openSheet(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('Plan it for me'), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
        expect(find.text('Make a plan'), findsOneWidget);
        expect(find.text('3 plans left today'), findsOneWidget);
      });
    }

    testWidgets('sends the sentence, closes the sheet and hands back the plan',
        (tester) async {
      final api = _FakePlanner();
      RidePlan? got;
      await show(tester, pill(api, onPlan: (plan) => got = plan));
      await openSheet(tester);

      await tester.enterText(
          find.byType(TextField), ' Chennai to Munnar on bikes, 3 days ');
      await tester.tap(find.text('Make a plan'));
      await tester.pumpAndSettle();

      expect(api.asked, ['Chennai to Munnar on bikes, 3 days']);
      expect(got?.destination, 'Munnar');
      expect(find.text('Make a plan'), findsNothing);

      // The next time the sheet opens it knows one plan is gone.
      await openSheet(tester);
      expect(find.text('2 plans left today'), findsOneWidget);
    });

    testWidgets(
        'says it is working, cannot be pressed twice and cannot be closed',
        (tester) async {
      final api = _FakePlanner()..hold = Completer<void>();
      RidePlan? got;
      await show(tester, pill(api, onPlan: (plan) => got = plan));
      await openSheet(tester);

      await tester.enterText(
          find.byType(TextField), 'Chennai to Munnar, 3 days');
      await tester.tap(find.text('Make a plan'));
      await tester.pump();

      expect(find.text('Writing your plan…'), findsOneWidget);
      expect(find.text('This can take up to a minute.'), findsOneWidget);
      await tester.tap(find.text('Writing your plan…'), warnIfMissed: false);
      await tester.pump();
      expect(api.asked, hasLength(1));

      // Neither the close button nor a tap outside loses the plan.
      await tester.tap(find.byTooltip('Close'), warnIfMissed: false);
      await tester.tapAt(const Offset(20, 20));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Writing your plan…'), findsOneWidget);

      api.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Writing your plan…'), findsNothing);
      expect(got?.origin, 'Chennai');
    });

    testWidgets('closes by its own button and hands back nothing',
        (tester) async {
      final api = _FakePlanner();
      RidePlan? got;
      await show(tester, pill(api, onPlan: (plan) => got = plan));
      await openSheet(tester);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      expect(find.text('Make a plan'), findsNothing);
      expect(api.asked, isEmpty);
      expect(got, isNull);
    });

    testWidgets('asks for more than a word before calling the server',
        (tester) async {
      final api = _FakePlanner();
      await show(tester, pill(api));
      await openSheet(tester);

      await tester.enterText(find.byType(TextField), 'goa');
      await tester.tap(find.text('Make a plan'));
      await tester.pumpAndSettle();

      expect(api.asked, isEmpty);
      expect(
        find.text(
            'Say where you are riding from and to, and for how many days.'),
        findsOneWidget,
      );

      // The message goes once the rider types again.
      await tester.enterText(find.byType(TextField), 'goa from pune');
      await tester.pump();
      expect(
        find.text(
            'Say where you are riding from and to, and for how many days.'),
        findsNothing,
      );
    });

    testWidgets('shows why a plan could not be made and keeps the sentence',
        (tester) async {
      final api = _FakePlanner(failure: 'The planner is busy. Try again in a minute.');
      await show(tester, pill(api));
      await openSheet(tester);

      await tester.enterText(
          find.byType(TextField), 'Chennai to Munnar, 3 days');
      await tester.tap(find.text('Make a plan'));
      await tester.pumpAndSettle();

      expect(find.text('The planner is busy. Try again in a minute.'),
          findsOneWidget);
      expect(find.text('Chennai to Munnar, 3 days'), findsOneWidget);
      expect(find.text('Make a plan'), findsOneWidget);
    });

    testWidgets('with no plans left, says so and the button is off',
        (tester) async {
      final api = _FakePlanner(remaining: 0);
      await show(tester, pill(api));
      await openSheet(tester);

      expect(find.text("You've used today's plans. More tomorrow."),
          findsOneWidget);
      await tester.tap(find.text('Make a plan'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(api.asked, isEmpty);
    });

    testWidgets('fits a small phone at the largest text size', (tester) async {
      await show(
        tester,
        pill(_FakePlanner()),
        textScale: 2,
        size: const Size(320, 640),
      );
      expect(tester.takeException(), isNull);
      await openSheet(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('RidePlanScreen', () {
    for (final entry
        in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
      testWidgets('shows totals, each day and the AI note (${entry.key})',
          (tester) async {
        await show(tester, RidePlanScreen(plan: _plan), theme: entry.value);

        expect(tester.takeException(), isNull);
        expect(find.text('Chennai to Munnar'), findsOneWidget);
        expect(find.text('Bike · 6 riders'), findsOneWidget);
        expect(find.text('1,180 km'), findsOneWidget);
        expect(find.text('₹4,200'), findsOneWidget);
        expect(find.text('Day 1 · Chennai to Dindigul'), findsOneWidget);
        expect(find.text('420 km'), findsOneWidget);
        expect(find.text('5:00 am · Leave before the Tambaram traffic'),
            findsOneWidget);
        expect(find.text('Day 2 · Dindigul to Munnar'), findsOneWidget);
        expect(find.text('Carry rain liners and a puncture kit'),
            findsOneWidget);
        expect(
          find.text(
              'Written by AI. Check road and weather conditions before you ride.'),
          findsOneWidget,
        );
      });
    }

    testWidgets('"Use this plan" answers yes; going back answers nothing',
        (tester) async {
      final results = <bool?>[];
      await show(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => results.add(
                await Navigator.of(context).push<bool>(MaterialPageRoute(
                  builder: (_) => RidePlanScreen(plan: _plan),
                )),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use this plan'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(results, [true, null]);
    });

    testWidgets('fits a small phone at the largest text size', (tester) async {
      await show(
        tester,
        RidePlanScreen(plan: _plan),
        textScale: 2,
        size: const Size(320, 640),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
