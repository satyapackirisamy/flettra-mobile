/// Words and numbers for the ride recap and the picture it shares.
library;

import '../services/api_recap.dart';

const List<String> _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// A whole number the way India writes it: 1,23,456.
String indianNumber(int value) {
  final digits = value.abs().toString();
  final sign = value < 0 ? '-' : '';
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

/// `₹18,450`, or `₹620.50` when there are paise.
String recapRupees(double amount) {
  final paise = (amount * 100).round();
  final whole = paise ~/ 100;
  final part = (paise % 100).abs();
  final base = '₹${indianNumber(whole)}';
  return part == 0 ? base : '$base.${part.toString().padLeft(2, '0')}';
}

/// The distance as a whole number of km, or null when there is none.
String? recapKm(double? km) => km == null ? null : indianNumber(km.round());

/// "1 day", "3 days".
String recapDays(int days) => days == 1 ? '1 day' : '$days days';

/// "12 to 14 Dec 2026", "28 Nov to 2 Dec 2026", "30 Dec 2026 to 2 Jan 2027",
/// or "12 Dec 2026" for a single day. Null when no date is known.
String? recapDateRange(DateTime? start, DateTime? end) {
  final a = start ?? end;
  final b = end ?? start;
  if (a == null || b == null) return null;
  final first = a.isAfter(b) ? b : a;
  final last = a.isAfter(b) ? a : b;
  String day(DateTime d) => '${d.day}';
  String month(DateTime d) => _months[d.month - 1];

  if (first.year == last.year &&
      first.month == last.month &&
      first.day == last.day) {
    return '${day(first)} ${month(first)} ${first.year}';
  }
  if (first.year == last.year && first.month == last.month) {
    return '${day(first)} to ${day(last)} ${month(last)} ${last.year}';
  }
  if (first.year == last.year) {
    return '${day(first)} ${month(first)} to ${day(last)} ${month(last)} '
        '${last.year}';
  }
  return '${day(first)} ${month(first)} ${first.year} to '
      '${day(last)} ${month(last)} ${last.year}';
}

/// "Via Mysore", or null when the ride has no via.
String? recapVia(RideRecap recap) {
  final via = recap.routeVia?.trim() ?? '';
  return via.isEmpty ? null : 'Via $via';
}

/// The words that go out with the shared picture. No names, no money, and a
/// planned distance is never stated as one that was ridden.
String recapShareText(RideRecap recap, {String? link}) {
  final km = recapKm(recap.distanceKm);
  final days = recapDays(recap.days);
  // A planned distance is the route's length, not what was ridden.
  final facts = km == null
      ? days
      : recap.distanceIsEstimate
          ? 'a $km km route over $days'
          : '$km km in $days';
  final line = 'We rode ${recap.title} on Flettra: $facts.';
  return link == null || link.isEmpty ? line : '$line\n$link';
}
