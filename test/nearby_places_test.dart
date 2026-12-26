import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/screens/group_live_map_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/services/nearby_poi_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'live_fakes.dart';

/// The app's API, with `/places/nearby` answered by [places].
class _Server implements HttpClientAdapter {
  _Server({required this.ride, this.places});

  Map<String, dynamic> ride;

  /// The `data` of the answer, or null for a 500.
  Map<String, dynamic>? Function(Uri uri)? places;

  /// Throw a connection error instead of answering.
  bool offline = false;

  final List<Uri> requests = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final uri = options.uri;
    requests.add(uri);
    if (uri.path == '/places/nearby') {
      if (offline) {
        throw DioException.connectionError(
            requestOptions: options, reason: 'offline');
      }
      final data = places?.call(uri);
      if (data == null) return _json(500, {'message': 'boom'});
      return _ok(data);
    }
    if (uri.path == '/rides/ride-1') return _ok(ride);
    if (uri.path == '/users/profile') return _ok({'id': 'me-1'});
    return _json(404, {'message': 'not in this test'});
  }

  ResponseBody _ok(Object? data) =>
      _json(200, {'success': true, 'data': data, 'timestamp': 'now'});

  ResponseBody _json(int status, Map<String, dynamic> body) =>
      ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _place(String id, double lat, double lng,
        {String? name, String? address, String? kind, Object? openNow}) =>
    {
      'id': id,
      'name': name ?? id,
      'lat': lat,
      'lng': lng,
      'address': address,
      'kind': kind,
      'openNow': openNow,
    };

