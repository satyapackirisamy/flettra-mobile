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

  test('goes back to the server in the shape it came in', () {
    // Everything the server sends for a plan, as it sends it.
    final sent = server(over: {
      'about': 'Highway to Dindigul, then the ghat up into tea country.',
      'days': 2,
      'tips': ['Carry rain liners and a puncture kit', 'Fuel up at Theni'],
    });
    final json = RidePlan.from(sent)!.toJson();
    expect(json, sent);
    // And it reads back to the same plan, so a change can be asked of it.
    expect(RidePlan.from(json)!.toJson(), sent);

    final car = RidePlan.from(server(over: {
      'transportMode': 'car',
      'startDate': null,
    }))!
        .toJson();
    expect(car['transportMode'], 'car');
    expect(car['startDate'], isNull);
    expect(car.keys, [
      'title', 'about', 'origin', 'destination', 'transportMode', 'days',
      'riders', 'distanceKm', 'perHeadInr', 'startDate', 'dayPlans', 'tips',
    ]);
  });

  test('a day edited by hand changes that day and nothing else', () {
    final plan = RidePlan.from(server())!;
    final edited = plan.withDay(
      1,
      plan.dayPlans[1].edited(
        title: 'Munnar rest day',
        notes: const [PlanNote(time: '6:00 am', text: 'Tea estate walk')],
      ),
    );

    expect(edited.dayPlans[1].heading, 'Day 2 · Munnar rest day');
    expect(edited.dayPlans[1].notes.single.line, '6:00 am · Tea estate walk');
    // Its number and distance are the server's, not the rider's.
    expect(edited.dayPlans[1].day, 2);
    expect(edited.dayPlans[1].distanceKm, 0);
    expect(edited.dayPlans.first.toJson(), plan.dayPlans.first.toJson());
    expect(edited.days, 2);
    expect(edited.title, plan.title);
    expect(edited.tips, plan.tips);
    // The plan it came from is untouched.
    expect(plan.dayPlans[1].title, 'Munnar');

    // Both what is sent for a change and what is saved with the ride carry it.
    expect((edited.toJson()['dayPlans'] as List)[1], {
      'day': 2,
      'title': 'Munnar rest day',
      'distanceKm': 0,
      'notes': [
        {'time': '6:00 am', 'text': 'Tea estate walk'},
      ],
    });
    expect((edited.asItinerary['dailyPlan'] as List)[1], {
      'day': 2,
      'title': 'Munnar rest day',
      'activities': [
        {'time': '6:00 am', 'description': 'Tea estate walk'},
      ],
    });
  });

  test('a day left with no title is headed by its number alone', () {
    final day = RidePlan.from(server())!
        .dayPlans
        .first
        .edited(title: '', notes: const [PlanNote(time: '', text: 'Ride')]);
    expect(day.title, 'Day 1');
    expect(day.heading, 'Day 1');
  });

  test('words are stored on one line with single spaces', () {
    expect(cleanPlanText('  Fuel at\n Theni \t then  lunch '),
        'Fuel at Theni then lunch');
    expect(cleanPlanText('   '), '');
  });

  test('the limits on a day edited by hand are the server\'s', () {
    expect(maxPlanDayTitleLength, 80);
    expect(maxPlanNoteLength, 140);
    expect(maxPlanNoteTimeLength, 12);
    expect(maxPlanNotesPerDay, 5);
    expect(minPlanChangeLength, 4);
    expect(maxPlanChangeLength, 300);
  });

  test('says how many changes are left', () {
    expect(changesLeftLabel(9), '9 changes left today');
    expect(changesLeftLabel(1), '1 change left today');
  });

  test('says how many plans are left', () {
    expect(plansLeftLabel(3), '3 plans left today');
    // The day's limit is ten now; the line reads the same.
    expect(plansLeftLabel(10), '10 plans left today');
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

  test('error messages for a change are written for a rider too', () {
    // The server's own words, whichever status they came with.
    expect(
      plannerErrorMessage(
        422,
        {'message': 'Say what should change, for example "add a rest day in Munnar".'},
        change: true,
      ),
      'Say what should change, for example "add a rest day in Munnar".',
    );
    expect(
      plannerErrorMessage(
          429, {'message': 'The planner is busy. Try again in a minute.'},
          change: true),
      'The planner is busy. Try again in a minute.',
    );
    expect(
      plannerErrorMessage(
        400,
        {
          'message': ['change must be longer than or equal to 4 characters'],
        },
        change: true,
      ),
      'Say what should change.',
    );
    expect(
      plannerErrorMessage(502, '<html>', change: true),
      "Couldn't change the plan just now. Try again in a moment.",
    );
    expect(
      plannerErrorMessage(null, null, change: true),
      'No connection. Check your signal and try again.',
    );
  });
}
