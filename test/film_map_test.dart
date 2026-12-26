import 'dart:convert';

import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/live_route.dart';
import 'package:flettra_mobile/src/utils/map_view_pref.dart';
import 'package:flettra_mobile/src/widgets/live/film_map.dart';
import 'package:flettra_mobile/src/widgets/live/live_map_view.dart';
import 'package:flettra_mobile/src/widgets/live/map_look_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

const _line = [LatLng(13.08, 80.27), LatLng(12.62, 80.19), LatLng(11.93, 79.83)];

LiveMapMarker _rider({bool isMe = false, bool alert = false}) => LiveMapMarker(
      id: isMe ? 'me-1' : 'host-1',
      lat: 12.9,
      lng: 80.2,
      label: isMe ? 'You' : 'VS',
      color: isMe ? FlettraColors.light.brand : FlettraColors.light.route,
      filmColor: isMe ? FlettraColors.dark.brand : FlettraColors.dark.route,
      isMe: isMe,
      alert: alert,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the dark map style', () {
    test('is JSON Google Maps can read', () {
      final rules = jsonDecode(filmMapStyle) as List;
      expect(rules, isNotEmpty);
      for (final r in rules) {
        expect((r as Map)['stylers'], isA<List>());
      }
    });

    test('road shields are hidden, town names and their dots are not', () {
      final rules = (jsonDecode(filmMapStyle) as List).cast<Map>();
      final iconsOff = rules.where((r) =>
          r['elementType'] == 'labels.icon' &&
          '${r['stylers']}'.contains('off'));
      expect(iconsOff.map((r) => r['featureType']), ['road']);
      // Nothing turns the towns' labels off.
      expect(
          rules.where((r) =>
              '${r['featureType']}'.startsWith('administrative.locality') &&
              '${r['stylers']}'.contains('visibility')),
          isEmpty);
    });

    test('hides shops and transit, and keeps the ground near-black', () {
      final rules = (jsonDecode(filmMapStyle) as List).cast<Map>();
      Map ruleFor(String feature) =>
          rules.firstWhere((r) => r['featureType'] == feature);
      expect(ruleFor('poi')['stylers'], [
        {'visibility': 'off'}
      ]);
      expect(ruleFor('transit')['stylers'], [
        {'visibility': 'off'}
      ]);
      final ground = rules.firstWhere((r) =>
          r['featureType'] == null && r['elementType'] == 'geometry');
      // The same colour the app paints under the map before it arrives.
      final hex = filmMapGround.toARGB32().toRadixString(16).substring(2);
      expect(ground['stylers'], [
        {'color': '#$hex'}
      ]);
    });

    test('only the dark look is styled', () {
      expect(mapStyleFor(MapLook.dark), filmMapStyle);
      expect(mapStyleFor(MapLook.light), isNull);
      expect(mapStyleFor(MapLook.satellite), isNull);
    });
  });

  group('the route', () {
    test('on the dark map is lime with a glow under it', () {
      final lines = routeLinesFor(MapLook.dark,
          points: _line, plain: FlettraColors.light.route, width: 5);
      expect(lines, hasLength(3));
      final byId = {for (final l in lines) l.polylineId.value: l};
      final core = byId['route']!;
      expect(core.color, filmRouteColor);
      expect(core.width, 5);
      // Wider and fainter the further out, and drawn under the line itself.
      final halo = byId['route-halo']!, glow = byId['route-glow']!;
      expect(glow.width, greaterThan(halo.width));
      expect(halo.width, greaterThan(core.width));
      expect(glow.color.a, lessThan(halo.color.a));
      expect(halo.color.a, lessThan(1));
      expect(glow.zIndex, lessThan(halo.zIndex));
      expect(halo.zIndex, lessThan(core.zIndex));
      for (final l in lines) {
        expect(l.points, _line);
        expect(l.patterns, isEmpty);
      }
    });

    test('the road still to ride is dotted, under the part ridden', () {
      final dots = filmAheadPattern(
          width: 5,
          zoom: 9,
          lat: 12.4,
          pixelRatio: 3,
          platform: TargetPlatform.android);
      final lines = routeLinesFor(MapLook.dark,
          points: _line.sublist(0, 2),
          ahead: _line.sublist(1),
          aheadPattern: dots,
          plain: FlettraColors.light.route);
      expect(lines, hasLength(4));
      final ahead =
          lines.firstWhere((l) => l.polylineId.value == 'route-ahead');
      expect(ahead.points, _line.sublist(1));
      expect(ahead.patterns, dots);
      expect(ahead.color.a, lessThan(1));
      final core = lines.firstWhere((l) => l.polylineId.value == 'route');
      expect(ahead.zIndex, lessThan(core.zIndex));
    });

    test('with no pattern the road ahead is a thin faint line', () {
      final lines = routeLinesFor(MapLook.dark,
          points: _line.sublist(0, 2),
          ahead: _line.sublist(1),
          plain: FlettraColors.light.route,
          width: 5);
      final ahead =
          lines.firstWhere((l) => l.polylineId.value == 'route-ahead');
      expect(ahead.patterns, isEmpty);
      expect(ahead.width, lessThan(5));
      expect(ahead.color.a, lessThan(0.5));
    });

    test('Android dots are its own round dot, spaced in screen pixels', () {
      final p = filmAheadPattern(
          width: 5,
          zoom: 9,
          lat: 12.4,
          pixelRatio: 3,
          platform: TargetPlatform.android);
      expect(p.first, PatternItem.dot);
      expect(p, hasLength(2));
      // The same at any zoom: pixels do not change with the map.
      final closer = filmAheadPattern(
          width: 5,
          zoom: 14,
          lat: 12.4,
          pixelRatio: 3,
          platform: TargetPlatform.android);
      expect([for (final i in closer) i.toJson()], [for (final i in p) i.toJson()]);
    });

    test('iPhone dots are dashes in metres, shorter the closer the map', () {
      double dash(double zoom, {double lat = 12.4}) {
        final p = filmAheadPattern(
            width: 5,
            zoom: zoom,
            lat: lat,
            pixelRatio: 3,
            platform: TargetPlatform.iOS);
        expect(p, hasLength(2));
        expect((p.first.toJson() as List).first, 'dash');
        expect((p.last.toJson() as List).first, 'gap');
        return (p.first.toJson() as List)[1] as double;
      }

      // One zoom level in halves the ground under a point of screen.
      expect(dash(9) / dash(10), closeTo(2, 0.001));
      // At zoom 9 near Coorg a point is about 300 m: a 4 point dot, 1.2 km.
      expect(dash(9), closeTo(1195, 15));
      // Never zero or endless, even off the edge of the map's range.
      expect(dash(21, lat: 89.9), greaterThan(0));
      expect(dash(2, lat: -90).isFinite, isTrue);
    });

    test('before the ride moves, the whole route is the dotted road ahead',
        () {
      final lines = routeLinesFor(MapLook.dark,
          points: const [], ahead: _line, plain: FlettraColors.light.route);
      expect(lines.map((l) => l.polylineId.value), ['route-ahead']);
    });

    test('on the light map and on satellite it is the one plain line', () {
      for (final look in [MapLook.light, MapLook.satellite]) {
        final lines = routeLinesFor(look,
            points: _line.sublist(0, 2),
            ahead: _line.sublist(1),
            plain: FlettraColors.light.route,
            width: 5);
        expect(lines, hasLength(1));
        // The two parts joined, the shared point once.
        expect(lines.single.points, _line);
        expect(lines.single.color, FlettraColors.light.route);
        expect(lines.single.patterns, isEmpty);
      }
    });

    test('a route of one point draws nothing, in any look', () {
      for (final look in MapLook.values) {
        expect(
            routeLinesFor(look,
                points: _line.sublist(0, 1), plain: FlettraColors.light.route),
            isEmpty);
      }
    });
  });

  group('a route cut where the rider is', () {
    final line = RouteLine.of(const [
      (lat: 0.0, lng: 0.0),
      (lat: 0.0, lng: 1.0),
      (lat: 0.0, lng: 2.0),
    ])!;

    test('the two parts meet at the cut', () {
      final cut = line.splitAt(line.lengthKm * 0.75);
      expect(cut.behind, hasLength(3));
      expect(cut.ahead, hasLength(2));
      expect(cut.behind.last, cut.ahead.first);
      expect(cut.behind.last.lng, closeTo(1.5, 0.001));
      expect(cut.behind.first, line.points.first);
      expect(cut.ahead.last, line.points.last);
    });

    test('a cut on a point of the line keeps that point in both', () {
      final cut = line.splitAt(line.lengthKm / 2);
      expect(cut.behind.last.lng, closeTo(1, 0.001));
      expect(cut.ahead.first.lng, closeTo(1, 0.001));
    });

    test('before the start all of it is ahead, past the end all behind', () {
      expect(line.splitAt(0).behind, isEmpty);
      expect(line.splitAt(0).ahead, line.points);
      expect(line.splitAt(-3).ahead, line.points);
      expect(line.splitAt(double.nan).ahead, line.points);
      expect(line.splitAt(line.lengthKm).ahead, isEmpty);
      expect(line.splitAt(line.lengthKm + 5).behind, line.points);
    });
  });

  group('place labels', () {
    setUp(debugClearFilmPlacePins);

    test('a town is labelled by its own name, not its whole address', () {
      expect(filmPlaceName('Madikeri, Karnataka, India'), 'Madikeri');
      expect(filmPlaceName('  Pondicherry '), 'Pondicherry');
      expect(filmPlaceName(''), '');
    });

    test('the dot is where the marker is pinned, name above or below',
        () async {
      final above = await filmPlacePin(place: FilmPlace.end, label: 'Madikeri');
      final below = await filmPlacePin(
          place: FilmPlace.end, label: 'Madikeri', labelBelow: true);
      // The name is centred on the dot either way.
      expect(above.anchor.dx, 0.5);
      expect(below.anchor.dx, 0.5);
      expect(above.anchor.dy, greaterThan(0.5));
      expect(below.anchor.dy, lessThan(0.5));
      expect(below.anchor.dy, closeTo(1 - above.anchor.dy, 0.001));
    });

    test('with no name, the dot alone, pinned by its middle', () async {
      final pin = await filmPlacePin(place: FilmPlace.stop, label: '  ');
      expect(pin.anchor, const Offset(0.5, 0.5));
      final under = await filmPlacePin(
          place: FilmPlace.stop, label: '', labelBelow: true);
      expect(under.anchor, const Offset(0.5, 0.5));
    });

    test('drawn once per look and kept', () async {
      final first = filmPlacePin(place: FilmPlace.start, label: 'Chennai');
      expect(
          identical(
              filmPlacePin(place: FilmPlace.start, label: 'Chennai'), first),
          isTrue);
      filmPlacePin(place: FilmPlace.end, label: 'Chennai');
      filmPlacePin(place: FilmPlace.start, label: 'Chennai', pixelRatio: 3);
      expect(filmPlacePinCacheSize, 3);
      await first;
    });

    const chennai = (
      id: 'start',
      place: FilmPlace.start,
      name: 'Chennai, Tamil Nadu',
      lat: 13.08,
      lng: 80.27,
    );
    const pondy = (
      id: 'end',
      place: FilmPlace.end,
      name: 'Pondicherry',
      lat: 11.93,
      lng: 79.83,
    );
    const stop = (
      id: 'stop-0',
      place: FilmPlace.stop,
      name: 'Mahabalipuram, Tamil Nadu',
      lat: 12.62,
      lng: 80.19,
    );

    test('a name sits on the side its route does not leave by', () async {
      // South from Chennai: its name above. Into Pondicherry from the
      // north: its name below.
      final markers = await filmPlaceMarkers([chennai, pondy],
          route: _line, pixelRatio: 2);
      final byId = {for (final m in markers) m.markerId.value: m};
      expect(byId.keys, unorderedEquals(['place-start', 'place-end']));
      expect(byId['place-start']!.anchor.dy, greaterThan(0.5));
      expect(byId['place-end']!.anchor.dy, lessThan(0.5));
      expect(byId['place-end']!.position, const LatLng(11.93, 79.83));

      // The same ride the other way round.
      final back = await filmPlaceMarkers([
        (id: 'start', place: FilmPlace.start, name: 'Pondicherry', lat: 11.93, lng: 79.83),
        (id: 'end', place: FilmPlace.end, name: 'Chennai', lat: 13.08, lng: 80.27),
      ], route: _line.reversed.toList(), pixelRatio: 2);
      final backById = {for (final m in back) m.markerId.value: m};
      expect(backById['place-start']!.anchor.dy, lessThan(0.5));
      expect(backById['place-end']!.anchor.dy, greaterThan(0.5));
    });

    test('with no route line, the other end says which way the ride goes',
        () async {
      final markers = await filmPlaceMarkers([chennai, pondy], pixelRatio: 2);
      final byId = {for (final m in markers) m.markerId.value: m};
      expect(byId['place-start']!.anchor.dy, greaterThan(0.5));
      expect(byId['place-end']!.anchor.dy, lessThan(0.5));
    });

    test('a place alone on the map has its name above it', () async {
      final markers = await filmPlaceMarkers([pondy], pixelRatio: 2);
      expect(markers.single.anchor.dy, greaterThan(0.5));
    });

    test('a stop is its dot, and says its name when tapped', () async {
      final markers = await filmPlaceMarkers([chennai, stop, pondy],
          route: _line, pixelRatio: 2);
      final byId = {for (final m in markers) m.markerId.value: m};
      final s = byId['place-stop-0']!;
      expect(s.anchor, const Offset(0.5, 0.5));
      expect(s.infoWindow.title, 'Mahabalipuram');
      expect(s.consumeTapEvents, isFalse);
      // The ends already show their names: a tap opens nothing.
      expect(byId['place-start']!.consumeTapEvents, isTrue);
      expect(byId['place-start']!.infoWindow.title, isNull);
      expect(await filmPlaceMarkers(const [], pixelRatio: 2), isEmpty);
    });
  });

  group('riders on the dark map', () {
    test('a pin of its own, not the light map one', () async {
      const c = FlettraColors.light;
      for (final m in [_rider(), _rider(isMe: true), _rider(alert: true)]) {
        final light = await liveInitialsPin(m, c: c, pixelRatio: 2);
        final film = await liveInitialsPin(m, c: c, pixelRatio: 2, film: true);
        expect(film, isNot(same(light)));
        // Kept: the same look is the same bitmap.
        expect(await liveInitialsPin(m, c: c, pixelRatio: 2, film: true),
            same(film));
      }
    });

    test('a photo is ringed in the dark map colour', () {
      const c = FlettraColors.light;
      final m = LiveMapMarker(
        id: 'host-1',
        lat: 1,
        lng: 1,
        label: 'VS',
        color: c.route,
        filmColor: FlettraColors.dark.route,
        alert: true,
        photoUrl: 'https://cdn/v.jpg',
      );
      final light = livePhotoSpecFor(m, c: c, pixelRatio: 2)!;
      final film = livePhotoSpecFor(m, c: c, pixelRatio: 2, film: true)!;
      expect(light.ring, c.route);
      expect(film.ring, FlettraColors.dark.route);
      // The light wash would vanish into the dark ground.
      expect(film.alertRing, isNot(light.alertRing));
      expect(film.key, isNot(light.key));
    });

    test('without a dark map colour, the rider keeps their own', () {
      const c = FlettraColors.light;
      final m = LiveMapMarker(
          id: 'a',
          lat: 1,
          lng: 1,
          label: 'A',
          color: c.ok,
          photoUrl: 'https://cdn/a.jpg');
      expect(livePhotoSpecFor(m, c: c, pixelRatio: 2, film: true)!.ring, c.ok);
    });
  });

  group('the map view sheet', () {
    testWidgets('offers the three looks and marks the one in use',
        (tester) async {
      MapLook? picked;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                picked = await pickMapLook(context, MapLook.dark),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Map view'), findsOneWidget);
      expect(find.text('Dark map'), findsOneWidget);
      expect(find.text('Light map'), findsOneWidget);
      expect(find.text('Satellite'), findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key('map-look-dark')),
              matching: find.byIcon(Icons.check_rounded)),
          findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      await tester.tap(find.byKey(const Key('map-look-light')));
      await tester.pumpAndSettle();
      expect(picked, MapLook.light);
      expect(find.text('Map view'), findsNothing);
    });

    testWidgets('closed without a choice, nothing is picked', (tester) async {
      MapLook? picked = MapLook.satellite;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                picked = await pickMapLook(context, MapLook.light),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(picked, isNull);
    });
  });
}
