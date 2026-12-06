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
}
