/// How many days a ride is, the way riders say it.
library;

/// Every calendar day the ride touches, both ends counted: Saturday to Sunday
/// is a 2-day ride, and out and back on one date is 1. The clock does not
/// matter, only the dates, and a ride never counts as less than a day.
int rideDays(DateTime leave, DateTime back) {
  final first = DateTime(leave.year, leave.month, leave.day);
  final last = DateTime(back.year, back.month, back.day);
  // Rounded, because a day is not always 24 hours where clocks change.
  final between = (last.difference(first).inHours / 24).round();
  return between < 0 ? 1 : between + 1;
}
