import 'lagging_riders.dart';
import 'live_route.dart';

/// What the lock-screen ride tracker shows, worked out from plain values.
/// No Flutter here, so all of it is unit tested.

/// One of my own positions with when it was read.
typedef TrackFix = ({double lat, double lng, DateTime at});

/// The lock-screen tracker's content, as it goes to the phone.
class RideTrackerState {
  const RideTrackerState({
    required this.title,
    required this.riders,
    required this.distance,
    required this.target,
    this.time,
    this.progress,
    this.warning,
    this.staleAfterSeconds = defaultStaleAfterSeconds,
  });

  /// How long the phone shows the content before marking it out of date.
  static const int defaultStaleAfterSeconds = 180;

  /// The ride's name, else "Chennai to Wayanad".
  final String title;

  /// "4 riders on the road".
  final String riders;

  /// "62 km", "4 km", "600 m".
  final String distance;

  /// "to Mysuru": the next stop, else the destination.
  final String target;

  /// "1 h 10 min" to [target]; null when it cannot be estimated.
  final String? time;

  /// How far along the ride, 0 to 1; null when unknown.
  final double? progress;

  /// An SOS or a rider fallen behind; null when there is neither.
  final String? warning;

  final int staleAfterSeconds;

  /// What goes over the platform channel. The keys are the contract with the
  /// native side.
  Map<String, Object?> toMap() => {
        'title': title,
        'riders': riders,
        'distance': distance,
        'target': target,
        'time': time,
        'progress': progress,
        'warning': warning,
        'staleAfterSeconds': staleAfterSeconds,
      };

  @override
  bool operator ==(Object other) =>
      other is RideTrackerState &&
      other.title == title &&
      other.riders == riders &&
      other.distance == distance &&
      other.target == target &&
      other.time == time &&
      other.progress == progress &&
      other.warning == warning &&
      other.staleAfterSeconds == staleAfterSeconds;

  @override
  int get hashCode => Object.hash(
      title, riders, distance, target, time, progress, warning, staleAfterSeconds);

  @override
  String toString() => 'RideTrackerState(${toMap()})';
}

/// "Kochi" from "Kochi, Kerala, India".
String shortPlace(Object? raw) {
  final s = '${raw ?? ''}'.trim();
  if (s.isEmpty || s == 'null') return '';
  return s.split(',').first.trim();
}

/// The first word of a name: "Vikram" from "Vikram S".
String firstNameOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  return parts.isEmpty || parts.first.isEmpty ? 'A rider' : parts.first;
}

/// The ride's name, else "Chennai to Wayanad" from its short place names.
String rideTrackerTitle(Map ride) {
  final name = '${ride['name'] ?? ''}'.trim();
  if (name.isNotEmpty && name != 'null') return name;
  final from = shortPlace(ride['origin']);
  final to = shortPlace(ride['destination']);
  if (from.isNotEmpty && to.isNotEmpty) return '$from to $to';
  if (to.isNotEmpty) return 'Ride to $to';
  return 'Live ride';
}

/// "1 rider on the road", "4 riders on the road".
String ridersOnTheRoad(int count) {
  final n = count < 1 ? 1 : count;
  return n == 1 ? '1 rider on the road' : '$n riders on the road';
}

/// The slowest and fastest pace an estimate may assume, in km/h.
const double trackerMinKmh = 10;
const double trackerMaxKmh = 110;

/// How far back my own speed is measured.
const Duration trackerSpeedWindow = Duration(minutes: 10);

double? _num(Object? raw) {
  if (raw is num) return raw.toDouble();
  return double.tryParse('${raw ?? ''}');
}

/// My average speed over the last [trackerSpeedWindow] of [trail], in km/h:
/// null with fewer than two fixes at least a minute apart in that time.
double? recentSpeedKmh(List<TrackFix> trail, DateTime now) {
  final recent = [
    for (final f in trail)
      if (!f.at.isAfter(now) && now.difference(f.at) <= trackerSpeedWindow) f,
  ]..sort((a, b) => a.at.compareTo(b.at));
  if (recent.length < 2) return null;
  final span = recent.last.at.difference(recent.first.at);
  if (span < const Duration(seconds: 60)) return null;
  var km = 0.0;
  for (var i = 1; i < recent.length; i++) {
    km += kmBetweenPoints(
        recent[i - 1].lat, recent[i - 1].lng, recent[i].lat, recent[i].lng);
  }
  return km / (span.inMilliseconds / Duration.millisecondsPerHour);
}

/// The pace the ride was planned at, from its estimated distance and
/// duration, in km/h; null when either is missing or not positive.
double? plannedSpeedKmh(Map ride) {
  final km = _num(ride['estimatedDistanceKm']);
  final min = _num(ride['estimatedDurationMin']);
  if (km == null || min == null || km <= 0 || min <= 0) return null;
  return km / (min / 60);
}

