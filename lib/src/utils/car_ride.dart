/// What a car trip is, read from a ride as the server sends it.
///
/// A car trip counts cars and people, not only seats. It has no live
/// positions: its map shows the route, hazards and weather. With one car
/// everyone is in the same cabin, so the quick signals and ride talk are
/// hidden; with two or more they stay, car to car.
library;

/// How people may join a car trip.
enum CarJoinMode {
  seat('seat', 'Take a seat'),
  car('car', 'Bring a car'),
  either('either', 'Either');

  const CarJoinMode(this.apiValue, this.label);

  final String apiValue;
  final String label;

  /// Whether a joiner may ask for seats in a car already going.
  bool get takesSeats => this != CarJoinMode.car;

  /// Whether a joiner may come in their own car.
  bool get takesCars => this != CarJoinMode.seat;

  static CarJoinMode of(Object? raw) {
    final value = '${raw ?? ''}'.toLowerCase();
    return CarJoinMode.values.firstWhere(
      (m) => m.apiValue == value,
      orElse: () => CarJoinMode.seat,
    );
  }
}

/// The limits of the form, the same ones the server keeps.
const int carCountMax = 20;
const int peopleCountMax = 99;
const int carSeatsMax = 20;
const int partySizeMax = 20;
const int joinerCarSeatsMax = 10;

int? _int(Object? v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse('${v ?? ''}');
}

/// Whether [ride] goes by car. A ride that names no mode is a bike ride
/// here: every ride the app made before cars had their own flow said so.
bool isCarRide(Object? ride) =>
    ride is Map && '${ride['transportMode'] ?? ''}'.toLowerCase() == 'car';

/// How many cars go on [ride], or null when the ride does not say (a bike
/// ride, or a car ride made before the app asked).
int? carCountOf(Object? ride) {
  if (!isCarRide(ride)) return null;
  final n = _int((ride as Map)['carCount']);
  return n != null && n > 0 ? n : null;
}

/// How many people go on [ride], or null when it does not say.
int? peopleCountOf(Object? ride) {
  if (!isCarRide(ride)) return null;
  final n = _int((ride as Map)['peopleCount']);
  return n != null && n > 0 ? n : null;
}

/// Seats still open to others, never below zero.
int openSeatsOf(Object? ride) {
  if (ride is! Map) return 0;
  final n = _int(ride['seatsAvailable']) ?? 0;
  return n < 0 ? 0 : n;
}

CarJoinMode joinModeOf(Object? ride) =>
    CarJoinMode.of(ride is Map ? ride['joinMode'] : null);

/// Two or more cars: the signals and ride talk between cars are worth having.
bool isConvoy(Object? ride) => (carCountOf(ride) ?? 1) >= 2;

/// Whether [ride] shows where its riders are. Never for a car trip.
bool ridesWithLivePositions(Object? ride) => !isCarRide(ride);

/// Whether the quick signals and ride talk belong on [ride]: always on a
/// bike ride, and on a car trip only between cars.
bool ridesWithSignals(Object? ride) => !isCarRide(ride) || isConvoy(ride);

/// "2 cars", "1 car".
String carsLabel(int cars) => cars == 1 ? '1 car' : '$cars cars';

/// "4 going", "1 going".
String goingLabel(int people) => '$people going';

/// "3 seats open", "1 seat open", "No seats open".
String openSeatsLabel(int seats) => switch (seats) {
      <= 0 => 'No seats open',
      1 => '1 seat open',
      _ => '$seats seats open',
    };

/// What a joiner brought with them, for the host's list of requests and the
/// people on the trip: "3 people · needs 3 seats", "2 people · own car, 2
/// free seats", or null for one person taking one seat on a ride that is not
/// a car trip.
String? partyLine(Object? row, {required bool carRide}) {
  if (!carRide || row is! Map) return null;
  final size = (_int(row['partySize']) ?? 1).clamp(1, partySizeMax);
  final people = size == 1 ? '1 person' : '$size people';
  if (row['bringsCar'] == true) {
    final free = _int(row['carSeats']) ?? 0;
    if (free <= 0) return '$people · own car';
    return '$people · own car, $free free ${free == 1 ? 'seat' : 'seats'}';
  }
  return '$people · ${size == 1 ? 'needs 1 seat' : 'needs $size seats'}';
}

/// The same, for someone already on the trip, and only when it says more
/// than "one person in one seat": "3 people", "2 people · own car".
String? joinerLine(Object? row, {required bool carRide}) {
  if (!carRide || row is! Map) return null;
  final size = (_int(row['partySize']) ?? 1).clamp(1, partySizeMax);
  final own = row['bringsCar'] == true;
  if (size == 1 && !own) return null;
  return [
    if (size > 1) '$size people',
    if (own) 'own car',
  ].join(' · ');
}

/// Where a joiner asked to be picked up, or null.
String? pickupOf(Object? row) {
  if (row is! Map) return null;
  final place = '${row['pickupPlace'] ?? ''}'.trim();
  return place.isEmpty ? null : place;
}
