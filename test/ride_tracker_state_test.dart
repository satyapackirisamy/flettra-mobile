import 'package:flettra_mobile/src/utils/live_route.dart';
import 'package:flettra_mobile/src/utils/ride_tracker_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 11, 10);

  Map<String, dynamic> ride({
    String? name = 'Wayanad weekend',
    String origin = 'Bengaluru, Karnataka, India',
    String destination = 'Kalpetta, Wayanad, Kerala',
    Map<String, dynamic> extra = const {},
  }) =>
      {
        'name': name,
        'origin': origin,
        'destination': destination,
        'originLat': 12.0,
        'originLng': 77.0,
        'destinationLat': 13.0,
        'destinationLng': 77.0,
        ...extra,
      };

  group('title', () {
    test('the ride name when there is one', () {
      expect(rideTrackerTitle(ride()), 'Wayanad weekend');
    });

    test('else "<origin> to <destination>" with short place names', () {
      expect(rideTrackerTitle(ride(name: null)), 'Bengaluru to Kalpetta');
      expect(rideTrackerTitle(ride(name: '  ')), 'Bengaluru to Kalpetta');
    });

    test('with places missing', () {
      expect(rideTrackerTitle({'destination': 'Ooty, TN'}), 'Ride to Ooty');
      expect(rideTrackerTitle(const {}), 'Live ride');
    });
  });

  test('riders, singular and plural', () {
    expect(ridersOnTheRoad(1), '1 rider on the road');
    expect(ridersOnTheRoad(0), '1 rider on the road');
    expect(ridersOnTheRoad(4), '4 riders on the road');
  });

  group('target and distance', () {
    test('the next stop when there is one ahead', () {
      final s = buildRideTrackerState(
        ride: ride(),
        me: (lat: 12.2, lng: 77.0),
        upNext: const UpNext(name: 'Mysuru, Karnataka', km: 62.3, isStop: true),
        riderCount: 3,
        now: now,
      )!;
      expect(s.target, 'to Mysuru');
      expect(s.distance, '62 km');
      expect(s.riders, '3 riders on the road');
      expect(s.title, 'Wayanad weekend');
      expect(s.staleAfterSeconds, 180);
    });

    test('the destination once the stops are behind', () {
      final s = buildRideTrackerState(
        ride: ride(),
        me: (lat: 12.2, lng: 77.0),
        upNext: const UpNext(name: 'Kalpetta, Wayanad', km: 0.6, isStop: false),
        riderCount: 1,
        now: now,
      )!;
      expect(s.target, 'to Kalpetta');
      expect(s.distance, '600 m');
    });

    test('without an up-next, straight to the destination', () {
      final s = buildRideTrackerState(
        ride: ride(),
        me: (lat: 12.5, lng: 77.0),
        riderCount: 2,
        now: now,
      )!;
      expect(s.target, 'to Kalpetta');
      expect(s.distance, '56 km');
    });

    test('null when my position is not known', () {
      expect(
          buildRideTrackerState(
              ride: ride(), me: null, riderCount: 2, now: now),
          isNull);
    });

    test('null when there is nothing to measure to', () {
      expect(
          buildRideTrackerState(
              ride: const {'name': 'x'},
              me: (lat: 12.0, lng: 77.0),
              riderCount: 2,
              now: now),
          isNull);
    });
  });

  group('time', () {
    // Fixes heading north at [kmh], one a minute, ending now.
    List<TrackFix> trail(double kmh, {int minutes = 5, int everySecs = 60}) {
      final out = <TrackFix>[];
      for (var s = 0; s <= minutes * 60; s += everySecs) {
        final km = kmh * s / 3600;
        out.add((
          lat: 12.0 + km / 111.195,
          lng: 77.0,
          at: now.subtract(Duration(seconds: minutes * 60 - s)),
        ));
      }
      return out;
    }

    test('my own recent speed', () {
      expect(recentSpeedKmh(trail(60), now), closeTo(60, 0.5));
    });

    test('no speed with one fix, or fixes under a minute apart', () {
      expect(recentSpeedKmh(trail(60).sublist(0, 1), now), isNull);
      expect(
          recentSpeedKmh([
            (lat: 12.0, lng: 77.0, at: now.subtract(const Duration(seconds: 30))),
            (lat: 12.1, lng: 77.0, at: now),
          ], now),
          isNull);
    });

    test('only the last ten minutes count', () {
      final old = [
        (lat: 11.0, lng: 77.0, at: now.subtract(const Duration(minutes: 30))),
        ...trail(40),
      ];
      expect(recentSpeedKmh(old, now), closeTo(40, 0.5));
    });

    test('the planned pace from the estimate', () {
      expect(
          plannedSpeedKmh({'estimatedDistanceKm': 120, 'estimatedDurationMin': 180}),
          closeTo(40, 1e-9));
      expect(plannedSpeedKmh({'estimatedDistanceKm': 120}), isNull);
      expect(
          plannedSpeedKmh({'estimatedDistanceKm': 0, 'estimatedDurationMin': 60}),
          isNull);
      expect(
          plannedSpeedKmh({'estimatedDistanceKm': '90', 'estimatedDurationMin': '90'}),
          closeTo(60, 1e-9));
    });

    test('my speed first, else the plan, else none; kept within 10-110', () {
      expect(trackerSpeedKmh(recentKmh: 50, plannedKmh: 40), 50);
      // Crawling or stopped: the plan instead.
      expect(trackerSpeedKmh(recentKmh: 4, plannedKmh: 40), 40);
      expect(trackerSpeedKmh(recentKmh: null, plannedKmh: 40), 40);
      expect(trackerSpeedKmh(recentKmh: 4, plannedKmh: null), isNull);
      expect(trackerSpeedKmh(), isNull);
      expect(trackerSpeedKmh(recentKmh: 180), 110);
      expect(trackerSpeedKmh(plannedKmh: 5), 10);
    });

    test('formatting', () {
      expect(formatTrackerMinutes(0.2), '1 min');
      expect(formatTrackerMinutes(12.4), '12 min');
      expect(formatTrackerMinutes(59.4), '59 min');
      expect(formatTrackerMinutes(59.6), '1 h');
      expect(formatTrackerMinutes(70), '1 h 10 min');
      expect(formatTrackerMinutes(72), '1 h 10 min');
      expect(formatTrackerMinutes(118), '2 h');
      expect(formatTrackerMinutes(121), '2 h');
      expect(formatTrackerMinutes(153), '2 h 35 min');
    });

    test('in the state: from my speed, the plan, or not at all', () {
      const next = UpNext(name: 'Mysuru', km: 30, isStop: true);
      RideTrackerState build(Map<String, dynamic> r, List<TrackFix> t) =>
          buildRideTrackerState(
            ride: r,
            me: (lat: 12.0, lng: 77.0),
            upNext: next,
            riderCount: 2,
            myTrail: t,
            now: now,
          )!;
      expect(build(ride(), trail(60)).time, '30 min');
      final planned = ride(
          extra: {'estimatedDistanceKm': 120, 'estimatedDurationMin': 240});
      expect(build(planned, const []).time, '1 h');
      expect(build(ride(), const []).time, isNull);
    });
  });

  group('progress', () {
    test('along the route when there is one', () {
      final line = RouteLine.of(const [
        (lat: 12.0, lng: 77.0),
        (lat: 13.0, lng: 77.0),
      ])!;
      final p = trackerProgress(
          ride: ride(), me: (lat: 12.25, lng: 77.0), route: line);
      expect(p, closeTo(0.25, 0.01));
    });

    test('else from straight-line distances', () {
      expect(trackerProgress(ride: ride(), me: (lat: 12.5, lng: 77.0)),
          closeTo(0.5, 0.01));
    });

    test('kept between 0 and 1', () {
      expect(trackerProgress(ride: ride(), me: (lat: 11.0, lng: 77.0)), 0);
      expect(trackerProgress(ride: ride(), me: (lat: 13.0, lng: 77.0)), 1);
    });

    test('null without the coordinates', () {
      expect(
          trackerProgress(
              ride: const {'destinationLat': 13.0, 'destinationLng': 77.0},
              me: (lat: 12.5, lng: 77.0)),
          isNull);
    });
  });

  group('warning', () {
    String name(String id) => switch (id) {
          'host-1' => 'Vikram S',
          'r-2' => 'Asha',
          _ => 'A rider',
        };

    test('an SOS beats a rider behind', () {
      expect(
          trackerWarning(
            sos: (userId: 'r-2', name: 'Asha Menon'),
            lagging: const [(userId: 'host-1', kmBehind: 8)],
            myId: 'me-1',
            nameOf: name,
          ),
          'SOS from Asha');
    });

    test('my own SOS', () {
      expect(trackerWarning(sos: (userId: 'me-1', name: 'Me'), myId: 'me-1'),
          'You sent an SOS');
    });

    test('the rider furthest behind, in whole km', () {
      expect(
          trackerWarning(
            lagging: const [
              (userId: 'r-2', kmBehind: 5.2),
              (userId: 'host-1', kmBehind: 6.4),
            ],
            myId: 'me-1',
            nameOf: name,
          ),
          'Vikram is 6 km behind');
    });

    test('never under the threshold', () {
      expect(
          trackerWarning(
              lagging: const [(userId: 'r-2', kmBehind: 4.6)], nameOf: name),
          'Asha is 5 km behind');
    });

    test('me behind', () {
      expect(
          trackerWarning(
              lagging: const [(userId: 'me-1', kmBehind: 6)], myId: 'me-1'),
          "You're 6 km behind the group");
    });

    test('none', () {
      expect(trackerWarning(), isNull);
    });
  });

  group('the state', () {
    test('equal by value, and its map has the agreed keys', () {
      RideTrackerState make() => buildRideTrackerState(
            ride: ride(),
            me: (lat: 12.5, lng: 77.0),
            upNext: const UpNext(name: 'Mysuru', km: 4, isStop: true),
            riderCount: 2,
            lagging: const [(userId: 'r-2', kmBehind: 7)],
            nameOf: (_) => 'Asha',
            now: now,
          )!;
      expect(make(), make());
      expect(make().hashCode, make().hashCode);
      final map = make().toMap();
      expect(map.keys.toSet(), {
        'title',
        'riders',
        'distance',
        'target',
        'time',
        'progress',
        'warning',
        'staleAfterSeconds',
      });
      expect(map['distance'], '4 km');
      expect(map['warning'], 'Asha is 7 km behind');
      expect(map['time'], isNull);
      expect(map['progress'], isA<double>());
      expect(map['staleAfterSeconds'], 180);
    });
  });
}
