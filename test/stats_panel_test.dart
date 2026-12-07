import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/leaderboard_screen.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/rider_stats.dart';
import 'package:flettra_mobile/src/widgets/stats_panel.dart';

/// The Stats tab on You and the leaderboard it opens.
void main() {
  final stats = RiderStats.from({
    'totalRides': 12,
    'completedRides': 8,
    'ridesAsDriver': 5,
    'ridesAsPassenger': 7,
    'totalDistanceKm': 2480,
    'compassPoints': 340,
    'rank': 4,
    'nextAbove': {'rank': 3, 'name': 'Arun Raj', 'compassPoints': 400},
    'averageRating': '4.8',
    'totalRatings': 12,
    'topRoutes': [
      {'route': 'Chennai - Pondicherry', 'trips': 4},
    ],
  });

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
  }

  Widget panel({
    RiderStats? data,
    bool failed = false,
    VoidCallback? onRetry,
    VoidCallback? onOpen,
  }) =>
      Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: StatsPanel(
            stats: data,
            failed: failed,
            onRetry: onRetry ?? () {},
            onOpenLeaderboard: onOpen ?? () {},
          ),
        ),
      );

  for (final entry in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
    testWidgets('shows points, rank and the four numbers (${entry.key})',
        (tester) async {
      await show(tester, panel(data: stats), theme: entry.value);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('340'), findsOneWidget);
      expect(find.text('Rank 4'), findsOneWidget);
      expect(find.text('60 points behind Arun at rank 3'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('2,480 km'), findsOneWidget);
      expect(find.text('5 · 7'), findsOneWidget);
      expect(find.text('4.8'), findsOneWidget);
      expect(find.text('5 of 5'), findsOneWidget);
      expect(find.text('Chennai to Pondicherry'), findsOneWidget);
    });
  }

  testWidgets('nothing the old screen invented is carried over', (tester) async {
    await show(tester, panel(data: stats));
    await tester.pumpAndSettle();

    expect(find.textContaining('30-Day'), findsNothing);
    expect(find.textContaining('Money'), findsNothing);
    expect(find.textContaining('WEEKLY'), findsNothing);
  });

  testWidgets('the points card opens the leaderboard', (tester) async {
    var opened = 0;
    await show(tester, panel(data: stats, onOpen: () => opened++));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rank 4'));
    await tester.pumpAndSettle();
    expect(opened, 1);
  });

  testWidgets('a locked badge carries a lock and says how to earn it',
      (tester) async {
    final fresh = RiderStats.from({'rank': 9, 'compassPoints': 0});
    await show(tester, panel(data: fresh));
    await tester.pumpAndSettle();

    expect(find.text('0 of 5'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline_rounded), findsNWidgets(5));
    expect(
      find.bySemanticsLabel('Host badge, locked. Host a ride'),
      findsOneWidget,
    );
    expect(find.text('Routes you host most will show up here.'), findsOneWidget);
    expect(find.text('–'), findsOneWidget, reason: 'no rating is not 0.0');
  });

  testWidgets('fits a small phone at the largest text size', (tester) async {
    await show(
      tester,
      panel(data: stats),
      textScale: 2,
      size: const Size(320, 640),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed load says so and can be retried', (tester) async {
    var retried = 0;
    await show(tester, panel(failed: true, onRetry: () => retried++));

    expect(find.text("Couldn't load your stats"), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(retried, 1);
  });

  group('Leaderboard', () {
    final rows = [
      {'rank': 1, 'id': 'a', 'name': 'Mukesh K', 'compassPoints': 620},
      {'rank': 2, 'id': 'b', 'name': 'Divya V', 'compassPoints': 480},
      {'rank': 3, 'id': 'me', 'name': 'Sathya P', 'compassPoints': 340},
    ];

    testWidgets('lists riders in order and marks your own row', (tester) async {
      await show(
        tester,
        LeaderboardScreen(myId: 'me', myRank: 3, load: () async => rows),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Mukesh K'), findsOneWidget);
      expect(find.text('620'), findsOneWidget);
      expect(find.text('You'), findsOneWidget);
      expect(find.text('Sathya P'), findsNothing);
      expect(
        find.bySemanticsLabel('Rank 3, You, 340 points'),
        findsOneWidget,
      );
    });

    testWidgets('a rider outside the list still sees their own rank',
        (tester) async {
      await show(
        tester,
        LeaderboardScreen(
          myId: 'zz',
          myRank: 27,
          myPoints: 15,
          load: () async => rows.take(2).toList(),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.bySemanticsLabel('Rank 27, You, 15 points'),
        findsOneWidget,
      );
    });

    testWidgets('a failed load can be retried', (tester) async {
      var calls = 0;
      await show(
        tester,
        LeaderboardScreen(load: () async {
          calls++;
          if (calls == 1) throw Exception('offline');
          return rows;
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text("Couldn't load the leaderboard"), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Mukesh K'), findsOneWidget);
    });
  });
}
