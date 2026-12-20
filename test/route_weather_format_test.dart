import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/services/api_weather.dart';
import 'package:flettra_mobile/src/utils/route_weather_format.dart';

import 'route_weather_fixtures.dart';

RouteWeatherPoint _point({
  String name = 'Mandya',
  DateTime? at,
  bool isNow = false,
  String? condition = 'clear',
  int? temperatureC = 26,
  int? chance,
  int? windKmh,
  int? gustKmh,
  int? visibilityM,
  int distanceKm = 0,
  WeatherSeverity severity = WeatherSeverity.none,
  String? alert,
}) =>
    RouteWeatherPoint(
      name: name,
      arrivalAt: at ?? DateTime.utc(2026, 12, 20, 11, 40),
      isNow: isNow,
      condition: condition,
      temperatureC: temperatureC,
      precipitationProbability: chance,
      windKmh: windKmh,
      gustKmh: gustKmh,
      visibilityM: visibilityM,
      distanceKm: distanceKm,
      severity: severity,
      alert: alert,
    );

void main() {
  final now = weatherNow; // 2:30 pm in India, Sun 20 Dec 2026

  group('India time', () {
    test('a 12-hour clock with am and pm', () {
      expect(indiaTime(DateTime.utc(2026, 12, 20, 11, 40)), '5:10 pm');
      expect(indiaTime(DateTime.utc(2026, 12, 20, 10, 50)), '4:20 pm');
      expect(indiaTime(DateTime.utc(2026, 12, 20, 0, 30)), '6:00 am');
      expect(indiaTime(DateTime.utc(2026, 12, 20, 6, 30)), '12:00 pm');
      expect(indiaTime(DateTime.utc(2026, 12, 20, 18, 30)), '12:00 am');
      expect(indiaTime(DateTime.utc(2026, 12, 20, 18, 35)), '12:05 am');
      expect(indiaTime(DateTime.utc(2026, 12, 20, 3, 35)), '9:05 am');
    });

    test('the same whatever zone the instant was written in', () {
      final utc = DateTime.utc(2026, 12, 20, 11, 40);
      final local = utc.toLocal();
      final newYork = DateTime.parse('2026-12-20T06:40:00-05:00');
      expect(indiaTime(local), '5:10 pm');
      expect(indiaTime(newYork), '5:10 pm');
    });

    test('the date is India\'s, across midnight', () {
      // 11:30 pm on the 20th in India.
      expect(indiaDate(DateTime.utc(2026, 12, 20, 18, 0)), 'Sun 20 Dec');
      // Half past midnight on the 21st in India, still the 20th in UTC.
      expect(indiaDate(DateTime.utc(2026, 12, 20, 19, 0)), 'Mon 21 Dec');
      expect(indiaDate(DateTime.utc(2026, 12, 31, 20, 0)), 'Fri 1 Jan');
    });

    test('days between are India calendar days', () {
      expect(indiaDaysBetween(now, now), 0);
      // 11:59 pm tonight is still today; a minute later is tomorrow.
      expect(indiaDaysBetween(now, DateTime.utc(2026, 12, 20, 18, 29)), 0);
      expect(indiaDaysBetween(now, DateTime.utc(2026, 12, 20, 18, 30)), 1);
      expect(indiaDaysBetween(now, DateTime.utc(2026, 12, 24, 0, 30)), 4);
      expect(indiaDaysBetween(now, DateTime.utc(2026, 12, 19, 12)), -1);
    });

    test('the day above the rows', () {
      expect(forecastDayLabel(DateTime.utc(2026, 12, 20, 9, 30), now: now),
          'Today');
      expect(forecastDayLabel(DateTime.utc(2026, 12, 21, 0, 30), now: now),
          'Tomorrow, Mon 21 Dec');
      expect(forecastDayLabel(DateTime.utc(2026, 12, 22, 0, 30), now: now),
          'Tue 22 Dec');
      // A ride under way since yesterday reads as today.
      expect(forecastDayLabel(DateTime.utc(2026, 12, 19, 9), now: now),
          'Today');
    });
  });

  group('condition wording', () {
    test('every word the server sends', () {
      expect(conditionLabel('clear'), 'clear');
      expect(conditionLabel('partly_cloudy'), 'partly cloudy');
      expect(conditionLabel('cloudy'), 'cloudy');
      expect(conditionLabel('fog'), 'fog possible');
      expect(conditionLabel('drizzle'), 'light rain');
      expect(conditionLabel('rain'), 'rain');
      expect(conditionLabel('heavy_rain'), 'heavy rain');
      expect(conditionLabel('thunderstorm'), 'thunderstorms');
      expect(conditionLabel('snow'), 'snow');
      expect(conditionLabel('hail'), 'hail');
    });

    test('no forecast, and a word from a newer server', () {
      expect(conditionLabel(null), 'no forecast yet');
      expect(conditionLabel('dust_storm'), 'dust storm');
    });

    test('rain the server did not flag is only possible', () {
      expect(pointConditionLabel(_point(condition: 'rain', chance: 25)),
          'rain possible');
      expect(pointConditionLabel(_point(condition: 'drizzle', chance: 20)),
          'light rain possible');
    });

    test('rain the server flagged is stated', () {
      expect(
          pointConditionLabel(_point(
              condition: 'rain',
              severity: WeatherSeverity.watch,
              alert: 'rain')),
          'rain');
      expect(
          pointConditionLabel(_point(
              condition: 'drizzle',
              severity: WeatherSeverity.watch,
              alert: 'light_rain')),
          'light rain');
      expect(
          pointConditionLabel(_point(
              condition: 'heavy_rain',
              severity: WeatherSeverity.warn,
              alert: 'heavy_rain')),
          'heavy rain');
    });

    test('what the sky alone does not say is added', () {
      expect(
          pointConditionLabel(_point(
              condition: 'cloudy',
              severity: WeatherSeverity.watch,
              alert: 'wind')),
          'cloudy, gusty');
      expect(
          pointConditionLabel(_point(
              condition: 'clear',
              severity: WeatherSeverity.warn,
              alert: 'wind')),
          'clear, strong gusts');
      expect(
          pointConditionLabel(_point(
              condition: 'clear',
              severity: WeatherSeverity.watch,
              alert: 'heat')),
          'clear, very hot');
      expect(
          pointConditionLabel(_point(
              condition: 'clear',
              severity: WeatherSeverity.warn,
              alert: 'heat')),
          'clear, extreme heat');
      expect(
          pointConditionLabel(_point(
              condition: 'cloudy',
              severity: WeatherSeverity.watch,
              alert: 'visibility')),
          'cloudy, poor visibility');
      expect(
          pointConditionLabel(_point(
              condition: 'cloudy',
              severity: WeatherSeverity.watch,
              alert: 'rain_chance')),
          'cloudy, rain possible');
      // Fog says it already.
      expect(
          pointConditionLabel(_point(
              condition: 'fog',
              severity: WeatherSeverity.watch,
              alert: 'fog')),
          'fog possible');
    });

    test('a place with no forecast says so and nothing more', () {
      expect(pointConditionLabel(_point(condition: null)), 'no forecast yet');
    });
  });

  group('rows', () {
    final firstDay = DateTime.utc(2026, 12, 20, 9, 30);

    test('time and sky: "4:20 pm · cloudy"', () {
      expect(
          pointSubtitle(
              _point(
                  at: DateTime.utc(2026, 12, 20, 10, 50), condition: 'cloudy'),
              firstDay: firstDay),
          '4:20 pm · cloudy');
    });

    test('a place already reached: "Now · clear"', () {
      expect(pointSubtitle(_point(isNow: true), firstDay: firstDay),
          'Now · clear');
    });

    test('a later day names its weekday', () {
      // 6:10 am on Mon 21 Dec in India.
      final next = _point(at: DateTime.utc(2026, 12, 21, 0, 40));
      expect(arrivalLabel(next, firstDay: firstDay), 'Mon 6:10 am');
      // Past midnight India time, still the 20th in UTC.
      final late = _point(at: DateTime.utc(2026, 12, 20, 19, 15));
      expect(arrivalLabel(late, firstDay: firstDay), 'Mon 12:45 am');
    });

    test('temperature', () {
      expect(temperatureLabel(26), '26°');
      expect(temperatureLabel(-3), '-3°');
      expect(temperatureLabel(null), '');
    });

    test('visibility in metres, then kilometres', () {
      expect(visibilityLabel(800), '800 m');
      expect(visibilityLabel(140), '150 m');
      expect(visibilityLabel(10), '50 m');
      expect(visibilityLabel(990), '950 m');
      expect(visibilityLabel(1000), '1 km');
      expect(visibilityLabel(2500), '2.5 km');
      expect(visibilityLabel(9960), '10 km');
      expect(visibilityLabel(24140), '24 km');
    });

    test('details: rain chance, wind and gusts, visibility, distance', () {
      expect(
          pointDetails(_point(
              chance: 70,
              windKmh: 18,
              gustKmh: 35,
              visibilityM: 800,
              distanceKm: 100)),
          [
            'Rain chance 70%',
            'Wind 18 km/h, gusts 35',
            'Visibility 800 m',
            '100 km from the start',
          ]);
    });

    test('details: only what the server sent', () {
      expect(pointDetails(_point(chance: 0, windKmh: 9)),
          ['Rain chance 0%', 'Wind 9 km/h']);
      // Gusts no stronger than the wind add nothing.
      expect(pointDetails(_point(windKmh: 12, gustKmh: 12)), ['Wind 12 km/h']);
      expect(pointDetails(_point(gustKmh: 40)), ['Gusts 40 km/h']);
      expect(pointDetails(_point()), ['No more detail for this hour.']);
    });

    test('details: a place too far ahead explains itself', () {
      expect(pointDetails(_point(condition: null, distanceKm: 900)), [
        'This place is too far ahead for a forecast yet.',
        '900 km from the start',
      ]);
    });

    test('what a screen reader hears', () {
      expect(
          pointSemantics(
              _point(
                  at: DateTime.utc(2026, 12, 20, 10, 50), condition: 'cloudy'),
              firstDay: firstDay),
          'Mandya, 4:20 pm, cloudy, 26 degrees');
    });

    test('the footnote explains "Now" only when places are behind the group',
        () {
      const base = 'Times are when your group should reach each place.';
      expect(timesFootnote([_point(), _point()]), base);
      expect(timesFootnote([_point(isNow: true), _point()]), base);
      expect(
          timesFootnote([_point(isNow: true), _point(isNow: true), _point()]),
          '$base Places marked Now show the weather there at the moment.');
    });
  });

  group('headline', () {
    final at = DateTime.utc(2026, 12, 20, 11, 40);

    WeatherHeadline alert(String kind,
            {WeatherSeverity severity = WeatherSeverity.watch,
            bool continues = false,
            bool isNow = false,
            DateTime? when}) =>
        WeatherHeadline(
          kind: kind,
          severity: severity,
          place: 'Mandya',
          at: when ?? at,
          continues: continues,
          isNow: isNow,
        );

    test('the design\'s line', () {
      expect(headlineText(alert('rain', continues: true), now: now),
          'Rain from Mandya, around 5:10 pm');
    });

    test('one place only: "near"', () {
      expect(headlineText(alert('rain'), now: now),
          'Rain near Mandya, around 5:10 pm');
    });

    test('every alert has its words', () {
      String words(String kind,
              [WeatherSeverity severity = WeatherSeverity.watch]) =>
          headlineText(alert(kind, severity: severity), now: now)
              .split(' near ')
              .first;

      expect(words('thunderstorm', WeatherSeverity.warn), 'Thunderstorms');
      expect(words('hail', WeatherSeverity.warn), 'Hail possible');
      expect(words('snow', WeatherSeverity.warn), 'Snow');
      expect(words('heavy_rain', WeatherSeverity.warn), 'Heavy rain');
      expect(words('rain'), 'Rain');
      expect(words('light_rain'), 'Light rain');
      expect(words('rain_chance'), 'Rain possible');
      expect(words('fog'), 'Fog possible');
      expect(words('fog', WeatherSeverity.warn), 'Dense fog possible');
      expect(words('visibility'), 'Poor visibility');
      expect(words('visibility', WeatherSeverity.warn), 'Very poor visibility');
      expect(words('wind'), 'Gusty wind');
      expect(words('wind', WeatherSeverity.warn), 'Strong gusts');
      expect(words('heat'), 'Very hot');
      expect(words('heat', WeatherSeverity.warn), 'Extreme heat');
      expect(words('meteor_shower'), 'Weather to watch');
    });

    test('under way: "now"', () {
      expect(headlineText(alert('rain', isNow: true), now: now),
          'Rain near Mandya, now');
    });

    test('another day is named', () {
      expect(
          headlineText(
              alert('fog', when: DateTime.utc(2026, 12, 21, 0, 40)), now: now),
          'Fog possible near Mandya, around 6:10 am tomorrow');
      expect(
          headlineText(
              alert('fog', when: DateTime.utc(2026, 12, 22, 0, 40)), now: now),
          'Fog possible near Mandya, around 6:10 am on Tue');
    });

    test('calm rides', () {
      expect(
          headlineText(
              const WeatherHeadline(kind: 'clear', tempMinC: 24, tempMaxC: 31),
              now: now),
          'Clear all the way, 24° to 31°');
      expect(
          headlineText(
              const WeatherHeadline(kind: 'dry', tempMinC: 24, tempMaxC: 31),
              now: now),
          'Dry all the way, 24° to 31°');
      expect(
          headlineText(
              const WeatherHeadline(
                  kind: 'mostly_dry', tempMinC: 22, tempMaxC: 22),
              now: now),
          'Mostly dry all the way, around 22°');
      expect(headlineText(const WeatherHeadline(kind: 'clear'), now: now),
          'Clear all the way');
    });

    test('calm, but only as far as the forecast reaches', () {
      expect(
          headlineText(
              const WeatherHeadline(
                  kind: 'dry', tempMinC: 18, tempMaxC: 29, partial: true),
              now: now),
          'Dry as far as the forecast reaches, 18° to 29°');
    });

    test('an alert that lost its place still says what it is', () {
      expect(
          headlineText(
              const WeatherHeadline(
                  kind: 'rain', severity: WeatherSeverity.watch),
              now: now),
          'Rain');
    });

    test('worse weather later gets a second line', () {
      final headline = WeatherHeadline(
        kind: 'light_rain',
        severity: WeatherSeverity.watch,
        place: 'Mandya',
        at: at,
        continues: true,
        then: WeatherHeadlineThen(
          kind: 'heavy_rain',
          place: 'Mysore',
          at: DateTime.utc(2026, 12, 20, 13),
        ),
      );
      expect(headlineText(headline, now: now),
          'Light rain from Mandya, around 5:10 pm');
      expect(headlineThenText(headline, now: now),
          'Then heavy rain near Mysore, around 6:30 pm');
      expect(headlineThenText(alert('rain'), now: now), isNull);
    });
  });

  group('around the forecast', () {
    test('how fresh it is', () {
      expect(updatedLabel(now, now: now), 'Updated just now');
      expect(
          updatedLabel(now.subtract(const Duration(seconds: 59)), now: now),
          'Updated just now');
      expect(updatedLabel(now.subtract(const Duration(minutes: 5)), now: now),
          'Updated 5 min ago');
      expect(updatedLabel(now.subtract(const Duration(minutes: 59)), now: now),
          'Updated 59 min ago');
      expect(updatedLabel(now.subtract(const Duration(minutes: 61)), now: now),
          'Updated 1 h ago');
      // A phone clock running behind never reads as the future.
      expect(updatedLabel(now.add(const Duration(minutes: 3)), now: now),
          'Updated just now');
    });

    test('when the forecast opens', () {
      expect(forecastOpensText(DateTime.utc(2026, 12, 24, 0, 30), now: now),
          'The forecast opens on Thu 24 Dec, two days before the ride.');
      expect(forecastOpensText(DateTime.utc(2026, 12, 21, 0, 30), now: now),
          'The forecast opens tomorrow at 6:00 am, two days before the ride.');
      expect(forecastOpensText(DateTime.utc(2026, 12, 20, 12, 30), now: now),
          'The forecast opens today at 6:00 pm, two days before the ride.');
      expect(forecastOpensText(null, now: now),
          'The forecast opens two days before the ride.');
    });

    test('the ride page\'s line before the forecast opens', () {
      expect(weatherOpensSoonText, 'Weather opens 2 days before the ride');
    });

    test('no forecast: why, in plain words', () {
      for (final reason in ['provider', 'budget', 'off', null]) {
        final words = weatherUnavailableText(reason);
        expect(words.title, "Weather isn't available right now");
        expect(words.message, 'Pull down to try again.');
      }
      final noRoute = weatherUnavailableText('no_route');
      expect(noRoute.title, 'No forecast for this ride');
      expect(noRoute.message, contains('no route on the map'));
    });
  });

  test('nothing promises the weather', () {
    // A forecast is a forecast: times are "around", fog is "possible".
    final headline = RouteWeather.fromJson(weatherJson()).headline!;
    expect(headlineText(headline, now: now), contains('around'));
    expect(conditionLabel('fog'), contains('possible'));
    for (final kind in ['rain', 'fog', 'wind', 'heat', 'thunderstorm']) {
      final text = headlineText(
          WeatherHeadline(
              kind: kind,
              severity: WeatherSeverity.watch,
              place: 'Mandya',
              at: DateTime.utc(2026, 12, 20, 11, 40)),
          now: now);
      expect(text.toLowerCase(), isNot(contains('will')));
      expect(text.toLowerCase(), isNot(contains('guaranteed')));
    }
  });
}
