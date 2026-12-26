/// Dates, days and distances on the ride page, worked out from the raw ride.
///
/// Every function takes the ride map as the API sends it and copes with any
/// field being missing, which older servers do.
library;

import 'package:intl/intl.dart';

import 'itinerary_titles.dart';
import 'ride_days.dart';

/// The calendar day in [raw], or null. A date-only string ("2026-12-10") is
/// read as that day; a full timestamp is moved to local time first.
DateTime? rideCalendarDay(Object? raw) {
  if (raw == null) return null;
  final text = raw.toString().trim();
  if (text.isEmpty) return null;
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  final local = parsed.isUtc && text.length > 10 ? parsed.toLocal() : parsed;
  return DateTime(local.year, local.month, local.day);
}

/// How many days the ride lasts: `duration` when the server sent it, else
/// counted from the leave and return dates, else the itinerary's length. Null
/// when nothing says.
int? rideTotalDays(Map ride) {
  final duration = ride['duration'];
  final stated = duration is num
      ? duration.toInt()
      : int.tryParse('${duration ?? ''}'.trim());
  if (stated != null && stated > 0) return stated;

  final leave = rideCalendarDay(ride['departureDate']);
  final back = rideCalendarDay(ride['arrivalDate']);
  if (leave != null && back != null) return rideDays(leave, back);

  final planned = itineraryDays(ride).length;
  return planned > 0 ? planned : null;
}

/// Which day of the ride today is, as "day X of N".
///
/// X counts from the day the host started the ride (`actualStartTime`), or
/// from the planned leave date when that is missing, and is held between 1
/// and N. Null when the length of the ride is unknown.
({int day, int total})? rideTodayOf(Map ride, {DateTime? now}) {
  final total = rideTotalDays(ride);
  if (total == null || total < 1) return null;
  final start = rideCalendarDay(ride['actualStartTime']) ??
      rideCalendarDay(ride['departureDate']);
  if (start == null) return (day: 1, total: total);
  final today = now ?? DateTime.now();
  final elapsed = (DateTime(today.year, today.month, today.day)
              .difference(start)
              .inHours /
          24)
      .round();
  return (day: (elapsed + 1).clamp(1, total), total: total);
}

/// "10–18 Dec · 9 days", "28 Nov – 3 Dec · 6 days", or just "10 Dec" for a
/// ride that is one day. Null without a leave date.
String? rideDateRangeLabel(Map ride) {
  final leave = rideCalendarDay(ride['departureDate']);
  if (leave == null) return null;
  final total = rideTotalDays(ride);
  final dayMonth = DateFormat('d MMM');
  if (total == null || total <= 1) return dayMonth.format(leave);

  final back = rideCalendarDay(ride['arrivalDate']) ??
      leave.add(Duration(days: total - 1));
  final String range;
  if (back.year == leave.year && back.month == leave.month) {
    range = '${leave.day}–${dayMonth.format(back)}';
  } else {
    range = '${dayMonth.format(leave)} – ${dayMonth.format(back)}';
  }
  return '$range · $total days';
}

/// The calendar date of day [dayNumber] of the ride, from its leave date.
DateTime? rideDateOfDay(Map ride, int dayNumber) {
  final leave = rideCalendarDay(ride['actualStartTime']) ??
      rideCalendarDay(ride['departureDate']);
  return leave?.add(Duration(days: dayNumber - 1));
}

/// "5:00 AM" from the stored "05:00". Null when there is no usable time.
String? rideLeaveTime(Map ride) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})')
      .firstMatch('${ride['departureTime'] ?? ''}'.trim());
  if (m == null) return null;
  final h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  if (h > 23 || min > 59) return null;
  return DateFormat('h:mm a').format(DateTime(2000, 1, 1, h, min));
}

/// A whole number with Indian digit grouping: 2,140 and 1,23,456.
String indianGrouped(num value) {
  final whole = value.round();
  final digits = whole.abs().toString();
  final sign = whole < 0 ? '-' : '';
  if (digits.length <= 3) return '$sign$digits';
  final last3 = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final groups = <String>[];
  while (rest.length > 2) {
    groups.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) groups.insert(0, rest);
  return '$sign${groups.join(',')},$last3';
}

num? _number(Object? raw) {
  if (raw is num) return raw;
  return num.tryParse('${raw ?? ''}'.trim());
}

/// "2,140 km" from `estimatedDistanceKm`, or null when it is missing or zero.
String? rideDistanceLabel(Map ride) {
  final km = _number(ride['estimatedDistanceKm']);
  if (km == null || km <= 0) return null;
  return '${indianGrouped(km)} km';
}

/// "about 31 h 20 min", "about 5 h", "about 45 min" from
/// `estimatedDurationMin`. Null when it is missing or zero.
String? rideDriveTimeLabel(Map ride) {
  final total = _number(ride['estimatedDurationMin'])?.round();
  if (total == null || total <= 0) return null;
  final h = total ~/ 60;
  final m = total % 60;
  if (h == 0) return 'about $m min';
  if (m == 0) return 'about $h h';
  return 'about $h h $m min';
}

/// A non-empty trimmed string field, or null.
String? rideText(Map ride, String key) {
  final value = ride[key];
  if (value is! String) return null;
  final t = value.trim();
  return t.isEmpty ? null : t;
}

/// The ride's name, else its destination, else [fallback]. Blank counts as
/// missing, so a ride saved with `name: ""` still has a heading.
String rideTitle(Map ride, {String fallback = 'Trip'}) =>
    rideText(ride, 'name') ?? rideText(ride, 'destination') ?? fallback;
