import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/api_weather.dart';

import 'route_weather_fixtures.dart';

/// Records what was asked and answers one body inside `{success, data}`.
class _Server implements HttpClientAdapter {
  _Server(this.data);

  final Object? data;
  final List<RequestOptions> asked = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    asked.add(options);
    return ResponseBody.fromString(
        jsonEncode({'success': true, 'data': data, 'timestamp': 'now'}), 200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('RouteWeather.fromJson', () {
    test('ok: places in ride order with their weather', () {
      final weather = RouteWeather.fromJson(weatherJson());

      expect(weather.status, RouteWeatherStatus.ok);
      expect(weather.hasForecast, isTrue);
      expect(weather.points.map((p) => p.name),
          ['Bengaluru', 'Ramanagara', 'Mandya', 'Mysore', 'Madikeri']);
      expect(weather.rainGear, isTrue);
      expect(weather.attribution, 'Weather data by Open-Meteo.com');
      expect(weather.attributionUrl, 'https://open-meteo.com/');
      expect(weather.updatedAt, DateTime.utc(2026, 12, 20, 8, 55));
      expect(weather.startsAt, DateTime.utc(2026, 12, 20, 9, 30));

      final mandya = weather.points[2];
      expect(mandya.kind, 'via');
      expect(mandya.distanceKm, 100);
      expect(mandya.arrivalAt, DateTime.utc(2026, 12, 20, 11, 40));
      expect(mandya.arrivalAt.isUtc, isTrue);
      expect(mandya.condition, 'drizzle');
      expect(mandya.temperatureC, 24);
      expect(mandya.precipitationProbability, 70);
      expect(mandya.precipitationMm, 0.6);
      expect(mandya.visibilityM, 800);
      expect(mandya.windKmh, 18);
      expect(mandya.gustKmh, 35);
      expect(mandya.isDay, isTrue);
      expect(mandya.severity, WeatherSeverity.watch);
      expect(mandya.alert, 'light_rain');

      expect(weather.points[3].severity, WeatherSeverity.warn);
      expect(weather.points[0].severity, WeatherSeverity.none);
      expect(weather.points[0].alert, isNull);
    });

    test('ok: the headline and the warning that follows it', () {
      final headline = RouteWeather.fromJson(weatherJson()).headline!;

      expect(headline.kind, 'rain');
      expect(headline.severity, WeatherSeverity.watch);
      expect(headline.place, 'Mandya');
      expect(headline.at, DateTime.utc(2026, 12, 20, 11, 40));
      expect(headline.continues, isTrue);
      expect(headline.isNow, isFalse);
      expect(headline.tempMinC, 17);
      expect(headline.tempMaxC, 27);
      expect(headline.partial, isFalse);
      expect(headline.then!.kind, 'heavy_rain');
      expect(headline.then!.place, 'Mysore');
      expect(headline.then!.severity, WeatherSeverity.warn);
      expect(headline.then!.at, DateTime.utc(2026, 12, 20, 13));
    });

    test('ok: a calm headline has no place', () {
      final headline = RouteWeather.fromJson(calmWeatherJson()).headline!;
      expect(headline.kind, 'clear');
      expect(headline.severity, WeatherSeverity.none);
      expect(headline.place, isNull);
      expect(headline.at, isNull);
      expect(headline.then, isNull);
    });

    test('too_early: when the forecast opens, and nothing else', () {
      final weather = RouteWeather.fromJson(tooEarlyJson());
      expect(weather.status, RouteWeatherStatus.tooEarly);
      expect(weather.opensAt, DateTime.utc(2026, 12, 24, 0, 30));
      expect(weather.startsAt, DateTime.utc(2026, 12, 26, 0, 30));
      expect(weather.points, isEmpty);
      expect(weather.headline, isNull);
      expect(weather.hasForecast, isFalse);
    });

    test('finished', () {
      final weather = RouteWeather.fromJson(finishedJson());
      expect(weather.status, RouteWeatherStatus.finished);
      expect(weather.points, isEmpty);
      expect(weather.hasForecast, isFalse);
    });

    test('unavailable: keeps the reason', () {
      for (final reason in ['off', 'no_route', 'budget', 'provider']) {
        final weather = RouteWeather.fromJson(unavailableJson(reason));
        expect(weather.status, RouteWeatherStatus.unavailable);
        expect(weather.reason, reason);
        expect(weather.hasForecast, isFalse);
      }
    });

    test('anything unreadable is unavailable, never a crash', () {
      for (final junk in <Object?>[null, 'oops', 42, <dynamic>[], {}]) {
        expect(RouteWeather.fromJson(junk).status,
            RouteWeatherStatus.unavailable);
      }
      expect(RouteWeather.fromJson({'status': 'brand_new'}).status,
          RouteWeatherStatus.unavailable);
    });

    test('"ok" with no forecast at any place is unavailable', () {
      final none = weatherJson(points: []);
      expect(RouteWeather.fromJson(none).status,
          RouteWeatherStatus.unavailable);

      final blank = weatherJson(points: [
        weatherPoint('Bengaluru', '2026-12-20T09:30:00.000Z', condition: null),
      ]);
      final weather = RouteWeather.fromJson(blank);
      expect(weather.status, RouteWeatherStatus.unavailable);
      expect(weather.points, isEmpty);
      expect(weather.headline, isNull);
      expect(weather.rainGear, isFalse);
    });

    test('points and a headline sent with another status are dropped', () {
      final odd = {...weatherJson(), 'status': 'finished'};
      final weather = RouteWeather.fromJson(odd);
      expect(weather.points, isEmpty);
      expect(weather.headline, isNull);
      expect(weather.rainGear, isFalse);
    });

    test('a place without a name or a time is skipped', () {
      final json = weatherJson();
      json['points'] = [
        weatherPoint('Bengaluru', '2026-12-20T09:30:00.000Z'),
        weatherPoint('', '2026-12-20T10:00:00.000Z'),
        weatherPoint('Mandya', 'not a time'),
        'junk',
        weatherPoint('Mysore', '2026-12-20T13:00:00.000Z'),
      ];
      final weather = RouteWeather.fromJson(json);
      expect(weather.points.map((p) => p.name), ['Bengaluru', 'Mysore']);
    });

    test('a place too far ahead: no forecast, so nothing to warn about', () {
      final json = weatherJson(points: [
        weatherPoint('Bengaluru', '2026-12-20T09:30:00.000Z'),
        weatherPoint('Leh', '2026-12-24T09:30:00.000Z',
            condition: null,
            temperatureC: null,
            chance: null,
            mm: null,
            visibilityM: null,
            windKmh: null,
            gustKmh: null,
            isDay: null,
            severity: 'warn',
            alert: 'snow'),
      ]);
      final leh = RouteWeather.fromJson(json).points[1];
      expect(leh.hasForecast, isFalse);
      expect(leh.temperatureC, isNull);
      expect(leh.severity, WeatherSeverity.none);
      expect(leh.alert, isNull);
    });

    test('numbers arrive as numbers or text; a chance stays within 0-100', () {
      final json = weatherJson(points: [
        {
          ...weatherPoint('Bengaluru', '2026-12-20T09:30:00.000Z'),
          'temperatureC': '26.6',
          'precipitationProbability': 140,
          'distanceKm': 12.4,
          'windKmh': 'fast',
        },
      ]);
      final p = RouteWeather.fromJson(json).points.single;
      expect(p.temperatureC, 27);
      expect(p.precipitationProbability, 100);
      expect(p.distanceKm, 12);
      expect(p.windKmh, isNull);
    });

    test('an unknown severity is none', () {
      final json = weatherJson(points: [
        weatherPoint('Bengaluru', '2026-12-20T09:30:00.000Z',
            severity: 'catastrophic'),
      ]);
      expect(RouteWeather.fromJson(json).points.single.severity,
          WeatherSeverity.none);
    });

    test('the credit: text with or without a link, https links only', () {
      final google = RouteWeather.fromJson(weatherJson(
          attribution: {'text': 'Source: Includes weather data from Google'}));
      expect(google.attribution, 'Source: Includes weather data from Google');
      expect(google.attributionUrl, isNull);

      final odd = RouteWeather.fromJson(weatherJson(
          attribution: {'text': 'Weather', 'url': 'javascript:alert(1)'}));
      expect(odd.attribution, 'Weather');
      expect(odd.attributionUrl, isNull);

      final plain = RouteWeather.fromJson(weatherJson(
          attribution: {'text': 'Weather', 'url': 'http://example.com'}));
      expect(plain.attributionUrl, isNull);

      expect(RouteWeather.fromJson(weatherJson(attribution: null)).attribution,
          isNull);
    });

    test('times with an offset are the same instants', () {
      final json = weatherJson(points: [
        weatherPoint('Bengaluru', '2026-12-20T15:00:00+05:30'),
      ]);
      final at = RouteWeather.fromJson(json).points.single.arrivalAt;
      expect(at, DateTime.utc(2026, 12, 20, 9, 30));
      expect(at.isUtc, isTrue);
    });
  });

  group('getRideWeather', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      ApiService.wakeRetryPause = Duration.zero;
    });

