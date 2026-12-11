import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/utils/itinerary_titles.dart';

Map<String, dynamic> _day(int n, List<String> activities, {String? title}) => {
      'day': n,
      if (title != null) 'title': title,
      'activities': [
        for (final a in activities) {'time': '09:00 AM', 'description': a},
      ],
    };

String _title(Map<String, dynamic> day, int index, int count,
        {String? origin = 'Chennai', String? destination = 'Jaisalmer'}) =>
    itineraryDayTitle(day,
        index: index, dayCount: count, origin: origin, destination: destination);

void main() {
  group('itineraryDayTitle', () {
    test("the day's own title wins", () {
      expect(_title(_day(2, ['Ride on'], title: ' Hyderabad to Nagpur '), 1, 9),
          'Hyderabad to Nagpur');
      expect(_title(_day(1, ['Ride on'], title: 'Up the ghat'), 0, 9),
          'Up the ghat');
    });

    test('day 1 of a one-way ride is the way there', () {
      expect(_title(_day(1, ['Departure from Chennai']), 0, 9),
          'Chennai to Jaisalmer');
    });

    test('day 1 of a loop falls back to the first activity', () {
      expect(
          _title(_day(1, ['Breakfast at the lake']), 0, 2,
              origin: 'Ooty', destination: 'ooty'),
          'Breakfast at the lake');
    });

    test('a last day that heads back is "Back to" the start', () {
      expect(
          _title(
              _day(3, ['Souvenir shopping', 'Return journey to Chennai']), 2, 3),
          'Back to Chennai');
    });

    test('a last day that does not head back uses its first activity', () {
      expect(_title(_day(3, ['Sunrise at the dunes']), 2, 3),
          'Sunrise at the dunes');
    });

    test('a middle day uses its first activity, cut at a word', () {
      final t = _title(
          _day(2, [
            'Sightseeing across the old city walls, the fort and the lakes in the evening'
          ]),
          1,
          3);
      expect(t, endsWith('…'));
      expect(t.length, lessThanOrEqualTo(41));
      expect(t, 'Sightseeing across the old city walls…');
    });

    test('never empty: the last resort is "Day N"', () {
      expect(_title(_day(4, const []), 3, 6), 'Day 4');
      expect(_title({'activities': 'nonsense'}, 1, 3), 'Day 2');
      expect(
          _title(_day(1, const []), 0, 1, origin: null, destination: null),
          'Day 1');
    });

    test('reads the other keys the generator has used', () {
      expect(
          _title({
            'day': 2,
            'activities': [
              {'time': '', 'activity': 'Tea estate walk'},
            ],
          }, 1, 3),
          'Tea estate walk');
    });
  });

  group('trimAtWord', () {
    test('leaves short text alone, minus trailing punctuation', () {
      expect(trimAtWord('Check in.', 40), 'Check in');
    });

    test('cuts a single long word where it is', () {
      expect(trimAtWord('a' * 60, 40), '${'a' * 40}…');
    });
  });

  test('itineraryDays skips what is not a day', () {
    expect(itineraryDays({'itinerary': null}), isEmpty);
    expect(
        itineraryDays({
          'itinerary': {
            'dailyPlan': [_day(1, const []), 'junk', _day(2, const [])],
          },
        }).length,
        2);
  });

  test('activityCountLabel', () {
    expect(activityCountLabel(1), '1 activity');
    expect(activityCountLabel(3), '3 activities');
  });
}
