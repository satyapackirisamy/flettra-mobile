/// The route film: a short video in which a finished ride's route draws
/// itself. Everything here is plain maths with no widgets, so it is all unit
/// tested: what the film says ([RouteFilmSpec]), the shape it draws
/// ([RouteFilmPath]), where things sit in a frame ([RouteFilmLayout]) and what
/// happens when ([RouteFilmTimeline]).
///
/// The film never uses the phone's own position. It draws the ride's stored
/// route, or failing that the places the host entered, on a plain canvas.
library;

import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import '../services/api_recap.dart';
import 'live_route.dart' show kmBetweenPoints, rideStopsOf;
import 'polyline.dart';
import 'recap_format.dart';

/// Frames per second of the finished film.
const int routeFilmFps = 30;

/// The most photos a film carries.
const int routeFilmMaxPhotos = 4;

/// The most stop names a film shows; more than this and they collide.
const int routeFilmMaxStops = 4;

/// The shape of the film.
enum RouteFilmAspect {
  /// A 9:16 story or reel.
  story(1080, 1920, 'Story 9:16'),

  /// A square post.
  post(1080, 1080, 'Post 1:1');

  const RouteFilmAspect(this.width, this.height, this.label);

  /// Full-size pixels.
  final int width;
  final int height;

  /// What the format chip says.
  final String label;

  double get ratio => width / height;
}

/// How long the film runs.
enum RouteFilmLength {
  short(12),
  long(15);

  const RouteFilmLength(this.seconds);

  final int seconds;
}

/// A named place on the way.
class RouteFilmStop {
  const RouteFilmStop(this.name, this.point);

  final String name;
  final RoutePoint point;
}

/// Everything a film says and draws, apart from the photos' pixels.
class RouteFilmSpec {
  const RouteFilmSpec({
    required this.title,
    this.dateLine,
    this.distanceKm,
    this.distanceIsPlanned = false,
    this.durationLine,
    this.durationMinutes,
    this.riders = 0,
    this.route = const [],
    this.routeIsRoad = true,
    this.startName = '',
    this.endName = '',
    this.stops = const [],
    this.photoCount = 0,
    this.aspect = RouteFilmAspect.story,
    this.length = RouteFilmLength.short,
  });

  final String title;

  /// "14 Dec 2026" or "12 to 14 Dec 2026"; null when no date is known.
  final String? dateLine;

  final double? distanceKm;

  /// True when [distanceKm] is the planned route's length, not what was
  /// ridden. The film then says "planned" and never states it as ridden.
  final bool distanceIsPlanned;

  /// "6 h 10 min" or "3 days"; null when neither is known.
  final String? durationLine;

  /// The minutes behind [durationLine] when it reads in hours and minutes,
  /// so the film can count up to it; null when it reads in days.
  final int? durationMinutes;

  /// How many rode. The film shows the count, never the names.
  final int riders;

  /// The line the film draws, start to end.
  final List<RoutePoint> route;

  /// False when [route] is only the places joined up, because the ride has no
  /// stored road route.
  final bool routeIsRoad;

  final String startName;
  final String endName;
  final List<RouteFilmStop> stops;

  /// Photos the maker chose, at most [routeFilmMaxPhotos].
  final int photoCount;

  final RouteFilmAspect aspect;
  final RouteFilmLength length;

  RouteFilmSpec copyWith({
    int? photoCount,
    RouteFilmAspect? aspect,
    RouteFilmLength? length,
  }) {
    return RouteFilmSpec(
      title: title,
      dateLine: dateLine,
      distanceKm: distanceKm,
      distanceIsPlanned: distanceIsPlanned,
      durationLine: durationLine,
      durationMinutes: durationMinutes,
      riders: riders,
      route: route,
      routeIsRoad: routeIsRoad,
      startName: startName,
      endName: endName,
      stops: stops,
      photoCount: (photoCount ?? this.photoCount).clamp(0, routeFilmMaxPhotos),
      aspect: aspect ?? this.aspect,
      length: length ?? this.length,
    );
  }

  /// "265 km", or null when no distance is known.
  String? get distanceLabel {
    final km = recapKm(distanceKm);
    return km == null ? null : '$km km';
  }

  /// "4 riders", "1 rider", or null when nobody is counted.
  String? get ridersLabel =>
      riders <= 0 ? null : (riders == 1 ? '1 rider' : '$riders riders');

  /// What sits under the distance once the route is drawn, a piece at a
  /// time: "6 h 10 min", "4 riders".
  List<String> get detailItems => [
        if (distanceKm != null && distanceIsPlanned) 'planned route',
        if (durationLine != null) durationLine!,
        if (ridersLabel != null) ridersLabel!,
      ];

  /// The same as one line: "6 h 10 min · 4 riders".
  String get detailLine => detailItems.join(' · ');

  /// The whole line: "265 km · 6 h 10 min · 4 riders".
  String get statsLine => [
        if (distanceLabel != null)
          distanceIsPlanned ? '${distanceLabel!} planned' : distanceLabel!,
        if (durationLine != null) durationLine!,
        if (ridersLabel != null) ridersLabel!,
      ].join(' · ');

  /// "Bengaluru to Madikeri", or whichever end has a name.
  String get placesLine {
    final from = startName.trim();
    final to = endName.trim();
    if (from.isEmpty) return to;
    if (to.isEmpty || to == from) return from;
    return '$from to $to';
  }
}

/// "6 h 10 min", "45 min", "6 h". Under a minute reads "1 min".
String routeFilmDuration(Duration elapsed) {
  final minutes = elapsed.inMinutes < 1 ? 1 : elapsed.inMinutes;
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m min';
  if (m == 0) return '$h h';
  return '$h h $m min';
}

/// The first part of a place: "Madikeri, Karnataka, India" → "Madikeri".
String routeFilmPlace(String raw) => raw.split(',').first.trim();

double? _num(Object? raw) {
  if (raw is num) return raw.isFinite ? raw.toDouble() : null;
  return double.tryParse('${raw ?? ''}'.trim());
}

RoutePoint? _coord(Object? lat, Object? lng) {
  final a = _num(lat);
  final b = _num(lng);
  if (a == null || b == null || a.abs() > 90 || b.abs() > 180) return null;
  // The server writes 0,0 for a place it never located.
  if (a == 0 && b == 0) return null;
  return (lat: a, lng: b);
}

