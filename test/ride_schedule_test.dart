import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/utils/ride_schedule.dart';

void main() {
  group('rideTodayOf: day X of N', () {
    final now = DateTime(2026, 12, 11, 15, 30);

    test('counts from the day the host started the ride', () {
      final today = rideTodayOf({
        'duration': 9,
        'departureDate': '2026-12-08',
        'actualStartTime': '2026-12-10T05:10:00',
      }, now: now);
      expect(today, (day: 2, total: 9));
    });

    test('falls back to the planned leave date', () {
      final today =
          rideTodayOf({'duration': 9, 'departureDate': '2026-12-10'}, now: now);
      expect(today, (day: 2, total: 9));
    });

    test('is held between 1 and N', () {
      expect(
          rideTodayOf({'duration': 3, 'departureDate': '2026-12-01'}, now: now),
          (day: 3, total: 3));
      expect(
          rideTodayOf({'duration': 3, 'departureDate': '2026-12-20'}, now: now),
          (day: 1, total: 3));
    });

    test('N comes from the dates, then the itinerary', () {
      expect(
          rideTodayOf({
            'departureDate': '2026-12-10',
            'arrivalDate': '2026-12-14',
          }, now: now),
          (day: 2, total: 5));
      expect(
          rideTodayOf({
            'departureDate': '2026-12-11',
            'itinerary': {
              'dailyPlan': [
                {'day': 1},
                {'day': 2},
              ],
            },
          }, now: now),
          (day: 1, total: 2));
    });

    test('null when the length of the ride is unknown', () {
      expect(rideTodayOf({'departureDate': '2026-12-10'}, now: now), isNull);
    });

    test('day 1 when there is no date at all', () {
      expect(rideTodayOf({'duration': 4}, now: now), (day: 1, total: 4));
    });
  });

  group('rideDateRangeLabel', () {
    test('a range in one month', () {
      expect(
          rideDateRangeLabel({'departureDate': '2026-12-10', 'duration': 9}),
          '10–18 Dec · 9 days');
    });

    test('a range across months', () {
      expect(
          rideDateRangeLabel({
            'departureDate': '2026-11-28',
            'arrivalDate': '2026-12-03',
          }),
          '28 Nov – 3 Dec · 6 days');
    });

    test('a one-day ride is just the date', () {
      expect(rideDateRangeLabel({'departureDate': '2026-12-10', 'duration': 1}),
          '10 Dec');
    });

    test('null without a date', () {
      expect(rideDateRangeLabel({'duration': 3}), isNull);
    });
  });

  test('indianGrouped', () {
    expect(indianGrouped(940), '940');
    expect(indianGrouped(2140), '2,140');
    expect(indianGrouped(123456), '1,23,456');
    expect(indianGrouped(12345678), '1,23,45,678');
  });

  test('rideDistanceLabel and rideDriveTimeLabel hide without data', () {
    expect(rideDistanceLabel({'estimatedDistanceKm': 2140.4}), '2,140 km');
    expect(rideDistanceLabel({'estimatedDistanceKm': '312'}), '312 km');
    expect(rideDistanceLabel({}), isNull);
    expect(rideDistanceLabel({'estimatedDistanceKm': 0}), isNull);
    expect(rideDriveTimeLabel({'estimatedDurationMin': 1880}), 'about 31 h 20 min');
    expect(rideDriveTimeLabel({'estimatedDurationMin': 300}), 'about 5 h');
    expect(rideDriveTimeLabel({'estimatedDurationMin': 45}), 'about 45 min');
    expect(rideDriveTimeLabel({}), isNull);
  });

  test('rideLeaveTime', () {
    expect(rideLeaveTime({'departureTime': '05:00'}), '5:00 AM');
    expect(rideLeaveTime({'departureTime': '18:30'}), '6:30 PM');
    expect(rideLeaveTime({'departureTime': ''}), isNull);
    expect(rideLeaveTime({}), isNull);
  });

  test('rideTitle treats blank as missing', () {
    expect(rideTitle({'name': 'Desert run', 'destination': 'Jaisalmer'}), 'Desert run');
    expect(rideTitle({'name': '  ', 'destination': 'Jaisalmer'}), 'Jaisalmer');
    expect(rideTitle({'name': '', 'destination': ''}), 'Trip');
    expect(rideTitle({}, fallback: 'a ride'), 'a ride');
  });
}
