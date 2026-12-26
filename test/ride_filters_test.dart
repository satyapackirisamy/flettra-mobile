import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/utils/ride_filters.dart';

final _now = DateTime(2026, 12, 7, 10); // a Monday

String _day(int fromNow) =>
    _now.add(Duration(days: fromNow)).toIso8601String().substring(0, 10);

Map<String, dynamic> _ride(
  String id, {
  String origin = 'Chennai',
  String destination = 'Pondicherry',
  String? name,
  int leavesIn = 3,
  int days = 1,
  String mode = 'bike',
  String price = '1500.00',
  int seats = 2,
  String status = 'scheduled',
}) =>
    {
      'id': id,
      'name': name,
      'origin': origin,
      'destination': destination,
      'departureDate': _day(leavesIn),
      'departureTime': '06:30',
      'duration': days,
      'transportMode': mode,
      'pricePerSeat': price,
      'seatsAvailable': seats,
      'status': status,
      'driverId': 'host',
    };

void main() {
  group('reading a ride', () {
    test('the leaving time is added to a date that has none', () {
      final leaves = rideDeparture(_ride('a'))!;
      expect(leaves.hour, 6);
      expect(leaves.minute, 30);
    });

    test('days come from the ride, then from its dates', () {
      expect(rideLengthDays(_ride('a', days: 3)), 3);
      expect(
        rideLengthDays({'departureDate': '2026-12-12', 'arrivalDate': '2026-12-13'}),
        2,
      );
      expect(rideLengthDays({'departureDate': '2026-12-12'}), 1);
    });

    test('every spelling of a motorbike is a bike', () {
      expect(rideMode({'transportMode': 'Motorcycle'}), 'bike');
      expect(rideMode({'transportMode': 'car'}), 'car');
      expect(rideMode({}), 'car');
    });

    test('the host and a rider who joined both own the ride', () {
      final ride = {
        'driverId': 'h',
        'passengers': [
          {'id': 'p'},
        ],
      };
      expect(rideIsMine(ride, 'h'), isTrue);
      expect(rideIsMine(ride, 'p'), isTrue);
      expect(rideIsMine(ride, 'x'), isFalse);
      expect(rideIsHostedBy(ride, 'p'), isFalse);
      expect(rideIsHostedBy({'driver': {'id': 'h'}}, 'h'), isTrue);
    });
  });

  group('distance', () {
    test('Chennai to Pondicherry is about 135 km', () {
      final km = kmBetween(13.0827, 80.2707, 11.9416, 79.8083);
      expect(km, closeTo(136, 5));
    });

    test('nearby by the map or by the name of the city', () {
      final ride = _ride('a', origin: 'Chennai, Tamil Nadu');
      expect(rideIsNearby(ride, km: 12), isTrue);
      expect(rideIsNearby(ride, km: 300), isFalse);
      expect(rideIsNearby(ride, km: 300, city: 'Chennai'), isTrue);
      expect(rideIsNearby(ride, city: 'Madurai'), isFalse);
      expect(rideIsNearby(ride), isFalse);
    });

    test('labels', () {
      expect(distanceLabel(0.4), 'Under 1 km');
      expect(distanceLabel(12.4), '12 km');
      expect(distanceLabel(1240), '1,240 km');
    });

    test('nearby rides lead, each group soonest first', () {
      final rides = [
        _ride('far-soon', origin: 'Delhi', leavesIn: 1),
        _ride('near-late', leavesIn: 9),
        _ride('near-soon', leavesIn: 2),
        _ride('far-late', origin: 'Mumbai', leavesIn: 20),
      ];
      final sorted = nearbyThenSoonest(
          rides, (r) => rideStartsIn(r, 'Chennai'), now: _now);
      expect([for (final r in sorted) r['id']],
          ['near-soon', 'near-late', 'far-soon', 'far-late']);
    });

    test('in the rider\'s own city it is named, never measured', () {
      final local = _ride('a', origin: 'Chennai');
      expect(rideWhere(local, km: 0.2, city: 'Chennai'), 'In Chennai');
      expect(rideWhere(local, km: 0.2, city: 'Chennai', short: true), 'Nearby');
      final far = _ride('b', origin: 'Madurai');
      expect(rideWhere(far, km: 462, city: 'Chennai'), '462 km away');
      expect(rideWhere(far, km: 462, city: 'Chennai', short: true), '462 km');
      expect(rideWhere(far, city: 'Chennai'), isNull);
    });

    test('a ride whose date went by unstarted comes after those to come', () {
      final rides = [
        _ride('gone', leavesIn: -200),
        _ride('later', leavesIn: 20),
        _ride('gone-recently', leavesIn: -3),
        _ride('soon', leavesIn: 1),
      ]..sort((a, b) => compareSoonest(a, b, now: _now));
      expect([for (final r in rides) r['id']], ['soon', 'later', 'gone-recently', 'gone']);
    });

    test('a ride on the road leads the ones still to leave', () {
      final rides = [
        _ride('later', leavesIn: 1),
        _ride('riding', leavesIn: -1, status: 'ongoing'),
      ]..sort((a, b) => compareSoonest(a, b, now: _now));
      expect(rides.first['id'], 'riding');
    });
  });

  group('filters', () {
    test('nothing on lets every ride through', () {
      expect(const RideFilter().isEmpty, isTrue);
      expect(const RideFilter().matches(_ride('a'), now: _now), isTrue);
    });

    test('leaving soon is the next seven days', () {
      const filter = RideFilter(quick: {RideQuick.leavingSoon});
      expect(filter.matches(_ride('a', leavesIn: 7), now: _now), isTrue);
      expect(filter.matches(_ride('a', leavesIn: 8), now: _now), isFalse);
      expect(filter.matches(_ride('a', leavesIn: -1), now: _now), isFalse);
      expect(
        filter.matches(_ride('a', leavesIn: -1, status: 'ongoing'), now: _now),
        isTrue,
      );
    });

    test('one day and weekend', () {
      const oneDay = RideFilter(quick: {RideQuick.oneDay});
      expect(oneDay.matches(_ride('a', days: 1), now: _now), isTrue);
      expect(oneDay.matches(_ride('a', days: 2), now: _now), isFalse);

      // _now is a Monday, so five days on is a Saturday.
      const weekend = RideFilter(quick: {RideQuick.weekend});
      expect(weekend.matches(_ride('a', leavesIn: 5), now: _now), isTrue);
      expect(weekend.matches(_ride('a', leavesIn: 2), now: _now), isFalse);
    });

    test('nearby needs a distance or a matching city', () {
      const filter = RideFilter(quick: {RideQuick.nearby});
      expect(filter.matches(_ride('a'), km: 20, now: _now), isTrue);
      expect(filter.matches(_ride('a'), city: 'Chennai', now: _now), isTrue);
      expect(filter.matches(_ride('a'), now: _now), isFalse);
    });

    test('the sheet: length, vehicle, budget and seats together', () {
      const filter = RideFilter(
        lengths: {TripLength.short, TripLength.long},
        modes: {'bike'},
        maxBudget: 2000,
        seatsOpen: true,
      );
      expect(filter.sheetCount, 5);
      expect(filter.matches(_ride('a', days: 2), now: _now), isTrue);
      expect(filter.matches(_ride('a', days: 1), now: _now), isFalse);
      expect(filter.matches(_ride('a', days: 2, mode: 'car'), now: _now), isFalse);
      expect(filter.matches(_ride('a', days: 2, price: '2500'), now: _now), isFalse);
      expect(filter.matches(_ride('a', days: 2, seats: 0), now: _now), isFalse);
    });

    test('a ride with no amount is not within a budget', () {
      const filter = RideFilter(maxBudget: 2000);
      expect(filter.matches(_ride('a', price: '0'), now: _now), isFalse);
    });

    test('a chip toggles on and off and keeps the sheet', () {
      const start = RideFilter(seatsOpen: true);
      final on = start.toggled(RideQuick.nearby);
      expect(on.quick, {RideQuick.nearby});
      expect(on.seatsOpen, isTrue);
      expect(on.toggled(RideQuick.nearby).quick, isEmpty);
    });
  });

  group('search', () {
    final rides = [
      _ride('to-goa', origin: 'Mumbai', destination: 'Goa', leavesIn: 9),
      _ride('from-goa', origin: 'Goa', destination: 'Gokarna', leavesIn: 2),
      _ride('named', origin: 'Pune', destination: 'Hampi', name: 'Goa was the plan'),
      _ride('other', origin: 'Chennai', destination: 'Pondicherry'),
      _ride('old', origin: 'Mumbai', destination: 'Goa', leavesIn: -30, status: 'completed'),
    ];

    test('where it is going counts ahead of where it starts and its name', () {
      final hits = searchRides(rides, 'goa', now: _now);
      expect([for (final h in hits) (h.ride as Map)['id']],
          ['from-goa', 'to-goa', 'named', 'old']);
      expect(hits[0].field, RideField.from);
      expect(hits[1].field, RideField.to);
      expect(hits[2].field, RideField.name);
    });

    test('a finished ride is found, after the ones still open', () {
      final hits = searchRides(rides, 'mumbai');
      expect((hits.last.ride as Map)['id'], 'old');
    });

    test('the start and the destination are counted apart', () {
      final hits = searchRides(rides, 'goa', now: _now);
      expect(hits.where((h) => h.inFrom).length, 1);
      expect(hits.where((h) => h.inTo).length, 2);
    });

    test('several words may be spread over the route', () {
      final hits = searchRides(rides, 'chennai pondi');
      expect(hits.length, 1);
      expect((hits.single.ride as Map)['id'], 'other');
      expect(hits.single.inFrom && hits.single.inTo, isTrue);
    });

    test('case, commas and spaces do not matter', () {
      expect(searchRides(rides, '  GOA, ').length, 4);
      expect(searchRides(rides, ''), isEmpty);
      expect(searchRides(rides, 'zzz'), isEmpty);
    });

    test('the match is cut out for showing in bold', () {
      expect(highlightParts('Mumbai to Goa', 'goa'), [
        (text: 'Mumbai to ', hit: false),
        (text: 'Goa', hit: true),
      ]);
      expect(highlightParts('Chennai to Pondicherry', 'pondi chennai'), [
        (text: 'Chennai', hit: true),
        (text: ' to ', hit: false),
        (text: 'Pondi', hit: true),
        (text: 'cherry', hit: false),
      ]);
      expect(highlightParts('Hampi', ''), [(text: 'Hampi', hit: false)]);
    });

    test('one shared place, or none', () {
      expect(sharedPlace(['Chennai', 'Chennai, Tamil Nadu']), 'Chennai');
      expect(sharedPlace(['Chennai', 'Coimbatore']), isNull);
    });
  });
}