DateTime? _instant(Object? raw) {
  final v = '${raw ?? ''}'.trim();
  return v.isEmpty ? null : DateTime.tryParse(v);
}

/// The film of [recap].
///
/// [ride] is the ride as `GET /rides/:id` gives it, when it could be had. It
/// adds the stops, the places' positions and the real start and finish times;
/// the film is made without it when it is missing.
RouteFilmSpec routeFilmSpecOf(
  RideRecap recap, {
  Map<dynamic, dynamic>? ride,
  int photoCount = 0,
  RouteFilmAspect aspect = RouteFilmAspect.story,
  RouteFilmLength length = RouteFilmLength.short,
}) {
  final stops = <RouteFilmStop>[
    if (ride != null)
      for (final s in rideStopsOf(ride))
        RouteFilmStop(routeFilmPlace(s.name), (lat: s.lat, lng: s.lng)),
  ];

  var route = decodePolyline(recap.routePolyline);
  var isRoad = true;
  if (_lengthKm(route) < _minRouteKm) {
    // No stored road route: join the places the host entered.
    isRoad = false;
    final start =
        ride == null ? null : _coord(ride['originLat'], ride['originLng']);
    final end = ride == null
        ? null
        : _coord(ride['destinationLat'], ride['destinationLng']);
    route = joinedPlaces([
      if (start != null) start,
      for (final s in stops) s.point,
      if (end != null) end,
    ]);
  }

  // A real start and finish on one day reads as hours; anything longer, or
  // anything only planned, reads as days.
  var duration = recapDays(recap.days);
  int? minutes;
  final started = ride == null ? null : _instant(ride['actualStartTime']);
  final ended = ride == null ? null : _instant(ride['actualEndTime']);
  if (started != null && ended != null && ended.isAfter(started)) {
    final elapsed = ended.difference(started);
    if (elapsed < const Duration(hours: 20)) {
      duration = routeFilmDuration(elapsed);
      minutes = elapsed.inMinutes < 1 ? 1 : elapsed.inMinutes;
    }
  }

  return RouteFilmSpec(
    title: recap.title,
    dateLine: recapDateRange(recap.startDate, recap.endDate),
    distanceKm: recap.distanceKm,
    distanceIsPlanned: recap.distanceIsEstimate,
    durationLine: duration,
    durationMinutes: minutes,
    riders: recap.riders.length,
    route: route,
    routeIsRoad: isRoad,
    startName: routeFilmPlace(recap.origin),
    endName: routeFilmPlace(recap.destination),
    stops: stops,
    photoCount: photoCount.clamp(0, routeFilmMaxPhotos),
    aspect: aspect,
    length: length,
  );
}

// ── Geometry ────────────────────────────────────────────────────────────────

/// Shorter than this and there is nothing to draw.
const double _minRouteKm = 0.05;

double _lengthKm(List<RoutePoint> points) {
  var km = 0.0;
  for (var i = 1; i < points.length; i++) {
    km += kmBetweenPoints(
        points[i - 1].lat, points[i - 1].lng, points[i].lat, points[i].lng);
  }
  return km;
}

/// Web-Mercator on a unit square: x grows east, y grows south.
Offset routeFilmMercator(RoutePoint p) {
  final lat = p.lat.clamp(-85.0, 85.0) * math.pi / 180;
  final s = math.sin(lat);
  return Offset(
    (p.lng + 180) / 360,
    0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi),
  );
}

/// [places] joined by gentle arcs, for a ride with no stored road route.
///
/// A dead-straight line reads as a mistake; a slight bow reads as a sketch of
/// the way, which is all it is. Fewer than two places gives nothing.
List<RoutePoint> joinedPlaces(List<RoutePoint> places, {int perLeg = 24}) {
  final unique = <RoutePoint>[];
  for (final p in places) {
    if (unique.isEmpty ||
        kmBetweenPoints(unique.last.lat, unique.last.lng, p.lat, p.lng) >
            _minRouteKm) {
      unique.add(p);
    }
  }
  if (unique.length < 2) return const [];
  final out = <RoutePoint>[unique.first];
  for (var i = 1; i < unique.length; i++) {
    final a = unique[i - 1];
    final b = unique[i];
    // The control point sits off the middle of the leg, to one side.
    final midLat = (a.lat + b.lat) / 2;
    final midLng = (a.lng + b.lng) / 2;
    final squeeze = math.cos(midLat * math.pi / 180).abs().clamp(0.05, 1.0);
    final dx = (b.lng - a.lng) * squeeze;
    final dy = b.lat - a.lat;
    const bow = 0.09;
    final cLat = midLat + dx * bow;
    final cLng = midLng - dy * bow / squeeze;
    for (var s = 1; s <= perLeg; s++) {
      final t = s / perLeg;
      final u = 1 - t;
      out.add((
        lat: u * u * a.lat + 2 * u * t * cLat + t * t * b.lat,
        lng: u * u * a.lng + 2 * u * t * cLng + t * t * b.lng,
      ));
    }
  }
  return out;
}

double _segmentDistance2(Offset p, Offset a, Offset b) {
  final dx = b.dx - a.dx, dy = b.dy - a.dy;
  final len2 = dx * dx + dy * dy;
  var t = len2 == 0 ? 0.0 : ((p.dx - a.dx) * dx + (p.dy - a.dy) * dy) / len2;
  t = t < 0 ? 0 : (t > 1 ? 1 : t);
  final x = a.dx + t * dx - p.dx, y = a.dy + t * dy - p.dy;
  return x * x + y * y;
}

/// How far [p] is from the nearest part of [line].
double distanceToLine(Offset p, List<Offset> line) {
  if (line.isEmpty) return double.infinity;
  if (line.length == 1) return (p - line.first).distance;
  var best = double.infinity;
  for (var i = 1; i < line.length; i++) {
    best = math.min(best, _segmentDistance2(p, line[i - 1], line[i]));
  }
  return math.sqrt(best);
}

List<Offset> _douglasPeucker(List<Offset> pts, double tolerance) {
  final keep = List<bool>.filled(pts.length, false);
  keep[0] = true;
  keep[pts.length - 1] = true;
  final tol2 = tolerance * tolerance;
  // A stack, not recursion: a route can have thousands of points.
  final stack = <(int, int)>[(0, pts.length - 1)];
  while (stack.isNotEmpty) {
    final (from, to) = stack.removeLast();
    var worst = -1.0;
    var at = -1;
    for (var i = from + 1; i < to; i++) {
      final d = _segmentDistance2(pts[i], pts[from], pts[to]);
      if (d > worst) {
        worst = d;
        at = i;
      }
    }
    if (at != -1 && worst > tol2) {
      keep[at] = true;
      stack.add((from, at));
      stack.add((at, to));
    }
  }
  return [
    for (var i = 0; i < pts.length; i++)
      if (keep[i]) pts[i],
  ];
}