/// The speed an estimate uses: my own recent speed when it is at least
/// [trackerMinKmh], else the planned pace, else null. Kept within
/// [trackerMinKmh] and [trackerMaxKmh].
double? trackerSpeedKmh({double? recentKmh, double? plannedKmh}) {
  final double? speed;
  if (recentKmh != null && recentKmh >= trackerMinKmh) {
    speed = recentKmh;
  } else if (plannedKmh != null && plannedKmh > 0) {
    speed = plannedKmh;
  } else {
    speed = null;
  }
  return speed?.clamp(trackerMinKmh, trackerMaxKmh).toDouble();
}

/// "12 min", "1 h 10 min", "2 h". Under an hour to the minute (at least
/// "1 min"); from an hour, to the nearest five minutes.
String formatTrackerMinutes(double minutes) {
  final m = minutes.round();
  if (m < 60) return '${m < 1 ? 1 : m} min';
  final five = (minutes / 5).round() * 5;
  final h = five ~/ 60;
  final rest = five % 60;
  return rest == 0 ? '$h h' : '$h h $rest min';
}

/// How long [km] takes at [kmh], in words; null without a speed.
String? trackerTime(double km, double? kmh) {
  if (kmh == null || kmh <= 0) return null;
  return formatTrackerMinutes(km / kmh * 60);
}

/// How far along the ride [me] is, 0 to 1 in whole percent: along the
/// [route] when there is one, else by straight-line distance from the origin
/// to the destination. Null when neither can be measured.
double? trackerProgress(
    {required Map ride, required ({double lat, double lng}) me, RouteLine? route}) {
  if (route != null && route.lengthKm > 0) {
    return _percent(route.locate(me.lat, me.lng).alongKm / route.lengthKm);
  }
  final oLat = _num(ride['originLat']), oLng = _num(ride['originLng']);
  final dLat = _num(ride['destinationLat']), dLng = _num(ride['destinationLng']);
  if (oLat == null || oLng == null || dLat == null || dLng == null) return null;
  final total = kmBetweenPoints(oLat, oLng, dLat, dLng);
  if (total <= 0) return null;
  final left = kmBetweenPoints(me.lat, me.lng, dLat, dLng);
  return _percent(1 - left / total);
}

/// Kept within 0 and 1, to the whole percent: finer steps would change the
/// tracker with every few metres for nothing a progress bar can show.
double _percent(double v) => (v.clamp(0.0, 1.0) * 100).round() / 100;

/// The tracker's warning: an SOS first, then the rider furthest behind.
String? trackerWarning({
  ({String userId, String name})? sos,
  List<LaggingRider> lagging = const [],
  String? myId,
  String Function(String userId)? nameOf,
}) {
  if (sos != null) {
    if (myId != null && sos.userId == myId) return 'You sent an SOS';
    return 'SOS from ${firstNameOf(sos.name)}';
  }
  if (lagging.isEmpty) return null;
  final worst = lagging.reduce((a, b) => b.kmBehind > a.kmBehind ? b : a);
  var km = worst.kmBehind.round();
  if (km < laggingThresholdKm.round()) km = laggingThresholdKm.round();
  if (myId != null && worst.userId == myId) {
    return "You're $km km behind the group";
  }
  final name = nameOf?.call(worst.userId) ?? 'A rider';
  return '${firstNameOf(name)} is $km km behind';
}

/// The tracker's content for [ride], or null while my own position is not
/// known.
///
/// [upNext] is the next stop or the destination as the live card works it
/// out; without it the destination's saved position is measured to in a
/// straight line. Null as well when there is nothing to measure to.
RideTrackerState? buildRideTrackerState({
  required Map ride,
  required ({double lat, double lng})? me,
  RouteLine? route,
  UpNext? upNext,
  required int riderCount,
  List<LaggingRider> lagging = const [],
  String? myId,
  String Function(String userId)? nameOf,
  ({String userId, String name})? sos,
  List<TrackFix> myTrail = const [],
  required DateTime now,
}) {
  if (me == null) return null;
  double km;
  String place;
  if (upNext != null) {
    km = upNext.km;
    place = shortPlace(upNext.name);
  } else {
    final dLat = _num(ride['destinationLat']), dLng = _num(ride['destinationLng']);
    if (dLat == null || dLng == null) return null;
    km = kmBetweenPoints(me.lat, me.lng, dLat, dLng);
    place = shortPlace(ride['destination']);
  }
  if (km < 0) km = 0;
  final speed = trackerSpeedKmh(
    recentKmh: recentSpeedKmh(myTrail, now),
    plannedKmh: plannedSpeedKmh(ride),
  );
  return RideTrackerState(
    title: rideTrackerTitle(ride),
    riders: ridersOnTheRoad(riderCount),
    distance: formatKm(km),
    target: place.isEmpty ? 'to the destination' : 'to $place',
    time: trackerTime(km, speed),
    progress: trackerProgress(ride: ride, me: me, route: route),
    warning: trackerWarning(sos: sos, lagging: lagging, myId: myId, nameOf: nameOf),
  );
}
