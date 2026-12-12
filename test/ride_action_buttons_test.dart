import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/ride/ride_action_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final taps = <String>[];

  Future<void> pump(
    WidgetTester tester, {
    int unread = 0,
    bool reduced = false,
    double width = 390,
    double textScale = 1,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = Size(width, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    taps.clear();
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 700),
          disableAnimations: reduced,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(
          body: Padding(
            padding: const EdgeInsets.fromLTRB(16, 40, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RideActionButtons(
                  unreadChat: unread,
                  onChat: () => taps.add('chat'),
                  onExpenses: () => taps.add('expenses'),
                  onRiders: () => taps.add('riders'),
                ),
              ],
            ),
          ),
        ),
      ),
    ));
  }

  group('layout and taps', () {
    testWidgets('Chat, Expenses, Riders in order, equal and 44 tall',
        (tester) async {
      await pump(tester, reduced: true);
      final chat = tester.getRect(find.text('Chat'));
      final exp = tester.getRect(find.text('Expenses'));
      final riders = tester.getRect(find.text('Riders'));
      expect(chat.left, lessThan(exp.left));
      expect(exp.left, lessThan(riders.left));

      Rect box(String key) => tester.getRect(find.byKey(Key(key)));
      final e = box('ride-action-expenses');
      final r = box('ride-action-riders');
      expect(e.height, 44);
      expect(r.height, 44);
      expect(e.width, closeTo(r.width, .01));
      // Chat's cell carries the badge's 6 px overhang on top and right.
      final c = box('ride-action-chat');
      expect(c.width - 6, closeTo(e.width, .01));
      expect(c.height - 6, 44);
      expect(r.right, closeTo(390 - 16, .01));
      expect(c.left, 16);
      expect(e.left - (c.right - 6), closeTo(8, .01));
    });

    testWidgets('each tap fires its own callback once', (tester) async {
      await pump(tester, unread: 2, reduced: true);
      await tester.tap(find.text('Chat'));
      await tester.tap(find.text('Expenses'));
      await tester.tap(find.text('Riders'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(taps, ['chat', 'expenses', 'riders']);
    });

    testWidgets('a tap on the overhanging badge opens Chat', (tester) async {
      await pump(tester, unread: 3, reduced: true);
      final badge = tester.getRect(find.byKey(const Key('ride-action-badge')));
      // The top-right corner region, outside the button itself.
      await tester.tapAt(badge.topRight + const Offset(-4, 4));
      await tester.pump(const Duration(milliseconds: 400));
      expect(taps, ['chat']);
    });
  });

  group('badge and semantics', () {
    testWidgets('labels for 0 and N unread', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, unread: 0, reduced: true);
      expect(find.bySemanticsLabel('Chat'), findsOneWidget);
      expect(find.bySemanticsLabel('Split expenses'), findsOneWidget);
      expect(find.bySemanticsLabel('Riders'), findsOneWidget);

      await pump(tester, unread: 4, reduced: true);
      expect(find.bySemanticsLabel('Chat, 4 new messages'), findsOneWidget);
      await pump(tester, unread: 1, reduced: true);
      expect(find.bySemanticsLabel('Chat, 1 new message'), findsOneWidget);
      // The icons and the badge's number are not read on their own.
      expect(find.bySemanticsLabel('1'), findsNothing);
      semantics.dispose();
    });

    testWidgets('absent at 0, the count otherwise, 99+ above 99',
        (tester) async {
      await pump(tester, unread: 0, reduced: true);
      expect(find.byKey(const Key('ride-action-badge')), findsNothing);

      await pump(tester, unread: 7, reduced: true);
      expect(find.descendant(
              of: find.byKey(const Key('ride-action-badge')),
              matching: find.text('7')),
          findsOneWidget);

      await pump(tester, unread: 140, reduced: true);
      expect(find.text('99+'), findsOneWidget);
      expect(chatBadgeText(99), '99');
      expect(chatBadgeText(100), '99+');
    });
  });

  group('motion', () {
    testWidgets('reduced motion: no tickers, everything still and visible',
        (tester) async {
      await pump(tester, unread: 3, reduced: true);
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      for (final o in tester.widgetList<FadeTransition>(find.descendant(
          of: find.byType(RideActionButtons),
          matching: find.byType(FadeTransition)))) {
        expect(o.opacity.value, 1);
      }
      final scale = tester.widget<ScaleTransition>(find.descendant(
          of: find.byKey(const Key('ride-action-badge')),
          matching: find.byType(ScaleTransition)));
      expect(scale.scale.value, 1);
    });

    testWidgets('motion on: loops run, rise and pop finish', (tester) async {
      await pump(tester, unread: 3);
      await tester.pump();
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      final badgeScale = tester.widget<ScaleTransition>(find.descendant(
          of: find.byKey(const Key('ride-action-badge')),
          matching: find.byType(ScaleTransition)));
      expect(badgeScale.scale.value, 0); // waits 500 ms
      await tester.pump(const Duration(milliseconds: 1000));
      expect(badgeScale.scale.value, closeTo(1, .001));
      // Still looping: the loops never settle.
      await tester.pump(const Duration(seconds: 5));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      // Gone with the tree: nothing left ticking.
      await tester.pumpWidget(const SizedBox());
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('loops stop while the row is covered (TickerMode off)',
        (tester) async {
      final on = ValueNotifier(true);
      addTearDown(on.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: ValueListenableBuilder<bool>(
          valueListenable: on,
          builder: (_, enabled, child) =>
              TickerMode(enabled: enabled, child: child!),
          child: Scaffold(
            body: RideActionButtons(
              unreadChat: 3,
              onChat: () {},
              onExpenses: () {},
              onRiders: () {},
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(seconds: 2));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      on.value = false;
      await tester.pump();
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      on.value = true;
      await tester.pump();
      expect(tester.binding.transientCallbackCount, greaterThan(0));
    });
  });

  group('keyframes', () {
    test('chat dot: 1.6 below at 0% and 55%, 3.4 above at 28%', () {
      expect(dotOffset(0), closeTo(1.6, 1e-4));
      expect(dotOffset(.28), closeTo(-3.4, 1e-4));
      expect(dotOffset(.55), closeTo(1.6, 1e-4));
      expect(dotOffset(.8), closeTo(1.6, 1e-4));
      // Staggered 160 ms: dot 2 at 160 + 28% of 1.2 s is at its peak.
      expect(chatDotOffsetAt(.16 + .336, 1), closeTo(-3.4, 1e-4));
      expect(chatDotOffsetAt(.32 + .336, 2), closeTo(-3.4, 1e-4));
      // Before its delay a dot sits where it is drawn.
      expect(chatDotOffsetAt(.1, 2), 0);
    });

    test('banknote: joined at 22% and 92%, apart at 44% to 72%', () {
      expect(tearAmount(0), 0);
      expect(tearAmount(.22), 0);
      expect(tearAmount(.33), inExclusiveRange(0, 1));
      expect(tearAmount(.44), closeTo(1, 1e-4));
      expect(tearAmount(.6), closeTo(1, 1e-4));
      expect(tearAmount(.72), closeTo(1, 1e-4));
      expect(tearAmount(.92), 0);
      expect(tearAmount(.96), 0);
      expect(tearAt(3.4 * .5), closeTo(1, 1e-4));
    });

    test('side riders: hidden to 14%, out from 38% to 84%, back at 100%', () {
      expect(joinAmount(.14), 0);
      expect(joinAmount(.38), closeTo(1, 1e-4));
      expect(joinAmount(.84), closeTo(1, 1e-4));
      expect(joinAmount(1), closeTo(0, 1e-4));

      final r = rightRiderAt(3.6 * .38);
      expect(r.opacity, closeTo(.75, 1e-4));
      expect(r.dx, closeTo(0, 1e-4));
      final r0 = rightRiderAt(0);
      expect(r0.opacity, 0);
      expect(r0.dx, -4);

      // Left: 280 ms behind the right one, held at its first frame before.
      final l0 = leftRiderAt(.2);
      expect(l0.opacity, 0);
      expect(l0.dx, 4);
      final l = leftRiderAt(kLeftRiderDelay + 3.6 * .38);
      expect(l.opacity, closeTo(.75, 1e-4));
      expect(l.dx, closeTo(0, 1e-4));
      // At the right rider's arrival the left one is still on its way.
      expect(leftRiderAt(3.6 * .38).opacity, lessThan(.75));
    });

    test('lead rider: still at 30% and 50%, lifted 0.8 at 40%', () {
      expect(nodOffset(.3), 0);
      expect(nodOffset(.4), closeTo(-.8, 1e-4));
      expect(nodOffset(.5), closeTo(0, 1e-4));
      expect(nodAt(3.6 * .4), closeTo(-.8, 1e-4));
    });

    test('badge pulse: waits 1 s, grows to 1.9 and fades by 70%', () {
      expect(pingAt(.5), isNull);
      final start = pingAt(1)!;
      expect(start.$1, 1);
      expect(start.$2, closeTo(.55, 1e-4));
      final end = pingAt(1 + 2.4 * .7)!;
      expect(end.$1, closeTo(1.9, 1e-4));
      expect(end.$2, closeTo(0, 1e-4));
    });
  });

  group('fit', () {
    for (final scale in [1.0, 1.3]) {
      testWidgets('320 wide at text scale $scale: no overflow', (tester) async {
        await pump(tester, unread: 140, width: 320, textScale: scale,
            reduced: true);
        expect(tester.takeException(), isNull);
        expect(find.text('Expenses'), findsOneWidget);
      });
    }

    for (final dark in [false, true]) {
      testWidgets('${dark ? 'dark' : 'light'} theme builds', (tester) async {
        await pump(tester,
            unread: 3, theme: dark ? AppTheme.dark : AppTheme.light);
        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
        expect(find.text('Riders'), findsOneWidget);
      });
    }
  });
}
