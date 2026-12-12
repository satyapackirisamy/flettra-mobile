import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/motion.dart';

/// The bike loader's motion, its reduced-motion still, and the Home
/// pull-to-refresh that shows it.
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

  group('motion', () {
    test('wheels turn once every 0.55 s, clockwise', () {
      expect(bikeWheelAngle(0), 0);
      expect(bikeWheelAngle(0.275), closeTo(math.pi, 1e-9));
      expect(bikeWheelAngle(0.1375), closeTo(math.pi / 2, 1e-9));
      expect(bikeWheelAngle(0.55 + 0.275), closeTo(math.pi, 1e-9));
    });

    test('body bobs 0 to -1.2 and back over 0.42 s', () {
      expect(bikeBobOffset(0), 0);
      expect(bikeBobOffset(0.21), closeTo(-1.2, 1e-9));
      expect(bikeBobOffset(0.42), closeTo(0, 1e-9));
      // Eased: a quarter of the way is half the lift.
      expect(bikeBobOffset(0.105), closeTo(-0.6, 1e-3));
      expect(bikeBobOffset(0.315), closeTo(-0.6, 1e-3));
    });

    test('road dashes run 19 over 0.38 s', () {
      expect(bikeRoadDashOffset(0), 0);
      expect(bikeRoadDashOffset(0.19), closeTo(9.5, 1e-9));
      expect(bikeRoadDashOffset(0.38 + 0.095), closeTo(4.75, 1e-9));
    });

    test('wind lines stream with 0, 0.23 and 0.46 s delays', () {
      // First line: 8 → -10 over 0.7 s, opacity 0 → 0.9 at 30 % → 0.
      var f = bikeWindFrame(0, 0);
      expect(f.dx, 8);
      expect(f.opacity, 0);
      f = bikeWindFrame(0, 0.21);
      expect(f.dx, closeTo(8 - 18 * 0.3, 1e-9));
      expect(f.opacity, closeTo(0.9, 1e-9));
      f = bikeWindFrame(0, 0.455);
      expect(f.dx, closeTo(-3.7, 1e-9));
      expect(f.opacity, closeTo(0.45, 1e-9));
      expect(bikeWindFrame(0, 0.7).opacity, closeTo(0, 1e-9));

      // Second line waits 0.23 s, the third 0.46 s.
      expect(bikeWindFrame(1, 0.2).opacity, 0);
      expect(bikeWindFrame(1, 0.23).opacity, closeTo(0, 1e-9));
      f = bikeWindFrame(1, 0.23 + 0.21);
      expect(f.opacity, closeTo(0.9, 1e-9));
      expect(f.dx, closeTo(2.6, 1e-9));
      expect(bikeWindFrame(2, 0.45).opacity, 0);
      f = bikeWindFrame(2, 0.46 + 0.21);
      expect(f.opacity, closeTo(0.9, 1e-9));
      expect(f.dx, closeTo(2.6, 1e-9));
      // And they keep looping.
      expect(bikeWindFrame(2, 0.46 + 0.7 + 0.21).opacity, closeTo(0.9, 1e-9));
    });
  });

  group('BikeLoader', () {
    testWidgets('rides with one ticker and keeps the 124:72 ratio',
        (tester) async {
      await tester.pumpWidget(
          app(const Scaffold(body: Center(child: BikeLoader(width: 62)))));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue);
      final paint = tester.widget<CustomPaint>(find.descendant(
          of: find.byType(BikeLoader), matching: find.byType(CustomPaint)));
      expect(paint.size, const Size(62, 36));
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    });

    testWidgets('reduced motion: a still drawing, nothing ticks',
        (tester) async {
      await tester.pumpWidget(app(
          const Scaffold(body: Center(child: BikeLoader(label: 'Finding rides'))),
          reduced: true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.text('Finding rides'), findsOneWidget);
      // The still frame has no wind: 7 road dashes, 4 spokes, the seat,
      // 3 rider strokes and the visor are its only lines.
      final paint = find.descendant(
          of: find.byType(BikeLoader), matching: find.byType(CustomPaint));
      expect(paint, paintsExactlyCountTimes(#drawLine, 16));
    });

    testWidgets('a fixed value holds still', (tester) async {
      await tester.pumpWidget(app(
          const Scaffold(body: Center(child: BikeLoader(value: 0.5)))));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('builds in both themes', (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await tester.pumpWidget(app(
            const Scaffold(body: Center(child: BikeLoader(label: 'Loading'))),
            theme: theme));
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('stops under TickerMode off', (tester) async {
      await tester.pumpWidget(app(const Scaffold(
          body: TickerMode(enabled: false, child: BikeLoader()))));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('RouteRefresh', () {
    Widget list(Future<void> Function() onRefresh) => Scaffold(
          body: RouteRefresh(onRefresh: onRefresh, child: _rows()),
        );

    /// Pulls and pumps 20 ms frames until [onRefresh] has been called, so
    /// the clock below starts when the refresh does.
    Future<void> pull(WidgetTester tester, int Function() calls) async {
      final before = calls();
      await tester.fling(find.text('Row 1'), const Offset(0, 400), 1000);
      for (var i = 0; i < 50 && calls() == before; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(calls(), before + 1);
    }

    testWidgets('once per pull, lingers 700 ms, data applied at once',
        (tester) async {
      var calls = 0;
      var applied = false;
      await tester.pumpWidget(app(list(() async {
        calls++;
        applied = true;
      })));

      await pull(tester, () => calls);
      expect(applied, isTrue);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(BikeLoader), findsOneWidget);
      // It rides while it lingers.
      expect(tester.hasRunningAnimations, isTrue);

      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(BikeLoader), findsOneWidget, reason: 'at 600 ms');
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(BikeLoader), findsNothing);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);

      await pull(tester, () => calls);
      expect(calls, 2);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(BikeLoader), findsNothing);
    });

    testWidgets('a slow refresh ends when the data arrives',
        (tester) async {
      var calls = 0;
      final done = Completer<void>();
      await tester.pumpWidget(app(list(() {
        calls++;
        return done.future;
      })));
      await pull(tester, () => calls);
      await tester.pump(const Duration(milliseconds: 300));
      // A second pull while it runs starts nothing.
      await tester.fling(find.text('Row 1'), const Offset(0, 400), 1000);
      await tester.pump(const Duration(milliseconds: 900));
      expect(calls, 1);
      expect(find.byType(BikeLoader), findsOneWidget);
      done.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(BikeLoader), findsNothing);
      await tester.pumpAndSettle();
    });

    testWidgets('dispose mid-linger leaves no timers', (tester) async {
      var calls = 0;
      await tester.pumpWidget(app(list(() async => calls++)));
      await pull(tester, () => calls);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(BikeLoader), findsOneWidget);
      await tester.pumpWidget(app(const SizedBox()));
      await tester.pump(const Duration(seconds: 1));
    });
  });
}

Widget _rows() => ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        for (var i = 0; i < 30; i++)
          SizedBox(height: 60, child: Text('Row $i')),
      ],
    );
