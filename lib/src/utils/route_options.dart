import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'polyline.dart';

/// The ways a host can go between two towns, as `POST /places/routes` returns
/// them, and the few pieces of arithmetic the route picker needs.
///
/// Nothing here touches Flutter widgets, so all of it is unit tested.

/// A town on the way, with where it is.
class RouteStop {
  const RouteStop({required this.name, required this.lat, required this.lng});

  final String name;
  final double lat;
  final double lng;

  RoutePoint get point => (lat: lat, lng: lng);

  Map<String, dynamic> toJson() => {'name': name, 'lat': lat, 'lng': lng};

  /// Null when [raw] is not a stop with a name and a real position.
  static RouteStop? from(dynamic raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    final lat = _number(raw['lat']);
    final lng = _number(raw['lng']);
    if (name is! String || name.trim().isEmpty) return null;
    if (lat == null || lng == null || !_validLatLng(lat, lng)) return null;
    return RouteStop(name: name.trim(), lat: lat.toDouble(), lng: lng.toDouble());
  }
}

/// One way between the two towns.
class RouteOption {
  RouteOption({
    required this.id,
    required this.via,
    required this.distanceKm,
    required this.durationMin,
    required this.polyline,
    this.tags = const [],
    this.origin,
    this.destination,
    this.stops = const [],
  });

  final String id;

  /// The towns it goes through, without the word "via": "Bengaluru and Mysore".
  final String via;
  final double distanceKm;
  final double durationMin;

  /// Google's encoded polyline, as the server stores it.
  final String polyline;

  /// "fastest", "shortest", or neither.
  final List<String> tags;
  final RoutePoint? origin;
  final RoutePoint? destination;
  final List<RouteStop> stops;

  bool get fastest => tags.contains('fastest');
  bool get shortest => tags.contains('shortest');

  /// The line to draw: the decoded polyline, or, without one, a straight run
  /// from the start through the stops to the end.
  late final List<RoutePoint> points = () {
    final decoded = decodePolyline(polyline);
    if (decoded.length >= 2) return decoded;
    return [
      if (origin != null) origin!,
      for (final s in stops) s.point,
      if (destination != null) destination!,
    ];
  }();

  /// "Fastest" or "Shortest", or null for neither.
  String? get tagLabel => fastest
      ? 'Fastest'
      : shortest
          ? 'Shortest'
          : null;

  /// Null when [raw] is not a usable route.
  static RouteOption? from(dynamic raw) {
    if (raw is! Map) return null;
    final via = raw['via'];
    final distance = _number(raw['distanceKm']);
    final duration = _number(raw['durationMin']);
    if (via is! String || via.trim().isEmpty) return null;
    if (distance == null || distance <= 0 || duration == null || duration <= 0) {
      return null;
    }
    final id = raw['id'];
    final polyline = raw['polyline'];
    final tags = raw['tags'];
    final stops = raw['stops'];
    return RouteOption(
      id: id == null ? via.trim() : '$id',
      via: _stripVia(via.trim()),
      distanceKm: distance.toDouble(),
      durationMin: duration.toDouble(),
      polyline: polyline is String ? polyline : '',
      tags: tags is List ? [for (final t in tags) if (t is String) t] : const [],
      origin: _point(raw['origin']),
      destination: _point(raw['destination']),
      stops: stops is List
          ? stops.map(RouteStop.from).whereType<RouteStop>().take(3).toList()
          : const [],
    );
  }

  /// The route a ride was saved with, or null when it has none.
  static RouteOption? fromRide(Map ride) {
    final via = ride['routeVia'];
    if (via is! String || via.trim().isEmpty) return null;
    final waypoints = ride['waypoints'];
    RoutePoint? at(dynamic lat, dynamic lng) {
      final la = _number(lat);
      final ln = _number(lng);
      if (la == null || ln == null || !_validLatLng(la, ln)) return null;
      return (lat: la.toDouble(), lng: ln.toDouble());
    }

    final polyline = ride['routePolyline'];
    return RouteOption(
      id: 'saved',
      via: via.trim(),
      distanceKm: (_number(ride['estimatedDistanceKm']) ?? 0).toDouble(),
      durationMin: (_number(ride['estimatedDurationMin']) ?? 0).toDouble(),
      polyline: polyline is String ? polyline : '',
      origin: at(ride['originLat'], ride['originLng']),
      destination: at(ride['destinationLat'], ride['destinationLng']),
      stops: waypoints is List
          ? waypoints.map(RouteStop.from).whereType<RouteStop>().take(3).toList()
          : const [],
    );
  }

  /// What a ride is created or updated with when this route is chosen.
  /// [label] is the name riders see, after any rename.
  Map<String, dynamic> toRideFields(String label) => {
        'routeVia': label,
        if (polyline.isNotEmpty) 'routePolyline': polyline,
        if (distanceKm > 0) 'estimatedDistanceKm': distanceKm,
        if (durationMin > 0) 'estimatedDurationMin': durationMin.round(),
        if (origin != null) ...{
          'originLat': origin!.lat,
          'originLng': origin!.lng,
        },
        if (destination != null) ...{
          'destinationLat': destination!.lat,
          'destinationLng': destination!.lng,
        },
        'waypoints': [for (final s in stops) s.toJson()],
      };
}

