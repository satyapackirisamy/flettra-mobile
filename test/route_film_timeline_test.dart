import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/services/api_recap.dart';
import 'package:flettra_mobile/src/utils/polyline.dart';
import 'package:flettra_mobile/src/utils/route_film.dart';

import 'route_film_fakes.dart';

const _sizes = <Size>[
  Size(1080, 1920),
  Size(1080, 1080),
  Size(720, 1280),
  Size(720, 720),
  Size(225, 400),
];

/// Every frame of a film, as the exporter steps through it.
Iterable<RouteFilmFrame> _frames(RouteFilmTimeline timeline) sync* {
  for (var i = 0; i < timeline.frameCount; i++) {
    yield timeline.at(timeline.tOfFrame(i));
  }
}

RideRecap _recap({
  Object? polyline,
  Object? distance = 265,
  bool estimate = false,
  int days = 1,
  String? name = 'Coorg coffee run',
}) =>
    RideRecap.fromJson({
      'rideId': 'r1',
      'name': name,
      'origin': 'Bengaluru, Karnataka, India',
      'destination': 'Madikeri, Karnataka',
      'routePolyline': polyline,
      'startDate': '2026-12-14',
      'endDate': '2026-12-14',
      'days': days,
      'distanceKm': distance,
      'distanceIsEstimate': estimate,
      'riders': [
        {'id': 'u1', 'firstName': 'Vikram', 'lastName': 'Rao', 'isHost': true},
        {'id': 'u2', 'firstName': 'Priya', 'lastName': 'S'},
        {'id': 'u3', 'firstName': 'Arun', 'lastName': 'K'},
        {'id': 'u4', 'firstName': 'Sara', 'lastName': 'M'},
      ],
    });

/// Google's encoded polyline form, as the server stores a route.
String _encode(List<RoutePoint> points) {
  final out = StringBuffer();
  var lastLat = 0, lastLng = 0;
  void write(int value) {
    var v = value < 0 ? ~(value << 1) : (value << 1);
    while (v >= 0x20) {
      out.writeCharCode((0x20 | (v & 0x1f)) + 63);
      v >>= 5;
    }
    out.writeCharCode(v + 63);
  }

  for (final p in points) {
    final lat = (p.lat * 1e5).round(), lng = (p.lng * 1e5).round();
    write(lat - lastLat);
    write(lng - lastLng);
    lastLat = lat;
    lastLng = lng;
  }
  return out.toString();
}

