import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/ride_status.dart';
import 'package:flettra_mobile/src/widgets/on_road_pill.dart';

void main() {
  test('a ride is on the road from the start until it ends', () {
    for (final s in ['ongoing', 'paused', 'in_progress', 'Started']) {
      expect(rideIsOnRoad({'status': s}), isTrue, reason: s);
    }
    for (final s in ['scheduled', 'completed', 'cancelled', '', null]) {
      expect(rideIsOnRoad({'status': s}), isFalse, reason: '$s');
    }
    expect(rideIsOver({'status': 'completed'}), isTrue);
    expect(rideIsOver({'status': 'cancelled'}), isTrue);
    expect(rideIsOver({'status': 'ongoing'}), isFalse);
    expect(rideIsOver(null), isFalse);
  });

  test('joining is open only before a ride sets off', () {
    expect(rideTakesRequests({'status': 'scheduled'}), isTrue);
    expect(rideJoinClosed({'status': 'scheduled'}), isNull);

    expect(rideTakesRequests({'status': 'ongoing'}), isFalse);
    expect(rideJoinClosed({'status': 'ongoing'})!.title, 'This ride has started');
    expect(rideJoinClosed({'status': 'paused'})!.title, 'This ride has started');
    expect(rideJoinClosed({'status': 'completed'})!.title, 'This ride is over');
    expect(rideJoinClosed({'status': 'cancelled'})!.title,
        'This ride was cancelled');
    expect(rideJoinClosed({'status': 'ongoing'})!.detail, 'Joining is closed.');
  });

  test('says when a ride started, in the words of the day', () {
    final now = DateTime(2026, 12, 7, 15);
    String label(DateTime at) => rideStartedLabel(
        {'actualStartTime': at.toUtc().toIso8601String()},
        now: now);

    expect(label(DateTime(2026, 12, 7, 6)), 'Started today');
    expect(label(DateTime(2026, 12, 6, 23, 50)), 'Started yesterday');
    expect(label(DateTime(2026, 12, 3, 9)), 'Started 3 Dec');
    expect(rideStartedLabel({'status': 'ongoing'}, now: now), 'Started');
    expect(rideStartedLabel({'actualStartTime': 'soon'}, now: now), 'Started');
  });

  test('counts the host with the riders', () {
    expect(rideRidingLabel({'passengers': []}), '1 riding');
    expect(rideRidingLabel({'passengers': [{}, {}]}), '3 riding');
    expect(rideRidingLabel({}), '1 riding');
  });

  testWidgets('the pill reads as one thing', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const Scaffold(body: Center(child: OnRoadPill())),
    ));
    expect(find.text('On the road'), findsOneWidget);
    expect(find.bySemanticsLabel('On the road'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
