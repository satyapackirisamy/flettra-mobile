import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/ride_plan_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/ride_plan.dart';
import 'package:flettra_mobile/src/widgets/confirm_action_sheet.dart';
import 'package:flettra_mobile/src/widgets/plan_day_edit_sheet.dart';
import 'package:flettra_mobile/src/widgets/plan_ride_box.dart';
import 'package:flettra_mobile/src/widgets/settle/pill_button.dart';

/// "Plan it for me" on a new ride, and the plan screen it opens.
class _FakePlanner extends PlannerApi {
  _FakePlanner({
    this.available = true,
    this.remaining = 3,
    this.failure,
    this.reviseFailure,
    this.statusFails = false,
  });

  final bool available;
  int remaining;
  final String? failure;

  /// Why "Rewrite plan" fails, in the server's words; null when it works.
  final String? reviseFailure;
  final bool statusFails;
  final List<String> asked = [];

  /// What "Rewrite plan" sent: the plan as the server would get it, and the
  /// change asked for.
  final List<({Map<String, dynamic> plan, String change})> revised = [];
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

  @override
  Future<PlannerAnswer> revise(RidePlan plan, String change) async {
    revised.add((plan: plan.toJson(), change: change));
    await hold?.future;
    if (reviseFailure != null) throw PlannerFailure(reviseFailure!);
    remaining -= 1;
    return PlannerAnswer(plan: _rewritten, remaining: remaining);
  }
}

/// What the fake planner rewrites any plan into.
final RidePlan _rewritten = RidePlan.from({
  'title': 'Chennai to Thekkady',
  'about': 'Highway south, then the ghat to Thekkady and a morning in Periyar.',
  'origin': 'Chennai',
  'destination': 'Thekkady',
  'transportMode': 'bike',
  'riders': 6,
  'distanceKm': 1260,
  'perHeadInr': 5100,
  'startDate': '',
  'dayPlans': [
    {
      'title': 'Chennai to Madurai',
      'distanceKm': 460,
      'notes': [
        {'time': '5:00 am', 'text': 'Leave before the Tambaram traffic'},
      ],
    },
    {
      'title': 'Madurai to Thekkady',
      'distanceKm': 140,
      'notes': [
        {'time': '', 'text': 'Kumily ghat after breakfast'},
      ],
    },
    {
      'title': 'Thekkady',
      'distanceKm': 0,
      'notes': [
        {'time': '6:30 am', 'text': 'Jeep safari in Periyar'},
      ],
    },
  ],
  'tips': ['Book the safari a day ahead'],
})!;

/// One day with three notes, for taking the middle one out.
final RidePlan _threeNotes = RidePlan.from({
  'title': 'Chennai to Yercaud',
  'origin': 'Chennai',
  'destination': 'Yercaud',
  'transportMode': 'bike',
  'riders': 4,
  'distanceKm': 360,
  'perHeadInr': 1800,
  'dayPlans': [
    {
      'title': 'Chennai to Yercaud',
      'distanceKm': 360,
      'notes': [
        {'time': '5:30 am', 'text': 'Leave from Sriperumbudur toll'},
        {'time': '9:00 am', 'text': 'Breakfast at Krishnagiri'},
        {'time': '', 'text': 'Twenty hairpins up to Yercaud'},
      ],
    },
  ],
  'tips': <String>[],
})!;

/// Answers the planner's own requests the way the API does, and keeps what
/// was sent.
class _PlannerServer implements HttpClientAdapter {
  _PlannerServer({this.status = 200, this.message});

  final int status;
  final String? message;
  final List<String> calls = [];
  final Map<String, dynamic> bodies = {};
  Duration? allowance;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final key = '${options.method} ${options.path}';
    calls.add(key);
    allowance = options.receiveTimeout;
    if (requestStream != null) {
      final bytes = <int>[];
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
      if (bytes.isNotEmpty) bodies[key] = jsonDecode(utf8.decode(bytes));
    }
    final body = status == 200
        ? {
            'success': true,
            'data': {'plan': _rewritten.toJson(), 'remaining': 7, 'limit': 10},
            'timestamp': 'now',
          }
        : {'statusCode': status, 'message': message};
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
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