/// [points] thinned to at most [maxPoints] with Douglas-Peucker, which keeps
/// the corners and drops what lies along a straight.
///
/// Returns the line and the tolerance used: no dropped point is further than
/// that from the line returned. The ends are always kept, and so is the far
/// end of a route that goes out and comes back.
({List<Offset> points, double tolerance}) simplifyRoute(List<Offset> points,
    {int maxPoints = 360}) {
  assert(maxPoints >= 2);
  // Repeats add nothing and break the distance maths.
  var pts = <Offset>[];
  for (final p in points) {
    if (pts.isEmpty || pts.last != p) pts.add(p);
  }
  if (pts.length <= maxPoints) return (points: pts, tolerance: 0);

  // Very long lines are first picked evenly down to a size the search below
  // gets through in a few milliseconds.
  const working = 6000;
  var slack = 0.0;
  if (pts.length > working) {
    final step = (pts.length - 1) / (working - 1);
    final picked = <Offset>[
      for (var i = 0; i < working - 1; i++) pts[(i * step).floor()],
      pts.last,
    ];
    // What the picking alone moved the line by: between two picked points
    // the dropped ones are at most this far from the chord.
    var k = 0;
    for (var i = 0; i < pts.length; i++) {
      while (k < working - 2 && ((k + 1) * step).floor() <= i) {
        k++;
      }
      slack = math.max(
          slack, math.sqrt(_segmentDistance2(pts[i], picked[k], picked[k + 1])));
    }
    pts = picked;
  }

  var minX = double.infinity, maxX = -double.infinity;
  var minY = double.infinity, maxY = -double.infinity;
  for (final p in pts) {
    minX = math.min(minX, p.dx);
    maxX = math.max(maxX, p.dx);
    minY = math.min(minY, p.dy);
    maxY = math.max(maxY, p.dy);
  }
  final diagonal = math.sqrt(
      (maxX - minX) * (maxX - minX) + (maxY - minY) * (maxY - minY));

  // The smallest tolerance that fits: a bigger one always keeps fewer points.
  var lo = 0.0;
  var hi = diagonal;
  var best = _douglasPeucker(pts, hi);
  var bestTolerance = hi;
  for (var i = 0; i < 18; i++) {
    final mid = (lo + hi) / 2;
    final tried = _douglasPeucker(pts, mid);
    if (tried.length <= maxPoints) {
      best = tried;
      bestTolerance = mid;
      hi = mid;
    } else {
      lo = mid;
    }
  }
  return (points: best, tolerance: bestTolerance + slack);
}

/// A stop placed on the line.
class RouteFilmPathStop {
  const RouteFilmPathStop(this.name, this.at, this.point);

  final String name;

  /// How far along the route it is, 0 to 1.
  final double at;

  /// The place on the line nearest to it.
  final Offset point;
}

/// The route as the film draws it: projected, thinned, measured.
///
/// Points are Web-Mercator, moved and scaled so the longer side of the
/// route's bounds runs from -0.5 to 0.5. A [RouteFilmCamera] turns them into
/// pixels.
class RouteFilmPath {
  RouteFilmPath._(
      this.points, this._along, this.bounds, this.stops, this.tolerance);

