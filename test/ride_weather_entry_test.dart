import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/ride_details_screen.dart';
import 'package:flettra_mobile/src/screens/route_weather_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/api_weather.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/widgets/ride/ride_weather_entry.dart';

import 'route_weather_fixtures.dart';

const _rideId = 'ride-1';
const _meId = 'me-1';

Map<String, dynamic> _ride({
  String status = 'scheduled',
  String updatedAt = '2026-12-18T10:00:00.000Z',
  List<Map<String, dynamic>> passengers = const [],
}) =>
    {
      'id': _rideId,
      'name': 'Coffee run',
      'origin': 'Bengaluru',
      'destination': 'Madikeri',
      'departureDate': '2026-12-20',
      'departureTime': '15:00',
      'duration': 1,
      'seatsAvailable': 2,
      'pricePerSeat': '0.00',
      'priceType': 'free',
      'description': 'Down the Mysore road and up into the hills.',
      'rules': '',
      'transportMode': 'bike',
      'visibility': 'anyone',
      'status': status,
      'updatedAt': updatedAt,
      'coverImage': null,
      'driver': {'id': 'host-1', 'name': 'Vikram S', 'profilePicture': null},
      'passengers': passengers,
    };

/// Answers what the ride page asks for, each answer inside `{success, data}`.
/// The weather is whatever [weather] says, or a failure with [weatherStatus].
class _Server implements HttpClientAdapter {
  _Server({required this.ride, this.weather, this.weatherStatus = 200});

  Map<String, dynamic> ride;
  Map<String, dynamic>? weather;
  int weatherStatus;
  int weatherAsked = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    if (path == '/users/profile') return _ok({'id': _meId, 'name': 'Me'});
    if (path == '/rides/$_rideId') return _ok(ride);
    if (path == '/rides/$_rideId/requests') return _ok(<dynamic>[]);
    if (path == '/rides/my-request/$_rideId') return _ok(null);
    if (path == '/rides/$_rideId/weather') {
      weatherAsked++;
      if (weatherStatus != 200) {
        return _json(weatherStatus, {'message': 'Internal server error'});
      }
      return _ok(weather);
    }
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

