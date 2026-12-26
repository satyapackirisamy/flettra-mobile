import 'dart:math' as math;

import 'polyline.dart';

/// Distances on a live ride: how far along the route someone is, and what is
/// coming up next. No Flutter here, so all of it is unit tested.

const double _earthKm = 6371.0;

double _rad(double deg) => deg * math.pi / 180;

/// Great-circle distance in kilometres.
double kmBetweenPoints(double lat1, double lng1, double lat2, double lng2) {
  final dLat = _rad(lat2 - lat1);
  final dLng = _rad(lng2 - lng1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_rad(lat1)) *
          math.cos(_rad(lat2)) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return _earthKm * 2 * math.asin(math.min(1, math.sqrt(a)));
}

/// A ride's route as a line with distances along it.
class RouteLine {
  RouteLine._(this.points, this._along);

  /// Null when [points] cannot make a line.
  static RouteLine? of(List<RoutePoint> points) {
    if (points.length < 2) return null;
    final along = <double>[0];
    for (var i = 1; i < points.length; i++) {
      along.add(along.last +
          kmBetweenPoints(points[i - 1].lat, points[i - 1].lng, points[i].lat,
              points[i].lng));
    }
    return RouteLine._(List.unmodifiable(points), along);
  }

  /// From an encoded polyline, as the server stores `routePolyline`.
  static RouteLine? decode(String? encoded) => of(decodePolyline(encoded));

  final List<RoutePoint> points;
  final List<double> _along;

  double get lengthKm => _along.last;
  RoutePoint get end => points.last;

  /// How far along the line, in kilometres, the point on it nearest to
  /// ([lat], [lng]) is.
  double progressKm(double lat, double lng) => locate(lat, lng).alongKm;

  /// The line cut in two [km] along it: the part behind and the part ahead.
  /// Both carry the point of the cut, so the two meet with no gap. Before the
  /// start everything is ahead; past the end everything is behind.
  ({List<RoutePoint> behind, List<RoutePoint> ahead}) splitAt(double km) {
    if (!(km > 0)) return (behind: const [], ahead: points);
    if (km >= lengthKm) return (behind: points, ahead: const []);
    var i = 1;
    while (i < points.length - 1 && _along[i] < km) {
      i++;
    }
    final a = points[i - 1];
    final b = points[i];
    final seg = _along[i] - _along[i - 1];
    final t = seg <= 0 ? 0.0 : ((km - _along[i - 1]) / seg).clamp(0.0, 1.0);
    final RoutePoint cut =
        (lat: a.lat + (b.lat - a.lat) * t, lng: a.lng + (b.lng - a.lng) * t);
    return (
      behind: [...points.sublist(0, i), cut],
      ahead: [cut, ...points.sublist(i)],
    );
  }

  /// Where ([lat], [lng]) falls on the line: how far along, and how far off
  /// it, both in kilometres.
  ///
  /// With [afterKm], the rider's progress last time, only the line from a
  /// little behind that ([backKm]) onwards is searched. A route that comes
  /// back on itself (out and back, or a loop) passes the same place twice,
  /// and the nearest stretch overall may be the wrong one.
  ({double alongKm, double offKm}) locate(double lat, double lng,
      {double? afterKm, double backKm = 2}) {
    var bestDist = double.infinity;
    var bestAlong = 0.0;
    final from = afterKm == null ? null : afterKm - backKm;
    // Flat projection around the point: plenty for picking the nearest
    // stretch of road a few hundred kilometres long.
    final cosLat = math.cos(_rad(lat));
    for (var i = 1; i < points.length; i++) {
      if (from != null && _along[i] < from) continue;
      final a = points[i - 1];
      final b = points[i];
      final ax = (a.lng - lng) * cosLat, ay = a.lat - lat;
      final bx = (b.lng - lng) * cosLat, by = b.lat - lat;
      final dx = bx - ax, dy = by - ay;
      final len2 = dx * dx + dy * dy;
      var t = len2 == 0 ? 0.0 : -(ax * dx + ay * dy) / len2;
      t = t.clamp(0.0, 1.0);
      final along = _along[i - 1] + t * (_along[i] - _along[i - 1]);
      if (from != null && along < from) {
        // Only the part of this stretch past the window's start counts.
        final segLen = _along[i] - _along[i - 1];
        if (segLen <= 0) continue;
        t = ((from - _along[i - 1]) / segLen).clamp(0.0, 1.0);
      }
      final px = ax + t * dx, py = ay + t * dy;
      final d = px * px + py * py;
      if (d < bestDist) {
        bestDist = d;
        bestAlong = _along[i - 1] + t * (_along[i] - _along[i - 1]);
      }
    }
    // Degrees to kilometres: one degree of latitude is about 111.2 km.
    return (alongKm: bestAlong, offKm: math.sqrt(bestDist) * 111.2);
  }
}