  /// Null when [spec] has no route worth drawing: fewer than two places, or
  /// all of them within a few metres of each other.
  static RouteFilmPath? of(RouteFilmSpec spec, {int maxPoints = 360}) {
    final route = spec.route;
    if (route.length < 2 || _lengthKm(route) < _minRouteKm) return null;

    final raw = [for (final p in route) routeFilmMercator(p)];
    var minX = double.infinity, maxX = -double.infinity;
    var minY = double.infinity, maxY = -double.infinity;
    for (final p in raw) {
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    final extent = math.max(maxX - minX, maxY - minY);
    if (extent <= 0) return null;
    final centre = Offset((minX + maxX) / 2, (minY + maxY) / 2);
    Offset place(Offset p) => (p - centre) / extent;

    final thinned =
        simplifyRoute([for (final p in raw) place(p)], maxPoints: maxPoints);
    final points = thinned.points;
    if (points.length < 2) return null;

    final along = <double>[0];
    for (var i = 1; i < points.length; i++) {
      along.add(along.last + (points[i] - points[i - 1]).distance);
    }
    if (along.last <= 0) return null;

    final bounds = Rect.fromLTRB(
      (minX - centre.dx) / extent,
      (minY - centre.dy) / extent,
      (maxX - centre.dx) / extent,
      (maxY - centre.dy) / extent,
    );

    final bare = RouteFilmPath._(List.unmodifiable(points), along, bounds,
        const [], thinned.tolerance);
    return RouteFilmPath._(bare.points, along, bounds,
        bare._placeStops(spec.stops, place), thinned.tolerance);
  }

  final List<Offset> points;
  final List<double> _along;

  /// The box the route fills.
  final Rect bounds;

  /// The stops the film names, in riding order.
  final List<RouteFilmPathStop> stops;

  /// The most the thinning moved the line, in this path's own units.
  final double tolerance;

  double get length => _along.last;
  Offset get start => points.first;
  Offset get end => points.last;

  /// True when the ride ends where it began, near enough that the two pins
  /// would sit on top of each other.
  bool get closes => (end - start).distance < 0.035;

  /// Where the route is once [progress] of it, 0 to 1, has been ridden.
  Offset pointAt(double progress) {
    final target = progress.clamp(0.0, 1.0) * length;
    final i = _segmentAt(target);
    final span = _along[i + 1] - _along[i];
    final t = span <= 0 ? 0.0 : (target - _along[i]) / span;
    return Offset.lerp(points[i], points[i + 1], t)!;
  }

  /// [pointAt], smoothed over a short stretch either side so a camera
  /// following it does not jerk at each corner.
  Offset smoothPointAt(double progress, {double window = 0.05}) {
    var sum = Offset.zero;
    const taps = 5;
    for (var i = 0; i < taps; i++) {
      sum += pointAt(progress + (i / (taps - 1) - 0.5) * window);
    }
    return sum / taps.toDouble();
  }

  /// How far along the line point [i] of [points] is, 0 to 1.
  double fractionAt(int i) => _along[i] / length;

  static const int _trackSamples = 240;

  // Worked out once, the first time a camera asks.
  late final List<Offset> _focusTrack = _buildFocusTrack();
  late final List<double> _breathTrack = _buildBreathTrack();

  /// Where a camera following the head looks once [progress] of the route is
  /// ridden: a little ahead of the head, in the direction of travel, and
  /// smoothed so it glides round corners instead of turning with each one.
  Offset focusAt(double progress) {
    final x = progress.clamp(0.0, 1.0) * _trackSamples;
    final i = math.min(x.floor(), _trackSamples - 1);
    return Offset.lerp(_focusTrack[i], _focusTrack[i + 1], x - i)!;
  }

  /// How a following camera breathes at [progress]: a little wider than 1 on
  /// a long straight, a little closer through bends and as a stop goes by.
  double breathAt(double progress) {
    final x = progress.clamp(0.0, 1.0) * _trackSamples;
    final i = math.min(x.floor(), _trackSamples - 1);
    final f = x - i;
    return _breathTrack[i] + (_breathTrack[i + 1] - _breathTrack[i]) * f;
  }

  List<Offset> _buildFocusTrack() {
    // The look-ahead is a distance on the canvas, not a share of the ride,
    // so a long winding route is led by no more than a short straight one.
    final ahead = math.min(0.25, 0.11 / length);
    final behind = math.min(0.08, 0.03 / length);
    const taps = 9;
    var track = <Offset>[
      for (var i = 0; i <= _trackSamples; i++)
        () {
          final p = i / _trackSamples;
          var sum = Offset.zero;
          for (var j = 0; j < taps; j++) {
            sum += pointAt(p - behind + (ahead + behind) * j / (taps - 1));
          }
          return sum / taps.toDouble();
        }(),
    ];
    for (var pass = 0; pass < 3; pass++) {
      track = [
        track.first,
        for (var i = 1; i < track.length - 1; i++)
          (track[i - 1] + track[i] * 2 + track[i + 1]) / 4,
        track.last,
      ];
    }
    return track;
  }

  List<double> _buildBreathTrack() {
    final reach = math.min(0.2, 0.09 / length);
    var track = <double>[
      for (var i = 0; i <= _trackSamples; i++)
        () {
          final p = i / _trackSamples;
          final a = math.max(0.0, p - reach);
          final b = math.min(1.0, p + reach);
          final arc = (b - a) * length;
          final chord = (pointAt(b) - pointAt(a)).distance;
          // 1 on a ruler-straight stretch, less the more it winds.
          final straight = arc <= 0 ? 1.0 : (chord / arc).clamp(0.0, 1.0);
          final s = ((straight - 0.55) / 0.40).clamp(0.0, 1.0);
          var breath = 1.07 - 0.15 * s * s * (3 - 2 * s);
          for (final stop in stops) {
            final x = (p - stop.at) / 0.045;
            breath *= 1 + 0.12 * math.exp(-x * x);
          }
          return breath;
        }(),
    ];
    // Breathing is slow. Averaged three times over a fifteenth of the ride,
    // the camera takes a good half second over any change, however sharply
    // the road turns.
    const radius = 8;
    for (var pass = 0; pass < 3; pass++) {
      track = [
        for (var i = 0; i < track.length; i++)
          () {
            var sum = 0.0;
            for (var j = i - radius; j <= i + radius; j++) {
              sum += track[j.clamp(0, track.length - 1)];
            }
            return sum / (radius * 2 + 1);
          }(),
      ];
    }
    return track;
  }

  /// The line from [from] to [to], both 0 to 1, ends included.
  List<Offset> between(double from, double to) {
    final a = from.clamp(0.0, 1.0);
    final b = to.clamp(0.0, 1.0);
    if (b <= a) return [pointAt(a)];
    final lo = a * length;
    final hi = b * length;
    final first = _segmentAt(lo);
    final last = _segmentAt(hi);
    return [
      pointAt(a),
      for (var i = first + 1; i <= last; i++)
        if (_along[i] > lo && _along[i] < hi) points[i],
      pointAt(b),
    ];
  }

  /// The line from the start as far as [progress].
  List<Offset> upTo(double progress) => between(0, progress);

  // The index of the segment holding [target], a distance along the line.
  int _segmentAt(double target) {
    var lo = 0;
    var hi = points.length - 2;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_along[mid + 1] < target) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  List<RouteFilmPathStop> _placeStops(
      List<RouteFilmStop> stops, Offset Function(Offset) place) {
    final found = <RouteFilmPathStop>[];
    // Each stop is looked for after the one before it. A route that goes out
    // and comes back passes the same road twice, and the nearest stretch
    // overall may be the wrong leg.
    var after = 0.0;
    for (final stop in stops) {
      final name = stop.name.trim();
      if (name.isEmpty) continue;
      final p = place(routeFilmMercator(stop.point));
      // Every stretch of the line still ahead, with how near it comes.
      final near = <({double d, double along, Offset point})>[];
      var best = double.infinity;
      for (var i = 1; i < points.length; i++) {
        if (_along[i] < after) continue;
        final a = points[i - 1];
        final b = points[i];
        final dx = b.dx - a.dx, dy = b.dy - a.dy;
        final len2 = dx * dx + dy * dy;
        var t =
            len2 == 0 ? 0.0 : ((p.dx - a.dx) * dx + (p.dy - a.dy) * dy) / len2;
        t = t < 0 ? 0 : (t > 1 ? 1 : t);
        var along = _along[i - 1] + t * (_along[i] - _along[i - 1]);
        if (along < after) {
          along = after;
          final span = _along[i] - _along[i - 1];
          t = span <= 0 ? 0 : (after - _along[i - 1]) / span;
        }
        final q = Offset(a.dx + t * dx, a.dy + t * dy);
        final d = (q - p).distance;
        near.add((d: d, along: along, point: q));
        if (d < best) best = d;
      }
      if (near.isEmpty) continue;
      // The first stretch that comes about as near as any: where the road is
      // ridden twice, the earlier pass is the one meant.
      final hit = near.firstWhere((n) => n.d <= best + 0.01);
      final bestAlong = hit.along;
      final bestPoint = hit.point;
      // A stop nowhere near the line was entered wrongly; leave it out
      // rather than pin it somewhere it is not.
      if (best > 0.12) continue;
      final at = bestAlong / length;
      // Too close to an end, or to the stop before, and the names overlap.
      if (at < 0.06 || at > 0.94) continue;
      if (found.isNotEmpty && at - found.last.at < 0.08) continue;
      found.add(RouteFilmPathStop(name, at, bestPoint));
      after = bestAlong;
    }
    if (found.length <= routeFilmMaxStops) return List.unmodifiable(found);
    // More than fit: keep an even spread of them.
    final step = (found.length - 1) / (routeFilmMaxStops - 1);
    return List.unmodifiable([
      for (var i = 0; i < routeFilmMaxStops; i++) found[(i * step).round()],
    ]);
  }
}

// ── Layout ──────────────────────────────────────────────────────────────────

/// Where things sit in a frame of a given size. Every measure is a share of
/// the frame, so 1080 x 1920, 720 x 1280 and the small preview all agree.
class RouteFilmLayout {
  RouteFilmLayout(this.size) : assert(!size.isEmpty);