    tearDown(() {
      ApiService.debugAdapter = null;
      ApiService.wakeRetryPause = const Duration(seconds: 2);
    });

    test('asks for the ride by id and sends nothing else', () async {
      final server = _Server(weatherJson());
      ApiService.debugAdapter = server;

      final weather = await ApiService().getRideWeather('ride-7');

      expect(weather.status, RouteWeatherStatus.ok);
      expect(weather.points, hasLength(5));
      final asked =
          server.asked.where((o) => o.uri.path.endsWith('/weather')).toList();
      expect(asked, hasLength(1));
      expect(asked.single.method, 'GET');
      expect(asked.single.uri.path, '/rides/ride-7/weather');
      // No position, no query, no body: the server works from the ride alone.
      expect(asked.single.uri.query, isEmpty);
      expect(asked.single.data, isNull);
    });

    test('reads every status off the wire', () async {
      final bodies = {
        RouteWeatherStatus.ok: weatherJson(),
        RouteWeatherStatus.tooEarly: tooEarlyJson(),
        RouteWeatherStatus.finished: finishedJson(),
        RouteWeatherStatus.unavailable: unavailableJson(),
      };
      for (final entry in bodies.entries) {
        ApiService.debugAdapter = _Server(entry.value);
        final weather = await ApiService().getRideWeather('r1');
        expect(weather.status, entry.key);
      }
    });
  });

  // The strict rule of this feature: it works from the ride's planned route
  // and never asks for, reads or sends the phone's location.
  test('the weather files never touch the phone\'s location', () {
    const files = [
      'lib/src/services/api_weather.dart',
      'lib/src/utils/route_weather_format.dart',
      'lib/src/screens/route_weather_screen.dart',
      'lib/src/widgets/ride/route_weather_parts.dart',
      'lib/src/widgets/ride/ride_weather_entry.dart',
    ];
    final banned = RegExp(
        r'geolocator|geocoding|ride_locator|location_service|live_ride_session|'
        r'live_socket|Geolocator|getCurrentPosition|getLastKnownPosition|'
        r'requestPermission|Position\b|latitude|longitude',
        caseSensitive: true);
    for (final path in files) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: '$path is missing');
      final code = file
          .readAsLinesSync()
          // Comments may say "location" to state the rule itself.
          .where((line) => !line.trimLeft().startsWith('//'))
          .join('\n');
      final hit = banned.firstMatch(code);
      expect(hit, isNull,
          reason: '$path mentions "${hit?.group(0)}": weather must work from '
              'the planned route only');
      for (final line in code.split('\n')) {
        if (!line.trimLeft().startsWith('import ')) continue;
        expect(line, isNot(contains('location')),
            reason: '$path imports a location file');
      }
    }
  });
}
