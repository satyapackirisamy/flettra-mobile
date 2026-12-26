import 'live_route.dart';

/// Who has dropped back from the group, worked out from where everyone last
/// was. No Flutter here, so the maths is unit tested.

/// One rider's position at a moment, on the phone's own clock.
typedef RiderFix = ({String userId, double lat, double lng, DateTime at});

/// A rider at least [kmBehind] behind the rest.
typedef LaggingRider = ({String userId, double kmBehind});

/// How far back counts as fallen behind.
const double laggingThresholdKm = 5;

/// A position older than this says nothing about where someone is now.
const Duration laggingMaxAge = Duration(minutes: 10);

/// A rider farther than this from the route is not measured along it.
const double laggingOffRouteKm = 1;

/// Riders at least [thresholdKm] behind the others.
///
/// With a [route], each rider's progress along it is compared with the median
/// progress of everyone else. Without one, a rider is behind when they are at
/// least [thresholdKm] from the others' centroid *and* at least [thresholdKm]
/// farther from the [destination] than the others' median rider; without a
/// destination nobody can be called behind, so the answer is empty.
///
/// With an even number of others the median is the lower of the middle two,
/// the one less far along. A plain average of the two let one rider far out
/// in front make the whole group behind them look "fallen behind".
///
/// Positions older than [maxAge] are left out, and so is any group with fewer
/// than two riders left. Only each rider's newest fix in [fixes] counts.
///
/// With a route, a rider more than [offRouteKm] off it is left out: where
/// they are along it means nothing. [progress] carries each rider's progress
/// from one call to the next, so that on a route that comes back on itself
/// a rider is placed on the stretch after where they were, not the nearest
/// one overall; the call updates it.
List<LaggingRider> laggingRiders({
  required Iterable<RiderFix> fixes,
  required DateTime now,
  RouteLine? route,
  ({double lat, double lng})? destination,
  double thresholdKm = laggingThresholdKm,
  Duration maxAge = laggingMaxAge,
  double offRouteKm = laggingOffRouteKm,
  Map<String, double>? progress,
}) {
  final latest = <String, RiderFix>{};
  for (final f in fixes) {
    if (now.difference(f.at) > maxAge) continue;
    final known = latest[f.userId];
    if (known == null || f.at.isAfter(known.at)) latest[f.userId] = f;
  }
  if (latest.length < 2) return const [];
  var riders = latest.values.toList();
  final out = <LaggingRider>[];

  if (route != null) {
    final along = <String, double>{};
    for (final r in riders) {
      final at = route.locate(r.lat, r.lng, afterKm: progress?[r.userId]);
      if (at.offKm > offRouteKm) continue;
      along[r.userId] = at.alongKm;
      progress?[r.userId] = at.alongKm;
    }
    riders = [for (final r in riders) if (along.containsKey(r.userId)) r];
    if (riders.length < 2) return const [];
    for (final r in riders) {
      final others = [
        for (final o in riders)
          if (o.userId != r.userId) along[o.userId]!,
      ];
      final behind = _lowerMedian(others) - along[r.userId]!;
      if (behind >= thresholdKm) out.add((userId: r.userId, kmBehind: behind));
    }
  } else {
    final dest = destination;
    if (dest == null) return const [];
    for (final r in riders) {
      final others = [
        for (final o in riders)
          if (o.userId != r.userId) o,
      ];
      final cLat = others.map((o) => o.lat).reduce((a, b) => a + b) / others.length;
      final cLng = others.map((o) => o.lng).reduce((a, b) => a + b) / others.length;
      final apart = kmBetweenPoints(r.lat, r.lng, cLat, cLng);
      if (apart < thresholdKm) continue;
      // Progress as nearness to the end: the larger, the further along.
      double along(RiderFix f) => -kmBetweenPoints(f.lat, f.lng, dest.lat, dest.lng);
      final behind = _lowerMedian([for (final o in others) along(o)]) - along(r);
      if (behind >= thresholdKm) out.add((userId: r.userId, kmBehind: behind));
    }
  }
  out.sort((a, b) => b.kmBehind.compareTo(a.kmBehind));
  return out;
}

/// The middle value; of an even count, the lower of the middle two.
double _lowerMedian(List<double> values) {
  final sorted = [...values]..sort();
  return sorted[(sorted.length - 1) ~/ 2];
}

/// How long the newest fix in [history] has stayed within [radiusMeters] of
/// where the rider is now: the time back to the oldest fix in an unbroken run
/// of nearby ones. Zero with fewer than two fixes.
///
/// [history] is one rider's fixes, oldest first.
Duration stillFor(List<RiderFix> history, {double radiusMeters = 100}) {
  if (history.length < 2) return Duration.zero;
  final now = history.last;
  var since = now.at;
  for (var i = history.length - 2; i >= 0; i--) {
    final f = history[i];
    if (kmBetweenPoints(f.lat, f.lng, now.lat, now.lng) * 1000 > radiusMeters) break;
    since = f.at;
  }
  return now.at.difference(since);
}

/// Stopped long enough to mention.
const Duration notMovingAfter = Duration(minutes: 5);
