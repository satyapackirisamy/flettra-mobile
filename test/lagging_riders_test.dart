import 'package:flettra_mobile/src/utils/lagging_riders.dart';
import 'package:flettra_mobile/src/utils/live_route.dart';
import 'package:flutter_test/flutter_test.dart';

/// A straight road due north from (12.0, 77.0): one degree of latitude is
/// about 111 km.
final RouteLine _road = RouteLine.of([
  for (var i = 0; i <= 20; i++) (lat: 12.0 + i * 0.05, lng: 77.0),
])!;

final DateTime _now = DateTime(2026, 12, 11, 10);

RiderFix _fix(String id, double lat, {double lng = 77.0, int minsAgo = 0}) =>
    (userId: id, lat: lat, lng: lng, at: _now.subtract(Duration(minutes: minsAgo)));

/// Kilometres north of the start, as a latitude.
double _km(double km) => 12.0 + km / 111.2;

void main() {
  group('laggingRiders with a route', () {
    test('a rider 8 km behind the rest is flagged, with how far', () {
      final out = laggingRiders(
        fixes: [
          _fix('a', _km(40)),
          _fix('b', _km(41)),
          _fix('c', _km(39.5)),
          _fix('r', _km(32)),
        ],
        now: _now,
        route: _road,
      );
      expect(out.map((l) => l.userId), ['r']);
      expect(out.single.kmBehind, closeTo(8, 0.3));
    });

    test('4 km back is not enough', () {
      final out = laggingRiders(
        fixes: [_fix('a', _km(40)), _fix('b', _km(40)), _fix('r', _km(36))],
        now: _now,
        route: _road,
      );
      expect(out, isEmpty);
    });

    test('one rider far ahead does not make the group look behind', () {
      final out = laggingRiders(
        fixes: [_fix('a', _km(40)), _fix('b', _km(41)), _fix('r', _km(55))],
        now: _now,
        route: _road,
      );
      expect(out, isEmpty);
    });

    test('the one ahead is never "behind"', () {
      final out = laggingRiders(
        fixes: [_fix('a', _km(20)), _fix('b', _km(30))],
        now: _now,
        route: _road,
      );
      expect(out.map((l) => l.userId), ['a']);
    });

    test('positions older than ten minutes are left out', () {
      final out = laggingRiders(
        fixes: [
          _fix('a', _km(40)),
          _fix('b', _km(40)),
          _fix('r', _km(20), minsAgo: 11),
        ],
        now: _now,
        route: _road,
      );
      expect(out, isEmpty);
    });

    test('fewer than two sharing riders gives nothing', () {
      expect(laggingRiders(fixes: [_fix('a', _km(40))], now: _now, route: _road),
          isEmpty);
      expect(
          laggingRiders(
              fixes: [_fix('a', _km(40)), _fix('b', _km(10), minsAgo: 30)],
              now: _now,
              route: _road),
          isEmpty);
    });

    test('only the newest fix of each rider counts', () {
      final out = laggingRiders(
        fixes: [
          _fix('a', _km(40)),
          _fix('b', _km(40)),
          _fix('r', _km(20), minsAgo: 3),
          _fix('r', _km(39), minsAgo: 1),
        ],
        now: _now,
        route: _road,
      );
      expect(out, isEmpty);
    });

    test('a rider beside the road is measured along it', () {
      // 2 km east of the road, level with the others: not behind.
      final out = laggingRiders(
        fixes: [
          _fix('a', _km(40)),
          _fix('b', _km(40)),
          _fix('r', _km(40), lng: 77.0 + 2 / 109),
        ],
        now: _now,
        route: _road,
      );
      expect(out, isEmpty);
    });
  });

  group('routes that come back on themselves', () {
    // 30 km north, then back down the same road to the start.
    final outAndBack = RouteLine.of([
      for (var i = 0; i <= 30; i++) (lat: _km(i.toDouble()), lng: 77.0),
      for (var i = 29; i >= 0; i--) (lat: _km(i.toDouble()), lng: 77.0),
    ])!;

    test('a rider on the way back is measured on the way back', () {
      // Three riders on the return leg, 50 km along; one still going out,
      // 10 km along. Where they meet is the same stretch of road.
      final progress = <String, double>{'a': 48, 'b': 49, 'c': 47, 'r': 9};
      final out = laggingRiders(
        fixes: [
          _fix('a', _km(12)),
          _fix('b', _km(11)),
          _fix('c', _km(13)),
          _fix('r', _km(10)),
        ],
        now: _now,
        route: outAndBack,
        progress: progress,
      );
      expect(out.map((l) => l.userId), ['r']);
      expect(out.single.kmBehind, closeTo(38, 0.5));
      expect(progress['a'], closeTo(48, 0.5));
      expect(progress['r'], closeTo(10, 0.5));
    });

    test('without what came before, the nearest stretch is taken', () {
      // Nobody can be told apart on the shared road; nobody is flagged.
      final out = laggingRiders(
        fixes: [_fix('a', _km(12)), _fix('b', _km(11)), _fix('r', _km(10))],
        now: _now,
        route: outAndBack,
      );
      expect(out, isEmpty);
    });
  });

  test('a rider more than 1 km off the route is left out', () {
    final out = laggingRiders(
      fixes: [
        _fix('a', _km(40)),
        _fix('b', _km(40)),
        // Level with the start but 3 km east: not on the road at all.
        _fix('r', _km(2), lng: 77.0 + 3 / 109),
      ],
      now: _now,
      route: _road,
    );
    expect(out, isEmpty);
  });

  group('laggingRiders without a route', () {
    const dest = (lat: 13.0, lng: 77.0);

    test('far from the group and farther from the end: behind', () {
      final out = laggingRiders(
        fixes: [_fix('a', _km(40)), _fix('b', _km(41)), _fix('r', _km(30))],
        now: _now,
        destination: dest,
      );
      expect(out.map((l) => l.userId), ['r']);
      expect(out.single.kmBehind, closeTo(10, 0.5));
    });

    test('far from the group but nearer the end: ahead, not behind', () {
      final out = laggingRiders(
        fixes: [_fix('a', _km(40)), _fix('b', _km(41)), _fix('r', _km(55))],
        now: _now,
        destination: dest,
      );
      expect(out, isEmpty);
    });

    test('without a destination nobody can be called behind', () {
      final out = laggingRiders(
        fixes: [_fix('a', _km(40)), _fix('b', _km(41)), _fix('r', _km(10))],
        now: _now,
      );
      expect(out, isEmpty);
    });
  });

  group('stillFor', () {
    RiderFix at(int minsAgo, double metresNorth) =>
        _fix('r', 12.5 + metresNorth / 111200, minsAgo: minsAgo);

    test('measures the run of fixes within 100 m of the newest', () {
      final history = [at(12, 0), at(8, 2000), at(6, 2030), at(3, 2050), at(0, 2060)];
      expect(stillFor(history), const Duration(minutes: 8));
    });

    test('moving gives zero', () {
      expect(stillFor([at(2, 0), at(1, 500), at(0, 1000)]), Duration.zero);
      expect(stillFor([at(0, 0)]), Duration.zero);
    });
  });

  group('upNextFor', () {
    final stops = [
      (name: 'Krishnagiri', lat: _km(30), lng: 77.0),
      (name: 'Hosur', lat: _km(60), lng: 77.0),
    ];
    final dest = (name: 'Mysore', lat: _road.end.lat, lng: _road.end.lng);

    test('the next stop ahead and how far along the route', () {
      final next = upNextFor(
          me: (lat: _km(10), lng: 77.0), stops: stops, line: _road, destination: dest)!;
      expect(next.name, 'Krishnagiri');
      expect(next.isStop, isTrue);
      expect(next.km, closeTo(20, 0.3));
    });

    test('past every stop: the destination', () {
      final next = upNextFor(
          me: (lat: _km(70), lng: 77.0), stops: stops, line: _road, destination: dest)!;
      expect(next.name, 'Mysore');
      expect(next.isStop, isFalse);
      expect(next.km, closeTo(_road.lengthKm - 70, 0.5));
    });

    test('without my position there is nothing to say', () {
      expect(upNextFor(me: null, stops: stops, line: _road, destination: dest), isNull);
    });

    test('without a route or destination there is nothing to say', () {
      expect(upNextFor(me: (lat: _km(10), lng: 77.0), stops: stops), isNull);
    });
  });

  test('formatKm', () {
    expect(formatKm(0.42), '420 m');
    expect(formatKm(8.2), '8 km');
    expect(formatKm(142.6), '143 km');
  });

  test('rideStopsOf orders by order and skips stops without a position', () {
    final stops = rideStopsOf({
      'waypoints': [
        {'name': 'B', 'lat': 12.5, 'lng': 77.1, 'order': 2},
        {'name': 'A', 'lat': '12.2', 'lng': '77.0', 'order': 1},
        {'name': 'C'},
      ],
    });
    expect(stops.map((s) => s.name), ['A', 'B']);
  });
}