  /// "Your plan" pushed from a page, so what it pops with can be read.
  Future<List<PlanReview?>> openPlan(
    WidgetTester tester, {
    _FakePlanner? api,
    RidePlan? plan,
    int? remaining = 3,
    ThemeData? theme,
    double textScale = 1,
    Size size = const Size(390, 844),
  }) async {
    final results = <PlanReview?>[];
    await show(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => results.add(
              await Navigator.of(context).push<PlanReview>(MaterialPageRoute(
                builder: (_) => RidePlanScreen(
                  plan: plan ?? _plan,
                  api: api ?? _FakePlanner(),
                  remaining: remaining,
                ),
              )),
            ),
            child: const Text('open'),
          ),
        ),
      ),
      theme: theme,
      textScale: textScale,
      size: size,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return results;
  }

  /// "Your plan" is a list that only builds what is near the screen, so a
  /// test goes to the end it wants to read.
  Future<void> toTop(WidgetTester tester) async {
    await tester.drag(find.byType(ListView), const Offset(0, 4000));
    await tester.pumpAndSettle();
  }

  Future<void> toBottom(WidgetTester tester) async {
    await tester.drag(find.byType(ListView), const Offset(0, -4000));
    await tester.pumpAndSettle();
  }

  /// Brings [finder] on screen, then taps it.
  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
  }

  /// The day editor's boxes, in order: the title, then an hour and the words
  /// for each note.
  Finder dayField(int index) => find
      .descendant(
        of: find.byType(PlanDayEditSheet),
        matching: find.byType(TextField),
      )
      .at(index);
  Finder noteTime(int note) => dayField(1 + note * 2);
  Finder noteText(int note) => dayField(2 + note * 2);
  String typed(WidgetTester tester, Finder field) =>
      tester.widget<TextField>(field).controller!.text;

  /// The sentence box under "Ask for changes".
  Finder changeField() => find.descendant(
        of: find.byType(RidePlanScreen),
        matching: find.byType(TextField),
      );

  Future<void> askFor(WidgetTester tester, String change) async {
    await toBottom(tester);
    await tester.enterText(changeField(), change);
    await tapVisible(tester, find.text('Rewrite plan'));
  }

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
      expect(find.text('Make a plan'), findsNothing);
      // The plan opens for a look first; it is handed back once it is taken.
      expect(find.text('Your plan'), findsOneWidget);
      expect(got, isNull);
      await tester.tap(find.text('Use this plan'));
      await tester.pumpAndSettle();
      expect(find.text('Your plan'), findsNothing);
      expect(got?.destination, 'Munnar');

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
      expect(find.text('Your plan'), findsOneWidget);
      await tester.tap(find.text('Use this plan'));
      await tester.pumpAndSettle();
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
        await show(tester, RidePlanScreen(plan: _plan, remaining: 3),
            theme: entry.value);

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
        await toBottom(tester);
        expect(find.text('Carry rain liners and a puncture kit'),
            findsOneWidget);
        expect(
          find.text(
              'Written by AI. Check road and weather conditions before you ride.'),
          findsOneWidget,
        );

        // The ways to change it: a pencil on each day, a box to ask for a
        // rewrite, and "Start over" beside "Use this plan".
        final c = entry.key == 'dark' ? FlettraColors.dark : FlettraColors.light;
        expect(find.text('Ask for changes'), findsOneWidget);
        expect(find.text('Skip Trichy, add a jeep safari on day 3'),
            findsOneWidget);
        expect(find.text('3 changes left today'), findsOneWidget);
        expect(find.text('Rewrite plan'), findsOneWidget);
        expect(tester.widget<TextField>(changeField()).maxLength, 300);
        // The box sits under the tips and over the AI note.
        expect(
            tester.getTopLeft(find.text('Ask for changes')).dy,
            greaterThan(tester
                .getBottomLeft(find.text('Carry rain liners and a puncture kit'))
                .dy));
        expect(
            tester.getBottomLeft(find.text('Rewrite plan')).dy,
            lessThan(tester
                .getTopLeft(find.textContaining('Written by AI'))
                .dy));

        await toTop(tester);
        for (final day in [1, 2]) {
          final pencil = find.byTooltip('Edit day $day');
          expect(pencil, findsOneWidget);
          final size = tester.getSize(
              find.ancestor(of: pencil, matching: find.byType(IconButton)));
          expect(size.width, greaterThanOrEqualTo(44));
          expect(size.height, greaterThanOrEqualTo(44));
        }
        for (final icon in tester.widgetList<Icon>(find.byIcon(Icons.edit_outlined))) {
          expect(icon.color, c.brand);
        }

        final startOver = tester.getRect(find.widgetWithText(OutlinedButton, 'Start over'));
        final use = tester.getRect(find.widgetWithText(FilledButton, 'Use this plan'));
        expect(startOver.left, 16);
        expect(startOver.right, lessThan(use.left));
        expect(use.right, 390 - 16);
        expect(use.width, greaterThan(startOver.width));
        expect(startOver.height, 52);
        expect(use.height, 52);
      });
    }

    testWidgets(
        '"Use this plan" answers with the plan; going back answers nothing',
        (tester) async {
      final results = await openPlan(tester);
      await tester.tap(find.text('Use this plan'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(results, hasLength(2));
      expect(results.first!.startOver, isFalse);
      expect(results.first!.plan!.toJson(), _plan.toJson());
      expect(results.first!.remaining, 3);
      expect(results.last, isNull);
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
  group('editing a day by hand', () {
    testWidgets('changes the plan on screen and what "Use this plan" hands on',
        (tester) async {
      final results = await openPlan(tester);

      await tester.tap(find.byTooltip('Edit day 1'));
      await tester.pumpAndSettle();
      expect(find.text('Edit day 1'), findsOneWidget);
      // It opens holding the day as it is.
      expect(typed(tester, dayField(0)), 'Chennai to Dindigul');
      expect(typed(tester, noteTime(0)), '5:00 am');
      expect(typed(tester, noteText(0)), 'Leave before the Tambaram traffic');
      expect(typed(tester, noteTime(1)), '');
      expect(typed(tester, noteText(1)), 'Night halt in Dindigul');

      await tester.enterText(dayField(0), ' Chennai to  Trichy ');
      await tester.enterText(noteTime(1), '7:00 pm');
      await tester.enterText(noteText(1), 'Night halt in Trichy');
      await tester.tap(find.text('Add a note'));
      await tester.pump();
      await tester.enterText(noteText(2), 'Fuel at Ulundurpet');
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.byType(PlanDayEditSheet), findsNothing);
      expect(find.text('Day 1 · Chennai to Trichy'), findsOneWidget);
      expect(find.text('Day 1 · Chennai to Dindigul'), findsNothing);
      expect(find.text('7:00 pm · Night halt in Trichy'), findsOneWidget);
      expect(find.text('Fuel at Ulundurpet'), findsOneWidget);
      // The distance is the plan's own; the other day is untouched.
      expect(find.text('420 km'), findsOneWidget);
      expect(find.text('Day 2 · Dindigul to Munnar'), findsOneWidget);

      await tester.tap(find.text('Use this plan'));
      await tester.pumpAndSettle();
      final plan = results.single!.plan!;
      expect(plan.dayPlans.first.title, 'Chennai to Trichy');
      expect(plan.dayPlans.first.notes.map((n) => n.line), [
        '5:00 am · Leave before the Tambaram traffic',
        '7:00 pm · Night halt in Trichy',
        'Fuel at Ulundurpet',
      ]);
      expect(plan.dayPlans.last.toJson(), _plan.dayPlans.last.toJson());
      // What would be saved with the ride is the edited day.
      expect((plan.asItinerary['dailyPlan'] as List).first['title'],
          'Chennai to Trichy');
    });

    testWidgets('taking out the middle note leaves the others as they were',
        (tester) async {
      final results = await openPlan(tester, plan: _threeNotes);
      await tester.tap(find.byTooltip('Edit day 1'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Remove note 2'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Two rows are left, each with its own hour and words.
      expect(
          find.descendant(
              of: find.byType(PlanDayEditSheet),
              matching: find.byType(TextField)),
          findsNWidgets(5));
      expect(typed(tester, noteTime(0)), '5:30 am');
      expect(typed(tester, noteText(0)), 'Leave from Sriperumbudur toll');
      expect(typed(tester, noteTime(1)), '');
      expect(typed(tester, noteText(1)), 'Twenty hairpins up to Yercaud');
      // And that is what is drawn in them, not only what they hold.
      Finder inSheet(String text) => find.descendant(
          of: find.byType(PlanDayEditSheet), matching: find.text(text));
      expect(inSheet('Leave from Sriperumbudur toll'), findsOneWidget);
      expect(inSheet('Twenty hairpins up to Yercaud'), findsOneWidget);
      expect(inSheet('Breakfast at Krishnagiri'), findsNothing);
      expect(inSheet('9:00 am'), findsNothing);
      expect(find.byTooltip('Remove note 3'), findsNothing);

      // Typing in the row that moved up changes that note and no other.
      await tester.enterText(noteText(1), 'Hairpins, then lunch by the lake');
      await tester.pump();
      expect(typed(tester, noteText(0)), 'Leave from Sriperumbudur toll');

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('5:30 am · Leave from Sriperumbudur toll'),
          findsOneWidget);
      expect(find.text('Hairpins, then lunch by the lake'), findsOneWidget);
      expect(find.textContaining('Krishnagiri'), findsNothing);

      await tester.tap(find.text('Use this plan'));
      await tester.pumpAndSettle();
      expect(results.single!.plan!.dayPlans.single.notes.map((n) => n.line), [
        '5:30 am · Leave from Sriperumbudur toll',
        'Hairpins, then lunch by the lake',
      ]);
    });

    testWidgets('holds what the server accepts: 80, 140 and 12 characters, '
        'five notes a day', (tester) async {
      await openPlan(tester);
      await tester.tap(find.byTooltip('Edit day 1'));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(dayField(0)).maxLength, 80);
      expect(tester.widget<TextField>(noteTime(0)).maxLength, 12);
      expect(tester.widget<TextField>(noteText(0)).maxLength, 140);
      await tester.enterText(dayField(0), 'x' * 90);
      await tester.enterText(noteTime(0), '1' * 20);
      await tester.enterText(noteText(0), 'y' * 150);
      expect(typed(tester, dayField(0)), 'x' * 80);
      expect(typed(tester, noteTime(0)), '1' * 12);
      expect(typed(tester, noteText(0)), 'y' * 140);

      // Two notes to start with; three more is the most a day holds.
      for (var i = 0; i < 3; i++) {
        await tester.ensureVisible(find.text('Add a note'));
        await tester.tap(find.text('Add a note'));
        await tester.pump();
      }
      expect(find.text('Add a note'), findsNothing);
      expect(find.text('A day holds up to 5 notes.'), findsOneWidget);
      expect(find.byTooltip('Remove note 5'), findsOneWidget);
      expect(find.byTooltip('Remove note 6'), findsNothing);

      // Room again once one is taken out.
      await tester.ensureVisible(find.byTooltip('Remove note 5'));
      await tester.tap(find.byTooltip('Remove note 5'));
      await tester.pumpAndSettle();
      expect(find.text('Add a note'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a day needs a title or a note, and a note needs words',
        (tester) async {
      final results = await openPlan(tester);
      await tester.tap(find.byTooltip('Edit day 2'));
      await tester.pumpAndSettle();

      // An hour with nothing beside it is not a note.
      await tester.enterText(noteText(0), '  ');
      await tester.enterText(noteTime(0), '4:00 pm');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Say what happens at 4:00 pm, or remove that note.'),
          findsOneWidget);
      expect(find.byType(PlanDayEditSheet), findsOneWidget);

      // Nothing at all is not a day.
      await tester.tap(find.byTooltip('Remove note 1'));
      await tester.pumpAndSettle();
      await tester.enterText(dayField(0), '   ');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Give the day a title or at least one note.'),
          findsOneWidget);
      expect(find.byType(PlanDayEditSheet), findsOneWidget);
      // The message goes once the rider types again.
      await tester.enterText(dayField(0), 'Munnar');
      await tester.pump();
      expect(find.text('Give the day a title or at least one note.'),
          findsNothing);

      // A note alone is enough; the day is then headed by its number.
      await tester.enterText(dayField(0), '');
      await tester.tap(find.text('Add a note'));
      await tester.pump();
      await tester.enterText(noteText(0), 'Tea estates and Top Station');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.byType(PlanDayEditSheet), findsNothing);
      expect(find.text('Day 2'), findsOneWidget);
      expect(find.text('Tea estates and Top Station'), findsOneWidget);

      // Closing the sheet without saving changes nothing.
      await tester.tap(find.byTooltip('Edit day 1'));
      await tester.pumpAndSettle();
      await tester.enterText(dayField(0), 'Somewhere else');
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.byType(PlanDayEditSheet), findsNothing);
      expect(find.text('Day 1 · Chennai to Dindigul'), findsOneWidget);
      expect(results, isEmpty);
    });

    for (final entry
        in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
      testWidgets(
          'fits a small phone at the largest text the app allows '
          '(${entry.key})', (tester) async {
        await openPlan(
          tester,
          plan: _threeNotes,
          theme: entry.value,
          textScale: 1.3,
          size: const Size(320, 568),
        );
        expect(tester.takeException(), isNull);
        await tapVisible(tester, find.byTooltip('Edit day 1'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (var i = 0; i < 2; i++) {
          await tester.ensureVisible(find.text('Add a note'));
          await tester.tap(find.text('Add a note'));
          await tester.pump();
        }
        expect(tester.takeException(), isNull);
        final remove = tester.getSize(find.ancestor(
            of: find.byTooltip('Remove note 1'),
            matching: find.byType(IconButton)));
        expect(remove.width, greaterThanOrEqualTo(44));
        expect(remove.height, greaterThanOrEqualTo(44));
      });
    }
  });

  group('asking for changes', () {
    const change = 'Skip Dindigul, add a jeep safari on day 3';

    testWidgets('sends the plan on screen with the change, and swaps the new '
        'plan in', (tester) async {
      final api = _FakePlanner(remaining: 2);
      final results = await openPlan(tester, api: api, remaining: 2);
      expect(find.text('2 changes left today'), findsOneWidget);

      // A day edited by hand first: the server must be sent that, not the
      // plan it wrote.
      await tester.tap(find.byTooltip('Edit day 1'));
      await tester.pumpAndSettle();
      await tester.enterText(dayField(0), 'Chennai to Trichy');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      await askFor(tester, '  $change ');
      await tester.pumpAndSettle();

      expect(api.revised, hasLength(1));
      expect(api.revised.single.change, change);
      final sent = api.revised.single.plan;
      expect((sent['dayPlans'] as List).first['title'], 'Chennai to Trichy');
      expect(sent, {
        ..._plan.toJson(),
        'dayPlans': [
          {..._plan.dayPlans.first.toJson(), 'title': 'Chennai to Trichy'},
          _plan.dayPlans.last.toJson(),
        ],
      });

      // The box is empty again, the count has moved, and it says so.
      expect(typed(tester, changeField()), '');
      expect(find.text('Plan updated'), findsOneWidget);
      expect(find.text('1 change left today'), findsOneWidget);
      expect(find.text('6:30 am · Jeep safari in Periyar'), findsOneWidget);
      expect(find.text('Book the safari a day ahead'), findsOneWidget);
      expect(find.byTooltip('Edit day 3'), findsOneWidget);

      // The new plan is on the same screen, top to bottom.
      await toTop(tester);
      expect(find.text('Your plan'), findsOneWidget);
      expect(find.text('Chennai to Thekkady'), findsOneWidget);
      expect(find.text('1,260 km'), findsOneWidget);
      expect(find.text('₹5,100'), findsOneWidget);
      expect(find.text('Day 1 · Chennai to Madurai'), findsOneWidget);
      expect(find.text('Day 1 · Chennai to Trichy'), findsNothing);
      expect(find.text('Day 1 · Chennai to Dindigul'), findsNothing);

      await tester.tap(find.text('Use this plan'));
      await tester.pumpAndSettle();
      expect(results.single!.plan!.toJson(), _rewritten.toJson());
      expect(results.single!.remaining, 1);
    });

    testWidgets('says it is working, and nothing else can be pressed meanwhile',
        (tester) async {
      final api = _FakePlanner()..hold = Completer<void>();
      final results = await openPlan(tester, api: api);

      await askFor(tester, change);
      await tester.pump();

      expect(
          find.text('Rewriting your plan. This can take up to a minute.'),
          findsOneWidget);
      expect(tester.widget<TextField>(changeField()).enabled, isFalse);
      final pill = tester.widget<PillButton>(find.byType(PillButton));
      expect(pill.busy, isTrue);
      expect(pill.onTap, isNull);
      for (final pencil in tester.widgetList<IconButton>(
          find.widgetWithIcon(IconButton, Icons.edit_outlined))) {
        expect(pencil.onPressed, isNull);
      }
      expect(
          tester
              .widget<OutlinedButton>(
                  find.widgetWithText(OutlinedButton, 'Start over'))
              .onPressed,
          isNull);
      expect(
          tester
              .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'Use this plan'))
              .onPressed,
          isNull);

      // Pressing them does nothing, and the change is not sent twice.
      await tester.tap(find.byType(PillButton), warnIfMissed: false);
      await tester.tap(find.text('Use this plan'), warnIfMissed: false);
      await tester.tap(find.text('Start over'), warnIfMissed: false);
      await tester.pump();
      expect(api.revised, hasLength(1));
      expect(results, isEmpty);
      expect(find.text('Start over?'), findsNothing);

      api.hold!.complete();
      await tester.pumpAndSettle();
      expect(
          find.text('Rewriting your plan. This can take up to a minute.'),
          findsNothing);
      expect(tester.widget<TextField>(changeField()).enabled, isTrue);
      await toTop(tester);
      expect(find.text('Chennai to Thekkady'), findsOneWidget);
    });

    testWidgets('a change that fails keeps the plan and the words, and says '
        'why in the server\'s words', (tester) async {
      final api = _FakePlanner(
          reviseFailure: 'That is not a change to this trip. Say what to '
              'add, skip or move.');
      final results = await openPlan(tester, api: api);

      await askFor(tester, change);
      await tester.pumpAndSettle();

      expect(api.revised, hasLength(1));
      expect(
          find.text('That is not a change to this trip. Say what to add, '
              'skip or move.'),
          findsOneWidget);
      // Their words are still in the box, and it can be tried again.
      expect(typed(tester, changeField()), change);
      expect(find.text('Plan updated'), findsNothing);
      expect(find.text('Rewrite plan'), findsOneWidget);
      expect(tester.widget<TextField>(changeField()).enabled, isTrue);
      // The plan is the one they had.
      await toTop(tester);
      expect(find.text('Chennai to Munnar'), findsOneWidget);
      expect(find.text('Day 1 · Chennai to Dindigul'), findsOneWidget);
      expect(find.text('Chennai to Thekkady'), findsNothing);
      await toBottom(tester);

      // The message goes once they type again, and the plan can still be used.
      await tester.enterText(changeField(), '$change please');
      await tester.pump();
      expect(find.textContaining('That is not a change'), findsNothing);
      await tester.tap(find.text('Use this plan'));
      await tester.pumpAndSettle();
      expect(results.single!.plan!.toJson(), _plan.toJson());
    });

    testWidgets('a failure that used up the day says so in place of the box',
        (tester) async {
      final api = _FakePlanner(
          remaining: 0,
          reviseFailure: "You have used today's 10 plans. More tomorrow.");
      await openPlan(tester, api: api, remaining: 1);
      expect(find.text('1 change left today'), findsOneWidget);

      await askFor(tester, change);
      await tester.pumpAndSettle();

      expect(find.text("You have used today's plans. More tomorrow."),
          findsOneWidget);
      expect(find.text('Rewrite plan'), findsNothing);
      await toTop(tester);
      expect(find.text('Day 1 · Chennai to Dindigul'), findsOneWidget);
    });

    testWidgets('fewer than four characters is not sent', (tester) async {
      final api = _FakePlanner();
      await openPlan(tester, api: api);

      await askFor(tester, ' no ');
      await tester.pumpAndSettle();
      expect(api.revised, isEmpty);
      expect(find.text('Say what should change.'), findsOneWidget);
      expect(typed(tester, changeField()), ' no ');

      await tester.enterText(changeField(), 'no h');
      await tester.pump();
      expect(find.text('Say what should change.'), findsNothing);

      // Four characters is enough.
      await tapVisible(tester, find.text('Rewrite plan'));
      await tester.pumpAndSettle();
      expect(api.revised.single.change, 'no h');
    });

    for (final entry
        in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
      testWidgets('with no changes left today, says so in place of the box '
          '(${entry.key})', (tester) async {
        final api = _FakePlanner(remaining: 0);
        final results =
            await openPlan(tester, api: api, remaining: 0, theme: entry.value);

        expect(tester.takeException(), isNull);
        expect(find.text('Ask for changes'), findsOneWidget);
        expect(find.text("You have used today's plans. More tomorrow."),
            findsOneWidget);
        expect(changeField(), findsNothing);
        expect(find.text('Rewrite plan'), findsNothing);
        expect(find.textContaining('left today'), findsNothing);

        // The plan can still be edited by hand and used.
        expect(
            tester
                .widget<IconButton>(find
                    .widgetWithIcon(IconButton, Icons.edit_outlined)
                    .first)
                .onPressed,
            isNotNull);
        await tester.tap(find.text('Use this plan'));
        await tester.pumpAndSettle();
        expect(results.single!.plan, isNotNull);
        expect(api.revised, isEmpty);
      });
    }

    testWidgets('leaves the count off when it is not known', (tester) async {
      await openPlan(tester, remaining: null);
      expect(find.textContaining('left today'), findsNothing);
      expect(changeField(), findsOneWidget);
      expect(find.text('Rewrite plan'), findsOneWidget);
    });

    testWidgets('fits a small phone at the largest text the app allows',
        (tester) async {
      final api = _FakePlanner(remaining: 10)..hold = Completer<void>();
      await openPlan(
        tester,
        api: api,
        remaining: 10,
        textScale: 1.3,
        size: const Size(320, 568),
      );
      expect(tester.takeException(), isNull);
      await toBottom(tester);
      expect(find.text('10 changes left today'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // And while it works, with the extra line under the box.
      await askFor(tester, change);
      await tester.pump();
      expect(find.text('Rewriting your plan. This can take up to a minute.'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      api.hold!.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('starting over', () {
    testWidgets('asks first; "Keep this plan" stays, "Start over" answers so',
        (tester) async {
      final results = await openPlan(tester);

      await tester.tap(find.text('Start over'));
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmActionSheet), findsOneWidget);
      expect(find.text('Start over?'), findsOneWidget);
      expect(find.text('This plan will be discarded.'), findsOneWidget);

      await tester.tap(find.text('Keep this plan'));
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmActionSheet), findsNothing);
      expect(find.text('Your plan'), findsOneWidget);
      expect(results, isEmpty);

      await tester.tap(find.text('Start over'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
          of: find.byType(ConfirmActionSheet),
          matching: find.text('Start over')));
      await tester.pumpAndSettle();
      expect(find.text('Your plan'), findsNothing);
      expect(results.single!.startOver, isTrue);
      expect(results.single!.plan, isNull);
      expect(results.single!.remaining, 3);
    });

    testWidgets('goes back to the sentence box with the sentence still in it',
        (tester) async {
      final api = _FakePlanner();
      final got = <RidePlan>[];
      await show(tester, pill(api, onPlan: got.add));
      await openSheet(tester);
      await tester.enterText(
          find.byType(TextField), 'Chennai to Munnar on bikes, 3 days');
      await tester.tap(find.text('Make a plan'));
      await tester.pumpAndSettle();
      expect(find.text('Your plan'), findsOneWidget);

      await tester.tap(find.text('Start over'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
          of: find.byType(ConfirmActionSheet),
          matching: find.text('Start over')));
      await tester.pumpAndSettle();

      // Back on the sheet, not on the form: the sentence is there to edit.
      expect(find.text('Your plan'), findsNothing);
      expect(find.text('Plan it for me'), findsOneWidget);
      expect(find.byType(PlanRideSheet), findsOneWidget);
      expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'Chennai to Munnar on bikes, 3 days');
      expect(find.text('2 plans left today'), findsOneWidget);
      expect(got, isEmpty);

      // A second sentence makes a second plan, and that one can be used.
      await tester.enterText(
          find.byType(TextField), 'Chennai to Munnar on bikes, 4 days');
      await tester.tap(find.text('Make a plan'));
      await tester.pumpAndSettle();
      expect(api.asked, [
        'Chennai to Munnar on bikes, 3 days',
        'Chennai to Munnar on bikes, 4 days',
      ]);
      await tester.tap(find.text('Use this plan'));
      await tester.pumpAndSettle();
      expect(got.single.destination, 'Munnar');
      expect(find.byType(PlanRideSheet), findsNothing);
    });

    testWidgets('closing the sheet after starting over hands back nothing',
        (tester) async {
      final api = _FakePlanner();
      final got = <RidePlan>[];
      await show(tester, pill(api, onPlan: got.add));
      await openSheet(tester);
      await tester.enterText(
          find.byType(TextField), 'Chennai to Munnar on bikes, 3 days');
      await tester.tap(find.text('Make a plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start over'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
          of: find.byType(ConfirmActionSheet),
          matching: find.text('Start over')));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(PlanRideSheet), findsNothing);
      expect(find.text(pillText), findsOneWidget);
      expect(got, isEmpty);
    });

    testWidgets('changes asked for on the plan count when the pill opens next',
        (tester) async {
      final api = _FakePlanner(remaining: 5);
      await show(tester, pill(api));
      await openSheet(tester);
      expect(find.text('5 plans left today'), findsOneWidget);
      await tester.enterText(
          find.byType(TextField), 'Chennai to Munnar on bikes, 3 days');
      await tester.tap(find.text('Make a plan'));
      await tester.pumpAndSettle();
      // The plan took one; a change takes another.
      expect(find.text('4 changes left today'), findsOneWidget);
      await askFor(tester, 'Add a jeep safari on day 3');
      await tester.pumpAndSettle();
      expect(find.text('3 changes left today'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await openSheet(tester);
      expect(find.text('3 plans left today'), findsOneWidget);
    });
  });

  group('PlannerApi', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));
    tearDown(() => ApiService.debugAdapter = null);

    test('asks for a change with the plan and the words, and waits a minute',
        () async {
      final server = _PlannerServer();
      ApiService.debugAdapter = server;

      final answer = await const PlannerApi().revise(_plan, 'Add a rest day');

      expect(server.calls, ['POST /planner/ride/revise']);
      expect(server.bodies['POST /planner/ride/revise'], {
        'plan': jsonDecode(jsonEncode(_plan.toJson())),
        'change': 'Add a rest day',
      });
      expect(server.allowance, const Duration(seconds: 60));
      expect(answer.plan.toJson(), _rewritten.toJson());
      expect(answer.remaining, 7);
    });

    for (final status in [422, 429, 502, 503]) {
      test('a change refused with $status fails in the server\'s words',
          () async {
        ApiService.debugAdapter = _PlannerServer(
            status: status, message: 'The planner is busy. Try again soon.');
        await expectLater(
          const PlannerApi().revise(_plan, 'Add a rest day'),
          throwsA(isA<PlannerFailure>().having((f) => f.message, 'message',
              'The planner is busy. Try again soon.')),
        );
      });
    }
  });
}