void main() {
  late String apiHost;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    ApiService.wakeRetryPause = Duration.zero;
    apiHost = Uri.parse(ApiService().client.options.baseUrl).host;
  });

  tearDown(() {
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
    LiveRideSession.debugInstance = null;
    GroupLiveMapScreen.showGoogleMap = true;
    GroupLiveMapScreen.lastKnownPosition = () async => null;
  });

  group('service', () {
    test('asks our server with lat, lng, category and radius, and reads the answer',
        () async {
      final server = _Server(
        ride: fakeRide(),
        places: (_) => {
          'source': 'google',
          'places': [
            _place('g:near', 12.001, 77.0,
                name: 'Indian Oil', address: 'MG Road', kind: 'Fuel station', openNow: true),
            _place('osm:node/7', 12.01, 77.0),
            {'id': 'bad', 'name': 'No position', 'lat': null, 'lng': null},
          ],
        },
      );
      ApiService.debugAdapter = server;
      final res = await NearbyPoiService.searchNearby(
          lat: 12.0, lng: 77.0, categoryKey: 'fuel', radiusM: 15000);

      final q = server.requests.single;
      expect(q.host, apiHost);
      expect(q.path, '/places/nearby');
      expect(q.queryParameters, {
        'lat': '12.0',
        'lng': '77.0',
        'category': 'fuel',
        'radiusM': '15000',
      });
      expect(res.source, PoiSource.google);
      expect(res.unavailable, isFalse);
      // As the server ordered them; the one without a position left out.
      expect(res.places.map((p) => p.id), ['g:near', 'osm:node/7']);
      final first = res.places.first;
      expect(first.name, 'Indian Oil');
      expect(first.address, 'MG Road');
      expect(first.kind, 'Fuel station');
      expect(first.openNow, isTrue);
      expect(first.subtitle, 'Fuel station · MG Road');
      expect(first.distanceKm, closeTo(0.11, 0.01));
      // Nulls are nulls, and the row still says what it is.
      final second = res.places.last;
      expect(second.address, isNull);
      expect(second.kind, isNull);
      expect(second.openNow, isNull);
      expect(second.subtitle, 'Fuel station');
    });

    test('"none", a 500 and a dead network all read as unavailable', () async {
      final server = _Server(
          ride: fakeRide(), places: (_) => {'source': 'none', 'places': []});
      ApiService.debugAdapter = server;
      expect((await NearbyPoiService.searchNearby(
              lat: 1, lng: 1, categoryKey: 'stay'))
          .unavailable, isTrue);
      server.places = (_) => null;
      expect((await NearbyPoiService.searchNearby(
              lat: 1, lng: 1, categoryKey: 'stay'))
          .unavailable, isTrue);
      server.offline = true;
      expect((await NearbyPoiService.searchNearby(
              lat: 1, lng: 1, categoryKey: 'stay'))
          .unavailable, isTrue);
      // An empty answer from a working source is not "unavailable".
      server
        ..offline = false
        ..places = (_) => {'source': 'osm', 'places': []};
      final empty = await NearbyPoiService.searchNearby(
          lat: 1, lng: 1, categoryKey: 'stay');
      expect(empty.unavailable, isFalse);
      expect(empty.places, isEmpty);
    });

    test('fuel with a destination: the next one ahead, one wider search', () async {
      final server = _Server(
        ride: fakeRide(),
        places: (_) => {
          'source': 'google',
          'places': [
            _place('behind', 11.98, 77.0),
            _place('ahead-far', 12.2, 77.0),
            _place('ahead-near', 12.05, 77.0),
          ],
        },
      );
      ApiService.debugAdapter = server;
      final res = await NearbyPoiService.searchOnRoute(
          currentLat: 12.0,
          currentLng: 77.0,
          destLat: 13.0,
          destLng: 77.0,
          categoryKey: 'fuel');
      expect(server.requests.single.queryParameters['radiusM'], '30000');
      expect(res.nextOnRoute?.id, 'ahead-near');
      expect(res.places.map((p) => p.id), ['ahead-near', 'ahead-far']);
      expect(res.places.first.routeProgress, isNotNull);
    });

    test('with none ahead, the plain nearest', () async {
      ApiService.debugAdapter = _Server(
        ride: fakeRide(),
        places: (_) => {
          'source': 'osm',
          'places': [_place('behind', 11.98, 77.0)],
        },
      );
      final res = await NearbyPoiService.searchOnRoute(
          currentLat: 12.0, currentLng: 77.0, destLat: 13.0, destLng: 77.0,
          categoryKey: 'fuel');
      expect(res.nextOnRoute, isNull);
      expect(res.places.map((p) => p.id), ['behind']);
    });

    test('coordinates as numbers or as strings', () {
      expect(poiCoord(12.5), 12.5);
      expect(poiCoord('12.5000000'), 12.5);
      expect(poiCoord(null), isNull);
      expect(poiCoord('x'), isNull);
    });
  });

  group('chips on the live map', () {
    late _Server server;
    late LiveRideSession session;

    Future<void> pumpMap(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> open(WidgetTester tester, Map<String, dynamic> ride) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      GroupLiveMapScreen.showGoogleMap = false;
      session = fakeSession(
          location: FakeLocation(now: LiveLocationAccess.denied),
          channels: [],
          rides: () => const []);
      LiveRideSession.debugInstance = session;
      ApiService.debugAdapter = server;
      await session.start();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: GroupLiveMapScreen(
            rideId: 'ride-1', ride: ride, currentUserId: 'me-1', session: session),
      ));
      await pumpMap(tester);
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      session.stop();
      await pumpMap(tester);
      // Nothing left for any host but ours.
      expect(server.requests.where((u) => u.host != apiHost), isEmpty);
    }

    // A paused ride: the map is read-only and nobody is sharing.
    Map<String, dynamic> paused({Map<String, dynamic> extra = const {}}) =>
        fakeRide(status: 'paused', extra: {
          'originLat': '12.9716000',
          'originLng': 77.5946,
          'origin': 'Bengaluru',
          ...extra,
        });

    testWidgets('results show, with their count on the chip', (tester) async {
      GroupLiveMapScreen.lastKnownPosition = () async => (lat: 12.0, lng: 77.0);
      server = _Server(
        ride: paused(),
        places: (_) => {
          'source': 'google',
          'places': [
            _place('a', 12.01, 77.0, name: 'Hotel One', kind: 'Hotel'),
            _place('b', 12.02, 77.0, name: 'Hotel Two'),
          ],
        },
      );
      await open(tester, paused());
      await tester.tap(find.text('Stay'));
      await pumpMap(tester);
      expect(find.text('Hotel One'), findsOneWidget);
      expect(find.text('Hotel Two'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      // From the phone's own position: no start-point line.
      expect(find.byKey(const Key('poi-origin-note')), findsNothing);
      expect(server.requests.last.queryParameters['lat'], '12.0');

      // Tapping the active chip turns it off.
      await tester.tap(find.text('Stay'));
      await pumpMap(tester);
      expect(find.text('Hotel One'), findsNothing);
      await close(tester);
    });

    testWidgets('nothing within the radius says so', (tester) async {
      GroupLiveMapScreen.lastKnownPosition = () async => (lat: 12.0, lng: 77.0);
      server = _Server(
          ride: paused(), places: (_) => {'source': 'google', 'places': []});
      await open(tester, paused());
      await tester.tap(find.text('Mechanic'));
      await pumpMap(tester);
      expect(find.text('No mechanics within 10 km'), findsOneWidget);
      expect(find.byKey(const Key('poi-retry')), findsNothing);
      await close(tester);
    });

    testWidgets('search unavailable reads differently, and tries again',
        (tester) async {
      GroupLiveMapScreen.lastKnownPosition = () async => (lat: 12.0, lng: 77.0);
      server = _Server(
          ride: paused(), places: (_) => {'source': 'none', 'places': []});
      await open(tester, paused());
      await tester.ensureVisible(find.text('Bike Shop'));
      await tester.tap(find.text('Bike Shop'));
      await pumpMap(tester);
      expect(find.text("Couldn't search right now. Tap to try again."),
          findsOneWidget);
      expect(find.byKey(const Key('poi-empty')), findsNothing);

      server.places = (_) => {
            'source': 'osm',
            'places': [_place('osm:node/1', 12.01, 77.0, name: 'Royal Bikes')],
          };
      final before = server.requests.length;
      await tester.tap(find.byKey(const Key('poi-retry')));
      await pumpMap(tester);
      expect(server.requests.length, before + 1);
      expect(find.text('Royal Bikes'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a network error reads as unavailable', (tester) async {
      GroupLiveMapScreen.lastKnownPosition = () async => (lat: 12.0, lng: 77.0);
      server = _Server(ride: paused())..offline = true;
      await open(tester, paused());
      await tester.tap(find.text('Stay'));
      await pumpMap(tester);
      expect(find.text("Couldn't search right now. Tap to try again."),
          findsOneWidget);
      await close(tester);
    });

    testWidgets('with no position at all, the ride start, and the line says so',
        (tester) async {
      GroupLiveMapScreen.lastKnownPosition = () async => null;
      server = _Server(
        ride: paused(),
        places: (_) => {
          'source': 'google',
          'places': [_place('g:1', 12.98, 77.6, name: 'Shell')],
        },
      );
      await open(tester, paused());
      await tester.tap(find.text('Mechanic'));
      await pumpMap(tester);
      expect(find.text('Near the start point, Bengaluru'), findsOneWidget);
      expect(find.text('Shell'), findsOneWidget);
      // The start point came as a string and a number; both read.
      final q = server.requests.last.queryParameters;
      expect(double.parse(q['lat']!), closeTo(12.9716, 1e-6));
      expect(double.parse(q['lng']!), closeTo(77.5946, 1e-6));
      await close(tester);
    });

    testWidgets("fuel with the ride's destination marks the next one ahead",
        (tester) async {
      GroupLiveMapScreen.lastKnownPosition = () async => (lat: 12.0, lng: 77.0);
      final ride = paused(extra: {'destinationLat': 13.0, 'destinationLng': '77.0'});
      server = _Server(
        ride: ride,
        places: (_) => {
          'source': 'google',
          'places': [
            _place('behind', 11.99, 77.0, name: 'Behind Fuel'),
            _place('next', 12.1, 77.0, name: 'Next Fuel'),
          ],
        },
      );
      await open(tester, ride);
      await tester.tap(find.text('Fuel'));
      await pumpMap(tester);
      // In the list, and in the "Next fuel" banner over the map.
      expect(find.text('Next Fuel'), findsWidgets);
      expect(find.text('NEXT'), findsOneWidget);
      expect(find.text('Behind Fuel'), findsNothing);
      expect(server.requests.last.queryParameters['radiusM'], '30000');
      await close(tester);
    });
  });
}
