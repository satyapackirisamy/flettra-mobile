import 'api_service.dart';

/// Weather on the route: the forecast at each place along a ride for the hour
/// the group should reach it.
///
/// The server works it out from the ride's planned route. Nothing here sends,
/// reads or needs the phone's location.

/// What `GET /rides/:id/weather` can say about a ride.
enum RouteWeatherStatus {
  /// There is a forecast: [RouteWeather.points] has the places.
  ok,

  /// The ride starts more than two days from now. [RouteWeather.opensAt] says
  /// when the forecast opens.
  tooEarly,

  /// The ride is over or was called off.
  finished,

  /// No forecast right now: the provider did not answer, the day's lookups
  /// are spent, weather is switched off, or the ride has no route on the map.
  unavailable,
}

/// How much attention a place's weather deserves.
enum WeatherSeverity { none, watch, warn }

WeatherSeverity _severity(Object? raw) => switch (_text(raw)) {
      'watch' => WeatherSeverity.watch,
      'warn' => WeatherSeverity.warn,
      _ => WeatherSeverity.none,
    };

/// One place on the ride with the weather for when the group should be there.
class RouteWeatherPoint {
  const RouteWeatherPoint({
    required this.name,
    required this.arrivalAt,
    this.kind = 'via',
    this.distanceKm = 0,
    this.isNow = false,
    this.condition,
    this.temperatureC,
    this.precipitationProbability,
    this.precipitationMm,
    this.visibilityM,
    this.windKmh,
    this.gustKmh,
    this.isDay,
    this.severity = WeatherSeverity.none,
    this.alert,
  });

  final String name;

  /// `start`, `stop`, `via` or `end`.
  final String kind;

  /// Road distance from the start.
  final int distanceKm;

  /// When the group should be there, as an instant (UTC).
  final DateTime arrivalAt;

  /// The planned time has passed: the weather is the weather there now.
  final bool isNow;

  /// `clear`, `partly_cloudy`, `cloudy`, `fog`, `drizzle`, `rain`,
  /// `heavy_rain`, `thunderstorm`, `snow` or `hail`. Null when this place is
  /// too far ahead for a forecast yet; every number is null with it.
  final String? condition;
  final int? temperatureC;

  /// 0 to 100.
  final int? precipitationProbability;
  final double? precipitationMm;
  final int? visibilityM;
  final int? windKmh;
  final int? gustKmh;
  final bool? isDay;
  final WeatherSeverity severity;

  /// Why [severity] is not `none`: `rain`, `fog`, `wind` and so on.
  final String? alert;

  bool get hasForecast => condition != null;

  static RouteWeatherPoint? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = _text(json['name']);
    final at = _instant(json['arrivalAt']);
    if (name == null || at == null) return null;
    final condition = _text(json['condition']);
    return RouteWeatherPoint(
      name: name,
      kind: _text(json['kind']) ?? 'via',
      distanceKm: _number(json['distanceKm'])?.round() ?? 0,
      arrivalAt: at,
      isNow: json['isNow'] == true,
      condition: condition,
      temperatureC: _number(json['temperatureC'])?.round(),
      precipitationProbability:
          _number(json['precipitationProbability'])?.round().clamp(0, 100),
      precipitationMm: _number(json['precipitationMm']),
      visibilityM: _number(json['visibilityM'])?.round(),
      windKmh: _number(json['windKmh'])?.round(),
      gustKmh: _number(json['gustKmh'])?.round(),
      isDay: json['isDay'] is bool ? json['isDay'] as bool : null,
      // A place with no forecast has nothing to warn about.
      severity:
          condition == null ? WeatherSeverity.none : _severity(json['severity']),
      alert: condition == null ? null : _text(json['alert']),
    );
  }
}

/// A warning further along, when the headline itself is only a watch.
class WeatherHeadlineThen {
  const WeatherHeadlineThen({
    required this.kind,
    required this.place,
    required this.at,
    this.severity = WeatherSeverity.warn,
    this.isNow = false,
  });

  final String kind;
  final String place;
  final DateTime at;
  final WeatherSeverity severity;
  final bool isNow;

  static WeatherHeadlineThen? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = _text(json['kind']);
    final place = _text(json['place']);
    final at = _instant(json['at']);
    if (kind == null || place == null || at == null) return null;
    return WeatherHeadlineThen(
      kind: kind,
      place: place,
      at: at,
      severity: _severity(json['severity']),
      isNow: json['isNow'] == true,
    );
  }
}

/// The one line that sums up the ride's weather.
class WeatherHeadline {
  const WeatherHeadline({
    required this.kind,
    this.severity = WeatherSeverity.none,
    this.place,
    this.at,
    this.isNow = false,
    this.continues = false,
    this.tempMinC,
    this.tempMaxC,
    this.partial = false,
    this.then,
  });

