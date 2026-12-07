import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/utils/ride_days.dart';

void main() {
  group('rideDays', () {
    test('Saturday to Sunday is a 2-day ride', () {
      expect(rideDays(DateTime(2026, 12, 5, 6), DateTime(2026, 12, 6, 20)), 2);
    });

    test('out and back on one date is 1 day', () {
      expect(rideDays(DateTime(2026, 12, 5, 6), DateTime(2026, 12, 5, 21)), 1);
    });

    test('counts by the date, not the clock', () {
      // Late out, early back: two dates, so two days.
      expect(rideDays(DateTime(2026, 12, 5, 23, 30), DateTime(2026, 12, 6, 0, 15)), 2);
      // Stray seconds on the way out must not cost a day.
      expect(
        rideDays(DateTime(2026, 12, 7, 13, 53, 40), DateTime(2026, 12, 10, 13, 53)),
        4,
      );
    });

    test('runs across a month and a year end', () {
      expect(rideDays(DateTime(2026, 12, 30, 6), DateTime(2027, 1, 2, 18)), 4);
    });

    test('a return dated before the start is still one day', () {
      expect(rideDays(DateTime(2026, 12, 5), DateTime(2026, 12, 3)), 1);
    });
  });
}
