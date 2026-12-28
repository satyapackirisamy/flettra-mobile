/// Asking the host before a ride is started well ahead of its leaving time.
///
/// Starting tells every rider the ride has begun, so one stray tap hours
/// early must not do it. Kept apart from the ride page so the rule and its
/// wording can be tested without one.
library;

import 'package:intl/intl.dart';

import 'ride_filters.dart';

/// How close to its leaving time a ride starts with one tap. Earlier than
/// this, the host is asked first.
const Duration rideStartGrace = Duration(minutes: 30);

/// Whether starting [ride] at [now] is early enough to ask first. A ride
/// that does not say when it leaves is never early.
bool rideStartIsEarly(Object? ride, DateTime now) {
  final leaves = rideDeparture(ride);
  return leaves != null && leaves.difference(now) > rideStartGrace;
}

/// "Leaves tomorrow, 4:00 AM": the day as a word when it is today or
/// tomorrow, else its date.
String rideLeavesLabel(DateTime leaves, DateTime now) {
  final days = DateTime(leaves.year, leaves.month, leaves.day)
      .difference(DateTime(now.year, now.month, now.day))
      .inDays;
  final day = switch (days) {
    0 => 'today',
    1 => 'tomorrow',
    _ => DateFormat(leaves.year == now.year ? 'd MMM' : 'd MMM y')
        .format(leaves),
  };
  return 'Leaves $day, ${DateFormat('h:mm a').format(leaves)}';
}

/// How long [wait] is, in the largest unit that says it plainly:
/// "45 minutes", "about 8 hours", "3 days".
String rideWaitLabel(Duration wait) {
  final minutes = wait.inMinutes;
  if (minutes < 60) return '$minutes ${minutes == 1 ? 'minute' : 'minutes'}';
  if (minutes < 48 * 60) {
    final hours = (minutes / 60).round();
    return 'about $hours ${hours == 1 ? 'hour' : 'hours'}';
  }
  final days = (minutes / (24 * 60)).round();
  return '$days days';
}