  /// Instagram lays its own controls over the top and bottom of a story.
  /// Nothing the film says may sit in these bands.
  static const double storySafeTop = 0.14;
  static const double storySafeBottom = 0.18;

  /// The margin on every other edge, and on all four of a square post.
  static const double margin = 0.07;

  final Size size;

  double get w => size.width;
  double get h => size.height;

  /// Tall enough to be a story.
  bool get tall => h > w * 1.2;

  /// What text and strokes are sized by: a share of the frame's width.
  double px(double share) => w * share;

  /// Where words may go.
  Rect get safe => tall
      ? Rect.fromLTRB(w * margin, h * storySafeTop, w * (1 - margin),
          h * (1 - storySafeBottom))
      : Rect.fromLTRB(
          w * margin, h * margin, w * (1 - margin), h * (1 - margin));

  /// The band the ride's name and date sit in once the route is drawing.
  Rect get header {
    final s = safe;
    return Rect.fromLTRB(
        s.left, s.top, s.right, s.top + h * (tall ? 0.10 : 0.16));
  }

  /// The band the distance and the numbers sit in.
  Rect get footer {
    final s = safe;
    return Rect.fromLTRB(
        s.left, s.bottom - h * (tall ? 0.105 : 0.16), s.right, s.bottom);
  }

  /// The box the whole route is fitted to once it is drawn.
  Rect get routeBox {
    final gap = h * (tall ? 0.04 : 0.045);
    final inset = w * (tall ? 0.13 : 0.16);
    return Rect.fromLTRB(
        inset, header.bottom + gap, w - inset, footer.top - gap);
  }

  /// Where a photo card sits: 4:5 in a story, 4:3 in a square post.
  Rect get photoBox {
    final top = header.bottom + h * 0.012;
    final bottom = footer.top - h * 0.012;
    final ratio = tall ? 4 / 5 : 4 / 3;
    var height = bottom - top;
    var width = height * ratio;
    final maxWidth = w * 0.80;
    if (width > maxWidth) {
      width = maxWidth;
      height = width / ratio;
    }
    return Rect.fromCenter(
        center: Offset(w / 2, (top + bottom) / 2),
        width: width,
        height: height);
  }

  /// The lime bar the route folds into at the end, above the Flettra name.
  Rect get markBar => Rect.fromCenter(
      center: wordmarkCentre - Offset(0, px(0.105)),
      width: px(0.15),
      height: px(0.013));

  /// The middle of the Flettra name at the end.
  Offset get wordmarkCentre => Offset(w / 2, h * 0.5);

  /// The middle of the line under it.
  Offset get brandLineCentre => wordmarkCentre + Offset(0, px(0.098));

  /// The top of the large opening title.
  double get titleCardTop => h * (tall ? 0.30 : 0.26);
}

/// Turns the route's own units into pixels: `pixel = point * scale + offset`.
class RouteFilmCamera {
  const RouteFilmCamera(this.scale, this.offset);

  /// The camera that fits [bounds] inside [box], centred, shape kept.
  factory RouteFilmCamera.fit(Rect bounds, Rect box) {
    final bw = bounds.width, bh = bounds.height;
    double scale;
    if (bw <= 0 && bh <= 0) {
      scale = 1;
    } else if (bw <= 0) {
      scale = box.height / bh;
    } else if (bh <= 0) {
      scale = box.width / bw;
    } else {
      scale = math.min(box.width / bw, box.height / bh);
    }
    return RouteFilmCamera(scale, box.center - bounds.center * scale);
  }

  final double scale;
  final Offset offset;

  Offset toScreen(Offset point) => point * scale + offset;

  static RouteFilmCamera lerp(
          RouteFilmCamera a, RouteFilmCamera b, double t) =>
      RouteFilmCamera(a.scale + (b.scale - a.scale) * t,
          Offset.lerp(a.offset, b.offset, t)!);

  /// The camera for [frame].
  ///
  /// At rest it is the whole route fitted to its box. Following, it is
  /// closer, with the point a little ahead of the head in the middle of the
  /// box, breathing as [RouteFilmPath.breathAt] says. In between it is a
  /// blend of the two, so pushing in and pulling back are each one move.
  static RouteFilmCamera at(
      RouteFilmPath path, RouteFilmLayout layout, RouteFilmFrame frame) {
    final box = layout.routeBox;
    final fit = RouteFilmCamera.fit(path.bounds, box);
    final follow = frame.follow;
    if (follow <= 0) return fit;
    final focus = path.focusAt(frame.focus);
    final close = RouteFilmTimeline.zoomFollow * path.breathAt(frame.focus);
    final scale = fit.scale * (1 + (close - 1) * follow);
    final target = Offset.lerp(fit.toScreen(focus), box.center, follow)!;
    return RouteFilmCamera(scale, target - focus * scale);
  }
}

// ── Timeline ────────────────────────────────────────────────────────────────

/// The film's beats, in order: the title, the ride, the reveal of the whole
/// route with its numbers, the photos, the Flettra ending.
enum RouteFilmScene { title, draw, settle, photos, outro }

/// One photo card at one moment.
class RouteFilmPhotoState {
  const RouteFilmPhotoState(this.index, this.opacity, this.drift, this.settle);

  /// Which photo, counting from 0.
  final int index;