void main() {
  group('what the film says', () {
    test('the stats line reads distance, time, riders', () {
      final spec = specOf(bengaluruToMadikeri);
      expect(spec.statsLine, '265 km · 6 h 10 min · 4 riders');
      expect(spec.detailLine, '6 h 10 min · 4 riders');
      expect(spec.detailItems, ['6 h 10 min', '4 riders']);
      expect(spec.placesLine, 'Bengaluru to Madikeri');
    });

    test('a planned distance is never stated as ridden', () {
      final spec = specOf(bengaluruToMadikeri, planned: true);
      expect(spec.statsLine, '265 km planned · 6 h 10 min · 4 riders');
      expect(spec.detailLine, 'planned route · 6 h 10 min · 4 riders');
      expect(spec.detailItems.first, 'planned route');
    });

    test('one rider, no riders and no distance all read right', () {
      expect(specOf(cityHop, riders: 1).statsLine, endsWith('1 rider'));
      expect(specOf(cityHop, riders: 0).statsLine, '265 km · 6 h 10 min');
      expect(specOf(cityHop, distanceKm: null).statsLine,
          '6 h 10 min · 4 riders');
    });

    test('big distances are grouped the Indian way', () {
      expect(specOf(cityHop, distanceKm: 123456).distanceLabel, '1,23,456 km');
    });

    test('durations read in hours and minutes', () {
      expect(routeFilmDuration(const Duration(hours: 6, minutes: 10)),
          '6 h 10 min');
      expect(routeFilmDuration(const Duration(minutes: 45)), '45 min');
      expect(routeFilmDuration(const Duration(hours: 3)), '3 h');
      expect(routeFilmDuration(const Duration(seconds: 20)), '1 min');
    });

    test('photos are capped at four', () {
      expect(specOf(cityHop).copyWith(photoCount: 9).photoCount,
          routeFilmMaxPhotos);
    });
  });

  group('the film of a recap', () {
    test('takes the stored route, the count of riders and never their names',
        () {
      final spec = routeFilmSpecOf(_recap(polyline: _encode(bengaluruToMadikeri)));
      expect(spec.title, 'Coorg coffee run');
      expect(spec.route.length, bengaluruToMadikeri.length);
      expect(spec.routeIsRoad, isTrue);
      expect(spec.riders, 4);
      expect(spec.startName, 'Bengaluru');
      expect(spec.endName, 'Madikeri');
      expect(spec.dateLine, '14 Dec 2026');
      expect(spec.statsLine, '265 km · 1 day · 4 riders');
      for (final name in ['Vikram', 'Priya', 'Arun', 'Sara', 'Rao']) {
        expect(spec.statsLine + spec.title + spec.placesLine,
            isNot(contains(name)));
      }
    });

    test('a real start and finish on one day reads as hours', () {
      final spec = routeFilmSpecOf(
        _recap(polyline: _encode(bengaluruToMadikeri)),
        ride: {
          'actualStartTime': '2026-12-14T01:00:00.000Z',
          'actualEndTime': '2026-12-14T07:10:00.000Z',
        },
      );
      expect(spec.durationLine, '6 h 10 min');
      expect(spec.durationMinutes, 370);
    });

    test('a ride over several days reads as days', () {
      final spec = routeFilmSpecOf(
        _recap(polyline: _encode(bengaluruToMadikeri), days: 3),
        ride: {
          'actualStartTime': '2026-12-12T01:00:00.000Z',
          'actualEndTime': '2026-12-14T07:10:00.000Z',
        },
      );
      expect(spec.durationLine, '3 days');
      expect(spec.durationMinutes, isNull,
          reason: 'days are stated, not counted up');
    });

    test('the stops come from the ride, in order', () {
      final spec = routeFilmSpecOf(
        _recap(polyline: _encode(bengaluruToMadikeri)),
        ride: {
          'waypoints': [
            {'name': 'Mysuru, Karnataka', 'lat': 12.2958, 'lng': 76.6394, 'order': 2},
            {'name': 'Ramanagara', 'lat': 12.7209, 'lng': 77.2810, 'order': 1},
          ],
        },
      );
      expect([for (final s in spec.stops) s.name], ['Ramanagara', 'Mysuru']);
      final path = RouteFilmPath.of(spec)!;
      expect([for (final s in path.stops) s.name], ['Ramanagara', 'Mysuru']);
      expect(path.stops[0].at, lessThan(path.stops[1].at));
    });

    test('with no stored route the places are joined up', () {
      final spec = routeFilmSpecOf(
        _recap(polyline: null),
        ride: {
          'originLat': 12.9716,
          'originLng': 77.5946,
          'destinationLat': 12.4244,
          'destinationLng': 75.7382,
          'waypoints': [
            {'name': 'Mysuru', 'lat': 12.2958, 'lng': 76.6394},
          ],
        },
      );
      expect(spec.routeIsRoad, isFalse);
      expect(spec.route.length, greaterThan(20));
      expect(spec.route.first, (lat: 12.9716, lng: 77.5946));
      expect(spec.route.last.lat, closeTo(12.4244, 1e-9));
      final path = RouteFilmPath.of(spec)!;
      expect([for (final s in path.stops) s.name], ['Mysuru']);
      expect(path.stops.single.at, inInclusiveRange(0.3, 0.7));
    });

    test('with no route and no positions there is no film', () {
      expect(RouteFilmScript.of(routeFilmSpecOf(_recap(polyline: null))), isNull);
      expect(
          RouteFilmScript.of(routeFilmSpecOf(_recap(polyline: null), ride: {
            'originLat': 12.9716,
            'originLng': 77.5946,
          })),
          isNull);
      // 0,0 is what the server holds for a place it never located.
      expect(
          RouteFilmScript.of(routeFilmSpecOf(_recap(polyline: null), ride: {
            'originLat': 0,
            'originLng': 0,
            'destinationLat': 12.4244,
            'destinationLng': 75.7382,
          })),
          isNull);
    });

    test('a route that never leaves one spot is no film either', () {
      const spot = (lat: 12.9716, lng: 77.5946);
      expect(RouteFilmPath.of(specOf(const [spot, spot, spot])), isNull);
      expect(RouteFilmPath.of(specOf(const [spot])), isNull);
      expect(RouteFilmPath.of(specOf(const [])), isNull);
      expect(
          RouteFilmPath.of(specOf(
              const [spot, (lat: 12.97161, lng: 77.59461)])),
          isNull);
    });
  });

  group('projection', () {
    test('Web-Mercator: the equator is the middle, north is up, east is right',
        () {
      expect(routeFilmMercator((lat: 0, lng: 0)).dx, closeTo(0.5, 1e-12));
      expect(routeFilmMercator((lat: 0, lng: 0)).dy, closeTo(0.5, 1e-12));
      final bengaluru = routeFilmMercator(bengaluruToMadikeri.first);
      final madikeri = routeFilmMercator(bengaluruToMadikeri.last);
      expect(bengaluru.dy, lessThan(0.5));
      expect(madikeri.dx, lessThan(bengaluru.dx), reason: 'Madikeri is west');
      expect(madikeri.dy, greaterThan(bengaluru.dy), reason: 'and south');
      // Known value: latitude 12.9716 is y = 0.46373 on the unit square.
      expect(bengaluru.dy, closeTo(0.46373, 1e-4));
    });

    test('a degree of latitude is drawn longer further north', () {
      double span(double lat) =>
          routeFilmMercator((lat: lat, lng: 77)).dy -
          routeFilmMercator((lat: lat + 1, lng: 77)).dy;
      expect(span(34), greaterThan(span(8)), reason: 'Ladakh against Kerala');
    });

    test('the whole route fits the route box at every size', () {
      for (final route in [dense(bengaluruToMadikeri), cityHop]) {
        final path = RouteFilmPath.of(specOf(route))!;
        for (final size in _sizes) {
          final layout = RouteFilmLayout(size);
          final box = layout.routeBox;
          final camera = RouteFilmCamera.fit(path.bounds, box);
          var seen = Rect.fromPoints(
              camera.toScreen(path.start), camera.toScreen(path.start));
          for (final p in path.points) {
            final at = camera.toScreen(p);
            expect(box.inflate(0.01).contains(at), isTrue,
                reason: '$at outside $box at $size');
            seen = seen.expandToInclude(Rect.fromPoints(at, at));
          }
          // It fills the box one way or the other, and sits in its middle.
          final fillsWidth = (seen.width - box.width).abs() < 0.5;
          final fillsHeight = (seen.height - box.height).abs() < 0.5;
          expect(fillsWidth || fillsHeight, isTrue);
          expect((seen.center - box.center).distance, lessThan(0.5));
        }
      }
    });

    test('the shape is kept: no stretching to fill', () {
      final path = RouteFilmPath.of(specOf(dense(bengaluruToMadikeri)))!;
      final wide = RouteFilmCamera.fit(path.bounds, const Rect.fromLTWH(0, 0, 900, 300));
      final tall = RouteFilmCamera.fit(path.bounds, const Rect.fromLTWH(0, 0, 300, 900));
      Offset span(RouteFilmCamera c) => c.toScreen(path.end) - c.toScreen(path.start);
      expect(span(wide).dx / span(wide).dy, closeTo(span(tall).dx / span(tall).dy, 1e-9));
    });

    test('a route due north, or due east, still fits', () {
      const north = [(lat: 12.0, lng: 77.0), (lat: 13.0, lng: 77.0)];
      const east = [(lat: 12.0, lng: 77.0), (lat: 12.0, lng: 78.0)];
      for (final route in [north, east]) {
        final path = RouteFilmPath.of(specOf(route))!;
        final layout = RouteFilmLayout(const Size(1080, 1920));
        final camera = RouteFilmCamera.fit(path.bounds, layout.routeBox);
        expect(camera.scale.isFinite && camera.scale > 0, isTrue);
        for (final p in path.points) {
          expect(layout.routeBox.inflate(0.01).contains(camera.toScreen(p)), isTrue);
        }
      }
    });

    test('a 2 km city ride makes a film like any other', () {
      final script = RouteFilmScript.of(specOf(cityHop, distanceKm: 2.1))!;
      expect(script.path.points.length, cityHop.length);
      expect(script.spec.distanceLabel, '2 km');
      expect(script.path.length, greaterThan(0));
    });
  });

  group('thinning a long route', () {
    test('a short line is left alone', () {
      final line = [for (var i = 0; i < 50; i++) Offset(i.toDouble(), (i % 3).toDouble())];
      final out = simplifyRoute(line, maxPoints: 360);
      expect(out.points, line);
      expect(out.tolerance, 0);
    });

    test('repeated points are dropped', () {
      final out = simplifyRoute(const [Offset.zero, Offset.zero, Offset(1, 1), Offset(1, 1)]);
      expect(out.points, const [Offset.zero, Offset(1, 1)]);
    });

    test('a long line comes down to the limit, ends kept, shape held', () {
      final random = math.Random(7);
      final line = <Offset>[
        for (var i = 0; i < 4000; i++)
          Offset(i / 4000, math.sin(i / 180) * 0.2 + random.nextDouble() * 0.002),
      ];
      for (final max in [50, 200, 360]) {
        final out = simplifyRoute(line, maxPoints: max);
        expect(out.points.length, lessThanOrEqualTo(max));
        expect(out.points.length, greaterThan(max ~/ 3),
            reason: 'it should not throw away more than it has to');
        expect(out.points.first, line.first);
        expect(out.points.last, line.last);
        // No point of the original is further from the thinned line than
        // the tolerance it reports.
        var worst = 0.0;
        for (final p in line) {
          worst = math.max(worst, distanceToLine(p, out.points));
        }
        expect(worst, lessThanOrEqualTo(out.tolerance + 1e-9));
        expect(out.tolerance, lessThan(0.02));
      }
    });

    test('a very long line is bounded too, and quickly', () {
      final line = <Offset>[
        for (var i = 0; i < 25000; i++)
          Offset(i / 25000, math.sin(i / 900) * 0.3 + math.sin(i / 37) * 0.001),
      ];
      final watch = Stopwatch()..start();
      final out = simplifyRoute(line);
      expect(watch.elapsedMilliseconds, lessThan(3000));
      expect(out.points.length, lessThanOrEqualTo(360));
      expect(out.points.first, line.first);
      expect(out.points.last, line.last);
      var worst = 0.0;
      for (var i = 0; i < line.length; i += 7) {
        worst = math.max(worst, distanceToLine(line[i], out.points));
      }
      expect(worst, lessThanOrEqualTo(out.tolerance + 1e-9));
      expect(out.tolerance, lessThan(0.01));
    });

    test('out and back keeps the far end', () {
      final out = <Offset>[
        for (var i = 0; i <= 600; i++) Offset(i / 600, 0),
        for (var i = 599; i >= 0; i--) Offset(i / 600, 0.0001),
      ];
      final thinned = simplifyRoute(out, maxPoints: 20).points;
      expect(thinned.any((p) => p.dx > 0.99), isTrue);
      expect(thinned.first, out.first);
      expect(thinned.last, out.last);
    });

    test('the path of a dense road route is thinned and still true', () {
      final route = dense(bengaluruToMadikeri, perLeg: 400);
      expect(route.length, greaterThan(4000));
      final path = RouteFilmPath.of(specOf(route))!;
      expect(path.points.length, lessThanOrEqualTo(360));
      // The path's units: the longer side of the route is 1. A thousandth of
      // that is about a pixel at full size.
      expect(path.tolerance, lessThan(0.002));
      expect(math.max(path.bounds.width, path.bounds.height), closeTo(1, 1e-9));
    });
  });

  group('the path', () {
    final path = RouteFilmPath.of(specOf(dense(bengaluruToMadikeri)))!;

    test('starts at the start, ends at the end, and only goes forward', () {
      expect(path.pointAt(0), path.start);
      expect(path.pointAt(1), path.end);
      expect(path.pointAt(-3), path.start);
      expect(path.pointAt(7), path.end);
      var travelled = 0.0;
      var last = path.start;
      for (var i = 1; i <= 20000; i++) {
        final p = path.pointAt(i / 20000);
        travelled += (p - last).distance;
        last = p;
      }
      // Stepping along it covers its length, near enough: no jumping about.
      expect(travelled, closeTo(path.length, path.length * 0.005));
      expect(travelled, lessThanOrEqualTo(path.length + 1e-9));
    });

    test('equal progress is equal distance', () {
      final quarter = path.upTo(0.25);
      var length = 0.0;
      for (var i = 1; i < quarter.length; i++) {
        length += (quarter[i] - quarter[i - 1]).distance;
      }
      expect(length, closeTo(path.length * 0.25, 1e-9));
    });

    test('a stretch of the line starts and ends where asked', () {
      final part = path.between(0.3, 0.6);
      expect(part.first, path.pointAt(0.3));
      expect(part.last, path.pointAt(0.6));
      expect(path.between(0.6, 0.3), [path.pointAt(0.6)]);
      expect(path.upTo(0).length, 1);
      expect(path.upTo(1).length, path.points.length);
    });

    test('the camera target is smooth where the line turns', () {
      final corner = path.smoothPointAt(0.5);
      expect((corner - path.pointAt(0.5)).distance, lessThan(0.02));
      expect((path.smoothPointAt(0) - path.start).distance, lessThan(0.03));
    });

    test('stops land where they are on the way', () {
      final withStops = RouteFilmPath.of(specOf(dense(bengaluruToMadikeri), stops: const [
        RouteFilmStop('Ramanagara', (lat: 12.7209, lng: 77.2810)),
        RouteFilmStop('Mysuru', (lat: 12.2958, lng: 76.6394)),
        RouteFilmStop('Kushalnagar', (lat: 12.4540, lng: 75.9650)),
      ]))!;
      expect([for (final s in withStops.stops) s.name],
          ['Ramanagara', 'Mysuru', 'Kushalnagar']);
      expect(withStops.stops[0].at, closeTo(0.19, 0.04));
      expect(withStops.stops[1].at, closeTo(0.57, 0.05));
      expect(withStops.stops[2].at, closeTo(0.89, 0.04));
      for (final stop in withStops.stops) {
        expect((withStops.pointAt(stop.at) - stop.point).distance, lessThan(1e-6));
      }
    });

    test('a stop nowhere near the route, or with no name, is left out', () {
      final p = RouteFilmPath.of(specOf(dense(bengaluruToMadikeri), stops: const [
        RouteFilmStop('Chennai', (lat: 13.0827, lng: 80.2707)),
        RouteFilmStop('  ', (lat: 12.2958, lng: 76.6394)),
      ]))!;
      expect(p.stops, isEmpty);
    });

    test('stops on top of an end, or of each other, are left out', () {
      final p = RouteFilmPath.of(specOf(dense(bengaluruToMadikeri), stops: const [
        RouteFilmStop('Start again', (lat: 12.9716, lng: 77.5946)),
        RouteFilmStop('Mysuru', (lat: 12.2958, lng: 76.6394)),
        RouteFilmStop('Mysuru palace', (lat: 12.3052, lng: 76.6552)),
        RouteFilmStop('The end', (lat: 12.4244, lng: 75.7382)),
      ]))!;
      expect([for (final s in p.stops) s.name], ['Mysuru']);
    });

    test('more stops than fit are thinned to an even spread', () {
      final towns = bengaluruToMadikeri.sublist(1, bengaluruToMadikeri.length - 1);
      final p = RouteFilmPath.of(specOf(dense(bengaluruToMadikeri), stops: [
        for (var i = 0; i < towns.length; i++) RouteFilmStop('Town $i', towns[i]),
      ]))!;
      expect(p.stops.length, routeFilmMaxStops);
      for (var i = 1; i < p.stops.length; i++) {
        expect(p.stops[i].at, greaterThan(p.stops[i - 1].at));
      }
    });

    test('out and back: a stop on the way home lands on the way home', () {
      final outbound = dense(bengaluruToMadikeri.sublist(0, 9)); // to Mysuru
      final route = [...outbound, ...outbound.reversed.skip(1)];
      final p = RouteFilmPath.of(specOf(route, stops: const [
        RouteFilmStop('Mandya', (lat: 12.5223, lng: 76.8970)),
        RouteFilmStop('Mysuru', (lat: 12.2958, lng: 76.6394)),
        RouteFilmStop('Ramanagara', (lat: 12.7209, lng: 77.2810)),
      ]))!;
      expect([for (final s in p.stops) s.name], ['Mandya', 'Mysuru', 'Ramanagara']);
      expect(p.stops[0].at, lessThan(0.5), reason: 'Mandya on the way out');
      expect(p.stops[1].at, closeTo(0.5, 0.03), reason: 'Mysuru at the turn');
      expect(p.stops[2].at, greaterThan(0.5),
          reason: 'Ramanagara was passed on the way out too, but it was '
              'named after Mysuru, so it is the pass on the way home');
      expect(p.closes, isTrue);
    });

    test('a one-way ride does not close', () {
      expect(path.closes, isFalse);
    });
  });

  group('layout', () {
    test('a story keeps clear of the top 14% and the bottom 18%', () {
      for (final size in const [Size(1080, 1920), Size(720, 1280), Size(225, 400)]) {
        final layout = RouteFilmLayout(size);
        expect(layout.tall, isTrue);
        expect(layout.safe.top, closeTo(size.height * 0.14, 1e-9));
        expect(layout.safe.bottom, closeTo(size.height * 0.82, 1e-9));
        expect(layout.safe.left, greaterThanOrEqualTo(size.width * 0.07 - 1e-9));
        expect(layout.safe.right, lessThanOrEqualTo(size.width * 0.93 + 1e-9));
      }
    });

    test('a square post has an even margin', () {
      final layout = RouteFilmLayout(const Size(1080, 1080));
      expect(layout.tall, isFalse);
      expect(layout.safe.left, closeTo(75.6, 1e-9));
      expect(layout.safe.top, closeTo(75.6, 1e-9));
      expect(layout.safe.right, closeTo(1004.4, 1e-9));
      expect(layout.safe.bottom, closeTo(1004.4, 1e-9));
    });

    test('nothing overlaps, and everything is inside the safe area', () {
      for (final size in _sizes) {
        final layout = RouteFilmLayout(size);
        final safe = layout.safe.inflate(1e-6);
        for (final rect in [
          layout.header,
          layout.footer,
          layout.routeBox,
          layout.photoBox,
          layout.markBar,
        ]) {
          expect(safe.contains(rect.topLeft) && safe.contains(rect.bottomRight), isTrue,
              reason: '$rect leaves $safe at $size');
        }
        expect(layout.header.bottom, lessThan(layout.routeBox.top));
        expect(layout.routeBox.bottom, lessThan(layout.footer.top));
        expect(layout.header.bottom, lessThanOrEqualTo(layout.photoBox.top));
        expect(layout.photoBox.bottom, lessThanOrEqualTo(layout.footer.top));
        expect(safe.contains(layout.wordmarkCentre), isTrue);
        expect(safe.contains(layout.brandLineCentre), isTrue);
        // The ending reads top to bottom: the bar, the name, the line.
        expect(layout.markBar.bottom, lessThan(layout.wordmarkCentre.dy));
        expect(layout.wordmarkCentre.dy, lessThan(layout.brandLineCentre.dy));
        expect(layout.markBar.center.dx, closeTo(size.width / 2, 1e-9));
        expect(layout.routeBox.width, greaterThan(size.width * 0.6));
        expect(layout.routeBox.height, greaterThan(size.height * 0.3));
      }
    });

    test('the same film at 1080 and 720 is the same picture, scaled', () {
      final big = RouteFilmLayout(const Size(1080, 1920));
      final small = RouteFilmLayout(const Size(720, 1280));
      const k = 720 / 1080;
      for (final pair in [
        (big.safe, small.safe),
        (big.routeBox, small.routeBox),
        (big.photoBox, small.photoBox),
        (big.markBar, small.markBar),
      ]) {
        expect(pair.$2.left, closeTo(pair.$1.left * k, 1e-6));
        expect(pair.$2.top, closeTo(pair.$1.top * k, 1e-6));
        expect(pair.$2.width, closeTo(pair.$1.width * k, 1e-6));
        expect(pair.$2.height, closeTo(pair.$1.height * k, 1e-6));
      }
      expect(small.px(0.05), closeTo(big.px(0.05) * k, 1e-9));
    });
  });

  group('timeline', () {
    test('twelve seconds is 360 frames, fifteen is 450', () {
      expect(RouteFilmTimeline(seconds: 12).frameCount, 360);
      expect(RouteFilmTimeline(seconds: 15).frameCount, 450);
      final t = RouteFilmTimeline(seconds: 12);
      expect(t.tOfFrame(0), 0);
      expect(t.tOfFrame(359), 1);
      expect(t.tOfFrame(180), closeTo(0.5014, 1e-3));
    });

    test('every frame knows its own number', () {
      for (final seconds in [12.0, 15.0]) {
        final t = RouteFilmTimeline(seconds: seconds, photoCount: 2);
        for (var i = 0; i < t.frameCount; i++) {
          expect(t.frameOf(t.tOfFrame(i)), i);
          expect(t.at(t.tOfFrame(i)).index, i);
        }
        // A moment between two frames belongs to the nearer one, which is
        // how the preview and the film come to share their grain.
        expect(t.at(t.tOfFrame(100) + 0.2 / (t.frameCount - 1)).index, 100);
        expect(t.at(t.tOfFrame(100) + 0.8 / (t.frameCount - 1)).index, 101);
      }
    });

    test('the beats run in order and fill the film', () {
      for (final seconds in [12.0, 15.0]) {
        for (var photos = 0; photos <= routeFilmMaxPhotos; photos++) {
          final t = RouteFilmTimeline(seconds: seconds, photoCount: photos);
          expect(t.titleEnd, greaterThan(0));
          expect(t.drawEnd, greaterThan(t.titleEnd));
          expect(t.settleEnd, greaterThan(t.drawEnd));
          expect(t.photosEnd, greaterThanOrEqualTo(t.settleEnd));
          expect(t.photosEnd, lessThan(seconds));
          // The ride always gets a good share of the film.
          expect(t.drawEnd - t.titleEnd, greaterThanOrEqualTo(4.4));
          // The reveal is long enough for the numbers to land.
          expect(t.settleEnd - t.drawEnd, greaterThanOrEqualTo(1.4));
          // And the ending is long enough to read.
          expect(seconds - t.photosEnd, greaterThanOrEqualTo(1.5));
          if (photos == 0) expect(t.photosEnd, t.settleEnd);

          var last = RouteFilmScene.title.index;
          final seen = <RouteFilmScene>{};
          for (final frame in _frames(t)) {
            expect(frame.scene.index, greaterThanOrEqualTo(last));
            last = frame.scene.index;
            seen.add(frame.scene);
          }
          expect(seen, {
            RouteFilmScene.title,
            RouteFilmScene.draw,
            RouteFilmScene.settle,
            if (photos > 0) RouteFilmScene.photos,
            RouteFilmScene.outro,
          });
        }
      }
    });

    test('the 12 second beat sheet, with and without photos', () {
      final two = RouteFilmTimeline(seconds: 12, photoCount: 2);
      expect(two.titleEnd, closeTo(1.4, 1e-9));
      expect(two.drawEnd, closeTo(7.1, 1e-9));
      expect(two.settleEnd, closeTo(8.5, 1e-9));
      expect(two.photosEnd, closeTo(10.5, 1e-9));

      // No photos: their time goes back to the ride and the reveal.
      final none = RouteFilmTimeline(seconds: 12);
      expect(none.titleEnd, closeTo(1.4, 1e-9));
      expect(none.drawEnd, closeTo(8.3, 1e-9));
      expect(none.settleEnd, closeTo(10.5, 1e-9));
      expect(none.photosEnd, closeTo(10.5, 1e-9));

      // Each photo takes 0.6 s from the ride.
      final four = RouteFilmTimeline(seconds: 12, photoCount: 4);
      expect(four.drawEnd, closeTo(5.9, 1e-9));
      expect(four.settleEnd, closeTo(7.3, 1e-9));
      expect(four.photosEnd, closeTo(10.5, 1e-9));
      final one = RouteFilmTimeline(seconds: 12, photoCount: 1);
      expect(one.drawEnd - two.drawEnd, closeTo(0.6, 1e-9));
    });

    test('a 15 second film is the 12 second one, stretched', () {
      final short = RouteFilmTimeline(seconds: 12, photoCount: 2);
      final long = RouteFilmTimeline(seconds: 15, photoCount: 2);
      expect(long.titleEnd, closeTo(short.titleEnd * 1.25, 1e-9));
      expect(long.drawEnd, closeTo(short.drawEnd * 1.25, 1e-9));
      expect(long.settleEnd, closeTo(short.settleEnd * 1.25, 1e-9));
      expect(long.photosEnd, closeTo(short.photosEnd * 1.25, 1e-9));
      for (final t in [0.0, 0.05, 0.1, 0.33, 0.5, 0.6, 0.71, 0.9, 0.95, 1.0]) {
        final a = short.at(t).values, b = long.at(t).values;
        expect(a.length, b.length);
        for (var i = 0; i < a.length; i++) {
          // Seconds and the frame's number differ, as they should; nothing
          // else does.
          if (i == 1 || i == 2) continue;
          expect(b[i], closeTo(a[i], 1e-9), reason: 'value $i at $t');
        }
      }
    });

    test('the route only ever grows, from nothing to all of it', () {
      for (var photos = 0; photos <= routeFilmMaxPhotos; photos++) {
        final t = RouteFilmTimeline(seconds: 12, photoCount: photos);
        var last = 0.0;
        for (final frame in _frames(t)) {
          expect(frame.routeProgress, greaterThanOrEqualTo(last));
          expect(frame.counter, frame.routeProgress);
          expect(frame.focus, frame.routeProgress);
          if (frame.seconds <= t.titleEnd) expect(frame.routeProgress, 0);
          if (frame.seconds >= t.drawEnd) expect(frame.routeProgress, 1);
          last = frame.routeProgress;
        }
        expect(last, 1);
      }
    });

    test('the head never stalls or leaps while the route draws', () {
      final t = RouteFilmTimeline(seconds: 12);
      final steps = <double>[];
      RouteFilmFrame? before;
      for (final frame in _frames(t)) {
        if (before != null &&
            before.scene == RouteFilmScene.draw &&
            frame.scene == RouteFilmScene.draw) {
          steps.add(frame.routeProgress - before.routeProgress);
        }
        before = frame;
      }
      expect(steps.every((s) => s > 0), isTrue, reason: 'always moving');
      final fastest = steps.reduce(math.max), slowest = steps.reduce(math.min);
      expect(fastest / slowest, lessThan(9), reason: 'eased, not lurching');
      expect(fastest, lessThan(0.012));
    });

    test('the draw easing is 0 to 1 and never turns back', () {
      expect(RouteFilmTimeline.drawEase(0), 0);
      expect(RouteFilmTimeline.drawEase(1), closeTo(1, 1e-12));
      expect(RouteFilmTimeline.drawEase(-1), 0);
      expect(RouteFilmTimeline.drawEase(2), closeTo(1, 1e-12));
      var last = 0.0;
      for (var i = 1; i <= 1000; i++) {
        final v = RouteFilmTimeline.drawEase(i / 1000);
        expect(v, greaterThan(last));
        last = v;
      }
    });

    test('the curves start at 0, end at 1, and none of them is a ramp', () {
      for (final curve in [
        routeFilmEaseInOut,
        routeFilmGlide,
        routeFilmEaseOut,
        routeFilmEaseOutQuart,
        routeFilmEaseIn,
        routeFilmPop,
      ]) {
        expect(curve(0), 0);
        expect(curve(1), closeTo(1, 1e-12));
        expect(curve(-3), 0);
        expect(curve(4), closeTo(1, 1e-12));
        expect((curve(0.25) - 0.25).abs() + (curve(0.75) - 0.75).abs(),
            greaterThan(0.1),
            reason: 'nothing in the film moves at a constant speed');
      }
      // The spring goes a little over and comes back: enough to feel, never
      // enough to bounce.
      var most = 0.0;
      for (var i = 0; i <= 1000; i++) {
        most = math.max(most, routeFilmPop(i / 1000));
      }
      expect(most, inExclusiveRange(1.02, 1.08));
    });

    test('every value stays in range on every frame', () {
      for (var photos = 0; photos <= routeFilmMaxPhotos; photos += 2) {
        final t = RouteFilmTimeline(
            seconds: 15, photoCount: photos, stopAts: const [0.2, 0.5, 0.85]);
        for (final f in _frames(t)) {
          for (final v in [
            f.titleReveal, f.titleCard, f.titleDate, f.dock, f.header,
            f.chrome, f.ghost, f.routeProgress, f.head, f.follow, f.focus,
            f.startDrop, f.startBurst, f.startLabel, f.endLabel, f.endPulse,
            f.labels, f.footer, f.counter, f.stats, f.timeRoll, f.routeDim,
            f.collapse, f.wordmark, f.brandLine, ...f.stops, ...f.stopPulses,
            for (var i = 0; i < 4; i++) f.statsItem(i),
            for (final p in f.photos) ...[p.opacity, p.drift, p.settle],
          ]) {
            expect(v, inInclusiveRange(0.0, 1.0), reason: 'at ${f.seconds}s');
          }
          // The dots overshoot a little as they land, and no more.
          expect(f.startPin, inInclusiveRange(0.0, 1.08));
          expect(f.endPin, inInclusiveRange(0.0, 1.08));
          expect(f.zoom, inInclusiveRange(1.0, RouteFilmTimeline.zoomFollow));
          expect(f.values.every((v) => v.isFinite), isTrue);
        }
      }
    });

    test('the title slides in, holds, and gives way to the small one', () {
      final t = RouteFilmTimeline(seconds: 12);
      // Already partway in on the first frame, and still moving.
      expect(t.at(0).titleReveal, greaterThan(0));
      expect(t.at(0).titleReveal, lessThan(1));
      // In by 0.85 s and held, with its date.
      expect(t.at(0.9 / 12).titleReveal, 1);
      expect(t.at(0.9 / 12).titleCard, closeTo(1, 1e-9));
      expect(t.at(0.95 / 12).titleDate, closeTo(1, 1e-9));
      expect(t.at(0.9 / 12).header, 0);
      // Never both at full strength.
      for (final f in _frames(t)) {
        expect(f.titleCard + f.header, lessThanOrEqualTo(1.0 + 1e-9));
      }
      // Gone as the ride begins, the small title in soon after.
      expect(t.at(1.5 / 12).titleCard, 0);
      expect(t.at(1.5 / 12).dock, 1);
      expect(t.at(1.9 / 12).header, 1);
      // The reveal only ever runs forward.
      var last = 0.0;
      for (final f in _frames(t)) {
        expect(f.titleReveal, greaterThanOrEqualTo(last));
        last = f.titleReveal;
      }
    });

    test('the first frame is a poster: the title and the faint route show',
        () {
      // Apps take frame 0 as the film's picture.
      for (final seconds in [12.0, 15.0]) {
        for (final photos in [0, 2, 4]) {
          final f = RouteFilmTimeline(seconds: seconds, photoCount: photos)
              .at(0);
          expect(f.index, 0);
          expect(f.titleCard, greaterThan(0.9));
          expect(f.ghost, greaterThan(0.8));
          // The first line of the title has as good as landed.
          expect(routeFilmEaseOutQuart(f.titleReveal / 0.84),
              greaterThan(0.9));
          expect(f.titleDate, greaterThan(0.2));
          expect(f.zoom, 1);
          expect(f.header, 0);
        }
      }
    });

    test('the camera opens wide, pushes in, follows, and pulls back once', () {
      for (final photos in [0, 2, 4]) {
        final t = RouteFilmTimeline(seconds: 12, photoCount: photos);
        // Wide on the whole route for the first beat.
        for (final sec in [0.0, 0.3, 0.5]) {
          expect(t.at(sec / 12).follow, 0, reason: 'wide at $sec s');
          expect(t.at(sec / 12).zoom, 1);
        }
        // In on the start before the head sets off far.
        expect(t.at(1.0 / 12).follow, inExclusiveRange(0.3, 0.7));
        expect(t.at(1.66 / 12).follow, 1);
        expect(t.at(1.66 / 12).zoom, RouteFilmTimeline.zoomFollow);
        // With the head through the middle of the ride.
        final mid = (t.titleEnd + t.drawEnd) / 2;
        expect(t.at(mid / 12).follow, 1);
        // Still close as the route arrives, and all the way back out before
        // the numbers have finished landing.
        expect(t.at(t.drawEnd / 12).follow, greaterThan(0.7));
        expect(t.at((t.drawEnd + 0.8) / 12).follow, closeTo(0, 1e-9));
        expect(t.at((t.drawEnd + 0.8) / 12).zoom, closeTo(1, 1e-9));

        // One move in, one move out: it rises, holds, falls, and never
        // turns round in between.
        var phase = 0; // 0 rising, 1 falling
        var last = 0.0;
        for (final f in _frames(t)) {
          if (phase == 0 && f.follow < last - 1e-12) phase = 1;
          if (phase == 1) {
            expect(f.follow, lessThanOrEqualTo(last + 1e-12),
                reason: 'the camera does not push in twice');
          }
          expect(f.zoom, closeTo(1 + 1.2 * f.follow, 1e-9));
          last = f.follow;
          // At rest from the reveal to the end.
          if (f.seconds >= t.drawEnd + 0.81) expect(f.follow, 0);
        }
        expect(phase, 1);
      }
    });

    test('the camera never lurches: its push and pull are eased', () {
      final t = RouteFilmTimeline(seconds: 12, photoCount: 2);
      RouteFilmFrame? before;
      for (final f in _frames(t)) {
        if (before != null) {
          expect((f.follow - before.follow).abs(), lessThan(0.06),
              reason: 'at ${f.seconds}s');
        }
        before = f;
      }
    });

    test('the start dot drops in while the title is up, with its ring', () {
      final t = RouteFilmTimeline(seconds: 12);
      expect(t.at(0.7 / 12).startPin, 0);
      expect(t.at(0.72 / 12).startDrop, 1);
      expect(t.at(1.1 / 12).startDrop, 0, reason: 'landed');
      expect(t.at(1.2 / 12).startPin, closeTo(1, 1e-9));
      // The ring spreads from where it landed, after it lands.
      expect(t.at(0.99 / 12).startBurst, 0);
      expect(t.at(1.3 / 12).startBurst, inExclusiveRange(0.2, 0.8));
      expect(t.at(1.8 / 12).startBurst, 1);
      // And the place is named once it is down.
      expect(t.at(1.0 / 12).startLabel, 0);
      expect(t.at(1.5 / 12).startLabel, 1);
    });

    test('each stop rings and names itself as the head reaches it, in order',
        () {
      const ats = [0.2, 0.55, 0.9];
      final t = RouteFilmTimeline(seconds: 12, stopAts: ats);
      expect(t.stopTimes.length, 3);
      for (var i = 0; i < ats.length; i++) {
        final when = t.stopTimes[i];
        expect(when, inExclusiveRange(t.titleEnd, t.drawEnd));
        if (i > 0) expect(when, greaterThan(t.stopTimes[i - 1]));
        // At that moment the head is at the stop.
        expect(t.at(when / 12).routeProgress, closeTo(ats[i], 1e-6));
        // Hidden just before, fully out under half a second after.
        expect(t.at((when - 0.01) / 12).stops[i], 0);
        expect(t.at((when - 0.01) / 12).stopPulses[i], 0);
        expect(t.at((when + 0.37) / 12).stops[i], 1);
        // The ring is still spreading after the name has landed.
        expect(t.at((when + 0.4) / 12).stopPulses[i], inExclusiveRange(0.3, 0.7));
        expect(t.at((when + 0.9) / 12).stopPulses[i], 1);
      }
      for (final f in _frames(t)) {
        expect(f.stops.length, 3);
        expect(f.stopPulses.length, 3);
        expect(f.stops[0], greaterThanOrEqualTo(f.stops[1]));
        expect(f.stops[1], greaterThanOrEqualTo(f.stops[2]));
      }
    });

    test('the numbers resolve one by one once the route has arrived', () {
      final t = RouteFilmTimeline(seconds: 12, photoCount: 2);
      final before = t.at((t.drawEnd - 0.05) / 12);
      expect(before.stats, closeTo(0, 1e-9));
      expect(before.statsClock, lessThan(0));
      expect(before.timeRoll, 0);
      expect(t.at((t.drawEnd - 0.5) / 12).endPin, 0);
      expect(t.at((t.drawEnd + 0.5) / 12).endPin, closeTo(1, 1e-9));
      expect(t.at((t.drawEnd + 0.5) / 12).endLabel, 1);

      // One after another: each a beat behind the one before.
      final mid = t.at((t.drawEnd + 0.25 + 0.30) / 12);
      expect(mid.statsItem(0), greaterThan(mid.statsItem(1)));
      expect(mid.statsItem(1), greaterThan(mid.statsItem(2)));
      expect(mid.statsItem(2), greaterThanOrEqualTo(0));
      expect(mid.statsItem(0), mid.stats);
      for (var i = 0; i < 3; i++) {
        final starts = t.drawEnd + 0.25 + RouteFilmTimeline.statsStagger * i;
        expect(t.at((starts - 0.01) / 12).statsItem(i), 0);
        expect(t.at((starts + 0.43) / 12).statsItem(i), 1);
      }

      // The time on the road counts up, quickly at first, and stops.
      var last = 0.0;
      for (final f in _frames(t)) {
        expect(f.timeRoll, greaterThanOrEqualTo(last));
        last = f.timeRoll;
      }
      expect(t.at((t.drawEnd + 0.25 + 0.2) / 12).timeRoll, greaterThan(0.5));
      expect(t.at((t.drawEnd + 0.25 + 0.86) / 12).timeRoll, 1);

      // The poster frame is the film at rest: all of it drawn, the camera
      // back, every number out, no photo yet.
      for (final photos in [0, 1, 4]) {
        final timeline = RouteFilmTimeline(seconds: 12, photoCount: photos);
        final poster = timeline.at(timeline.posterT);
        expect(poster.scene, RouteFilmScene.settle);
        expect(poster.routeProgress, 1);
        expect(poster.follow, 0);
        expect(poster.zoom, 1);
        for (var i = 0; i < 3; i++) {
          expect(poster.statsItem(i), 1);
        }
        expect(poster.timeRoll, 1);
        expect(poster.photos, isEmpty);
        expect(poster.routeDim, 0);
        expect(poster.chrome, 1);
        expect(poster.labels, 1);
        expect(poster.collapse, 0);
      }
    });

    test('with no photos there is never a photo, and the route is never dimmed',
        () {
      final t = RouteFilmTimeline(seconds: 12);
      for (final f in _frames(t)) {
        expect(f.photos, isEmpty);
        expect(f.routeDim, 0);
      }
    });

    test('each photo has its turn, in order, at most two crossing', () {
      for (var count = 1; count <= routeFilmMaxPhotos; count++) {
        final t = RouteFilmTimeline(seconds: 12, photoCount: count);
        final fullyShown = <int>{};
        var lastLead = -1;
        for (final f in _frames(t)) {
          expect(f.photos.length, lessThanOrEqualTo(2));
          for (final p in f.photos) {
            expect(p.index, inInclusiveRange(0, count - 1));
            if (p.opacity > 0.99) fullyShown.add(p.index);
          }
          if (f.photos.length == 2) {
            expect(f.photos[1].index, f.photos[0].index + 1);
          }
          if (f.photos.isNotEmpty) {
            expect(f.photos.first.index, greaterThanOrEqualTo(lastLead));
            lastLead = f.photos.first.index;
            expect(f.seconds, greaterThanOrEqualTo(t.settleEnd - 1e-9));
          }
        }
        expect(fullyShown, {for (var i = 0; i < count; i++) i});
        // Each is fully shown for at least half a second.
        final slot = (t.photosEnd - t.settleEnd) / count;
        expect(slot - 0.3, greaterThanOrEqualTo(0.5 - 1e-9));
        // While a photo is up the route is dimmed behind it and the place
        // names are gone.
        final mid = t.at((t.settleEnd + slot / 2) / 12);
        expect(mid.routeDim, greaterThan(0.95));
        expect(mid.labels, lessThan(0.05));
        expect(mid.chrome, 1);
        // By the ending the photos have left.
        expect(t.at((t.photosEnd + 0.4) / 12).photos, isEmpty);
        expect(t.at(1).routeDim, 0);
      }
    });

    test('a photo lands tilted, settles straight, and drifts while it is up',
        () {
      final t = RouteFilmTimeline(seconds: 12, photoCount: 1);
      final states = [
        for (final f in _frames(t))
          if (f.photos.isNotEmpty) f.photos.single,
      ];
      expect(states.first.settle, lessThan(0.2), reason: 'it arrives tilted');
      expect(states.first.drift, lessThan(0.05));
      expect(states.last.drift, greaterThan(0.9));
      for (var i = 1; i < states.length; i++) {
        expect(states[i].drift, greaterThan(states[i - 1].drift));
        expect(states[i].settle, greaterThanOrEqualTo(states[i - 1].settle));
      }
      // Straight within 0.6 s, and for the rest of its turn.
      final settled = t.at((t.settleEnd + 0.61) / 12).photos.single;
      expect(settled.settle, 1);
      expect(states.last.settle, 1);
    });

    test('the film ends on the Flettra mark, the route folded into its bar',
        () {
      for (final photos in [0, 4]) {
        final t = RouteFilmTimeline(seconds: 12, photoCount: photos);
        final end = t.at(1);
        expect(end.scene, RouteFilmScene.outro);
        expect(end.collapse, 1);
        expect(end.wordmark, 1);
        expect(end.brandLine, 1);
        expect(end.chrome, 0);
        expect(end.labels, 0);
        expect(end.head, 0);
        expect(end.follow, 0);
        // It is held for a moment, not flashed.
        final held = t.at((12 - 0.3) / 12);
        expect(held.collapse, 1);
        expect(held.wordmark, 1);
        expect(held.brandLine, 1);
        // Nothing of it shows before the ending starts.
        final before = t.at((t.photosEnd - 0.05) / 12);
        expect(before.wordmark, 0);
        expect(before.brandLine, 0);
        expect(before.collapse, 0);
        // The route folds first; the name comes once the bar is nearly made;
        // the line under it last.
        final folding = t.at((t.photosEnd + 0.45) / 12);
        expect(folding.collapse, inExclusiveRange(0.2, 0.9));
        expect(folding.wordmark, 0);
        final naming = t.at((t.photosEnd + 0.8) / 12);
        expect(naming.collapse, 1);
        expect(naming.wordmark, inExclusiveRange(0.3, 0.9));
        expect(naming.brandLine, lessThan(0.5));
        var last = 0.0;
        for (final f in _frames(t)) {
          expect(f.collapse, greaterThanOrEqualTo(last));
          last = f.collapse;
        }
      }
    });

    test('the same moment always gives the same frame', () {
      final a = RouteFilmTimeline(seconds: 12, photoCount: 3, stopAts: const [0.4]);
      final b = RouteFilmTimeline(seconds: 12, photoCount: 3, stopAts: const [0.4]);
      for (var i = 0; i <= 400; i++) {
        final t = i / 400;
        expect(a.at(t).values, b.at(t).values);
        // Asked twice of the same timeline, too: nothing is remembered from
        // one frame to the next, so the film can be scrubbed and exported in
        // any order.
        expect(a.at(t).values, a.at(t).values);
      }
      // Out of order gives the same answers as in order.
      final inOrder = [for (final f in _frames(a)) f.values];
      for (final i in [359, 0, 200, 17, 201, 199]) {
        expect(a.at(a.tOfFrame(i)).values, inOrder[i]);
      }
    });

    test('a time outside the film is its first or last frame', () {
      final t = RouteFilmTimeline(seconds: 12, photoCount: 1);
      expect(t.at(-2).seconds, 0);
      expect(t.at(9).seconds, 12);
      expect(t.at(double.nan).seconds, 0);
      expect(t.at(double.infinity).wordmark, 1);
      expect(t.at(-2).index, 0);
      expect(t.at(9).index, 359);
    });
  });

  group('camera', () {
    const stops = [
      RouteFilmStop('Mysuru', (lat: 12.2958, lng: 76.6394)),
    ];
    final outbound = dense(bengaluruToMadikeri);
    final scripts = <String, RouteFilmScript>{
      'the highway': RouteFilmScript.of(specOf(outbound, stops: stops))!,
      'a city hop': RouteFilmScript.of(specOf(cityHop))!,
      'out and back': RouteFilmScript.of(
          specOf([...outbound, ...outbound.reversed.skip(1)], stops: stops))!,
      'due north': RouteFilmScript.of(specOf(
          const [(lat: 12.0, lng: 77.0), (lat: 13.0, lng: 77.0)]))!,
      'the sample': RouteFilmScript.of(routeFilmSampleSpec(photoCount: 2))!,
    };
    final script = scripts['the highway']!;

    test('at rest it is exactly the fitted route', () {
      for (final size in _sizes) {
        final layout = RouteFilmLayout(size);
        final fit = RouteFilmCamera.fit(script.path.bounds, layout.routeBox);
        for (final t in [0.0, script.timeline.posterT, 1.0]) {
          final at = RouteFilmCamera.at(script.path, layout, script.timeline.at(t));
          expect(at.scale, closeTo(fit.scale, 1e-9));
          expect((at.offset - fit.offset).distance, lessThan(1e-9));
        }
      }
    });

    test('on the reveal, and to the end, the whole route is in its box', () {
      for (final entry in scripts.entries) {
        final s = entry.value;
        for (final size in _sizes) {
          final layout = RouteFilmLayout(size);
          final box = layout.routeBox.inflate(0.01);
          for (final f in _frames(s.timeline)) {
            if (f.seconds < s.timeline.drawEnd + 0.81 * s.timeline.scale) continue;
            final camera = RouteFilmCamera.at(s.path, layout, f);
            for (final p in s.path.points) {
              expect(box.contains(camera.toScreen(p)), isTrue,
                  reason: '${entry.key} leaves its box at ${f.seconds}s, $size');
            }
          }
        }
      }
    });

    test('the head is always on the frame, inside the safe area', () {
      for (final entry in scripts.entries) {
        final s = entry.value;
        for (final size in _sizes) {
          final layout = RouteFilmLayout(size);
          for (final f in _frames(s.timeline)) {
            final camera = RouteFilmCamera.at(s.path, layout, f);
            final head = camera.toScreen(s.path.pointAt(f.routeProgress));
            expect(layout.safe.contains(head), isTrue,
                reason: '${entry.key}: head at $head leaves ${layout.safe} '
                    'at ${f.seconds}s, $size');
          }
        }
      }
    });

    test('following, it is close: about twice the fitted route', () {
      final layout = RouteFilmLayout(const Size(1080, 1920));
      final fit = RouteFilmCamera.fit(script.path.bounds, layout.routeBox);
      final t = script.timeline;
      final mid = t.at((t.titleEnd + t.drawEnd) / 2 / t.seconds);
      expect(mid.follow, 1);
      final camera = RouteFilmCamera.at(script.path, layout, mid);
      expect(camera.scale / fit.scale,
          inInclusiveRange(RouteFilmTimeline.zoomFollow * 0.9,
              RouteFilmTimeline.zoomFollow * 1.2));
    });

    test('it looks ahead: the head sits behind the middle, towards where it '
        'came from', () {
      // Due west along a straight road: the camera's middle is west of the
      // head, so the head is drawn east of the middle.
      const west = [(lat: 12.5, lng: 77.6), (lat: 12.5, lng: 76.6)];
      final s = RouteFilmScript.of(specOf(west))!;
      final layout = RouteFilmLayout(const Size(1080, 1920));
      final t = s.timeline;
      final f = t.at((t.titleEnd + t.drawEnd) / 2 / t.seconds);
      final camera = RouteFilmCamera.at(s.path, layout, f);
      final head = camera.toScreen(s.path.pointAt(f.routeProgress));
      final middle = layout.routeBox.center;
      expect(head.dx, greaterThan(middle.dx + 1080 * 0.03));
      expect(head.dx, lessThan(middle.dx + 1080 * 0.20), reason: 'only a little');
      expect(head.dy, closeTo(middle.dy, 1));
      // The look-ahead is a distance on the canvas: the same for a route
      // four times as long.
      expect((s.path.focusAt(0.5) - s.path.pointAt(0.5)).distance,
          inInclusiveRange(0.02, 0.06));
      final winding = scripts['out and back']!.path;
      expect((winding.focusAt(0.3) - winding.pointAt(0.3)).distance,
          lessThan(0.07));
    });

    test('where the focus goes is smooth: no jump, no jitter at corners', () {
      for (final entry in scripts.entries) {
        final path = entry.value.path;
        const n = 2000;
        Offset? before;
        Offset? step;
        for (var i = 0; i <= n; i++) {
          final at = path.focusAt(i / n);
          if (before != null) {
            final now = at - before;
            // Each step is small, and no step is wildly unlike the last.
            expect(now.distance, lessThan(path.length / n * 3 + 1e-9),
                reason: '${entry.key} jumps at ${i / n}');
            if (step != null) {
              expect((now - step).distance, lessThan(path.length / n * 1.2),
                  reason: '${entry.key} jerks at ${i / n}');
            }
            step = now;
          }
          before = at;
        }
        // It starts near the start and ends near the end.
        expect((path.focusAt(0) - path.start).distance, lessThan(0.08));
        expect((path.focusAt(1) - path.end).distance, lessThan(0.03));
      }
    });

    test('it breathes: wider on a straight, closer through bends and at a stop',
        () {
      // A ruler-straight road.
      final straight = RouteFilmPath.of(specOf(
          const [(lat: 12.5, lng: 77.6), (lat: 12.5, lng: 76.6)]))!;
      expect(straight.breathAt(0.5), closeTo(0.92, 0.005));

      // The same road with a stop half way: closer as it goes by.
      final withStop = RouteFilmPath.of(specOf(
        const [(lat: 12.5, lng: 77.6), (lat: 12.5, lng: 76.6)],
        stops: const [RouteFilmStop('Half way', (lat: 12.5, lng: 77.1))],
      ))!;
      expect(withStop.breathAt(0.5), greaterThan(straight.breathAt(0.5) + 0.04));
      expect(withStop.breathAt(0.1), closeTo(straight.breathAt(0.1), 0.01));

      // A road that doubles back on itself over and over: closer throughout.
      final zigzag = RouteFilmPath.of(specOf([
        for (var i = 0; i <= 200; i++)
          (lat: 12.5 + (i.isEven ? 0.0 : 0.008), lng: 77.6 - i * 0.002),
      ]))!;
      expect(zigzag.breathAt(0.5), greaterThan(1.05));

      // Always a little, never a lot, and never sudden.
      for (final entry in scripts.entries) {
        final path = entry.value.path;
        var last = path.breathAt(0);
        for (var i = 0; i <= 1000; i++) {
          final b = path.breathAt(i / 1000);
          expect(b, inInclusiveRange(0.9, 1.3), reason: entry.key);
          expect((b - last).abs(), lessThan(0.01), reason: entry.key);
          last = b;
        }
      }
    });

    test('it moves smoothly: no jump from one frame to the next', () {
      for (final entry in scripts.entries) {
        final s = entry.value;
        final layout = RouteFilmLayout(const Size(1080, 1920));
        RouteFilmCamera? before;
        for (final f in _frames(s.timeline)) {
          final camera = RouteFilmCamera.at(s.path, layout, f);
          if (before != null) {
            final mid = layout.routeBox.center;
            // Where the same spot of the route lands, frame to frame.
            final world = (mid - before.offset) / before.scale;
            expect((camera.toScreen(world) - mid).distance, lessThan(48),
                reason: '${entry.key} at ${f.seconds}s');
            expect(camera.scale / before.scale, inInclusiveRange(0.95, 1.05),
                reason: '${entry.key} zooms too fast at ${f.seconds}s');
          }
          before = camera;
        }
      }
    });

    test('the same frame gives the same camera, in any order', () {
      final layout = RouteFilmLayout(const Size(1080, 1920));
      final again = RouteFilmScript.of(specOf(outbound, stops: stops))!;
      for (final i in [0, 30, 45, 120, 300, 213, 359, 120]) {
        final t = script.timeline.tOfFrame(i);
        final a = RouteFilmCamera.at(script.path, layout, script.timeline.at(t));
        final b = RouteFilmCamera.at(again.path, layout, again.timeline.at(t));
        expect(a.scale, b.scale);
        expect(a.offset, b.offset);
      }
    });
  });

  group('the sample ride', () {
    test('is a whole film: a route, three stops, real numbers', () {
      final script = RouteFilmScript.of(routeFilmSampleSpec(photoCount: 2))!;
      expect(script.spec.statsLine, '265 km · 6 h 10 min · 4 riders');
      expect([for (final s in script.path.stops) s.name],
          ['Ramanagara', 'Mysuru', 'Kushalnagar']);
      expect(script.timeline.photoCount, 2);
      expect(script.timeline.frameCount, 360);
    });
  });
}
