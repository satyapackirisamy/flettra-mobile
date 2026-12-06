import 'package:intl/intl.dart';

/// When a conversation last moved, as the chat list shows it: the time for
/// today, "Yesterday", the weekday for the past week, otherwise the date.
///
/// [now] is a parameter so the wording can be tested without waiting for
/// midnight.
String chatListTime(DateTime time, {DateTime? now}) {
  final local = time.toLocal();
  final today = now ?? DateTime.now();
  final days = DateTime(today.year, today.month, today.day)
      .difference(DateTime(local.year, local.month, local.day))
      .inDays;

  if (days <= 0) return DateFormat('h:mm a').format(local).toLowerCase();
  if (days == 1) return 'Yesterday';
  if (days < 7) return DateFormat('EEE').format(local);
  if (local.year == today.year) return DateFormat('d MMM').format(local);
  return DateFormat('d MMM yy').format(local);
}
