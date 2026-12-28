import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/services/signal_feed.dart';
import 'package:flettra_mobile/src/services/signal_speech.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/signal_models.dart';
import 'package:flettra_mobile/src/widgets/live/signal_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'signal_fakes.dart';

void main() {
  late FakeSignals server;
  late FakeSpeaker speaker;
  late SignalSpeech speech;
  late RideSignalFeed feed;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    speaker = FakeSpeaker();
    speech = SignalSpeech(speaker: speaker, appInFront: () => true);
  });

  /// A sheet test: the feed is closed before it ends, so no timer of its
  /// outlives the test.
  void sheetTest(String description, Future<void> Function(WidgetTester) body) =>
      testWidgets(description, (tester) async {
        DateTime now() => tester.binding.clock.now();
        server = FakeSignals(clock: now);
        feed = RideSignalFeed(rideId: 'ride-1', api: server.api, clock: now);
        try {
          await body(tester);
        } finally {
          await tester.pumpWidget(const SizedBox());
          feed
            ..undo()
            ..dispose();
        }
      });

  /// The map's "Signal" button, standing alone: a tap opens the sheet as the
  /// map does.
  Future<void> open(
    WidgetTester tester, {
    ThemeData? theme,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale), disableAnimations: true),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showSignalSheet(context, feed: feed, speech: speech),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> tapKind(WidgetTester tester, SignalKind kind) async {
    await tester.tap(find.byKey(Key('signal-${kind.wire}')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
  }

  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data!;

  final undo = find.byKey(const Key('signal-undo'));

  group('the six buttons', () {
    sheetTest('are there under the title, three across and two down',
        (tester) async {
      await open(tester);
      expect(find.text('Signal the group'), findsOneWidget);
      expect(find.text('One tap. Everyone sees it and hears it.'), findsOneWidget);
      final rects = [
        for (final k in SignalKind.values)
          tester.getRect(find.byKey(Key('signal-${k.wire}'))),
      ];
      expect(rects, hasLength(6));
      for (final k in SignalKind.values) {
        expect(find.text(k.label), findsOneWidget);
      }
      // Fuel stop, Regroup, Break; then Slow down, All good, Need help.
      for (final row in [rects.sublist(0, 3), rects.sublist(3)]) {
        expect(row[0].top, row[1].top);
        expect(row[1].top, row[2].top);
        expect(row[0].right, lessThan(row[1].left));
        expect(row[1].right, lessThan(row[2].left));
        // Large enough for a gloved thumb, and all one size.
        for (final r in row) {
          expect(r.height, greaterThanOrEqualTo(88));
          expect(r.width, closeTo(row[0].width, 0.5));
          expect(r.height, closeTo(row[0].height, 0.5));
        }
      }
      expect(rects[3].top, greaterThan(rects[0].bottom));
      expect(tester.takeException(), isNull);
    });

    sheetTest('point to SOS for an emergency, in one quiet line', (tester) async {
      await open(tester);
      expect(
          text(tester, 'signal-sos-line'),
          'Need help is for a breakdown or a puncture. '
          'In an emergency, use SOS.');
    });

    for (final (name, theme, c) in [
      ('light', AppTheme.light, FlettraColors.light),
      ('dark', AppTheme.dark, FlettraColors.dark),
    ]) {
      sheetTest('are lime for All good and the red wash for Need help in the $name theme',
          (tester) async {
        await open(tester, theme: theme);
        Color fill(SignalKind k) => (tester
                .widget<Container>(find
                    .descendant(
                        of: find.byKey(Key('signal-${k.wire}')),
                        matching: find.byType(Container))
                    .first)
                .decoration! as BoxDecoration)
            .color!;
        Color ink(SignalKind k) => tester.widget<Text>(find.text(k.label)).style!.color!;

        expect(fill(SignalKind.allGood), c.highlight);
        expect(ink(SignalKind.allGood), c.onHighlight);
        expect(fill(SignalKind.needHelp), c.badWash);
        expect(ink(SignalKind.needHelp), c.bad);
        for (final k in const [
          SignalKind.fuelStop,
          SignalKind.regroup,
          SignalKind.takeBreak,
          SignalKind.slowDown,
        ]) {
          expect(fill(k), c.surfaceSunken);
          expect(ink(k), c.ink);
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('a tap', () {
    sheetTest('shows "Sent: Fuel stop" with Undo, and nothing has gone yet',
        (tester) async {
      await open(tester);
      await tapKind(tester, SignalKind.fuelStop);
      expect(text(tester, 'signal-sent-title'), 'Sent: Fuel stop');
      expect(undo, findsOneWidget);
      expect(find.byKey(const Key('signal-fuel_stop')), findsNothing);
      expect(server.sent, isEmpty);

      await tester.pump(const Duration(milliseconds: 2500));
      expect(server.sent, isEmpty);
      expect(undo, findsOneWidget);
    });

    sheetTest('Undo sends nothing and brings the six buttons back', (tester) async {
      await open(tester);
      await tapKind(tester, SignalKind.fuelStop);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(undo);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const Key('signal-sent-title')), findsNothing);
      expect(find.byKey(const Key('signal-fuel_stop')), findsOneWidget);

      await tester.pump(const Duration(seconds: 20));
      expect(server.sent, isEmpty);
      expect(find.byKey(const Key('signal-last-sent')), findsNothing);
    });

    sheetTest('goes to the group once three seconds have passed', (tester) async {
      await open(tester);
      await tapKind(tester, SignalKind.regroup);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect([for (final s in server.sent) s.kind], [SignalKind.regroup]);
      expect(text(tester, 'signal-sent-title'), 'Sent: Regroup');
      expect(undo, findsNothing);
      expect(text(tester, 'signal-sent-line'), 'Waiting for 3 riders');
      expect(find.byKey(const Key('signal-another')), findsOneWidget);
      expect(find.byKey(const Key('signal-done')), findsOneWidget);
    });

    sheetTest('then shows who has tapped "Got it", as they do', (tester) async {
      await open(tester);
      await tapKind(tester, SignalKind.fuelStop);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      final id = feed.sent!.id;

      feed.receiveAck(ackJson(id, 'u-2', 'Priya'));
      await tester.pump();
      expect(text(tester, 'signal-sent-line'), 'Priya · 2 not yet');

      feed.receiveAck(ackJson(id, 'u-3', 'Karthik'));
      await tester.pump();
      expect(text(tester, 'signal-sent-line'), 'Priya, Karthik · 1 not yet');

      feed.receiveAck(ackJson(id, 'u-4', 'Meera'));
      await tester.pump();
      expect(text(tester, 'signal-sent-line'),
          'Priya, Karthik, Meera · everyone has it');
    });

    sheetTest('"Send another" goes back to the six, with the last one in a line',
        (tester) async {
      await open(tester);
      await tapKind(tester, SignalKind.fuelStop);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      feed.receiveAck(ackJson(feed.sent!.id, 'u-2', 'Priya'));
      await tester.tap(find.byKey(const Key('signal-another')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const Key('signal-regroup')), findsOneWidget);
      expect(find.byKey(const Key('signal-last-sent')), findsOneWidget);
      expect(find.text('You sent Fuel stop · Just now'), findsOneWidget);
      expect(find.text('Priya · 2 not yet'), findsOneWidget);
    });

    sheetTest('"Done" closes the sheet', (tester) async {
      await open(tester);
      await tapKind(tester, SignalKind.allGood);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      await tester.tap(find.byKey(const Key('signal-done')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Signal the group'), findsNothing);
      expect(server.sent, hasLength(1));
    });

    sheetTest('Need help says once more where an emergency goes', (tester) async {
      await open(tester);
      await tapKind(tester, SignalKind.needHelp);
      expect(text(tester, 'signal-sent-title'), 'Sent: Need help');
      expect(find.text('In an emergency, use SOS.'), findsOneWidget);
    });

    sheetTest('closing the sheet inside the three seconds does not take it back',
        (tester) async {
      await open(tester);
      await tapKind(tester, SignalKind.takeBreak);
      // Swiped away, or the barrier tapped.
      Navigator.of(tester.element(find.text('Signal the group'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Signal the group'), findsNothing);
      expect(server.sent, isEmpty);
      await tester.pump(const Duration(seconds: 3));
      expect([for (final s in server.sent) s.kind], [SignalKind.takeBreak]);

      // Opened again: the six, with that one in a line above them.
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('signal-fuel_stop')), findsOneWidget);
      expect(find.text('You sent Break · Just now'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    sheetTest('opened again inside the three seconds, Undo is still there',
        (tester) async {
      await open(tester);
      await tapKind(tester, SignalKind.takeBreak);
      Navigator.of(tester.element(find.text('Signal the group'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(text(tester, 'signal-sent-title'), 'Sent: Break');
      await tester.tap(undo);
      await tester.pump(const Duration(seconds: 10));
      expect(server.sent, isEmpty);
    });

    sheetTest("shows the server's reason when it is turned down, with the six to try again",
        (tester) async {
      final request = RequestOptions(path: '/rides/ride-1/signals');
      server.sendError = DioException(
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: 429,
          data: {
            'message': 'That is a lot of signals in an hour. Try again in a while.'
          },
        ),
      );
      await open(tester);
      await tapKind(tester, SignalKind.fuelStop);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(text(tester, 'signal-error'),
          'That is a lot of signals in an hour. Try again in a while.');
      expect(find.byKey(const Key('signal-fuel_stop')), findsOneWidget);
      expect(find.byKey(const Key('signal-sent-title')), findsNothing);
    });
  });

  group('"Read signals aloud"', () {
    final toggle = find.byKey(const Key('signal-read-aloud'));

    sheetTest('is on at first', (tester) async {
      await open(tester);
      expect(find.text('Read signals aloud'), findsOneWidget);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      expect(await speech.sayOnce('s-1', 'Arjun says fuel stop'), isTrue);
      expect(speaker.said, ['Arjun says fuel stop']);
    });

    sheetTest('turned off, signals are no longer said, and the phone remembers',
        (tester) async {
      await open(tester);
      await tester.tap(toggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.widget<Switch>(toggle).value, isFalse);
      expect(await speech.sayOnce('s-1', 'Arjun says fuel stop'), isFalse);
      expect(speaker.said, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(SignalSpeech.prefKey), isFalse);

      // Back on.
      await tester.tap(toggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.widget<Switch>(toggle).value, isTrue);
      expect(await speech.sayOnce('s-2', 'Priya says regroup'), isTrue);
      expect(speaker.said, ['Priya says regroup']);
      expect(prefs.getBool(SignalSpeech.prefKey), isTrue);
    });

    sheetTest('opens showing what was saved', (tester) async {
      SharedPreferences.setMockInitialValues({SignalSpeech.prefKey: false});
      await open(tester);
      await tester.pump();
      expect(tester.widget<Switch>(toggle).value, isFalse);
    });
  });

  group('on a 320 by 568 phone at 1.3 text size', () {
    for (final (name, theme) in [
      ('light', AppTheme.light),
      ('dark', AppTheme.dark),
    ]) {
      sheetTest('nothing overflows in the $name theme: the six, a tap, and sent',
          (tester) async {
        // My last signal on top as well, so the sheet is at its tallest.
        server.recent = [
          fakeSignal(
            id: 'earlier',
            mine: true,
            kind: SignalKind.slowDown,
            at: tester.binding.clock.now(),
            acks: [
              SignalAck(
                  userId: 'u-2',
                  name: 'Priya',
                  at: tester.binding.clock.now()),
            ],
          ),
        ];
        await feed.refresh();
        await open(tester,
            theme: theme, size: const Size(320, 568), textScale: 1.3);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('signal-last-sent')), findsOneWidget);
        for (final k in SignalKind.values) {
          final r = tester.getRect(find.byKey(Key('signal-${k.wire}')));
          expect(r.left, greaterThanOrEqualTo(0));
          expect(r.right, lessThanOrEqualTo(320));
          // Each name whole, on one line, inside its button.
          final label = tester.getRect(find.text(k.label));
          expect(label.left, greaterThanOrEqualTo(r.left));
          expect(label.right, lessThanOrEqualTo(r.right));
        }

        await tapKind(tester, SignalKind.needHelp);
        expect(tester.takeException(), isNull);
        expect(undo, findsOneWidget);

        await tester.pump(const Duration(seconds: 10));
        await tester.pump();
        feed.receiveAck(ackJson(feed.sent!.id, 'u-2', 'Priya'));
        feed.receiveAck(ackJson(feed.sent!.id, 'u-3', 'Karthikeyan'));
        await tester.pump();
        expect(text(tester, 'signal-sent-line'), 'Priya, Karthikeyan · 1 not yet');
        expect(tester.takeException(), isNull);
      });
    }
  });

  sheetTest('each button is one thing to a screen reader, named for its signal',
      (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    for (final k in SignalKind.values) {
      expect(find.bySemanticsLabel(k.label), findsOneWidget);
    }
    await tapKind(tester, SignalKind.fuelStop);
    expect(
        find.bySemanticsLabel(
            'Sent: Fuel stop. Everyone on the ride will see it.'),
        findsOneWidget);
    expect(find.bySemanticsLabel('Undo'), findsOneWidget);
    handle.dispose();
  });
}
