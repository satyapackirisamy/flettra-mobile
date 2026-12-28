import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'package:flettra_mobile/src/screens/ride_details_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/car_join_sheet.dart';

const _rideId = 'ride-1';
const _meId = 'user-me';
const _hostId = 'user-host';

/// Answers what the ride page asks for, and takes a request to join.
class _FakeServer implements HttpClientAdapter {
  _FakeServer(this.ride, {this.requests = const []});

  Map<String, dynamic> ride;
  final List<Map<String, dynamic>> requests;

  /// What each write carried, by `METHOD path`.
  final Map<String, dynamic> bodies = {};
  final List<String> writes = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    final key = '${options.method} $path';
    if (options.method != 'GET') {
      writes.add(key);
      if (requestStream != null) {
        final bytes = <int>[];
        await for (final chunk in requestStream) {
          bytes.addAll(chunk);
        }
        bodies[key] = bytes.isEmpty ? null : jsonDecode(utf8.decode(bytes));
      }
    }
    if (path == '/users/profile') return _ok({'id': _meId, 'name': 'Me'});
    if (key == 'POST /rides/$_rideId/request') {
      ride = {...ride, 'myRequestStatus': 'pending'};
      return _ok({'id': 'req-1', 'status': 'pending'});
    }
    if (path == '/rides/$_rideId') return _ok(ride);
    if (path == '/rides/$_rideId/requests') return _ok(requests);
    if (path == '/rides/my-request/$_rideId') return _ok(null);
    return _json(404, {'message': 'no such route in this test: $path'});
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

Map<String, dynamic> _ride({
  String mode = 'car',
  String host = _hostId,
  int? cars = 2,
  int? people = 4,
  int seats = 3,
  String? joinMode = 'either',
}) {
  final leaves = DateTime.now().add(const Duration(days: 6));
  return {
    'id': _rideId,
    'name': 'Munnar with the family',
    'origin': 'Chennai',
    'destination': 'Munnar',
    'departureDate': DateFormat('yyyy-MM-dd').format(leaves),
    'departureTime': '06:00',
    'duration': 3,
    'seatsAvailable': seats,
    'pricePerSeat': '4500.00',
    'priceType': 'budget',
    'transportMode': mode,
    'carCount': cars,
    'peopleCount': people,
    'joinMode': joinMode,
    'visibility': 'anyone',
    'status': 'scheduled',
    'coverImage': null,
    'driver': {'id': host, 'name': 'Vikram S', 'profilePicture': null},
    'passengers': <dynamic>[],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
            .accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.wakeRetryPause = Duration.zero;
  });

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
  });

  Future<void> show(WidgetTester tester, _FakeServer server,
      {ThemeData? theme}) async {
    ApiService.debugAdapter = server;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      home: const RideDetailsScreen(rideId: _rideId),
    ));
    await tester.pumpAndSettle();
  }

  group('a car trip, to someone looking at it', () {
    for (final entry
        in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
      testWidgets('says cars, people going and seats open (${entry.key})',
          (tester) async {
        await show(tester, _FakeServer(_ride()), theme: entry.value);
        expect(find.text('2 cars'), findsOneWidget);
        expect(find.text('4 going'), findsWidgets);
        expect(find.text('3 seats open'), findsOneWidget);
        expect(find.textContaining('3 seats left'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('its button says People', (tester) async {
      await show(tester, _FakeServer(_ride(host: _meId)));
      expect(find.text('People'), findsOneWidget);
      expect(find.text('Riders'), findsNothing);
    });

    testWidgets("a bike ride's button still says Riders", (tester) async {
      await show(tester, _FakeServer(_ride(mode: 'bike', host: _meId)));
      expect(find.text('Riders'), findsOneWidget);
      expect(find.text('People'), findsNothing);
    });

    testWidgets('a car ride from before the app asked shows "Car" and no count',
        (tester) async {
      await show(tester,
          _FakeServer(_ride(cars: null, people: null, joinMode: null)));
      expect(find.text('Car'), findsOneWidget);
      expect(find.byKey(const ValueKey('ride-people-chip')), findsNothing);
    });

    testWidgets('a bike ride is as it was', (tester) async {
      await show(tester, _FakeServer(_ride(mode: 'bike')));
      expect(find.text('Bike'), findsOneWidget);
      expect(find.text('3 seats left'), findsOneWidget);
      expect(find.byKey(const ValueKey('ride-people-chip')), findsNothing);
    });

    testWidgets('no seats but cars welcome: it can still be asked',
        (tester) async {
      await show(tester, _FakeServer(_ride(seats: 0)));
      expect(find.text('Bring your car'), findsOneWidget);
      expect(find.text('Request to join'), findsOneWidget);
      expect(find.textContaining('Bring your own car'), findsOneWidget);
    });
  });

  group('asking to join a car trip', () {
    testWidgets('the button opens the sheet, and nothing is sent yet',
        (tester) async {
      final server = _FakeServer(_ride());
      await show(tester, server);
      await tester.tap(find.text('Request to join'));
      await tester.pumpAndSettle();
      expect(find.byType(CarJoinSheet), findsOneWidget);
      expect(server.writes, isEmpty);
    });

    testWidgets('Not now sends nothing and leaves the button as it was',
        (tester) async {
      final server = _FakeServer(_ride());
      await show(tester, server);
      await tester.tap(find.text('Request to join'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(server.writes, isEmpty);
      expect(find.text('Request to join'), findsOneWidget);
    });

    testWidgets('Send request tells the host who is coming and how',
        (tester) async {
      final server = _FakeServer(_ride());
      await show(tester, server);
      await tester.tap(find.text('Request to join'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('join-party')),
          matching: find.byIcon(Icons.add_rounded)));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(
          find.byKey(const ValueKey('join-pickup')), 'Tambaram');
      await tester.tap(find.text('Send request'));
      await tester.pumpAndSettle();

      expect(server.bodies['POST /rides/$_rideId/request'],
          {'partySize': 2, 'bringsCar': false, 'pickupPlace': 'Tambaram'});
      expect(find.byType(CarJoinSheet), findsNothing);
      expect(find.text('Request sent'), findsWidgets);
    });

    testWidgets('a bike ride asks nothing and sends no details',
        (tester) async {
      final server = _FakeServer(_ride(mode: 'bike'));
      await show(tester, server);
      await tester.tap(find.text('Request to join'));
      await tester.pumpAndSettle();
      expect(find.byType(CarJoinSheet), findsNothing);
      expect(server.writes, ['POST /rides/$_rideId/request']);
      expect(server.bodies['POST /rides/$_rideId/request'], isNull);
    });
  });

  group('the host of a car trip', () {
    testWidgets('sees each request with its people, seats or car, and pickup',
        (tester) async {
      final server = _FakeServer(_ride(host: _meId), requests: [
        {
          'id': 'req-1',
          'status': 'pending',
          'partySize': 3,
          'bringsCar': false,
          'carSeats': 0,
          'pickupPlace': 'Tambaram',
          'user': {'id': 'u1', 'name': 'Asha R'},
        },
        {
          'id': 'req-2',
          'status': 'pending',
          'partySize': 2,
          'bringsCar': true,
          'carSeats': 2,
          'pickupPlace': null,
          'user': {'id': 'u2', 'name': 'Kabir M'},
        },
      ]);
      await show(tester, server);
      await tester.scrollUntilVisible(find.text('Join requests'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('3 people · needs 3 seats'), findsOneWidget);
      expect(find.text('Pick up at Tambaram'), findsOneWidget);
      expect(find.text('2 people · own car, 2 free seats'), findsOneWidget);
    });
  });
}
