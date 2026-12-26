import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/main_dock.dart';
import 'package:flettra_mobile/src/widgets/motion.dart';
import 'package:flettra_mobile/src/widgets/skeleton.dart';

/// The motion primitives: routes with the iOS back swipe, the card route,
/// the route loader, the pull-to-refresh, skeletons, the answering button,
/// the dock's sliding pill and the tab fade.
void main() {
  Widget app(Widget home, {bool reduced = false, ThemeData? theme}) =>
      MaterialApp(
        theme: theme ?? AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: child!,
        ),
        home: home,
      );

  /// A home page with a card that pushes [route] on tap.
  Widget launcher(Route<void> Function(BuildContext card) route) => Scaffold(
        body: Center(
          child: Builder(
            builder: (card) => GestureDetector(
              onTap: () => Navigator.of(card).push(route(card)),
              child: const SizedBox(
                  width: 200, height: 120, child: Text('Open card')),
            ),
          ),
        ),
      );

  const page = Scaffold(body: Center(child: Text('Detail page')));

  Future<void> swipeBack(WidgetTester tester) async {
    // The test screen is 800 wide: past half of it, so it pops on release.
    final gesture = await tester.startGesture(const Offset(5, 300));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(55, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  group('fadeThroughRoute', () {
    testWidgets('keeps its signature and pushes a page route', (tester) async {
      await tester.pumpWidget(app(launcher((_) => fadeThroughRoute(page))));
      await tester.tap(find.text('Open card'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Detail page'), findsOneWidget);
      final route = ModalRoute.of(tester.element(find.text('Detail page')))!;
      expect(route, isA<FadeThroughPageRoute<void>>());
      expect(route, isA<PageRoute<void>>());
      expect(route, isNot(isA<TaskPageRoute<void>>()));
    });

    testWidgets('on iOS the left-edge swipe follows the finger and goes back',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await tester.pumpWidget(app(launcher((_) => fadeThroughRoute(page))));
        await tester.tap(find.text('Open card'));
        await tester.pumpAndSettle();
        final route =
            ModalRoute.of(tester.element(find.text('Detail page')))! as PageRoute;
        expect(route.popGestureEnabled, isTrue);

        // Part way: the page has moved right with the finger.
        final gesture = await tester.startGesture(const Offset(5, 300));
        await gesture.moveBy(const Offset(40, 0));
        await tester.pump();
        await gesture.moveBy(const Offset(120, 0));
        await tester.pump();
        expect(route.popGestureInProgress, isTrue);
        expect(tester.getTopLeft(find.byType(Scaffold).last).dx,
            greaterThan(100));
        await gesture.moveBy(const Offset(400, 0));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(find.text('Detail page'), findsNothing);
        expect(find.text('Open card'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('on iOS with reduced motion the swipe still goes back',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await tester.pumpWidget(
            app(launcher((_) => fadeThroughRoute(page)), reduced: true));
        await tester.tap(find.text('Open card'));
        await tester.pumpAndSettle();
        await swipeBack(tester);
        expect(find.text('Detail page'), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('on Android an edge drag does nothing and back still pops',
        (tester) async {
      await tester.pumpWidget(app(launcher((_) => fadeThroughRoute(page))));
      await tester.tap(find.text('Open card'));
      await tester.pumpAndSettle();
      await swipeBack(tester);
      expect(find.text('Detail page'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Detail page'), findsNothing);
    });

    testWidgets('slideUpRoute keeps its type and has no edge swipe on iOS',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await tester.pumpWidget(app(launcher((_) => slideUpRoute(page))));
        await tester.tap(find.text('Open card'));
        await tester.pumpAndSettle();
        expect(ModalRoute.of(tester.element(find.text('Detail page'))),
            isA<TaskPageRoute<void>>());
        await swipeBack(tester);
        expect(find.text('Detail page'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('openCardRoute', () {
    testWidgets('grows from the card rect and shrinks back on pop',
        (tester) async {
      late Rect cardRect;
      await tester.pumpWidget(app(launcher((card) {
        final route = openCardRoute<void>(page, from: card);
        expect(route, isA<CardPageRoute<void>>());
        cardRect = (route as CardPageRoute<void>).cardRect;
        return route;
      })));
      final card = tester.getRect(find.byType(SizedBox).last);
      await tester.tap(find.text('Open card'));
      expect(cardRect, card);

      // Part way, the page is clipped to a box between the card and the
      // screen.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final grow = tester.getRect(find.byType(ClipRRect).last);
      expect(grow.width, greaterThan(card.width - 1));
      expect(grow.width, lessThan(800));

      await tester.pumpAndSettle();
      expect(find.text('Detail page'), findsOneWidget);
      expect(tester.getRect(find.byType(ClipRRect).last).size,
          const Size(800, 600));

      Navigator.of(tester.element(find.text('Detail page'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Detail page'), findsNothing);
    });

    testWidgets('the card keeps its cover and labels while the cover flies',
        (tester) async {
      const cover = ColoredBox(color: Colors.blue);
      final home = Scaffold(
        body: Center(
          child: Builder(
            builder: (card) => GestureDetector(
              onTap: () => Navigator.of(card).push(openCardRoute<void>(
                  Scaffold(
                    body: Column(children: [
                      SizedBox(
                          height: 200,
                          child: cardCoverHero(tag: 'c', child: cover)),
                      const Text('Detail page'),
                    ]),
                  ),
                  from: card)),
              child: SizedBox(
                width: 200,
                height: 120,
                child: Stack(children: [
                  Positioned.fill(child: cardCoverHero(tag: 'c', child: cover)),
                  const Text('Card label'),
                ]),
              ),
            ),
          ),
        ),
      );
      double shuttle() => tester
          .widget<FadeTransition>(find
              .ancestor(
                  of: find.byWidget(cover).last,
                  matching: find.byType(FadeTransition))
              .first)
          .opacity
          .value;
      final cards =
          find.descendant(of: find.byType(Stack).first, matching: find.byWidget(cover));

      await tester.pumpWidget(app(home));
      await tester.tap(find.byType(GestureDetector).first);
      await tester.pump();
      await tester.pump();
      // Leaving the card: the card still draws its cover and label, and the
      // flying cover is clear.
      expect(cards, findsOneWidget);
      expect(find.text('Card label'), findsOneWidget);
      expect(shuttle(), lessThan(0.2));
      // Mid-flight it is the cover that travels.
      await tester.pump(const Duration(milliseconds: 160));
      expect(shuttle(), greaterThan(0.9));
      await tester.pumpAndSettle();

      Navigator.of(tester.element(find.text('Detail page'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 310));
      // Landing on the card: the flying cover has faded out over it.
      expect(cards, findsOneWidget);
      expect(shuttle(), lessThan(0.2));
      await tester.pumpAndSettle();
      expect(find.text('Card label'), findsOneWidget);
    });

    testWidgets('falls back to fade-through when the card has no rect',
        (tester) async {
      late BuildContext gone;
      await tester.pumpWidget(app(Builder(builder: (context) {
        gone = context;
        return const SizedBox();
      })));
      await tester.pumpWidget(app(const SizedBox()));
      expect(openCardRoute<void>(page, from: gone),
          isA<FadeThroughPageRoute<void>>());
    });

    testWidgets('on iOS the grown page swipes back too', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await tester.pumpWidget(
            app(launcher((card) => openCardRoute<void>(page, from: card))));
        await tester.tap(find.text('Open card'));
        await tester.pumpAndSettle();
        await swipeBack(tester);
        expect(find.text('Detail page'), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    test('ride cover tags differ by place', () {
      expect(rideCoverHeroTag(7, 'home-soon'),
          isNot(rideCoverHeroTag(7, 'home-row')));
    });
  });

  group('BikeLoader', () {
    testWidgets('rides on one ticker and says Loading', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(app(const Center(child: BikeLoader())));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.hasRunningAnimations, isTrue);
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      // With words under it, the words are what is read.
      await tester.pumpWidget(
          app(const Center(child: BikeLoader(label: 'Finding rides'))));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.bySemanticsLabel('Finding rides'), findsOneWidget);
      expect(find.text('Finding rides'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('holds still under reduced motion', (tester) async {
      await tester.pumpWidget(
          app(const Center(child: BikeLoader()), reduced: true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('a fixed value does not tick', (tester) async {
      await tester.pumpWidget(app(const Center(child: BikeLoader(value: .4))));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('stops when its page is covered (TickerMode off)',
        (tester) async {
      await tester.pumpWidget(app(const TickerMode(
          enabled: false, child: Center(child: BikeLoader()))));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('draws on a dark surface too', (tester) async {
      await tester.pumpWidget(app(const Center(child: BikeLoader()),
          theme: AppTheme.dark, reduced: true));
      expect(tester.takeException(), isNull);
    });

    test('the loop rides and loops', () {
      expect(bikeWheelAngle(0), 0);
      expect(bikeWheelAngle(0.55), closeTo(0, 1e-9));
      expect(bikeWindFrame(0, 0.21).opacity, closeTo(0.9, 1e-9));
      expect(bikeWindFrame(0, 0.7).opacity, closeTo(0, 1e-9));
    });
  });

  group('skeletons', () {
    testWidgets('no running tickers under reduced motion', (tester) async {
      await tester.pumpWidget(app(
        const SingleChildScrollView(
          child: Column(children: [
            RideRowListSkeleton(count: 2),
            RideCarouselSkeleton(),
            SkeletonGroup(child: SkeletonLine(widthFactor: .5)),
          ]),
        ),
        reduced: true,
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('the ride page and profile skeletons lay out', (tester) async {
      await tester.pumpWidget(app(
          const Scaffold(body: RidePageSkeleton(coverHeight: 240)),
          reduced: true));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
          app(const Scaffold(body: ProfileSkeleton()), reduced: true));
      expect(tester.takeException(), isNull);
    });

    testWidgets('shimmer sweeps with motion on', (tester) async {
      await tester.pumpWidget(app(const RideRowListSkeleton(count: 1)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue);
    });
  });

  group('RouteRefresh', () {
    testWidgets('calls onRefresh once per pull and shows the loader',
        (tester) async {
      var calls = 0;
      var done = Completer<void>();
      await tester.pumpWidget(app(Scaffold(
        body: RouteRefresh(
          onRefresh: () {
            calls++;
            return done.future;
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              for (var i = 0; i < 30; i++) SizedBox(height: 60, child: Text('Row $i')),
            ],
          ),
        ),
      )));

      await tester.fling(find.text('Row 1'), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(calls, 1);
      expect(find.byType(BikeLoader), findsOneWidget);
      // While it runs, a second pull does not start another.
      await tester.fling(find.text('Row 1'), const Offset(0, 400), 1000);
      await tester.pump(const Duration(milliseconds: 200));
      expect(calls, 1);

      done.complete();
      await tester.pumpAndSettle();
      expect(find.byType(BikeLoader), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);

      done = Completer<void>()..complete();
      await tester.fling(find.text('Row 1'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(calls, 2);
    });
  });

  group('AnswerButton', () {
    Future<void> pumpButton(WidgetTester tester,
        Future<bool> Function()? onPressed,
        {bool reduced = false, VoidCallback? other}) async {
      await tester.pumpWidget(app(
        Scaffold(
          body: Column(children: [
            AnswerButton(
              label: 'Send',
              doneLabel: 'Sent',
              onPressed: onPressed,
            ),
            TextButton(onPressed: other, child: const Text('Other')),
          ]),
        ),
        reduced: reduced,
      ));
    }

    AnswerPhase phaseOf(WidgetTester tester) => tester
        .state<AnswerButtonState>(find.byType(AnswerButton))
        .phase;

    testWidgets('idle, busy, done with the label, then idle again',
        (tester) async {
      final call = Completer<bool>();
      var calls = 0;
      var others = 0;
      await pumpButton(tester, () {
        calls++;
        return call.future;
      }, other: () => others++);
      expect(find.text('Send'), findsOneWidget);

      await tester.tap(find.text('Send'));
      await tester.pump();
      expect(phaseOf(tester), AnswerPhase.busy);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AnswerDots), findsOneWidget);
      expect(find.text('Send'), findsNothing);

      // A second tap does nothing; another control still works.
      await tester.tap(find.byType(AnswerButton));
      await tester.tap(find.text('Other'));
      await tester.pump();
      expect(calls, 1);
      expect(others, 1);

      call.complete(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(phaseOf(tester), AnswerPhase.done);
      expect(find.text('Sent'), findsOneWidget);

      await tester.pump(AnswerButton.doneHold);
      await tester.pumpAndSettle();
      expect(phaseOf(tester), AnswerPhase.idle);
      expect(find.text('Send'), findsOneWidget);
      expect(find.text('Sent'), findsNothing);
    });

    testWidgets('a failure shakes and returns to rest', (tester) async {
      await pumpButton(tester, () async => false);
      await tester.tap(find.text('Send'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(phaseOf(tester), AnswerPhase.idle);
      // Mid-shake the button sits off its place.
      final moved = tester
          .widgetList<Transform>(find.descendant(
              of: find.byType(AnswerButton), matching: find.byType(Transform)))
          .any((t) => t.transform.getTranslation().x.abs() > 0.5);
      expect(moved, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Send'), findsOneWidget);
      expect(find.text('Sent'), findsNothing);
    });

    testWidgets('a throw counts as a failure', (tester) async {
      await pumpButton(tester, () async => throw StateError('offline'),
          reduced: true);
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(phaseOf(tester), AnswerPhase.idle);
      expect(find.text('Send'), findsOneWidget);
    });

    testWidgets('reduced motion: still dots, no shake, settles',
        (tester) async {
      final call = Completer<bool>();
      await pumpButton(tester, () => call.future, reduced: true);
      await tester.tap(find.text('Send'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.hasRunningAnimations, isFalse);
      call.complete(true);
      await tester.pump();
      await tester.pump();
      expect(find.text('Sent'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Send'), findsOneWidget);
    });

    testWidgets('disabled shows its disabled label and ignores taps',
        (tester) async {
      await tester.pumpWidget(app(const Scaffold(
        body: AnswerButton(
          label: 'Request to join',
          disabledLabel: 'Request sent',
          onPressed: null,
          expand: false,
        ),
      )));
      expect(find.text('Request sent'), findsOneWidget);
      await tester.tap(find.text('Request sent'));
      await tester.pump();
      expect(tester.state<AnswerButtonState>(find.byType(AnswerButton)).phase,
          AnswerPhase.idle);
    });
  });

  group('dock and tabs', () {
    Future<void> pumpDock(WidgetTester tester, int current) async {
      tester.view.physicalSize = const Size(390, 844) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          bottomNavigationBar: MainDock(currentIndex: current, onTab: (_) {}),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('the pill sits behind the selected tab, for each tab',
        (tester) async {
      for (var i = 0; i < MainDock.tabs.length; i++) {
        await pumpDock(tester, i);
        final pill = tester.getRect(find.byKey(MainDock.selectionPillKey));
        final icon = tester.getCenter(find.byIcon(MainDock.tabs[i].activeIcon));
        expect(pill.center.dx, closeTo(icon.dx, 0.5), reason: 'tab $i');
        // The well's own 28-high box is centred on the icon too.
        final well = tester.getRect(find
            .descendant(
                of: find.byKey(MainDock.selectionPillKey),
                matching: find.byType(Container))
            .first);
        expect(well.center.dy, closeTo(icon.dy, 0.5), reason: 'tab $i');
      }
    });

    testWidgets('the pill slides between tabs rather than jumping',
        (tester) async {
      await pumpDock(tester, 0);
      final from = tester.getRect(find.byKey(MainDock.selectionPillKey)).left;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          bottomNavigationBar: MainDock(currentIndex: 3, onTab: (_) {}),
        ),
      ));
      await tester.pump(MainDock.pillSlide ~/ 2);
      final mid = tester.getRect(find.byKey(MainDock.selectionPillKey)).left;
      await tester.pumpAndSettle();
      final to = tester.getRect(find.byKey(MainDock.selectionPillKey)).left;
      expect(mid, greaterThan(from));
      expect(mid, lessThan(to));
    });

    testWidgets('FadeIndexedStack keeps every tab\'s state across switches',
        (tester) async {
      Widget shell(int index) => app(FadeIndexedStack(
            index: index,
            children: const [_Counter('A'), _Counter('B')],
          ));
      await tester.pumpWidget(shell(0));
      await tester.tap(find.text('A 0'));
      await tester.pump();
      await tester.tap(find.text('A 1'));
      await tester.pump();
      expect(find.text('A 2'), findsOneWidget);

      await tester.pumpWidget(shell(1));
      await tester.pump(const Duration(milliseconds: 60));
      // Fading in, not yet fully shown.
      final fade = tester.widget<FadeTransition>(find.descendant(
          of: find.byType(FadeIndexedStack),
          matching: find.byType(FadeTransition)));
      expect(fade.opacity.value, lessThan(1));
      await tester.pumpAndSettle();
      expect(fade.opacity.value, 1);

      await tester.pumpWidget(shell(0));
      await tester.pumpAndSettle();
      expect(find.text('A 2'), findsOneWidget);
    });

    testWidgets('FadeIndexedStack does not animate under reduced motion',
        (tester) async {
      Widget shell(int index) => app(
          FadeIndexedStack(
              index: index, children: const [Text('one'), Text('two')]),
          reduced: true);
      await tester.pumpWidget(shell(0));
      await tester.pumpWidget(shell(1));
      await tester.pump();
      final fade = tester.widget<FadeTransition>(find.descendant(
          of: find.byType(FadeIndexedStack),
          matching: find.byType(FadeTransition)));
      expect(fade.opacity.value, 1);
      expect(find.text('two'), findsOneWidget);
    });
  });

  group('page transitions', () {
    /// A home page whose card pushes [route]; the home text is how far the
    /// page beneath has moved.
    /// Pushes [route] and stops 120 ms in; returns where the home text sat
    /// before.
    Future<double> pushMid(WidgetTester tester,
        Route<void> Function(BuildContext card) route,
        {ThemeData? theme}) async {
      await tester.pumpWidget(MaterialApp(
        theme: theme ?? AppTheme.light,
        home: launcher(route),
      ));
      final rest = tester.getTopLeft(find.text('Open card')).dx;
      await tester.tap(find.text('Open card'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      return rest;
    }

    double homeLeft(WidgetTester tester) =>
        tester.getTopLeft(find.text('Open card')).dx;

    testWidgets('iOS detail push: native slide in, page beneath in parallax, '
        'and the same in reverse', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await tester.pumpWidget(app(launcher((_) => fadeThroughRoute(page))));
        final rest = homeLeft(tester);
        await tester.tap(find.text('Open card'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        // Coming in from the right, not fading in place.
        expect(tester.getTopLeft(find.byType(Scaffold).last).dx,
            greaterThan(0));
        expect(find.byType(CupertinoPageTransition), findsWidgets);
        // The page beneath shifts left.
        expect(homeLeft(tester), lessThan(rest - 5));
        await tester.pumpAndSettle();

        // Back: slides right, beneath comes back from the left.
        Navigator.of(tester.element(find.text('Detail page'))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.getTopLeft(find.byType(Scaffold).last).dx,
            greaterThan(0));
        expect(homeLeft(tester), lessThan(rest));
        await tester.pumpAndSettle();
        expect(homeLeft(tester), rest);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('the page beneath a card route stays still, under a scrim',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final rest = await pushMid(
            tester, (card) => openCardRoute<void>(page, from: card));
        expect(homeLeft(tester), rest);
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.text('Detail page'))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(homeLeft(tester), rest);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('the page beneath a task route stays still', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final rest = await pushMid(tester, (_) => slideUpRoute(page));
        expect(homeLeft(tester), rest);
        await tester.pumpAndSettle();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('Android: the theme\'s page transition builder draws it',
        (tester) async {
      final theme = AppTheme.light.copyWith(
        pageTransitionsTheme: const PageTransitionsTheme(builders: {
          TargetPlatform.android: _MarkBuilder(),
        }),
      );
      await pushMid(tester, (_) => fadeThroughRoute(page), theme: theme);
      expect(find.byKey(_MarkBuilder.mark), findsWidgets);
      await tester.pumpAndSettle();
      // And the app's own theme asks for predictive back.
      expect(
          AppTheme.light.pageTransitionsTheme.builders[TargetPlatform.android],
          isA<PredictiveBackPageTransitionsBuilder>());
    });

    testWidgets('reduced motion: a cross-fade and the page beneath still',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      try {
        await tester.pumpWidget(MaterialApp(
            theme: AppTheme.light,
            home: launcher((_) => fadeThroughRoute(page))));
        final rest = homeLeft(tester);
        await tester.tap(find.text('Open card'));
        // The OS setting also shortens every animation to a twentieth.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 8));
        expect(homeLeft(tester), rest);
        expect(tester.getTopLeft(find.byType(Scaffold).last).dx, 0);
        final fades = tester.widgetList<FadeTransition>(find.ancestor(
            of: find.text('Detail page'), matching: find.byType(FadeTransition)));
        expect(fades.any((f) => f.opacity.value > 0 && f.opacity.value < 1),
            isTrue);
        await tester.pumpAndSettle();
      } finally {
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('AfterRouteTransition', () {
    const wait = AfterRouteTransition(
      placeholder: Text('placeholder'),
      child: Text('real child'),
    );

    testWidgets('placeholder while the route animates, then the child',
        (tester) async {
      await tester.pumpWidget(app(launcher((_) => fadeThroughRoute(
          const Scaffold(body: Center(child: wait))))));
      await tester.tap(find.text('Open card'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('placeholder'), findsOneWidget);
      expect(find.text('real child'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('real child'), findsOneWidget);
      expect(find.text('placeholder'), findsNothing);
    });

    testWidgets('the child at once with no animating route', (tester) async {
      await tester.pumpWidget(app(const Scaffold(body: wait)));
      expect(find.text('real child'), findsOneWidget);
      expect(find.text('placeholder'), findsNothing);
    });

    testWidgets('the child at once under reduced motion', (tester) async {
      await tester.pumpWidget(app(
          launcher((_) =>
              fadeThroughRoute(const Scaffold(body: Center(child: wait)))),
          reduced: true));
      await tester.tap(find.text('Open card'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('real child'), findsOneWidget);
      expect(find.text('placeholder'), findsNothing);
      await tester.pumpAndSettle();
    });

    testWidgets('keeps the child\'s state when the placeholder goes',
        (tester) async {
      await tester.pumpWidget(app(launcher((_) => fadeThroughRoute(
          const Scaffold(
              body: AfterRouteTransition(
                  placeholder: SizedBox(), child: _Counter('C')))))));
      await tester.tap(find.text('Open card'));
      await tester.pump();
      final route = ModalRoute.of(tester.element(
          find.byType(AfterRouteTransition, skipOffstage: false)))!
          as TransitionRoute;
      await tester.pump(route.transitionDuration);
      await tester.pump(const Duration(milliseconds: 50));
      // Ready, still fading in.
      expect(find.byType(SizedBox), findsWidgets);
      await tester.tap(find.text('C 0'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('C 1'), findsOneWidget);
    });
  });
}

class _Counter extends StatefulWidget {
  const _Counter(this.name);
  final String name;

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int n = 0;

  @override
  Widget build(BuildContext context) => Center(
        child: TextButton(
          onPressed: () => setState(() => n++),
          child: Text('${widget.name} $n'),
        ),
      );
}

/// A page transition builder that marks what it draws.
class _MarkBuilder extends PageTransitionsBuilder {
  const _MarkBuilder();

  static const Key mark = Key('theme-page-transition');

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context,
          Animation<double> animation, Animation<double> secondaryAnimation,
          Widget child) =>
      KeyedSubtree(key: mark, child: child);
}
