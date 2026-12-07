import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/utils/ride_plan.dart';

/// What the planner's answer becomes, away from any widget.
void main() {
  Map<String, dynamic> server({Map<String, dynamic> over = const {}}) => {
        'title': 'Chennai to Munnar',
        'origin': 'Chennai',
        'destination': 'Munnar',
        'transportMode': 'bike',
        'days': 3,
        'riders': 6,
        'distanceKm': 1180,
        'perHeadInr': 4200,
        'startDate': '2027-01-09',
        'dayPlans': [
          {
            'day': 1,
            'title': 'Chennai to Dindigul',
            'distanceKm': 420,
            'notes': [
              {'time': '5:00 am', 'text': 'Leave before the Tambaram traffic'},
              {'time': '', 'text': 'Fuel and breakfast at Villupuram'},
            ],
          },
          {
            'day': 2,
            'title': 'Munnar',
            'distanceKm': 0,
            'notes': [
              {'time': '', 'text': 'Top Station before sunset'},
            ],
          },
        ],
        'tips': ['Carry rain liners and a puncture kit'],
        ...over,
      };

  test('reads the plan the server sends', () {
    final plan = RidePlan.from(server())!;
    expect(plan.title, 'Chennai to Munnar');
    expect(plan.bike, isTrue);
    expect(plan.days, 2, reason: 'days are counted from what was written');
    expect(plan.distanceLabel, '1,180 km');
    expect(plan.perHeadLabel, '₹4,200');
    expect(plan.startDate, DateTime(2027, 1, 9));
    expect(plan.dayPlans.first.heading, 'Day 1 · Chennai to Dindigul');
    expect(plan.dayPlans.first.distanceLabel, '420 km');
    expect(plan.dayPlans.last.distanceLabel, '');
    expect(plan.dayPlans.first.notes.first.line,
        '5:00 am · Leave before the Tambaram traffic');
  });

  test('offers the group size less the host as seats', () {
    expect(RidePlan.from(server())!.seatsToOffer, 5);
    expect(RidePlan.from(server(over: {'riders': 1}))!.seatsToOffer, 1);
    expect(RidePlan.from(server(over: {'riders': 'x'}))!.seatsToOffer, 3);
  });

  test('no figure for the cost shows a dash, not ₹0', () {
    expect(RidePlan.from(server(over: {'perHeadInr': 0}))!.perHeadLabel, '–');
  });

  test('a broken answer is no plan at all', () {
    expect(RidePlan.from(null), isNull);
    expect(RidePlan.from('oops'), isNull);
    expect(RidePlan.from(server(over: {'origin': ''})), isNull);
    expect(RidePlan.from(server(over: {'dayPlans': 'x'})), isNull);
    expect(RidePlan.from(server(over: {'dayPlans': []})), isNull);
  });

  test('odd pieces are skipped, not thrown', () {
    final plan = RidePlan.from(server(over: {
      'startDate': null,
      'tips': ['', 4, 'Start early'],
      'dayPlans': [
        'junk',
        {'title': '', 'notes': []},
        {
          'title': 'Salem to Ooty',
          'distanceKm': '200',
          'notes': [
            'bare',
            {'text': ''},
            {'text': 'Kalhatti ghat is steep'},
          ],
        },
      ],
    }))!;
    expect(plan.startDate, isNull);
    expect(plan.tips, ['Start early']);
    expect(plan.dayPlans, hasLength(1));
    expect(plan.dayPlans.single.day, 1);
    expect(plan.dayPlans.single.distanceKm, 200);
    expect(plan.dayPlans.single.notes.single.text, 'Kalhatti ghat is steep');
  });

  test('"About the trip" is the short description, never the days', () {
    final plan = RidePlan.from(server(over: {
      'about': ' Highway to Dindigul, then the ghat up into tea country. ',
    }))!;
    expect(plan.about, 'Highway to Dindigul, then the ghat up into tea country.');
    expect(plan.about, isNot(contains('Day 1')));
    expect(plan.about, isNot(contains('Villupuram')));
  });

  test('a plan sent with no description still gets a plain one', () {
    final about = RidePlan.from(server())!.about;
    expect(about, startsWith('2 days on motorbikes from Chennai to Munnar'));
    expect(about, endsWith('The day-by-day plan is in the itinerary.'));
    expect(about, isNot(contains('Day 1')));

    final dayOut = RidePlan.from({
      'origin': 'Chennai',
      'destination': 'Puducherry',
      'transportMode': 'car',
      'distanceKm': 0,
      'dayPlans': [
        {'day': 1, 'title': 'Chennai to Puducherry', 'notes': []},
      ],
    })!;
    expect(dayOut.about,
        'A day by car from Chennai to Puducherry. The day-by-day plan is in the itinerary.');
  });

  test('the packing and safety notes become the rules, one a line', () {
    expect(RidePlan.from(server())!.asRules,
        'Carry rain liners and a puncture kit');
    expect(
      RidePlan.from(server(over: {'tips': ['Start early', 'Carry cash']}))!.asRules,
      'Start early\nCarry cash',
    );
    expect(RidePlan.from(server(over: {'tips': <String>[]}))!.asRules, '');
  });

  test('becomes the itinerary the ride page reads', () {
    final itinerary = RidePlan.from(server())!.asItinerary;
    expect(itinerary['destination'], 'Munnar');
    expect(itinerary['duration'], '2 days');
    final days = itinerary['dailyPlan'] as List;
    expect(days, hasLength(2));
    expect(days.first['day'], 1);
    expect((days.first['activities'] as List).first, {
      'time': '5:00 am',
      'description': 'Leave before the Tambaram traffic',
    });
  });

  test('says how many plans are left', () {
    expect(plansLeftLabel(3), '3 plans left today');
    expect(plansLeftLabel(1), '1 plan left today');
    expect(plansLeftLabel(0), "You've used today's plans. More tomorrow.");
  });

  test('error messages are written for a rider', () {
    expect(
      plannerErrorMessage(429, {
        'message': "You have used today's 3 plans. More tomorrow.",
      }),
      "You have used today's 3 plans. More tomorrow.",
    );
    expect(
      plannerErrorMessage(400, {
        'message': ['prompt must be longer than or equal to 8 characters'],
      }),
      'Say where you are riding from and to, and for how many days.',
    );
    expect(
      plannerErrorMessage(null, null),
      'No connection. Check your signal and try again.',
    );
    expect(
      plannerErrorMessage(500, '<html>'),
      "Couldn't make a plan just now. Try again in a moment.",
    );
  });
}