  group('on its own', () {
    Future<void> show(
      WidgetTester tester,
      Future<RouteWeather> Function(String) loader, {
      Map<String, dynamic>? ride,
    }) async {
      tester.view.physicalSize = const Size(390, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('above'),
              RideWeatherEntry(
                rideId: _rideId,
                ride: ride ?? _ride(),
                loader: loader,
                clock: () => weatherNow,
              ),
              const Text('below'),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    /// The gap the entry takes between its neighbours.
    double gap(WidgetTester tester) =>
        tester.getTopLeft(find.text('below')).dy -
        tester.getBottomLeft(find.text('above')).dy;

    testWidgets('with a forecast: the headline, and a tap opens the screen',
        (tester) async {
      var calls = 0;
      await show(tester, (id) async {
        calls++;
        expect(id, _rideId);
        return RouteWeather.fromJson(weatherJson());
      });

      expect(find.text('Rain from Mandya, around 5:10 pm'), findsOneWidget);
      expect(find.text('Weather on your route · carry rain gear'),
          findsOneWidget);
      expect(calls, 1);
      // Something to watch: the row sits on the amber wash.
      final c = Theme.of(tester.element(find.byType(RideWeatherEntry)))
          .extension<FlettraColors>()!;
      final row = tester.widget<Container>(find.descendant(
          of: find.byKey(const ValueKey('weather-entry')),
          matching: find.byType(Container)));
      expect((row.decoration! as BoxDecoration).color, c.warnWash);

      await tester.tap(find.text('Rain from Mandya, around 5:10 pm'));
      await tester.pumpAndSettle();

      expect(find.byType(RouteWeatherScreen), findsOneWidget);
      // The screen starts from the forecast the row already had.
      final screen =
          tester.widget<RouteWeatherScreen>(find.byType(RouteWeatherScreen));
      expect(screen.rideId, _rideId);
      expect(screen.initial, isNotNull);
      expect(find.text('Ramanagara'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('good news is quiet: no wash, no rain gear', (tester) async {
      await show(
          tester, (_) async => RouteWeather.fromJson(calmWeatherJson()));

      expect(find.text('Clear all the way, 22° to 27°'), findsOneWidget);
      expect(find.text('Weather on your route'), findsOneWidget);
      final c = Theme.of(tester.element(find.byType(RideWeatherEntry)))
          .extension<FlettraColors>()!;
      final row = tester.widget<Container>(find.descendant(
          of: find.byKey(const ValueKey('weather-entry')),
          matching: find.byType(Container)));
      expect((row.decoration! as BoxDecoration).color, c.surfaceSunken);
    });

    testWidgets('too early: one quiet line, nothing to tap', (tester) async {
      await show(tester, (_) async => RouteWeather.fromJson(tooEarlyJson()));

      expect(find.text('Weather opens 2 days before the ride'), findsOneWidget);
      expect(find.byKey(const ValueKey('weather-entry')), findsNothing);

      await tester.tap(find.text('Weather opens 2 days before the ride'));
      await tester.pumpAndSettle();
      expect(find.byType(RouteWeatherScreen), findsNothing);
    });

    testWidgets('a failure hides it without a word or a gap', (tester) async {
      await show(tester, (_) async => throw Exception('no network'));

      expect(find.byKey(const ValueKey('weather-entry')), findsNothing);
      expect(find.textContaining('Weather'), findsNothing);
      expect(find.textContaining('Exception'), findsNothing);
      expect(gap(tester), 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('finished and unavailable stay hidden too', (tester) async {
      for (final json in [finishedJson(), unavailableJson()]) {
        await show(tester, (_) async => RouteWeather.fromJson(json));
        expect(find.textContaining('Weather'), findsNothing);
        expect(gap(tester), 0);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('takes no room while it loads, and does not hold the page up',
        (tester) async {
      final answer = Completer<RouteWeather>();
      var calls = 0;
      tester.view.physicalSize = const Size(390, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Column(
            children: [
              const Text('above'),
              RideWeatherEntry(
                rideId: _rideId,
                ride: _ride(),
                loader: (_) {
                  calls++;
                  return answer.future;
                },
                clock: () => weatherNow,
              ),
              const Text('below'),
            ],
          ),
        ),
      ));

      // The first frame is on screen and the server has not been asked yet.
      expect(find.text('below'), findsOneWidget);
      expect(gap(tester), 0);

      await tester.pump();
      expect(calls, 1);
      expect(gap(tester), 0);

      answer.complete(RouteWeather.fromJson(weatherJson()));
      await tester.pumpAndSettle();
      expect(find.text('Rain from Mandya, around 5:10 pm'), findsOneWidget);
      expect(gap(tester), greaterThan(48));
    });

    testWidgets('with motion on, it grows into place without a jolt',
        (tester) async {
      TestWidgetsFlutterBinding.instance.platformDispatcher
          .clearAccessibilityFeaturesTestValue();
      final answer = Completer<RouteWeather>();
      tester.view.physicalSize = const Size(390, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Column(
            children: [
              const Text('above'),
              RideWeatherEntry(
                rideId: _rideId,
                ride: _ride(),
                loader: (_) => answer.future,
                clock: () => weatherNow,
              ),
              const Text('below'),
            ],
          ),
        ),
      ));
      await tester.pump();
      expect(gap(tester), 0);

      answer.complete(RouteWeather.fromJson(weatherJson()));
      await tester.pump(); // the answer lands
      await tester.pump(); // the row is built and starts to grow
      await tester.pump(const Duration(milliseconds: 60));
      final partWay = gap(tester);
      await tester.pumpAndSettle();
      final full = gap(tester);

      expect(partWay, greaterThan(0));
      expect(partWay, lessThan(full));
      expect(find.text('Rain from Mandya, around 5:10 pm'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a ride that is over is never asked about', (tester) async {
      for (final status in ['completed', 'cancelled']) {
        var calls = 0;
        await show(tester, (_) async {
          calls++;
          return RouteWeather.fromJson(weatherJson());
        }, ride: _ride(status: status));
        expect(calls, 0, reason: status);
        expect(find.textContaining('Weather'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('asks again when the ride changes, not on every rebuild',
        (tester) async {
      var calls = 0;
      Future<RouteWeather> loader(String _) async {
        calls++;
        return RouteWeather.fromJson(
            calls == 1 ? tooEarlyJson() : weatherJson());
      }

      await show(tester, loader);
      expect(calls, 1);
      expect(find.text('Weather opens 2 days before the ride'), findsOneWidget);

      // The same ride again: nothing new to ask.
      await show(tester, loader);
      expect(calls, 1);

      // The host moved the ride: the forecast may differ.
      await show(tester, loader,
          ride: _ride(updatedAt: '2026-12-19T08:00:00.000Z'));
      expect(calls, 2);
      expect(find.text('Rain from Mandya, around 5:10 pm'), findsOneWidget);

      // The ride ended: the row goes away and nobody is asked.
      await show(tester, loader, ride: _ride(status: 'completed'));
      expect(calls, 2);
      expect(find.textContaining('Rain from'), findsNothing);
    });
  });

  group('on the ride page', () {
    Future<void> show(WidgetTester tester, _Server server) async {
      ApiService.debugAdapter = server;
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const RideDetailsScreen(rideId: _rideId),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> leave(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }

    testWidgets('with a forecast: the headline row, which opens the screen',
        (tester) async {
      final server = _Server(ride: _ride(), weather: weatherJson());
      await show(tester, server);

      expect(find.text('Coffee run'), findsWidgets);
      expect(find.byKey(const ValueKey('weather-entry')), findsOneWidget);
      expect(server.weatherAsked, 1);

      await tester.ensureVisible(find.byKey(const ValueKey('weather-entry')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('weather-entry')));
      await tester.pumpAndSettle();

      expect(find.byType(RouteWeatherScreen), findsOneWidget);
      expect(find.text('Mandya'), findsOneWidget);
      expect(find.text('Times are when your group should reach each place.'),
          findsOneWidget);

      await leave(tester);
    });

    testWidgets('too early: the quiet line', (tester) async {
      final server = _Server(ride: _ride(), weather: tooEarlyJson());
      await show(tester, server);

      expect(find.text('Weather opens 2 days before the ride'), findsOneWidget);
      expect(find.byKey(const ValueKey('weather-entry')), findsNothing);

      await leave(tester);
    });

    testWidgets('a weather failure leaves the page whole and the row hidden',
        (tester) async {
      final server = _Server(ride: _ride(), weatherStatus: 500);
      await show(tester, server);

      // The page itself is all there.
      expect(find.text('Coffee run'), findsWidgets);
      expect(find.text('Down the Mysore road and up into the hills.'),
          findsOneWidget);
      expect(server.weatherAsked, greaterThan(0));
      expect(find.byKey(const ValueKey('weather-entry')), findsNothing);
      expect(find.textContaining('Weather'), findsNothing);
      expect(find.textContaining("Couldn't"), findsNothing);
      expect(tester.takeException(), isNull);

      await leave(tester);
    });

    testWidgets('a finished ride shows no weather and asks for none',
        (tester) async {
      final server =
          _Server(ride: _ride(status: 'completed'), weather: weatherJson());
      await show(tester, server);

      expect(server.weatherAsked, 0);
      expect(find.byKey(const ValueKey('weather-entry')), findsNothing);

      await leave(tester);
    });
  });
}
