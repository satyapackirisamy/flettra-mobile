import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/utils/route_options.dart';

/// Google's own example: (38.5, -120.2), (40.7, -120.95), (43.252, -126.453).
const _poly = '_p~iF~ps|U_ulLnnqC_mqNvxq`@';

Map<String, dynamic> _route(String id, String via,
        {num km = 600, num min = 690, List<String> tags = const []}) =>
    {
      'id': id,
      'via': via,
      'distanceKm': km,
      'durationMin': min,
      'polyline': _poly,
      'tags': tags,
      'origin': {'lat': 13.08, 'lng': 80.27},
      'destination': {'lat': 11.6, 'lng': 76.08},
      'stops': [
        {'name': 'Bengaluru', 'lat': 12.97, 'lng': 77.59},
      ],
    };

void main() {
  group('parseRoutes', () {
    test('reads the routes in the order sent', () {
      final routes = parseRoutes({
        'available': true,
        'routes': [
          _route('a', 'Bengaluru and Mysore', tags: ['fastest']),
          _route('b', 'Salem and Ooty', km: 640, min: 840),
          _route('c', 'Salem and Coimbatore', km: 580, tags: ['shortest']),
        ],
      });
      expect(routes.map((r) => r.via),
          ['Bengaluru and Mysore', 'Salem and Ooty', 'Salem and Coimbatore']);
      final first = routes.first;
      expect(first.id, 'a');
      expect(first.fastest, isTrue);
      expect(first.tagLabel, 'Fastest');
      expect(routes.last.tagLabel, 'Shortest');
      expect(routes[1].tagLabel, isNull);
      expect(first.points, hasLength(3));
      expect(first.origin, (lat: 13.08, lng: 80.27));
      expect(first.stops.single.name, 'Bengaluru');
    });

    test('takes off the envelope if it is still on', () {
      final routes = parseRoutes({
        'success': true,
        'data': {
          'available': true,
          'routes': [_route('a', 'Hosur')],
        },
      });
      expect(routes.single.via, 'Hosur');
    });

    test('drops a leading "via" from the label', () {
      final routes = parseRoutes({
        'available': true,
        'routes': [_route('a', 'via Hosur')],
      });
      expect(routes.single.via, 'Hosur');
    });

    test('is empty when the feature is off', () {
      final body = {
        'available': false,
        'routes': [_route('a', 'Hosur')],
      };
      expect(parseRoutes(body), isEmpty);
      expect(routesSwitchedOff(body), isTrue);
      expect(routesSwitchedOff({'available': true, 'routes': []}), isFalse);
    });

    test('ignores junk', () {
      for (final junk in [
        null,
        'nope',
        42,
        [],
        {},
        {'available': true},
        {'available': true, 'routes': 'x'},
        {'available': 'yes', 'routes': []},
      ]) {
        expect(parseRoutes(junk), isEmpty, reason: '$junk');
      }
      final routes = parseRoutes({
        'available': true,
        'routes': [
          'x',
          {'via': '', 'distanceKm': 10, 'durationMin': 10},
          {'via': 'A', 'distanceKm': -1, 'durationMin': 10},
          {'via': 'B', 'distanceKm': 10},
          {
            'via': 'C',
            'distanceKm': '12',
            'durationMin': 30,
            'tags': ['fastest', 3],
            'polyline': 7,
            'origin': {'lat': 200, 'lng': 0},
            'stops': [
              {'name': 'X'},
              {'name': 'Y', 'lat': 1, 'lng': 2},
            ],
          },
        ],
      });
      expect(routes, hasLength(1));
      final c = routes.single;
      expect(c.via, 'C');
      expect(c.distanceKm, 12);
      expect(c.tags, ['fastest']);
      expect(c.polyline, '');
      expect(c.origin, isNull);
      expect(c.stops.single.name, 'Y');
    });

    test('keeps at most three', () {
      final routes = parseRoutes({
        'available': true,
        'routes': [for (var i = 0; i < 5; i++) _route('$i', 'R$i')],
      });
      expect(routes, hasLength(3));
    });
  });

  group('the fields a ride is saved with', () {
    test('carry the label after a rename and the route itself', () {
      final r = parseRoutes({
        'available': true,
        'routes': [_route('a', 'Bengaluru and Mysore', min: 689.6)],
      }).single;
      final fields = r.toRideFields('the coast road');
      expect(fields['routeVia'], 'the coast road');
      expect(fields['routePolyline'], _poly);
      expect(fields['estimatedDistanceKm'], 600);
      expect(fields['estimatedDurationMin'], 690);
      expect(fields['originLat'], 13.08);
      expect(fields['originLng'], 80.27);
      expect(fields['destinationLat'], 11.6);
      expect(fields['destinationLng'], 76.08);
      expect(fields['waypoints'], [
        {'name': 'Bengaluru', 'lat': 12.97, 'lng': 77.59},
      ]);
    });

    test('a saved ride gives its route back', () {
      final r = RouteOption.fromRide({
        'routeVia': 'the coast road',
        'routePolyline': _poly,
        'estimatedDistanceKm': 600,
        'estimatedDurationMin': 690,
        'originLat': 13.08,
        'originLng': 80.27,
        'destinationLat': '11.6',
        'destinationLng': '76.08',
        'waypoints': [
          {'name': 'Bengaluru', 'lat': 12.97, 'lng': 77.59},
        ],
      })!;
      expect(r.via, 'the coast road');
      expect(r.destination, (lat: 11.6, lng: 76.08));
      expect(r.stops.single.name, 'Bengaluru');
      expect(RouteOption.fromRide({'routeVia': null}), isNull);
      expect(RouteOption.fromRide({'routeVia': '  '}), isNull);
    });
  });

  group('formatting', () {
    test('distance uses Indian grouping', () {
      expect(formatDistanceKm(600), '600 km');
      expect(formatDistanceKm(599.6), '600 km');
      expect(formatDistanceKm(1250), '1,250 km');
      expect(formatDistanceKm(123456), '1,23,456 km');
      expect(formatDistanceKm(12345678), '1,23,45,678 km');
      expect(groupIndian(0), '0');
      expect(groupIndian(-1234), '-1,234');
    });

    test('duration is hours and minutes', () {
      expect(formatDuration(690), 'about 11 h 30 min');
      expect(formatDuration(840), 'about 14 h');
      expect(formatDuration(740), 'about 12 h 20 min');
      expect(formatDuration(45), 'about 45 min');
      expect(formatDuration(1), 'about 5 min');
      expect(formatDuration(118), 'about 2 h');
    });

    test('town names compare without case or extra spaces', () {
      expect(normalizeTown('  Wayanad '), 'wayanad');
      expect(normalizeTown('Navi   Mumbai'), normalizeTown('navi mumbai'));
    });

    test('summary joins the two', () {
      final r = parseRoutes({
        'available': true,
        'routes': [_route('a', 'X')],
      }).single;
      expect(routeSummary(r), '600 km · about 11 h 30 min');
    });
  });

  group('RouteProjection', () {
    const box = Size(300, 120);
    final points = [
      (lat: 13.08, lng: 80.27),
      (lat: 12.97, lng: 77.59),
      (lat: 12.30, lng: 76.64),
      (lat: 11.60, lng: 76.08),
    ];

    test('puts every point inside the box, less the padding', () {
      final p = RouteProjection.fit(points, box,
          horizontalPadding: 28, verticalPadding: 24);
      for (final pt in points) {
        final o = p.project(pt);
        expect(o.dx, inInclusiveRange(28 - 1e-6, 300 - 28 + 1e-6));
        expect(o.dy, inInclusiveRange(24 - 1e-6, 120 - 24 + 1e-6));
      }
      // East is right, north is up.
      expect(p.project(points.first).dx, greaterThan(p.project(points.last).dx));
      expect(p.project(points.first).dy, lessThan(p.project(points.last).dy));
    });

    test('keeps the shape: one scale for both directions', () {
      // A square of a degree each way near the equator stays square.
      final square = [
        (lat: 0.0, lng: 0.0),
        (lat: 1.0, lng: 0.0),
        (lat: 1.0, lng: 1.0),
        (lat: 0.0, lng: 1.0),
      ];
      final p = RouteProjection.fit(square, box);
      final a = p.project(square[0]);
      final b = p.project(square[1]);
      final c = p.project(square[3]);
      final height = (a.dy - b.dy).abs();
      final width = (c.dx - a.dx).abs();
      expect(width / height, closeTo(1, 0.001));
      // Fitted to the shorter side and centred along the longer one.
      expect(height, closeTo(120, 0.001));
      expect((a.dx + c.dx) / 2, closeTo(150, 0.001));
    });

    test('copes with one point and with a straight line', () {
      final one = RouteProjection.fit([(lat: 10.0, lng: 10.0)], box);
      expect(one.project((lat: 10.0, lng: 10.0)), const Offset(150, 60));

      final line = RouteProjection.fit(
          [(lat: 10.0, lng: 10.0), (lat: 10.0, lng: 12.0)], box,
          horizontalPadding: 20);
      expect(line.project((lat: 10.0, lng: 10.0)).dx, closeTo(20, 1e-6));
      expect(line.project((lat: 10.0, lng: 12.0)).dx, closeTo(280, 1e-6));
      expect(line.project((lat: 10.0, lng: 12.0)).dy, closeTo(60, 1e-6));
    });
  });
}
