/// The words of "Weather on your route": every label the screen and the ride
/// page's weather row show, in one place.
///
/// Free of Flutter imports so the wording can be tested on its own. All times
/// are India time whatever the phone's zone is set to, and a forecast is
/// worded as a forecast: "around", "possible", never a promise.
library;

import '../services/api_weather.dart';

const List<String> _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const List<String> _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// India's clock for [at], as a UTC-flagged [DateTime] whose fields read as
/// the wall clock in India. India has kept UTC+5:30 with no summer time since
/// 1945, so adding the offset is exact.
DateTime indiaWallClock(DateTime at) =>
    at.toUtc().add(const Duration(hours: 5, minutes: 30));

/// "5:10 pm", India time.
String indiaTime(DateTime at) {
  final t = indiaWallClock(at);
  final h12 = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final minute = t.minute.toString().padLeft(2, '0');
  return '$h12:$minute ${t.hour < 12 ? 'am' : 'pm'}';
}

/// "Thu 24 Dec", India time.
String indiaDate(DateTime at) {
  final t = indiaWallClock(at);
  return '${_weekdays[t.weekday - 1]} ${t.day} ${_months[t.month - 1]}';
}

/// Whole India calendar days from [from] to [to]; negative when [to] is earlier.
int indiaDaysBetween(DateTime from, DateTime to) {
  final a = indiaWallClock(from);
  final b = indiaWallClock(to);
  return DateTime.utc(b.year, b.month, b.day)
      .difference(DateTime.utc(a.year, a.month, a.day))
      .inDays;
}

/// The day a forecast is for, above the rows: "Today", "Tomorrow, Mon 21
/// Dec", or "Thu 24 Dec".
String forecastDayLabel(DateTime at, {required DateTime now}) {
  final days = indiaDaysBetween(now, at);
  if (days <= 0) return 'Today';
  if (days == 1) return 'Tomorrow, ${indiaDate(at)}';
  return indiaDate(at);
}

/// What the sky is doing, as a row says it.
///
/// Fog is always "possible": it is the least sure thing a forecast says.
String conditionLabel(String? condition) => switch (condition) {
      null => 'no forecast yet',
      'clear' => 'clear',
      'partly_cloudy' => 'partly cloudy',
      'cloudy' => 'cloudy',
      'fog' => 'fog possible',
      'drizzle' => 'light rain',
      'rain' => 'rain',
      'heavy_rain' => 'heavy rain',
      'thunderstorm' => 'thunderstorms',
      'snow' => 'snow',
      'hail' => 'hail',
      // A word a newer server may send: shown plainly, not hidden.
      _ => condition.replaceAll('_', ' '),
    };

/// [conditionLabel] for a place, with what the sky alone does not say.
///
/// Rain the forecast shows but gives under an even chance (the server did not
/// flag it) is "possible", not stated. A place flagged for wind, heat, poor
/// visibility or a real chance of rain under a dry-looking sky says so, so
/// its colour is never a puzzle: "cloudy, gusty".
String pointConditionLabel(RouteWeatherPoint point) {
  final label = conditionLabel(point.condition);
  if (!point.hasForecast) return label;
  final wet = point.condition == 'drizzle' || point.condition == 'rain';
  if (wet && point.severity == WeatherSeverity.none) return '$label possible';
  final warn = point.severity == WeatherSeverity.warn;
  final extra = switch (point.alert) {
    'wind' => warn ? 'strong gusts' : 'gusty',
    'heat' => warn ? 'extreme heat' : 'very hot',
    'visibility' => warn ? 'very poor visibility' : 'poor visibility',
    'rain_chance' => 'rain possible',
    _ => null,
  };
  return extra == null ? label : '$label, $extra';
}

