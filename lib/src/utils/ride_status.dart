import 'package:intl/intl.dart';

import 'car_ride.dart';

String _statusOf(dynamic ride) =>
    ride is Map ? (ride['status'] ?? '').toString().toLowerCase() : '';

/// The ride has set off and is not finished: riding now, or stopped on the way.
bool rideIsOnRoad(dynamic ride) => const {
      'ongoing',
      'in_progress',
      'started',
      'paused',
    }.contains(_statusOf(ride));

/// Stopped for the night by the server: `paused` with `pauseReason`
/// `day_end`. A paused ride with any other reason, or none, was paused by
/// its host.
bool rideIsResting(dynamic ride) =>
    _statusOf(ride) == 'paused' &&
    ride is Map &&
    '${ride['pauseReason'] ?? ''}'.toLowerCase() == 'day_end';

/// What a list or pill calls a ride on the road: "Resting" for the night,
/// "Paused" by the host, else "On the road".
String rideOnRoadLabel(dynamic ride) {
  if (rideIsResting(ride)) return 'Resting';
  if (_statusOf(ride) == 'paused') return 'Paused';
  return 'On the road';
}

/// The ride is finished or was called off. It has no place in a list of rides
/// to go on.
bool rideIsOver(dynamic ride) =>
    const {'completed', 'cancelled', 'canceled'}.contains(_statusOf(ride));

/// The host took the viewer off this ride (`removedFromRide`). A server that
/// predates the field sends none: false.
bool rideRemovedMe(dynamic ride) =>
    ride is Map && ride['removedFromRide'] == true;

/// The viewer left this ride and still has expenses in its sums (`youLeft`):
/// it stays in their rides so they can settle. Missing counts as false.
bool rideYouLeft(dynamic ride) => ride is Map && ride['youLeft'] == true;

/// Joining is open only until a ride sets off.
bool rideTakesRequests(dynamic ride) => !rideIsOnRoad(ride) && !rideIsOver(ride);

/// Why someone cannot ask to join, as a heading and a line under it. Null
/// while the ride still takes requests.
({String title, String detail})? rideJoinClosed(dynamic ride) {
  if (rideIsOnRoad(ride)) {
    return (title: 'This ride has started', detail: 'Joining is closed.');
  }
  return switch (_statusOf(ride)) {
    'completed' => (title: 'This ride is over', detail: 'Joining is closed.'),
    'cancelled' || 'canceled' => (
        title: 'This ride was cancelled',
        detail: 'Joining is closed.'
      ),
    _ => null,
  };
}

/// "Started today", "Started yesterday" or "Started 5 Dec", from the moment
/// the host started the ride. Plain "Started" when the API did not send it.
String rideStartedLabel(dynamic ride, {DateTime? now}) {
  final raw = ride is Map ? ride['actualStartTime'] : null;
  final at = raw == null ? null : DateTime.tryParse(raw.toString())?.toLocal();
  if (at == null) return 'Started';
  final today = now ?? DateTime.now();
  final days = DateTime(today.year, today.month, today.day)
      .difference(DateTime(at.year, at.month, at.day))
      .inDays;
  if (days <= 0) return 'Started today';
  if (days == 1) return 'Started yesterday';
  return 'Started ${DateFormat('d MMM').format(at)}';
}

/// "2 riding": the host and everyone who joined.
String rideRidingLabel(dynamic ride) {
  final passengers = ride is Map ? ride['passengers'] : null;
  final n = 1 + (passengers is List ? passengers.length : 0);
  // A car trip counts people, not accounts: a family is one joiner.
  if (isCarRide(ride)) return goingLabel(peopleCountOf(ride) ?? n);
  return '$n riding';
}
