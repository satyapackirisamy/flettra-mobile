import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/utils/ride_start_check.dart';

Map<String, dynamic> _ride(String date, String time) =>
    {'departureDate': date, 'departureTime': time};

void main() {
  group('whether a start is early', () {
    final ride = _ride('2026-12-27', '04:00');

    test('eight hours ahead is early', () {
      expect(rideStartIsEarly(ride, DateTime(2026, 12, 26, 20, 1)), isTrue);
    });

    test('31 minutes ahead is early, 30 is not', () {
      expect(rideStartIsEarly(ride, DateTime(2026, 12, 27, 3, 29)), isTrue);
      expect(rideStartIsEarly(ride, DateTime(2026, 12, 27, 3, 30)), isFalse);
    });

    test('on time and late are not', () {
      expect(rideStartIsEarly(ride, DateTime(2026, 12, 27, 4)), isFalse);
      expect(rideStartIsEarly(ride, DateTime(2026, 12, 27, 9)), isFalse);
    });

    test('a ride that does not say when it leaves is never early', () {
      expect(rideStartIsEarly({}, DateTime(2026, 12, 26)), isFalse);
      expect(rideStartIsEarly(null, DateTime(2026, 12, 26)), isFalse);
    });
  });

  group('when it leaves, in words', () {
    final leaves = DateTime(2026, 12, 27, 4);

    test('tomorrow', () {
      expect(rideLeavesLabel(leaves, DateTime(2026, 12, 26, 20, 1)),
          'Leaves tomorrow, 4:00 AM');
    });

    test('today', () {
      expect(rideLeavesLabel(leaves, DateTime(2026, 12, 27, 0, 30)),
          'Leaves today, 4:00 AM');
    });

    test('a later day gets its date, with the year when it differs', () {
      expect(rideLeavesLabel(leaves, DateTime(2026, 12, 20, 9)),
          'Leaves 27 Dec, 4:00 AM');
      expect(
          rideLeavesLabel(DateTime(2027, 1, 2, 17, 30), DateTime(2026, 12, 26)),
          'Leaves 2 Jan 2027, 5:30 PM');
    });
  });

  group('how long until then', () {
    test('minutes under an hour', () {
      expect(rideWaitLabel(const Duration(minutes: 45)), '45 minutes');
    });

    test('hours are rounded and say about', () {
      expect(rideWaitLabel(const Duration(hours: 7, minutes: 59)),
          'about 8 hours');
      expect(rideWaitLabel(const Duration(minutes: 70)), 'about 1 hour');
    });

    test('days from two days on', () {
      expect(rideWaitLabel(const Duration(hours: 47)), 'about 47 hours');
      expect(rideWaitLabel(const Duration(days: 3, hours: 2)), '3 days');
    });
  });
}