/// The routes in a `POST /places/routes` answer, fastest first as the server
/// sent them. Empty when the feature is off, the answer is not one, or no
/// route in it is usable: the picker then hides itself.
List<RouteOption> parseRoutes(dynamic body) {
  var data = body;
  // The envelope is normally unwrapped already; take it off if it is not.
  if (data is Map && data['success'] != null && data.containsKey('data')) {
    data = data['data'];
  }
  if (data is! Map || data['available'] != true) return const [];
  final routes = data['routes'];
  if (routes is! List) return const [];
  return routes.map(RouteOption.from).whereType<RouteOption>().take(3).toList();
}

/// True when the answer says the feature is switched off, as opposed to there
/// being no route for these towns.
bool routesSwitchedOff(dynamic body) {
  var data = body;
  if (data is Map && data['success'] != null && data.containsKey('data')) {
    data = data['data'];
  }
  return data is Map && data['available'] == false;
}

/// A town name for comparing: trimmed, inner spaces collapsed, lower case.
String normalizeTown(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// "600 km", "1,250 km", "12,40,000 km": whole kilometres, Indian grouping.
String formatDistanceKm(num km) => '${groupIndian(km.round())} km';

/// Indian digit grouping: the last three digits, then pairs.
String groupIndian(int n) {
  final negative = n < 0;
  final digits = n.abs().toString();
  if (digits.length <= 3) return negative ? '-$digits' : digits;
  final last = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  final grouped = '${parts.join(',')},$last';
  return negative ? '-$grouped' : grouped;
}

/// "about 11 h 30 min", "about 14 h", "about 45 min". Rounded to five
/// minutes, which is as close as a road estimate is worth.
String formatDuration(num minutes) {
  var total = (minutes / 5).round() * 5;
  if (total < 5) total = 5;
  final h = total ~/ 60;
  final m = total % 60;
  if (h == 0) return 'about $m min';
  if (m == 0) return 'about $h h';
  return 'about $h h $m min';
}

/// "600 km · about 11 h 30 min", or whichever half is known.
String routeSummary(RouteOption r) => [
      if (r.distanceKm > 0) formatDistanceKm(r.distanceKm),
      if (r.durationMin > 0) formatDuration(r.durationMin),
    ].join(' · ');

/// Fits points given in degrees into a box, keeping their shape.
///
/// Longitude is narrowed by the cosine of the middle latitude so a route
/// looks as it would on a map, then the whole set is scaled by one factor
/// (so the aspect is kept) and centred inside the box less [padding].
class RouteProjection {
  RouteProjection._(this._cos, this._minX, this._maxY, this._scale, this._dx,
      this._dy);

  factory RouteProjection.fit(
    Iterable<RoutePoint> points,
    Size box, {
    double horizontalPadding = 0,
    double verticalPadding = 0,
  }) {
    final list = points.toList();
    if (list.isEmpty) {
      return RouteProjection._(1, 0, 0, 1, box.width / 2, box.height / 2);
    }
    var minLat = list.first.lat, maxLat = list.first.lat;
    var minLng = list.first.lng, maxLng = list.first.lng;
    for (final p in list) {
      minLat = math.min(minLat, p.lat);
      maxLat = math.max(maxLat, p.lat);
      minLng = math.min(minLng, p.lng);
      maxLng = math.max(maxLng, p.lng);
    }
    final cos = math.cos((minLat + maxLat) / 2 * math.pi / 180).abs();
    final c = cos < 0.01 ? 0.01 : cos;
    final minX = minLng * c, maxX = maxLng * c;
    final minY = -maxLat, maxY = -minLat;
    final spanX = maxX - minX, spanY = maxY - minY;
    final innerW = math.max(1.0, box.width - 2 * horizontalPadding);
    final innerH = math.max(1.0, box.height - 2 * verticalPadding);
    const tiny = 1e-9;
    final double scale;
    if (spanX < tiny && spanY < tiny) {
      scale = 1;
    } else if (spanX < tiny) {
      scale = innerH / spanY;
    } else if (spanY < tiny) {
      scale = innerW / spanX;
    } else {
      scale = math.min(innerW / spanX, innerH / spanY);
    }
    // Centre what is drawn.
    final dx = (box.width - spanX * scale) / 2;
    final dy = (box.height - spanY * scale) / 2;
    return RouteProjection._(c, minX, -maxLat, scale, dx, dy);
  }

  final double _cos;
  final double _minX;
  final double _maxY; // the smallest y, which is minus the largest latitude
  final double _scale;
  final double _dx;
  final double _dy;

  Offset project(RoutePoint p) => Offset(
        _dx + (p.lng * _cos - _minX) * _scale,
        _dy + (-p.lat - _maxY) * _scale,
      );
}

/// "Bengaluru and Mysore" stays; "via Bengaluru" loses its "via".
String _stripVia(String via) {
  final lower = via.toLowerCase();
  if (lower.startsWith('via ')) return via.substring(4).trim();
  return via;
}

num? _number(dynamic v) {
  if (v is num) return v.isFinite ? v : null;
  if (v is String) return num.tryParse(v);
  return null;
}

bool _validLatLng(num lat, num lng) => lat.abs() <= 90 && lng.abs() <= 180;

RoutePoint? _point(dynamic raw) {
  if (raw is! Map) return null;
  final lat = _number(raw['lat']);
  final lng = _number(raw['lng']);
  if (lat == null || lng == null || !_validLatLng(lat, lng)) return null;
  return (lat: lat.toDouble(), lng: lng.toDouble());
}
