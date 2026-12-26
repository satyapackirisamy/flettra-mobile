import 'package:flettra_mobile/src/utils/chat_time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 6, 21, 30);

  test('today shows the time', () {
    expect(chatListTime(DateTime(2026, 12, 6, 21, 12), now: now), '9:12 pm');
    expect(chatListTime(DateTime(2026, 12, 6, 0, 5), now: now), '12:05 am');
  });

  test('yesterday is named, even a few minutes before midnight', () {
    expect(chatListTime(DateTime(2026, 12, 5, 23, 58), now: now), 'Yesterday');
  });

  test('the past week shows the weekday', () {
    expect(chatListTime(DateTime(2026, 11, 30, 10), now: now), 'Mon');
  });

  test('older messages show the date, with the year once it differs', () {
    expect(chatListTime(DateTime(2026, 8, 16, 10), now: now), '16 Aug');
    expect(chatListTime(DateTime(2025, 12, 18, 10), now: now), '18 Dec 25');
  });

  group('notification time', () {
    test('under a minute is just now, even a little in the future', () {
      expect(notificationTime(DateTime(2026, 12, 6, 21, 29, 30), now: now), 'Just now');
      expect(notificationTime(DateTime(2026, 12, 6, 21, 31), now: now), 'Just now');
    });

    test('minutes, then hours, for today', () {
      expect(notificationTime(DateTime(2026, 12, 6, 21, 18), now: now), '12 min ago');
      expect(notificationTime(DateTime(2026, 12, 6, 20, 31), now: now), '59 min ago');
      expect(notificationTime(DateTime(2026, 12, 6, 19, 20), now: now), '2 h ago');
      expect(notificationTime(DateTime(2026, 12, 6, 0, 5), now: now), '21 h ago');
    });

    test('earlier days read as the chat list does', () {
      expect(notificationTime(DateTime(2026, 12, 5, 23, 58), now: now), 'Yesterday');
      expect(notificationTime(DateTime(2026, 12, 5, 23, 58), now: DateTime(2026, 12, 6, 0, 10)),
          'Yesterday');
      expect(notificationTime(DateTime(2026, 12, 5, 10), now: now), 'Yesterday');
      expect(notificationTime(DateTime(2026, 12, 1, 10), now: now), 'Tue');
      expect(notificationTime(DateTime(2026, 8, 16, 10), now: now), '16 Aug');
      expect(notificationTime(DateTime(2025, 12, 18, 10), now: now), '18 Dec 25');
    });

    test('a UTC time from the server is worded in local time', () {
      final local = DateTime(2026, 12, 6, 21, 18);
      expect(notificationTime(local.toUtc(), now: now), '12 min ago');
    });

    test('the sheet shows date and time, with the year once it differs', () {
      expect(notificationDateTime(DateTime(2026, 12, 15, 9, 31), now: now), '15 Dec, 9:31 am');
      expect(notificationDateTime(DateTime(2026, 3, 2, 18, 5), now: now), '2 Mar, 6:05 pm');
      expect(notificationDateTime(DateTime(2025, 12, 15, 9, 31), now: now),
          '15 Dec 2025, 9:31 am');
    });
  });
}
