import 'package:flettra_mobile/src/utils/car_ride.dart';
import 'package:flettra_mobile/src/utils/ride_status.dart';
import 'package:flettra_mobile/src/widgets/ride/ride_bar_kind.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a car trip is, read from a ride as the server sends it.
void main() {
  Map<String, dynamic> car({
    int? cars = 2,
    int? people = 4,
    int seats = 3,
    String? joinMode = 'either',
  }) =>
      {
        'id': 'r1',
        'transportMode': 'car',
        'carCount': cars,
        'peopleCount': people,
        'seatsAvailable': seats,
        'joinMode': joinMode,
        'status': 'scheduled',
      };

  const bike = {'id': 'r2', 'transportMode': 'bike', 'seatsAvailable': 3};

  group('reading a ride', () {
    test('only a ride that says car is a car trip', () {
      expect(isCarRide(car()), isTrue);
      expect(isCarRide(bike), isFalse);
      expect(isCarRide({'id': 'old'}), isFalse);
      expect(isCarRide(null), isFalse);
      expect(isCarRide({'transportMode': 'CAR'}), isTrue);
    });

    test('counts are null on a bike ride and on a car ride that never said',
        () {
      expect(carCountOf(car()), 2);
      expect(peopleCountOf(car()), 4);
      expect(carCountOf(car(cars: null)), isNull);
      expect(peopleCountOf(car(people: null)), isNull);
      // A bike ride never has them, whatever the row carries.
      expect(carCountOf({...bike, 'carCount': 3}), isNull);
      expect(peopleCountOf({...bike, 'peopleCount': 3}), isNull);
    });

    test('how people may join, with "take a seat" when the ride does not say',
        () {
      expect(joinModeOf(car()), CarJoinMode.either);
      expect(joinModeOf(car(joinMode: 'car')), CarJoinMode.car);
      expect(joinModeOf(car(joinMode: null)), CarJoinMode.seat);
      expect(CarJoinMode.seat.takesSeats, isTrue);
      expect(CarJoinMode.seat.takesCars, isFalse);
      expect(CarJoinMode.car.takesSeats, isFalse);
      expect(CarJoinMode.car.takesCars, isTrue);
      expect(CarJoinMode.either.takesSeats, isTrue);
      expect(CarJoinMode.either.takesCars, isTrue);
    });

    test('open seats are never below zero', () {
      expect(openSeatsOf(car(seats: -2)), 0);
      expect(openSeatsOf(car(seats: 5)), 5);
    });
  });

  group('what a car trip leaves out', () {
    test('no live positions on any car trip; a bike ride keeps them', () {
      expect(ridesWithLivePositions(car()), isFalse);
      expect(ridesWithLivePositions(car(cars: 1)), isFalse);
      expect(ridesWithLivePositions(bike), isTrue);
      expect(ridesWithLivePositions({'id': 'old'}), isTrue);
    });

    test('signals and ride talk only between cars', () {
      expect(ridesWithSignals(car(cars: 2)), isTrue);
      expect(ridesWithSignals(car(cars: 1)), isFalse);
      // A car ride that never said how many cars is one car.
      expect(ridesWithSignals(car(cars: null)), isFalse);
      expect(ridesWithSignals(bike), isTrue);
    });
  });

  group('words', () {
    test('cars, people and open seats', () {
      expect(carsLabel(1), '1 car');
      expect(carsLabel(3), '3 cars');
      expect(goingLabel(4), '4 going');
      expect(openSeatsLabel(0), 'No seats open');
      expect(openSeatsLabel(1), '1 seat open');
      expect(openSeatsLabel(3), '3 seats open');
    });

    test('a request says how many, and seats or own car', () {
      expect(partyLine({'partySize': 3}, carRide: true),
          '3 people · needs 3 seats');
      expect(partyLine({'partySize': 1}, carRide: true),
          '1 person · needs 1 seat');
      expect(
          partyLine({'partySize': 2, 'bringsCar': true, 'carSeats': 2},
              carRide: true),
          '2 people · own car, 2 free seats');
      expect(
          partyLine({'partySize': 2, 'bringsCar': true, 'carSeats': 1},
              carRide: true),
          '2 people · own car, 1 free seat');
      expect(partyLine({'partySize': 1, 'bringsCar': true}, carRide: true),
          '1 person · own car');
      // Nothing on a bike ride.
      expect(partyLine({'partySize': 3}, carRide: false), isNull);
    });

    test('someone on the trip: only when it says more than one seat', () {
      expect(joinerLine({'partySize': 1}, carRide: true), isNull);
      expect(joinerLine({'partySize': 3}, carRide: true), '3 people');
      expect(joinerLine({'partySize': 2, 'bringsCar': true}, carRide: true),
          '2 people · own car');
      expect(joinerLine({'partySize': 1, 'bringsCar': true}, carRide: true),
          'own car');
      expect(joinerLine({'partySize': 3}, carRide: false), isNull);
    });

    test('the pickup point, or nothing', () {
      expect(pickupOf({'pickupPlace': ' Tambaram '}), 'Tambaram');
      expect(pickupOf({'pickupPlace': ''}), isNull);
      expect(pickupOf({}), isNull);
    });

    test('a car trip counts people going, a bike ride counts riders', () {
      expect(
          rideRidingLabel({
            ...car(people: 6),
            'passengers': [
              {'id': 'a'}
            ],
          }),
          '6 going');
      // A car ride from before the app asked: the host and who joined.
      expect(
          rideRidingLabel({
            ...car(people: null),
            'passengers': [
              {'id': 'a'}
            ],
          }),
          '2 going');
      expect(
          rideRidingLabel({
            ...bike,
            'passengers': [
              {'id': 'a'}
            ],
          }),
          '2 riding');
    });
  });

  group('the bar under a car trip', () {
    RideBarKind bar(Map ride) =>
        rideBarKind(ride, isHost: false, isMember: false);

    test('no seat left but cars welcome: a stranger can still ask', () {
      expect(bar(car(seats: 0, joinMode: 'either')), RideBarKind.request);
      expect(bar(car(seats: 0, joinMode: 'car')), RideBarKind.request);
    });

    test('no seat left on a seats-only trip is full, as on a bike ride', () {
      expect(bar(car(seats: 0, joinMode: 'seat')), RideBarKind.full);
      expect(bar(car(seats: 0, joinMode: null)), RideBarKind.full);
      expect(bar({...bike, 'seatsAvailable': 0, 'status': 'scheduled'}),
          RideBarKind.full);
    });

    test('with seats open it asks, whatever the way in', () {
      expect(bar(car(seats: 2, joinMode: 'seat')), RideBarKind.request);
    });
  });
}
