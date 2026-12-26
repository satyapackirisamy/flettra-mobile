import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/route_weather_screen.dart';
import 'package:flettra_mobile/src/services/api_weather.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/widgets/ride/route_weather_parts.dart';

import 'route_weather_fixtures.dart';

typedef _Loader = Future<RouteWeather> Function(String rideId);

_Loader _serve(Map<String, dynamic> json) =>
    (_) async => RouteWeather.fromJson(json);

DioException _failure({int? status, DioExceptionType? type}) {
  final request = RequestOptions(path: '/rides/r1/weather');
  return DioException(
    requestOptions: request,
    type: type ??
        (status == null
            ? DioExceptionType.connectionError
            : DioExceptionType.badResponse),
    response: status == null
        ? null
        : Response<dynamic>(requestOptions: request, statusCode: status),
  );
}

void main() {
  setUp(() {
    // As with the system's "reduce motion" on, so the skeleton's shimmer
    // holds still and pumpAndSettle can settle.
    TestWidgetsFlutterBinding.instance.platformDispatcher
            .accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
  });

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
  });

  Future<void> show(WidgetTester tester, _Loader loader,
      {RouteWeather? initial, bool settle = true}) async {
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: RouteWeatherScreen(
        rideId: 'r1',
        initial: initial,
        loader: loader,
        clock: () => weatherNow,
      ),
    ));
    if (settle) await tester.pumpAndSettle();
  }

  /// Leaves the screen so its minute timer is cancelled before the test ends.
  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  Color washOf(WidgetTester tester, Finder within) {
    final box = tester.widget<Container>(within);
    return (box.decoration! as BoxDecoration).color!;
  }

  testWidgets('the forecast: banner, a row per place, footnote and credit',
      (tester) async {
    await show(tester, _serve(weatherJson()));

    expect(find.text('Weather on your route'), findsOneWidget);

    // The banner, on the amber wash of a watch.
    expect(find.text('Rain from Mandya, around 5:10 pm'), findsOneWidget);
    expect(find.text('Then heavy rain near Mysore, around 6:30 pm'),
        findsOneWidget);
    final c = Theme.of(tester.element(find.byType(RouteWeatherScreen)))
        .extension<FlettraColors>()!;
    expect(washOf(tester, find.byKey(const ValueKey('weather-headline'))),
        c.warnWash);

    expect(find.text('Carry rain gear'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);

    // One row per place, in ride order.
    final names = ['Bengaluru', 'Ramanagara', 'Mandya', 'Mysore', 'Madikeri'];
    var lastY = -1.0;
    for (final name in names) {
      expect(find.text(name), findsOneWidget);
      final y = tester.getTopLeft(find.text(name)).dy;
      expect(y, greaterThan(lastY), reason: '$name is out of order');
      lastY = y;
    }
    expect(find.text('3:00 pm · clear'), findsOneWidget);
    expect(find.text('4:20 pm · cloudy'), findsOneWidget);
    expect(find.text('5:10 pm · light rain'), findsOneWidget);
    expect(find.text('6:30 pm · heavy rain'), findsOneWidget);
    expect(find.text('9:05 pm · fog possible'), findsOneWidget);
    expect(find.text('27°'), findsOneWidget);
    expect(find.text('26°'), findsOneWidget);
    expect(find.text('24°'), findsOneWidget);
    expect(find.text('22°'), findsOneWidget);
    expect(find.text('17°'), findsOneWidget);

    expect(find.text('Times are when your group should reach each place.'),
        findsOneWidget);
    expect(find.text('Weather data by Open-Meteo.com'), findsOneWidget);
    expect(find.text('Updated 5 min ago'), findsOneWidget);

    await leave(tester);
  });

  testWidgets('icons: neutral when fine, amber to watch, red for a warning',
      (tester) async {
    await show(tester, _serve(weatherJson()));

    WeatherIconWell well(int row) => tester.widget<WeatherIconWell>(
        find.descendant(
            of: find.byKey(ValueKey('weather-row-$row')),
            matching: find.byType(WeatherIconWell)));

    expect(well(0).severity, WeatherSeverity.none); // Bengaluru, clear
    expect(well(1).severity, WeatherSeverity.none); // Ramanagara, cloudy
    expect(well(2).severity, WeatherSeverity.watch); // Mandya, light rain
    expect(well(3).severity, WeatherSeverity.warn); // Mysore, heavy rain
    expect(well(4).severity, WeatherSeverity.watch); // Madikeri, fog

    final c = Theme.of(tester.element(find.byType(RouteWeatherScreen)))
        .extension<FlettraColors>()!;
    expect(weatherTone(c, WeatherSeverity.none).wash, c.surfaceSunken);
    expect(weatherTone(c, WeatherSeverity.watch),
        (wash: c.warnWash, ink: c.warn));
    expect(weatherTone(c, WeatherSeverity.warn), (wash: c.badWash, ink: c.bad));
    // Brand lime is a fill only: it never colours weather text or icons.
    for (final severity in WeatherSeverity.values) {
      expect(weatherTone(c, severity).ink, isNot(c.highlight));
    }

    await leave(tester);
  });

  testWidgets('tapping a row opens its details in place, and closes them',
      (tester) async {
    await show(tester, _serve(weatherJson()));

    expect(find.text('Rain chance 70%'), findsNothing);

    await tester.tap(find.text('Mandya'));
    await tester.pumpAndSettle();

    expect(find.text('Rain chance 70%'), findsOneWidget);
    expect(find.text('Wind 18 km/h, gusts 35'), findsOneWidget);
    expect(find.text('Visibility 800 m'), findsOneWidget);
    expect(find.text('100 km from the start'), findsOneWidget);
    // Still the same screen, the other rows untouched.
    expect(find.text('Rain chance 90%'), findsNothing);
    expect(find.text('Mysore'), findsOneWidget);

    // A second row opens alongside.
    await tester.tap(find.text('Mysore'));
    await tester.pumpAndSettle();
    expect(find.text('Rain chance 90%'), findsOneWidget);
    expect(find.text('Rain chance 70%'), findsOneWidget);

    await tester.tap(find.text('Mandya'));
    await tester.pumpAndSettle();
    expect(find.text('Rain chance 70%'), findsNothing);
    expect(find.text('Rain chance 90%'), findsOneWidget);

    await leave(tester);
  });

  testWidgets('with motion on, a row opens smoothly', (tester) async {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
    await show(tester, _serve(weatherJson()),
        initial: RouteWeather.fromJson(weatherJson()));

    final card = find.byKey(const ValueKey('weather-row-2'));
    final closed = tester.getSize(card).height;

    await tester.tap(find.text('Mandya'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final partWay = tester.getSize(card).height;
    await tester.pumpAndSettle();
    final open = tester.getSize(card).height;

    expect(partWay, greaterThan(closed));
    expect(partWay, lessThan(open));
    expect(find.text('Rain chance 70%'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await leave(tester);
  });

  testWidgets('a warning headline sits on the red wash', (tester) async {
    await show(
        tester,
        _serve(weatherJson(headline: {
          'kind': 'thunderstorm',
          'severity': 'warn',
          'place': 'Mysore',
          'at': '2026-12-20T13:00:00.000Z',
          'continues': false,
        })));

    expect(find.text('Thunderstorms near Mysore, around 6:30 pm'),
        findsOneWidget);
    final c = Theme.of(tester.element(find.byType(RouteWeatherScreen)))
        .extension<FlettraColors>()!;
    expect(washOf(tester, find.byKey(const ValueKey('weather-headline'))),
        c.badWash);

    await leave(tester);
  });

  testWidgets('good news is calm: green wash, no rain gear', (tester) async {
    await show(tester, _serve(calmWeatherJson()));

    expect(find.text('Clear all the way, 22° to 27°'), findsOneWidget);
    final c = Theme.of(tester.element(find.byType(RouteWeatherScreen)))
        .extension<FlettraColors>()!;
    expect(washOf(tester, find.byKey(const ValueKey('weather-headline'))),
        c.okWash);
    expect(find.text('Carry rain gear'), findsNothing);
    expect(find.textContaining('Then '), findsNothing);

    await leave(tester);
  });

  testWidgets('a ride under way: places behind the group read "Now"',
      (tester) async {
    await show(
        tester,
        _serve(weatherJson(points: [
          weatherPoint('Bengaluru', '2026-12-20T09:00:00.000Z',
              kind: 'start', isNow: true),
          weatherPoint('Ramanagara', '2026-12-20T09:00:00.000Z',
              isNow: true, condition: 'cloudy'),
          weatherPoint('Mysore', '2026-12-20T11:00:00.000Z', kind: 'end'),
        ], headline: {
          'kind': 'dry',
          'severity': 'none',
          'tempMinC': 26,
          'tempMaxC': 26,
        }, rainGear: false)));

    expect(find.text('Now · clear'), findsOneWidget);
    expect(find.text('Now · cloudy'), findsOneWidget);
    expect(find.text('4:30 pm · clear'), findsOneWidget);
    expect(find.text('Dry all the way, around 26°'), findsOneWidget);
    expect(find.textContaining('Places marked Now'), findsOneWidget);

    await leave(tester);
  });

  testWidgets('a place too far ahead shows no forecast, and says why',
      (tester) async {
    await show(
        tester,
        _serve(weatherJson(points: [
          weatherPoint('Bengaluru', '2026-12-20T09:30:00.000Z', kind: 'start'),
          weatherPoint('Nagpur', '2026-12-23T09:30:00.000Z',
              kind: 'end',
              distanceKm: 1100,
              condition: null,
              temperatureC: null,
              chance: null,
              mm: null,
              visibilityM: null,
              windKmh: null,
              gustKmh: null,
              isDay: null),
        ], headline: {
          'kind': 'clear',
          'severity': 'none',
          'tempMinC': 26,
          'tempMaxC': 26,
          'partial': true,
        }, rainGear: false)));

    expect(find.text('Clear as far as the forecast reaches, around 26°'),
        findsOneWidget);
    expect(find.text('Wed 3:00 pm · no forecast yet'), findsOneWidget);

    await tester.tap(find.text('Nagpur'));
    await tester.pumpAndSettle();
    expect(find.text('This place is too far ahead for a forecast yet.'),
        findsOneWidget);

    await leave(tester);
  });

  testWidgets('loading shows the skeleton, then the forecast', (tester) async {
    final answer = Completer<RouteWeather>();
    await show(tester, (_) => answer.future, settle: false);
    await tester.pump();

    expect(find.bySemanticsLabel('Loading the forecast'), findsOneWidget);
    expect(find.text('Weather on your route'), findsOneWidget);
    expect(find.text('Mandya'), findsNothing);

    answer.complete(RouteWeather.fromJson(weatherJson()));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Loading the forecast'), findsNothing);
    expect(find.text('Mandya'), findsOneWidget);

    await leave(tester);
  });

  testWidgets('too early: says when the forecast opens', (tester) async {
    await show(tester, _serve(tooEarlyJson()));

    expect(find.text('Too early for a forecast'), findsOneWidget);
    expect(
        find.text(
            'The forecast opens on Thu 24 Dec, two days before the ride.'),
        findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(find.byKey(const ValueKey('weather-headline')), findsNothing);

    await leave(tester);
  });

  testWidgets('finished: says the ride is over', (tester) async {
    await show(tester, _serve(finishedJson()));

    expect(find.text('This ride is over'), findsOneWidget);
    expect(find.text('There is no forecast for a ride that has finished.'),
        findsOneWidget);
    expect(find.text('Try again'), findsNothing);

    await leave(tester);
  });

  testWidgets('unavailable: asks to pull down, and pulling down asks again',
      (tester) async {
    var calls = 0;
    await show(tester, (_) async {
      calls++;
      return RouteWeather.fromJson(
          calls == 1 ? unavailableJson() : weatherJson());
    });

    expect(find.text("Weather isn't available right now"), findsOneWidget);
    expect(find.text('Pull down to try again.'), findsOneWidget);

    await tester.fling(find.text("Weather isn't available right now"),
        const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('Mandya'), findsOneWidget);
    expect(find.text("Weather isn't available right now"), findsNothing);

    await leave(tester);
  });

  testWidgets('a ride with no route says so plainly', (tester) async {
    await show(tester, _serve(unavailableJson('no_route')));

    expect(find.text('No forecast for this ride'), findsOneWidget);
    expect(find.textContaining('no route on the map'), findsOneWidget);

    await leave(tester);
  });

  testWidgets('no connection: an error with a retry that works',
      (tester) async {
    var calls = 0;
    await show(tester, (_) async {
      calls++;
      if (calls == 1) throw _failure();
      return RouteWeather.fromJson(weatherJson());
    });

    expect(find.text("Couldn't load the weather"), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    // Never the raw exception.
    expect(find.textContaining('DioException'), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text("Couldn't load the weather"), findsNothing);
    expect(find.text('Rain from Mandya, around 5:10 pm'), findsOneWidget);

    await leave(tester);
  });

  testWidgets('a server fault is worded as ours', (tester) async {
    await show(tester, (_) async => throw _failure(status: 500));

    expect(find.text("Couldn't load the weather"), findsOneWidget);
    expect(find.text('Something went wrong on our side. Please try again.'),
        findsOneWidget);

    await leave(tester);
  });

  testWidgets('a ride that is gone or hidden: not found, nothing to retry',
      (tester) async {
    await show(tester, (_) async => throw _failure(status: 404));

    expect(find.text('Ride not found'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);

    await leave(tester);
  });

  testWidgets('asked too often: says to wait a minute', (tester) async {
    await show(tester, (_) async => throw _failure(status: 429));

    expect(find.text('Too many weather checks. Try again in a minute.'),
        findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    await leave(tester);
  });

  testWidgets('a refresh that fails keeps the forecast and says so',
      (tester) async {
    var calls = 0;
    await show(tester, (_) async {
      calls++;
      if (calls > 1) throw _failure();
      return RouteWeather.fromJson(weatherJson());
    });

    // Pulled from a row: rows are tappable but never swallow the pull.
    await tester.fling(find.text('Ramanagara'), const Offset(0, 600), 1000);
    await tester.pumpAndSettle();
    // The pull was not taken for a tap.
    expect(find.text('Rain chance 20%'), findsNothing);

    expect(calls, 2);
    expect(find.text('Mandya'), findsOneWidget);
    expect(find.text("Couldn't load the weather"), findsNothing);
    expect(
        find.text("Couldn't refresh the weather. Check your connection."),
        findsOneWidget);

    // Let the snackbar leave before the test ends.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await leave(tester);
  });

  testWidgets(
      'a forecast handed over shows at once and is freshened without a word',
      (tester) async {
    final fresh = Completer<RouteWeather>();
    var calls = 0;
    await show(tester, (_) {
      calls++;
      return fresh.future;
    }, initial: RouteWeather.fromJson(calmWeatherJson()), settle: false);
    await tester.pump();

    // No skeleton: what the ride page had is already on screen.
    expect(find.bySemanticsLabel('Loading the forecast'), findsNothing);
    expect(find.text('Clear all the way, 22° to 27°'), findsOneWidget);
    expect(calls, 1);

    fresh.complete(RouteWeather.fromJson(weatherJson()));
    await tester.pumpAndSettle();
    expect(find.text('Rain from Mandya, around 5:10 pm'), findsOneWidget);

    await leave(tester);
  });

  testWidgets('a quiet refresh that fails changes nothing', (tester) async {
    await show(tester, (_) async => throw _failure(),
        initial: RouteWeather.fromJson(weatherJson()));

    expect(find.text('Rain from Mandya, around 5:10 pm'), findsOneWidget);
    expect(find.textContaining("Couldn't"), findsNothing);

    await leave(tester);
  });

  testWidgets('a quiet refresh never swaps a forecast for a blank page',
      (tester) async {
    await show(tester, _serve(unavailableJson()),
        initial: RouteWeather.fromJson(weatherJson()));

    expect(find.text('Rain from Mandya, around 5:10 pm'), findsOneWidget);
    expect(find.text("Weather isn't available right now"), findsNothing);

    await leave(tester);
  });

  testWidgets('the forecast fits a small phone with large text',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.6)),
        child: child!,
      ),
      home: RouteWeatherScreen(
        rideId: 'r1',
        loader: _serve(weatherJson()),
        clock: () => weatherNow,
      ),
    ));
    await tester.pumpAndSettle();

    // No overflow is reported as an exception by the test binding.
    expect(tester.takeException(), isNull);
    expect(find.text('Bengaluru'), findsOneWidget);

    await leave(tester);
  });
}