  /// An alert (`rain`, `light_rain`, `rain_chance`, `heavy_rain`,
  /// `thunderstorm`, `hail`, `snow`, `fog`, `visibility`, `wind`, `heat`) with
  /// a [place] and a time, or a calm kind (`clear`, `dry`, `mostly_dry`).
  final String kind;
  final WeatherSeverity severity;
  final String? place;
  final DateTime? at;
  final bool isNow;

  /// The next place has the same weather: "from Mandya", not "near Mandya".
  final bool continues;
  final int? tempMinC;
  final int? tempMaxC;

  /// Some places are too far ahead for a forecast yet.
  final bool partial;
  final WeatherHeadlineThen? then;

  static WeatherHeadline? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = _text(json['kind']);
    if (kind == null) return null;
    return WeatherHeadline(
      kind: kind,
      severity: _severity(json['severity']),
      place: _text(json['place']),
      at: _instant(json['at']),
      isNow: json['isNow'] == true,
      continues: json['continues'] == true,
      tempMinC: _number(json['tempMinC'])?.round(),
      tempMaxC: _number(json['tempMaxC'])?.round(),
      partial: json['partial'] == true,
      then: WeatherHeadlineThen.fromJson(json['then']),
    );
  }
}

/// `GET /rides/:id/weather`.
class RouteWeather {
  const RouteWeather({
    required this.status,
    this.opensAt,
    this.startsAt,
    this.reason,
    this.points = const [],
    this.headline,
    this.rainGear = false,
    this.attribution,
    this.attributionUrl,
    this.updatedAt,
  });

  final RouteWeatherStatus status;

  /// With [RouteWeatherStatus.tooEarly]: when the forecast opens.
  final DateTime? opensAt;
  final DateTime? startsAt;

  /// With [RouteWeatherStatus.unavailable]: `off`, `no_route`, `budget` or
  /// `provider`.
  final String? reason;

  /// In ride order, start first.
  final List<RouteWeatherPoint> points;
  final WeatherHeadline? headline;

  /// Rain is likely or possible somewhere on the ride.
  final bool rainGear;

  /// The credit the weather provider's terms ask to be shown with the data.
  final String? attribution;
  final String? attributionUrl;

  /// When the forecast was fetched.
  final DateTime? updatedAt;

  /// A forecast that has something to show.
  bool get hasForecast =>
      status == RouteWeatherStatus.ok && points.any((p) => p.hasForecast);

  static RouteWeather fromJson(Object? json) {
    if (json is! Map) {
      return const RouteWeather(status: RouteWeatherStatus.unavailable);
    }
    final points = _list(json['points'], RouteWeatherPoint.fromJson);
    var status = switch (_text(json['status'])) {
      'ok' => RouteWeatherStatus.ok,
      'too_early' => RouteWeatherStatus.tooEarly,
      'finished' => RouteWeatherStatus.finished,
      // `unavailable`, and anything a newer server may add.
      _ => RouteWeatherStatus.unavailable,
    };
    // "ok" with nothing to show is not a forecast.
    if (status == RouteWeatherStatus.ok && !points.any((p) => p.hasForecast)) {
      status = RouteWeatherStatus.unavailable;
    }
    final credit = json['attribution'];
    final url = credit is Map ? _text(credit['url']) : null;
    return RouteWeather(
      status: status,
      opensAt: _instant(json['opensAt']),
      startsAt: _instant(json['startsAt']),
      reason: _text(json['reason']),
      points: status == RouteWeatherStatus.ok ? points : const [],
      headline: status == RouteWeatherStatus.ok
          ? WeatherHeadline.fromJson(json['headline'])
          : null,
      rainGear: status == RouteWeatherStatus.ok && json['rainGear'] == true,
      attribution: credit is Map ? _text(credit['text']) : null,
      // Only a web address is ever opened.
      attributionUrl: url != null && url.startsWith('https://') ? url : null,
      updatedAt: _instant(json['updatedAt']),
    );
  }
}

/// `GET /rides/:id/weather`. Sends the ride's id and nothing else.
extension WeatherApi on ApiService {
  Future<RouteWeather> getRideWeather(String rideId) async {
    final res = await client.get('/rides/$rideId/weather');
    return RouteWeather.fromJson(res.data);
  }
}

String? _text(Object? raw) {
  if (raw == null) return null;
  final v = raw.toString().trim();
  return v.isEmpty || v == 'null' ? null : v;
}

double? _number(Object? raw) {
  if (raw is num) return raw.isFinite ? raw.toDouble() : null;
  if (raw is String) {
    final v = double.tryParse(raw.trim());
    return v != null && v.isFinite ? v : null;
  }
  return null;
}

/// An ISO instant as UTC. Times are shown in India time whatever the phone's
/// zone, so they are kept as instants and never moved to local time.
DateTime? _instant(Object? raw) {
  final v = _text(raw);
  if (v == null) return null;
  return DateTime.tryParse(v)?.toUtc();
}

List<T> _list<T>(Object? raw, T? Function(Object?) parse) {
  if (raw is! List) return const [];
  return raw.map(parse).whereType<T>().toList(growable: false);
}
