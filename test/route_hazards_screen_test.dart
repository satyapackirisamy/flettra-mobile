import 'package:flettra_mobile/src/screens/ride_route_screen.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/road_hazard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'live_fakes.dart';

/// A straight road north from Mysore: a kilometre is 1/111.2 of a degree.
({double lat, double lng}) _at(double km, {double eastKm = 0}) =>
    (lat: 12.30 + km / 111.2, lng: 76.60 + eastKm / 108.6);
final _route = fakePolyline([_at(0), _at(50), _at(100)]);

void main() {
  RoadHazard hazard(String id, double km, {double eastKm = 0}) => fakeHazard(
      id: id, lat: _at(km, eastKm: eastKm).lat, lng: _at(km, eastKm: eastKm).lng);

  Future<void> open(WidgetTester tester, FakeHazards hazards,
      {String status = 'scheduled', bool withRoute = true}) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: RideRouteScreen(
        ride: fakeRide(
            status: status, extra: {if (withRoute) 'routePolyline': _route}),
        hazardApi: hazards.api,
      ),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  final count = find.byKey(const Key('route-hazard-count'));

  testWidgets('says how many hazards are reported on the route', (tester) async {
    final hazards = FakeHazards([hazard('a', 20), hazard('b', 60)]);
    await open(tester, hazards);
    expect(hazards.reads, 1);
    expect(tester.widget<Text>(count).data, '2 hazards reported on this route');
    // Read only: nothing here reports, confirms or clears.
    expect(find.text('Report'), findsNothing);
    expect(find.text('Still there'), findsNothing);
    expect(find.text('Cleared'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('counts one in the singular', (tester) async {
    await open(tester, FakeHazards([hazard('a', 20)]));
    expect(tester.widget<Text>(count).data, '1 hazard reported on this route');
  });

  testWidgets('leaves out the ones off the road', (tester) async {
    await open(tester, FakeHazards([hazard('a', 20), hazard('far', 40, eastKm: 3)]));
    expect(tester.widget<Text>(count).data, '1 hazard reported on this route');
  });

  testWidgets('says nothing when the road is clear', (tester) async {
    final hazards = FakeHazards();
    await open(tester, hazards);
    expect(hazards.reads, 1);
    expect(count, findsNothing);
  });

  testWidgets('does not ask about a ride that is over', (tester) async {
    final hazards = FakeHazards([hazard('a', 20)]);
    await open(tester, hazards, status: 'completed');
    expect(hazards.reads, 0);
    expect(count, findsNothing);
  });

  testWidgets('shows the route as before when the hazards cannot be read',
      (tester) async {
    final hazards = FakeHazards([hazard('a', 20)])..failNext = StateError('offline');
    await open(tester, hazards);
    expect(count, findsNothing);
    expect(find.textContaining('Wayanad'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