/// A named place on the way, with where it is.
typedef NamedPoint = ({String name, double lat, double lng});

/// What the live card says is coming up: the next stop, or the destination.
class UpNext {
  const UpNext({required this.name, required this.km, required this.isStop});

  final String name;
  final double km;

  /// True for a stop on the way, false for the destination.
  final bool isStop;
}

/// The next stop ahead of [me], or the destination once the stops are behind.
///
/// Null when it cannot be known: no position, or nothing to measure to. Never
/// a guess: without the route line, a stop counts as ahead only when it is
/// nearer the destination than [me], which needs the destination's position.
UpNext? upNextFor({
  required RoutePoint? me,
  required List<NamedPoint> stops,
  RouteLine? line,
  NamedPoint? destination,
}) {
  if (me == null) return null;
  final dest = destination ??
      (line == null
          ? null
          : (name: '', lat: line.end.lat, lng: line.end.lng));

  if (line != null) {
    final mine = line.progressKm(me.lat, me.lng);
    for (final s in stops) {
      final at = line.progressKm(s.lat, s.lng);
      // Half a kilometre of slack: riding through a town is not "ahead".
      if (at > mine + 0.5) {
        return UpNext(name: s.name, km: at - mine, isStop: true);
      }
    }
    if (dest == null || dest.name.isEmpty) return null;
    final left = line.lengthKm - mine;
    return UpNext(name: dest.name, km: left < 0 ? 0 : left, isStop: false);
  }

  if (dest == null) return null;
  final myToEnd = kmBetweenPoints(me.lat, me.lng, dest.lat, dest.lng);
  for (final s in stops) {
    final stopToEnd = kmBetweenPoints(s.lat, s.lng, dest.lat, dest.lng);
    if (stopToEnd < myToEnd - 0.5) {
      return UpNext(
          name: s.name,
          km: kmBetweenPoints(me.lat, me.lng, s.lat, s.lng),
          isStop: true);
    }
  }
  if (dest.name.isEmpty) return null;
  return UpNext(name: dest.name, km: myToEnd, isStop: false);
}

double? _num(Object? raw) {
  if (raw is num) return raw.toDouble();
  return double.tryParse('${raw ?? ''}');
}

/// The stops of a ride, in order, from `waypoints`. Anything without a real
/// position is left out.
List<NamedPoint> rideStopsOf(Map ride) {
  final raw = ride['waypoints'];
  if (raw is! List) return const [];
  final entries = <(num, NamedPoint)>[];
  for (var i = 0; i < raw.length; i++) {
    final w = raw[i];
    if (w is! Map) continue;
    final lat = _num(w['lat']);
    final lng = _num(w['lng']);
    if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) continue;
    final order = w['order'] is num ? w['order'] as num : i;
    final name = '${w['name'] ?? ''}'.trim();
    entries.add((order, (name: name.isEmpty ? 'Stop ${i + 1}' : name, lat: lat, lng: lng)));
  }
  entries.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final e in entries) e.$2];
}

/// Where the ride ends: its saved position, else the end of its route line.
/// Null when neither is known.
NamedPoint? rideDestinationOf(Map ride, {RouteLine? line}) {
  final name = '${ride['destination'] ?? ''}'.trim();
  final lat = _num(ride['destinationLat']);
  final lng = _num(ride['destinationLng']);
  if (lat != null && lng != null && lat.abs() <= 90 && lng.abs() <= 180) {
    return (name: name, lat: lat, lng: lng);
  }
  if (line != null) return (name: name, lat: line.end.lat, lng: line.end.lng);
  return null;
}

/// "800 m", "8 km", "142 km".
String formatKm(double km) {
  if (km < 1) {
    final m = (km * 1000 / 10).round() * 10;
    return '${m < 10 ? 10 : m} m';
  }
  return '${km.round()} km';
}

/// At most [max] points of [points], evenly picked, ends kept. A small map
/// needs no more, and a long route has thousands.
List<({double lat, double lng})> thinRoute(List<({double lat, double lng})> points,
    {int max = 240}) {
  if (points.length <= max) return points;
  final step = points.length / (max - 1);
  return [
    for (var i = 0; i < max - 1; i++) points[(i * step).floor()],
    points.last,
  ];
}