/// When the group should reach a place: "Now", "5:10 pm", or "Tue 6:10 am"
/// when it is a different India day from [firstDay] (the first row's day,
/// which the screen names once above the rows).
String arrivalLabel(RouteWeatherPoint point, {required DateTime firstDay}) {
  if (point.isNow) return 'Now';
  final time = indiaTime(point.arrivalAt);
  if (indiaDaysBetween(firstDay, point.arrivalAt) == 0) return time;
  final t = indiaWallClock(point.arrivalAt);
  return '${_weekdays[t.weekday - 1]} $time';
}

/// A row's second line: "4:20 pm · cloudy", "Now · clear".
String pointSubtitle(RouteWeatherPoint point, {required DateTime firstDay}) =>
    '${arrivalLabel(point, firstDay: firstDay)} · ${pointConditionLabel(point)}';

/// "26°", or an empty string without a temperature.
String temperatureLabel(int? celsius) => celsius == null ? '' : '$celsius°';

/// "800 m", "2.5 km", "12 km".
String visibilityLabel(int metres) {
  if (metres < 1000) {
    // To the nearest 50 m; never "0 m".
    final rounded = ((metres / 50).round() * 50).clamp(50, 950);
    return '$rounded m';
  }
  final km = metres / 1000;
  if (km < 10) {
    final one = (km * 10).round() / 10;
    return one == one.roundToDouble() ? '${one.round()} km' : '$one km';
  }
  return '${km.round()} km';
}

/// The lines a row opens to show: "Rain chance 70%", "Wind 18 km/h, gusts
/// 35", "Visibility 800 m", "105 km from the start". Each only when the
/// server sent the number.
List<String> pointDetails(RouteWeatherPoint point) {
  final lines = <String>[];
  if (point.hasForecast) {
    final chance = point.precipitationProbability;
    if (chance != null) lines.add('Rain chance $chance%');
    final wind = point.windKmh;
    final gust = point.gustKmh;
    if (wind != null && gust != null && gust > wind) {
      lines.add('Wind $wind km/h, gusts $gust');
    } else if (wind != null) {
      lines.add('Wind $wind km/h');
    } else if (gust != null) {
      lines.add('Gusts $gust km/h');
    }
    final visibility = point.visibilityM;
    if (visibility != null) lines.add('Visibility ${visibilityLabel(visibility)}');
  } else {
    lines.add('This place is too far ahead for a forecast yet.');
  }
  if (point.distanceKm > 0) lines.add('${point.distanceKm} km from the start');
  // An opened row is never blank.
  if (lines.isEmpty) lines.add('No more detail for this hour.');
  return lines;
}

/// What an alert is called at the head of a line.
String _alertWords(String kind, WeatherSeverity severity) {
  final warn = severity == WeatherSeverity.warn;
  return switch (kind) {
    'thunderstorm' => 'Thunderstorms',
    'hail' => 'Hail possible',
    'snow' => 'Snow',
    'heavy_rain' => 'Heavy rain',
    'rain' => 'Rain',
    'light_rain' => 'Light rain',
    'rain_chance' => 'Rain possible',
    'fog' => warn ? 'Dense fog possible' : 'Fog possible',
    'visibility' => warn ? 'Very poor visibility' : 'Poor visibility',
    'wind' => warn ? 'Strong gusts' : 'Gusty wind',
    'heat' => warn ? 'Extreme heat' : 'Very hot',
    _ => 'Weather to watch',
  };
}

/// "around 5:10 pm", "around 6:10 am tomorrow", "around 6:10 am on Thu", or
/// "now".
String _aroundWords(DateTime at, {required bool isNow, required DateTime now}) {
  if (isNow) return 'now';
  final time = 'around ${indiaTime(at)}';
  final days = indiaDaysBetween(now, at);
  if (days <= 0) return time;
  if (days == 1) return '$time tomorrow';
  return '$time on ${_weekdays[indiaWallClock(at).weekday - 1]}';
}

/// ", 24° to 31°", ", around 26°", or nothing.
String _tempWords(int? low, int? high) {
  if (low == null || high == null) return '';
  return low == high ? ', around $low°' : ', $low° to $high°';
}

