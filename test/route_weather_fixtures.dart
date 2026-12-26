/// What `GET /rides/:id/weather` answers, for the weather tests.
///
/// The ride is the one in the approved design: Bengaluru to Madikeri through
/// Ramanagara, Mandya and Mysore, leaving at 3:00 pm India time on Sunday
/// 20 December 2026.
library;

/// 2:30 pm in India on Sun 20 Dec 2026.
final DateTime weatherNow = DateTime.utc(2026, 12, 20, 9, 0);

Map<String, dynamic> weatherPoint(
  String name,
  String arrivalAt, {
  String kind = 'via',
  int distanceKm = 0,
  bool isNow = false,
  String? condition = 'clear',
  int? temperatureC = 26,
  int? chance = 5,
  double? mm = 0,
  int? visibilityM = 24000,
  int? windKmh = 9,
  int? gustKmh = 18,
  bool? isDay = true,
  String severity = 'none',
  String? alert,
}) =>
    {
      'name': name,
      'kind': kind,
      'lat': 12.97,
      'lng': 77.59,
      'distanceKm': distanceKm,
      'arrivalAt': arrivalAt,
      'isNow': isNow,
      'condition': condition,
      'temperatureC': temperatureC,
      'precipitationProbability': chance,
      'precipitationMm': mm,
      'visibilityM': visibilityM,
      'windKmh': windKmh,
      'gustKmh': gustKmh,
      'isDay': isDay,
      'severity': severity,
      'alert': alert,
    };

/// The five rows of the design, in ride order.
List<Map<String, dynamic>> designPoints() => [
      weatherPoint('Bengaluru', '2026-12-20T09:30:00.000Z',
          kind: 'start', temperatureC: 27),
      weatherPoint('Ramanagara', '2026-12-20T10:50:00.000Z',
          distanceKm: 50, condition: 'cloudy', chance: 20),
      weatherPoint('Mandya', '2026-12-20T11:40:00.000Z',
          distanceKm: 100,
          condition: 'drizzle',
          temperatureC: 24,
          chance: 70,
          mm: 0.6,
          windKmh: 18,
          gustKmh: 35,
          visibilityM: 800,
          severity: 'watch',
          alert: 'light_rain'),
      weatherPoint('Mysore', '2026-12-20T13:00:00.000Z',
          kind: 'stop',
          distanceKm: 145,
          condition: 'heavy_rain',
          temperatureC: 22,
          chance: 90,
          mm: 9.5,
          isDay: false,
          severity: 'warn',
          alert: 'heavy_rain'),
      weatherPoint('Madikeri', '2026-12-20T15:35:00.000Z',
          kind: 'end',
          distanceKm: 265,
          condition: 'fog',
          temperatureC: 17,
          chance: 10,
          visibilityM: 400,
          isDay: false,
          severity: 'watch',
          alert: 'fog'),
    ];

/// An `ok` answer. Defaults to the design: rain from Mandya around 5:10 pm.
Map<String, dynamic> weatherJson({
  List<Map<String, dynamic>>? points,
  Object? headline = const {
    'kind': 'rain',
    'severity': 'watch',
    'place': 'Mandya',
    'at': '2026-12-20T11:40:00.000Z',
    'isNow': false,
    'continues': true,
    'tempMinC': 17,
    'tempMaxC': 27,
    'partial': false,
    'then': {
      'kind': 'heavy_rain',
      'severity': 'warn',
      'place': 'Mysore',
      'at': '2026-12-20T13:00:00.000Z',
      'isNow': false,
    },
  },
  bool rainGear = true,
  Object? attribution = const {
    'text': 'Weather data by Open-Meteo.com',
    'url': 'https://open-meteo.com/',
  },
  String? updatedAt = '2026-12-20T08:55:00.000Z',
}) =>
    {
      'status': 'ok',
      'opensAt': null,
      'startsAt': '2026-12-20T09:30:00.000Z',
      'reason': null,
      'points': points ?? designPoints(),
      'headline': headline,
      'rainGear': rainGear,
      'attribution': attribution,
      'updatedAt': updatedAt,
    };

/// A dry ride: nothing to watch anywhere.
Map<String, dynamic> calmWeatherJson() => weatherJson(
      points: [
        weatherPoint('Bengaluru', '2026-12-20T09:30:00.000Z',
            kind: 'start', temperatureC: 27),
        weatherPoint('Mandya', '2026-12-20T11:40:00.000Z',
            distanceKm: 100, condition: 'partly_cloudy', temperatureC: 25),
        weatherPoint('Mysore', '2026-12-20T13:00:00.000Z',
            kind: 'end', distanceKm: 145, temperatureC: 22, isDay: false),
      ],
      headline: {
        'kind': 'clear',
        'severity': 'none',
        'place': null,
        'at': null,
        'isNow': false,
        'continues': false,
        'tempMinC': 22,
        'tempMaxC': 27,
        'partial': false,
        'then': null,
      },
      rainGear: false,
    );

/// The ride is more than two days off; the forecast opens on Thu 24 Dec.
Map<String, dynamic> tooEarlyJson() => {
      'status': 'too_early',
      'opensAt': '2026-12-24T00:30:00.000Z',
      'startsAt': '2026-12-26T00:30:00.000Z',
      'reason': null,
      'points': <dynamic>[],
      'headline': null,
      'rainGear': false,
      'attribution': null,
      'updatedAt': null,
    };

Map<String, dynamic> finishedJson() => {
      'status': 'finished',
      'opensAt': null,
      'startsAt': null,
      'reason': null,
      'points': <dynamic>[],
      'headline': null,
      'rainGear': false,
      'attribution': null,
      'updatedAt': null,
    };

Map<String, dynamic> unavailableJson([String reason = 'provider']) => {
      'status': 'unavailable',
      'opensAt': null,
      'startsAt': null,
      'reason': reason,
      'points': <dynamic>[],
      'headline': null,
      'rainGear': false,
      'attribution': null,
      'updatedAt': null,
    };