  /// 0 hidden, 1 fully shown.
  final double opacity;

  /// 0 as it comes in, 1 as it leaves: how far its slow drift has run.
  final double drift;

  /// 0 as it lands, tilted; 1 once it has come to rest, straight.
  final double settle;
}

/// Everything the painter needs for one moment of the film. Every value is a
/// plain number, most of them 0 to 1, and depends on nothing but `t`: the
/// preview and the finished video ask for the same frames and get the same
/// answers.
class RouteFilmFrame {
  const RouteFilmFrame({
    required this.t,
    required this.seconds,
    required this.index,
    required this.scene,
    required this.titleReveal,
    required this.titleCard,
    required this.titleDate,
    required this.dock,
    required this.header,
    required this.chrome,
    required this.ghost,
    required this.routeProgress,
    required this.head,
    required this.zoom,
    required this.follow,
    required this.focus,
    required this.startPin,
    required this.startDrop,
    required this.startBurst,
    required this.startLabel,
    required this.endPin,
    required this.endLabel,
    required this.endPulse,
    required this.stops,
    required this.stopPulses,
    required this.labels,
    required this.footer,
    required this.counter,
    required this.stats,
    required this.statsClock,
    required this.timeRoll,
    required this.routeDim,
    required this.photos,
    required this.collapse,
    required this.wordmark,
    required this.brandLine,
  });

  final double t;
  final double seconds;

  /// Which frame of the finished film this is, counting from 0. The grain is
  /// seeded with it, so a frame looks the same in the preview and the video.
  final int index;

  final RouteFilmScene scene;

  /// How far the opening title's reveal has run: its lines slide up out of
  /// a mask one after another as this goes 0 to 1.
  final double titleReveal;

  /// How visible the large opening title is.
  final double titleCard;

  /// How visible the date under it is.
  final double titleDate;

  /// 0 while the title is large, 1 once it has lifted away to the top corner.
  final double dock;

  /// How visible the small title in the top corner is. It comes in as the
  /// large one goes, never both at full strength.
  final double header;

  /// How visible the words around the route are; they leave for the ending.
  final double chrome;

  /// How visible the faint line of the whole route is.
  final double ghost;

  /// How much of the route is drawn.
  final double routeProgress;

  /// How bright the moving head and the trail of light behind it are.
  final double head;

  /// How close the camera is, before it breathes: 1 shows the whole route,
  /// [RouteFilmTimeline.zoomFollow] is as close as it follows.
  final double zoom;

  /// 1 while the camera follows the head, 0 while it rests on the whole
  /// route; in between as it pushes in and pulls back.
  final double follow;

  /// The part of the route the camera looks at.
  final double focus;

  /// How big the start dot is; it overshoots 1 a touch as it lands.
  final double startPin;

  /// 1 while the start dot is still up in the air, 0 once it has landed.
  final double startDrop;

  /// The soft ring that spreads from where the start dot lands: 0 to 1.
  final double startBurst;
  final double startLabel;

  /// How big the end dot is.
  final double endPin;
  final double endLabel;

  /// The burst that spreads from the end as the route arrives: 0 to 1.
  final double endPulse;

  /// One value per stop the path names: 0 before the head reaches it, 1 once
  /// its name has sprung out.
  final List<double> stops;

  /// One value per stop: the ring that spreads from it as the head goes by,
  /// 0 to 1.
  final List<double> stopPulses;

  /// How visible every place name is; they go when the photos come.
  final double labels;

  /// How visible the distance block is.
  final double footer;

  /// How much of the distance the counter has reached.
  final double counter;

  /// How visible the first of the numbers under the distance is.
  final double stats;

  /// Seconds since the numbers began to arrive, in 12-second-film seconds;
  /// negative before. Each number after the first follows a beat behind:
  /// see [statsItem].
  final double statsClock;

  /// How far the time on the road has counted up: 0 to 1.
  final double timeRoll;

  /// How far the route is dimmed behind the photos.
  final double routeDim;

  /// The photo cards on screen now: none, one, or two while they cross.
  final List<RouteFilmPhotoState> photos;

  /// 0 the route at full size, 1 folded into the lime bar of the Flettra
  /// mark.
  final double collapse;

  /// How far the Flettra name's reveal has run, and how visible the line
  /// under it is.
  final double wordmark;
  final double brandLine;

  /// How visible number [i] under the distance is: they resolve one by one.
  double statsItem(int i) =>
      routeFilmEaseOut((statsClock - RouteFilmTimeline.statsStagger * i) / 0.42);

