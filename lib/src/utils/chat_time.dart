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

/// When a notification arrived, as its row shows it: "Just now", "12 min
/// ago", "2 h ago" for today, then the same wording as [chatListTime]
/// ("Yesterday", the weekday for the past week, otherwise the date).
String notificationTime(DateTime time, {DateTime? now}) {
  final local = time.toLocal();
  final today = now ?? DateTime.now();
  final days = DateTime(today.year, today.month, today.day)
      .difference(DateTime(local.year, local.month, local.day))
      .inDays;

  if (days <= 0) {
    // A clock a little ahead of the phone's still reads as just now.
    final ago = today.difference(local);
    if (ago.inMinutes < 1) return 'Just now';
    if (ago.inMinutes < 60) return '${ago.inMinutes} min ago';
    return '${ago.inHours} h ago';
  }
  return chatListTime(time, now: today);
}

/// The full date and time of a notification, for its sheet: "15 Dec, 9:31
/// am", with the year once it is not this one ("15 Dec 2025, 9:31 am").
String notificationDateTime(DateTime time, {DateTime? now}) {
  final local = time.toLocal();
  final today = now ?? DateTime.now();
  final date = local.year == today.year
      ? DateFormat('d MMM').format(local)
      : DateFormat('d MMM yyyy').format(local);
  return '$date, ${DateFormat('h:mm a').format(local).toLowerCase()}';
}