/// The line at the top: "Rain from Mandya, around 5:10 pm", or for a calm
/// ride "Clear all the way, 24° to 31°".
String headlineText(WeatherHeadline headline, {required DateTime now}) {
  final calm = switch (headline.kind) {
    'clear' => 'Clear',
    'dry' => 'Dry',
    'mostly_dry' => 'Mostly dry',
    _ => null,
  };
  if (calm != null) {
    final reach = headline.partial
        ? 'as far as the forecast reaches'
        : 'all the way';
    return '$calm $reach${_tempWords(headline.tempMinC, headline.tempMaxC)}';
  }

  final what = _alertWords(headline.kind, headline.severity);
  final place = headline.place;
  final at = headline.at;
  if (place == null || at == null) return what;
  final where = headline.continues ? 'from' : 'near';
  return '$what $where $place, '
      '${_aroundWords(at, isNow: headline.isNow, now: now)}';
}

/// The second line of the banner, when worse weather comes later: "Then heavy
/// rain near Mysore, around 6:30 pm". Null when there is none.
String? headlineThenText(WeatherHeadline headline, {required DateTime now}) {
  final then = headline.then;
  if (then == null) return null;
  final what = _alertWords(then.kind, then.severity);
  final lower = '${what[0].toLowerCase()}${what.substring(1)}';
  return 'Then $lower near ${then.place}, '
      '${_aroundWords(then.at, isNow: then.isNow, now: now)}';
}

/// "Updated just now", "Updated 5 min ago", "Updated 1 h ago".
String updatedLabel(DateTime updatedAt, {required DateTime now}) {
  final ago = now.toUtc().difference(updatedAt.toUtc());
  if (ago.inMinutes < 1) return 'Updated just now';
  if (ago.inMinutes < 60) return 'Updated ${ago.inMinutes} min ago';
  return 'Updated ${ago.inHours} h ago';
}

/// For a ride too far off: "The forecast opens on Thu 24 Dec, two days
/// before the ride." Today and tomorrow are said with the time instead.
String forecastOpensText(DateTime? opensAt, {required DateTime now}) {
  if (opensAt == null) {
    return 'The forecast opens two days before the ride.';
  }
  final days = indiaDaysBetween(now, opensAt);
  final when = days <= 0
      ? 'today at ${indiaTime(opensAt)}'
      : days == 1
          ? 'tomorrow at ${indiaTime(opensAt)}'
          : 'on ${indiaDate(opensAt)}';
  return 'The forecast opens $when, two days before the ride.';
}

/// The ride page's quiet line before the forecast opens.
const String weatherOpensSoonText = 'Weather opens 2 days before the ride';

/// Why there is no forecast, in the rider's words. [reason] is the server's.
({String title, String message}) weatherUnavailableText(String? reason) {
  if (reason == 'no_route') {
    return (
      title: 'No forecast for this ride',
      message:
          'This ride has no route on the map yet, so there is no forecast for it.',
    );
  }
  return (
    title: "Weather isn't available right now",
    message: 'Pull down to try again.',
  );
}

/// Under the rows. The second sentence only when places already passed are
/// showing present weather.
String timesFootnote(List<RouteWeatherPoint> points) {
  const base = 'Times are when your group should reach each place.';
  final passed = points.where((p) => p.isNow).length;
  // The start alone reading "Now" needs no explaining.
  if (passed < 2) return base;
  return '$base Places marked Now show the weather there at the moment.';
}

/// What a screen reader says for a row.
String pointSemantics(RouteWeatherPoint point, {required DateTime firstDay}) {
  final parts = [
    point.name,
    arrivalLabel(point, firstDay: firstDay),
    pointConditionLabel(point),
    if (point.temperatureC != null) '${point.temperatureC} degrees',
  ];
  return parts.join(', ');
}