  /// Every number in the frame, in a fixed order: two frames are the same
  /// frame exactly when these are equal.
  List<double> get values => [
        t, seconds, index.toDouble(), scene.index.toDouble(), titleReveal,
        titleCard, titleDate, dock, header, chrome, ghost, routeProgress,
        head, zoom, follow, focus, startPin, startDrop, startBurst,
        startLabel, endPin, endLabel, endPulse, ...stops, ...stopPulses,
        labels, footer, counter, stats, statsClock, timeRoll, routeDim,
        for (final p in photos) ...[
          p.index.toDouble(), p.opacity, p.drift, p.settle,
        ],
        collapse, wordmark, brandLine,
      ];
}

double _unit(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

/// Slow at both ends.
double routeFilmEaseInOut(double u) {
  final x = _unit(u);
  return x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2;
}

/// Fast, then settling.
double routeFilmEaseOut(double u) {
  final x = 1 - _unit(u);
  return 1 - x * x * x;
}

/// Slow at both ends and never hurried in between: for the camera, whose
/// moves should feel like one push of a hand.
double routeFilmGlide(double u) {
  final x = _unit(u);
  return x * x * x * (x * (x * 6 - 15) + 10);
}

/// Faster still off the mark, with a long soft landing: for words sliding
/// into place.
double routeFilmEaseOutQuart(double u) {
  final x = 1 - _unit(u);
  return 1 - x * x * x * x;
}

/// Gathering speed: for things leaving.
double routeFilmEaseIn(double u) {
  final x = _unit(u);
  return x * x * x;
}

/// Settling a little past the mark and back: a soft spring, about a twentieth
/// over at its most.
double routeFilmPop(double u) {
  if (u <= 0) return 0;
  if (u >= 1) return 1;
  final x = u - 1;
  const c = 1.2;
  return 1 + (c + 1) * x * x * x + c * x * x;
}

/// When things happen in a film of a given length.
///
/// Five beats, back to back, written here for a 12 second film with two
/// photos; a 15 second film is the same film stretched:
///
///  * **title**, 0 to 1.4 s: the whole route, faint and wide; the ride's name
///    finishes sliding up out of a mask, already readable on the first frame
///    so that frame works as the film's picture; the camera starts to push
///    in on the start, where the start dot drops.
///  * **draw**, 1.4 to 7.1 s: the ride. The camera follows the bright head
///    along the route, looking a little ahead of it; each stop rings and
///    names itself as the head goes by; the distance counts up.
///  * **settle**, 7.1 to 8.5 s: the reveal. The route arrives, and the camera
///    pulls back in one move to the whole of it while the numbers resolve
///    one by one.
///  * **photos**, 8.5 to 10.5 s: each photo lands as a card and dissolves
///    into the next.
///  * **outro**, 10.5 to 12 s: the route folds into the lime bar of the
///    Flettra mark; the name and its line come in and hold.
///
/// Each photo adds 0.6 s to the photos and takes it from the ride. With no
/// photos their time goes back to the ride and the reveal. The same `t`
/// always gives the same frame.
class RouteFilmTimeline {
  RouteFilmTimeline({
    required this.seconds,
    this.photoCount = 0,
    List<double> stopAts = const [],
  })  : assert(seconds > 0),
        assert(photoCount >= 0) {
    final k = scale;
    final photos = photoCount == 0 ? 0.0 : (0.8 + 0.6 * photoCount) * k;
    final settle = (photoCount == 0 ? 2.2 : 1.4) * k;
    const title = 1.4;
    const outro = 1.5;
    final draw = seconds - title * k - outro * k - photos - settle;
    titleEnd = title * k;
    drawEnd = titleEnd + draw;
    settleEnd = drawEnd + settle;
    photosEnd = settleEnd + photos;
    stopTimes = List.unmodifiable([
      for (final at in stopAts) titleEnd + _inverseDrawEase(at) * draw,
    ]);
  }

  /// How far into their entrance the title and the faint route already are
  /// on the first frame, in 12-second-film seconds. Apps take that frame as
  /// the film's picture, so it is a poster rather than an empty dark frame;
  /// the rest of the film keeps its time.
  static const double openingLead = 0.50;

  /// How close the camera follows the head: this many times closer than the
  /// whole route fitted to the frame.
  static const double zoomFollow = 2.2;

  /// The beat between one number under the distance and the next, in
  /// 12-second-film seconds.
  static const double statsStagger = 0.17;

  final double seconds;
  final int photoCount;

  /// Scene boundaries, in seconds from the start.
  late final double titleEnd;
  late final double drawEnd;
  late final double settleEnd;
  late final double photosEnd;

  /// When the head reaches each stop, in seconds.
  late final List<double> stopTimes;

  /// Every timing below was tuned for 12 seconds and stretches with the film.
  double get scale => seconds / 12;

  /// How many frames the film has at [routeFilmFps].
  int get frameCount => (seconds * routeFilmFps).round();

  /// The `t` of frame [index]: the first is 0, the last is 1.
  double tOfFrame(int index) =>
      frameCount <= 1 ? 0 : (index / (frameCount - 1)).clamp(0.0, 1.0);

  /// The frame `t` falls in.
  int frameOf(double t) =>
      frameCount <= 1 ? 0 : (_unit(t) * (frameCount - 1)).round();

  /// A moment that shows the film at its best: the whole route, at rest,
  /// every number out. The preview waits here under reduced motion.
  double get posterT => (drawEnd + (settleEnd - drawEnd) * 0.88) / seconds;

  /// How much of the route is drawn [u] of the way through the draw scene.
  /// Eased, so the head sets off and arrives gently, and always moving on.
  static double drawEase(double u) {
    final x = _unit(u);
    return 0.3 * x + 0.7 * routeFilmEaseInOut(x);
  }

  static double _inverseDrawEase(double progress) {
    final p = _unit(progress);
    var lo = 0.0, hi = 1.0;
    for (var i = 0; i < 40; i++) {
      final mid = (lo + hi) / 2;
      if (drawEase(mid) < p) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return (lo + hi) / 2;
  }

  RouteFilmScene sceneAt(double sec) {
    if (sec < titleEnd) return RouteFilmScene.title;
    if (sec < drawEnd) return RouteFilmScene.draw;
    if (sec < settleEnd) return RouteFilmScene.settle;
    if (sec < photosEnd) return RouteFilmScene.photos;
    return RouteFilmScene.outro;
  }

  /// The frame at [t], 0 at the start of the film and 1 at its end.
  RouteFilmFrame at(double t) {
    final clamped = t.isNaN ? 0.0 : _unit(t);
    final sec = clamped * seconds;
    final k = scale;
    // 0 before [from] seconds, 1 once [length] more have passed; [length] is
    // in 12-second-film seconds and stretches with the film.
    double ramp(double from, double length) =>
        _unit((sec - from) / (length * k));

    // The title: already partway in on the first frame (see [openingLead]),
    // lifting away over the last 0.4 s of its beat.
    final dock = routeFilmEaseInOut(ramp(titleEnd - 0.40 * k, 0.45));

    final u = _unit((sec - titleEnd) / (drawEnd - titleEnd));
    final progress = drawEase(u);

    // The camera: wide for a beat, in on the start, with the head, and back
    // out to the whole route in one move as it arrives.
    final push = routeFilmGlide(ramp(0.50 * k, 1.15));
    final pull = routeFilmGlide(ramp(drawEnd - 0.50 * k, 1.30));
    final follow = push * (1 - pull);

    final hasPhotos = photoCount > 0;
    final dimIn =
        hasPhotos ? routeFilmEaseInOut(ramp(settleEnd - 0.10 * k, 0.40)) : 0.0;
    final dimOut =
        hasPhotos ? routeFilmEaseInOut(ramp(photosEnd - 0.05 * k, 0.40)) : 0.0;

    final photos = <RouteFilmPhotoState>[];
    if (hasPhotos) {
      final slot = (photosEnd - settleEnd) / photoCount;
      const fade = 0.30;
      for (var i = 0; i < photoCount; i++) {
        final from = settleEnd + i * slot;
        final opacity = routeFilmEaseInOut(ramp(from, fade)) *
            (1 - routeFilmEaseInOut(ramp(from + slot, fade)));
        if (opacity <= 0) continue;
        photos.add(RouteFilmPhotoState(
          i,
          opacity,
          _unit((sec - from) / (slot + fade * k)),
          routeFilmEaseOut(ramp(from, 0.60)),
        ));
      }
    }

    final statsClock = (sec - (drawEnd + 0.25 * k)) / k;

    return RouteFilmFrame(
      t: clamped,
      seconds: sec,
      index: frameOf(clamped),
      scene: sceneAt(sec),
      titleReveal: ramp((0.10 - openingLead) * k, 0.75),
      titleCard:
          routeFilmEaseOut(ramp((0.10 - openingLead) * k, 0.40)) * (1 - dock),
      titleDate:
          routeFilmEaseOut(ramp((0.45 - openingLead) * k, 0.45)) * (1 - dock),
      dock: dock,
      header: routeFilmEaseOut(ramp(titleEnd - 0.05 * k, 0.45)),
      chrome: 1 - routeFilmEaseInOut(ramp(photosEnd, 0.35)),
      ghost: routeFilmEaseOut(ramp((0.05 - openingLead) * k, 0.70)),
      routeProgress: progress,
      head: routeFilmEaseOut(ramp(titleEnd - 0.15 * k, 0.25)) *
          (1 - routeFilmEaseOut(ramp(drawEnd + 0.10 * k, 0.50))),
      zoom: 1 + (zoomFollow - 1) * follow,
      follow: follow,
      focus: progress,
      startPin: routeFilmPop(ramp(0.72 * k, 0.42)),
      startDrop: 1 - routeFilmEaseOut(ramp(0.72 * k, 0.34)),
      startBurst: ramp(1.00 * k, 0.75),
      startLabel: ramp(1.05 * k, 0.40),
      endPin: routeFilmPop(ramp(drawEnd - 0.04 * k, 0.42)),
      endLabel: ramp(drawEnd + 0.08 * k, 0.40),
      endPulse: ramp(drawEnd, 1.10),
      stops: [for (final at in stopTimes) ramp(at, 0.36)],
      stopPulses: [for (final at in stopTimes) ramp(at, 0.85)],
      labels: (1 - dimIn) * (1 - routeFilmEaseOut(ramp(photosEnd, 0.30))),
      footer: routeFilmEaseOut(ramp(titleEnd - 0.10 * k, 0.50)),
      counter: progress,
      stats: routeFilmEaseOut(statsClock / 0.42),
      statsClock: statsClock,
      timeRoll: routeFilmEaseOutQuart(statsClock / 0.85),
      routeDim: dimIn * (1 - dimOut),
      photos: photos,
      collapse: routeFilmEaseInOut(
          ramp(photosEnd + (hasPhotos ? 0.10 : 0.0) * k, 0.70)),
      wordmark: ramp(photosEnd + 0.50 * k, 0.55),
      brandLine: routeFilmEaseOut(ramp(photosEnd + 0.75 * k, 0.35)),
    );
  }
}

/// A spec made ready to draw: its path and its timeline, worked out once.
class RouteFilmScript {
  RouteFilmScript._(this.spec, this.path, this.timeline);

  /// Null when [spec] has no route worth drawing.
  static RouteFilmScript? of(RouteFilmSpec spec) {
    final path = RouteFilmPath.of(spec);
    if (path == null) return null;
    return RouteFilmScript._(
      spec,
      path,
      RouteFilmTimeline(
        seconds: spec.length.seconds.toDouble(),
        photoCount: spec.photoCount,
        stopAts: [for (final s in path.stops) s.at],
      ),
    );
  }

  final RouteFilmSpec spec;
  final RouteFilmPath path;
  final RouteFilmTimeline timeline;
}

/// A ride that shows the film off, for previews and tests: Bengaluru to
/// Madikeri by way of Mysuru, on roughly the real road.
RouteFilmSpec routeFilmSampleSpec({
  int photoCount = 0,
  RouteFilmAspect aspect = RouteFilmAspect.story,
  RouteFilmLength length = RouteFilmLength.short,
}) {
  const towns = <RoutePoint>[
    (lat: 12.9716, lng: 77.5946), // Bengaluru
    (lat: 12.9080, lng: 77.4870),
    (lat: 12.7850, lng: 77.3800), // Bidadi
    (lat: 12.7209, lng: 77.2810), // Ramanagara
    (lat: 12.6510, lng: 77.2070), // Channapatna
    (lat: 12.5850, lng: 77.0450), // Maddur
    (lat: 12.5223, lng: 76.8970), // Mandya
    (lat: 12.4230, lng: 76.6930), // Srirangapatna
    (lat: 12.2958, lng: 76.6394), // Mysuru
    (lat: 12.3050, lng: 76.4500),
    (lat: 12.3060, lng: 76.2880), // Hunsur
    (lat: 12.4040, lng: 76.0800), // Periyapatna
    (lat: 12.4540, lng: 75.9650), // Kushalnagar
    (lat: 12.4350, lng: 75.8500),
    (lat: 12.4244, lng: 75.7382), // Madikeri
  ];
  // The towns joined with a little wander between them, so the line has the
  // feel of a road rather than of a ruler.
  final route = <RoutePoint>[towns.first];
  for (var i = 1; i < towns.length; i++) {
    final a = towns[i - 1], b = towns[i];
    const steps = 14;
    for (var s = 1; s <= steps; s++) {
      final t = s / steps;
      final wobble =
          math.sin(t * math.pi) * math.sin(i * 2.4 + t * 5.0) * 0.007;
      route.add((
        lat: a.lat + (b.lat - a.lat) * t + wobble,
        lng: a.lng + (b.lng - a.lng) * t - wobble * 0.6,
      ));
    }
  }
  return RouteFilmSpec(
    title: 'Coorg coffee run',
    dateLine: '14 Dec 2026',
    distanceKm: 265,
    durationLine: '6 h 10 min',
    durationMinutes: 370,
    riders: 4,
    route: route,
    startName: 'Bengaluru',
    endName: 'Madikeri',
    stops: const [
      RouteFilmStop('Ramanagara', (lat: 12.7209, lng: 77.2810)),
      RouteFilmStop('Mysuru', (lat: 12.2958, lng: 76.6394)),
      RouteFilmStop('Kushalnagar', (lat: 12.4540, lng: 75.9650)),
    ],
    photoCount: photoCount,
    aspect: aspect,
    length: length,
  );
}
