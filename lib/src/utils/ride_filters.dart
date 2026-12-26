/// Reading rides for the lists that show them: when one leaves, how long it
/// is, how far away it starts, and whether it passes a filter or a search.
///
/// Kept apart from the screens so every rule here can be tested without one.
library;

import 'dart:math' as math;

import 'money.dart';
import 'ride_days.dart';
import 'ride_status.dart';

// ─── What a ride says about itself ───────────────────────────────────────────

String _text(Object? ride, String key) =>
    ride is Map ? (ride[key]?.toString().trim() ?? '') : '';

/// When the ride leaves, in the phone's own time. The leaving time is added
/// when the ride carries one and its date does not.
DateTime? rideDeparture(Object? ride) {
  final raw = _text(ride, 'departureDate');
  if (raw.isEmpty) return null;
  final date = DateTime.tryParse(raw)?.toLocal();
  if (date == null) return null;
  if (date.hour != 0 || date.minute != 0) return date;
  final clock = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(_text(ride, 'departureTime'));
  if (clock == null) return date;
  return DateTime(date.year, date.month, date.day, int.parse(clock[1]!), int.parse(clock[2]!));
}

/// How many days the ride is: what it was published with, else what its two
/// dates work out to, else one.
int rideLengthDays(Object? ride) {
  final said = int.tryParse(_text(ride, 'duration'));
  if (said != null && said > 0) return said;
  final leave = rideDeparture(ride);
  final back = DateTime.tryParse(_text(ride, 'arrivalDate'))?.toLocal();
  if (leave == null || back == null) return 1;
  return rideDays(leave, back);
}

/// `bike`, `car`, `bus` or `train`, whatever spelling the ride was saved with.
String rideMode(Object? ride) {
  final mode = _text(ride, 'transportMode').toLowerCase();
  return switch (mode) {
    'bike' || 'motorcycle' || 'motorbike' || 'two_wheeler' => 'bike',
    '' => 'car',
    _ => mode,
  };
}

String rideModeLabel(Object? ride) {
  final mode = rideMode(ride);
  return mode[0].toUpperCase() + mode.substring(1);
}

/// The ride's own name, or its route when it has none.
String rideTitle(Object? ride) {
  final name = _text(ride, 'name').isNotEmpty ? _text(ride, 'name') : _text(ride, 'title');
  if (name.isNotEmpty) return name;
  final route = rideRoute(ride);
  return route.isEmpty ? 'Ride' : route;
}

/// "Chennai to Pondicherry".
String rideRoute(Object? ride) {
  final origin = _text(ride, 'origin');
  final dest = _text(ride, 'destination');
  if (origin.isNotEmpty && dest.isNotEmpty) return '$origin to $dest';
  return origin.isNotEmpty ? origin : dest;
}

/// The amount the ride asks for, or zero when none was set.
double ridePrice(Object? ride) => double.tryParse(_text(ride, 'pricePerSeat')) ?? 0;

int rideSeatsOpen(Object? ride) => int.tryParse(_text(ride, 'seatsAvailable')) ?? 0;

/// Whether [userId] hosts this ride or has joined it.
bool rideIsMine(Object? ride, String? userId) {
  if (ride is! Map || userId == null || userId.isEmpty) return false;
  if (rideIsHostedBy(ride, userId)) return true;
  final passengers = ride['passengers'];
  return passengers is List && passengers.any((p) => p is Map && p['id']?.toString() == userId);
}

/// Whether [userId] is the one who posted this ride.
bool rideIsHostedBy(Object? ride, String? userId) {
  if (ride is! Map || userId == null || userId.isEmpty) return false;
  if (ride['driverId']?.toString() == userId) return true;
  for (final key in const ['driver', 'creator', 'host']) {
    final person = ride[key];
    if (person is Map && person['id']?.toString() == userId) return true;
  }
  return ride['creatorId']?.toString() == userId;
}

DateTime _dayOf(DateTime at) => DateTime(at.year, at.month, at.day);

/// Not finished, and leaving today or later.
bool rideIsUpcoming(Object? ride, {DateTime? now}) {
  if (rideIsOver(ride)) return false;
  final leaves = rideDeparture(ride);
  if (leaves == null) return false;
  return !_dayOf(leaves).isBefore(_dayOf(now ?? DateTime.now()));
}

/// Leaving within [days] days from today, today included.
bool rideLeavesWithin(Object? ride, int days, {DateTime? now}) {
  final leaves = rideDeparture(ride);
  if (leaves == null || !rideIsUpcoming(ride, now: now)) return false;
  final today = _dayOf(now ?? DateTime.now());
  return _dayOf(leaves).difference(today).inHours <= days * 24 + 2;
}

/// Leaves on a Saturday or a Sunday.
bool rideLeavesOnWeekend(Object? ride) {
  final leaves = rideDeparture(ride);
  return leaves != null &&
      (leaves.weekday == DateTime.saturday || leaves.weekday == DateTime.sunday);
}

/// Rides on the road lead, then the ones still to leave, soonest first. A
/// ride whose date has gone by without it starting comes after those, most
/// recent first, and a ride with no date is last.
int compareSoonest(Object? a, Object? b, {DateTime? now}) {
  final roadA = rideIsOnRoad(a), roadB = rideIsOnRoad(b);
  if (roadA != roadB) return roadA ? -1 : 1;

  final leavesA = rideDeparture(a), leavesB = rideDeparture(b);
  final today = _dayOf(now ?? DateTime.now());
  int group(DateTime? leaves) =>
      leaves == null ? 2 : (_dayOf(leaves).isBefore(today) && !roadA ? 1 : 0);
  final groupA = group(leavesA), groupB = group(leavesB);
  if (groupA != groupB) return groupA - groupB;
  if (leavesA == null || leavesB == null) return 0;
  return groupA == 1 ? leavesB.compareTo(leavesA) : leavesA.compareTo(leavesB);
}

// ─── Distance ────────────────────────────────────────────────────────────────

/// A ride starting within this many kilometres of the rider is "nearby": a
/// start you can reach on the morning of the ride.
const double nearbyKm = 60;

/// Kilometres between two points, as the crow flies.
double kmBetween(double lat1, double lng1, double lat2, double lng2) {
  const earthKm = 6371.0;
  double rad(double degrees) => degrees * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final a = math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLng / 2), 2);
  return earthKm * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

/// "Chennai" from "Chennai, Tamil Nadu, India".
String cityOf(String place) => place.split(',').first.trim();

/// Whether the ride's start is written as being in [city].
bool rideStartsIn(Object? ride, String? city) {
  final wanted = foldText(cityOf(city ?? ''));
  if (wanted.isEmpty) return false;
  return foldText(_text(ride, 'origin')).contains(wanted);
}

/// Nearby by the map when the distance is known, and by name either way, so
/// a ride from the rider's own city is never left out by a poor map match.
bool rideIsNearby(Object? ride, {double? km, String? city}) =>
    (km != null && km <= nearbyKm) || rideStartsIn(ride, city);

/// "Under 1 km", "12 km", "1,240 km".
String distanceLabel(double km) {
  if (km < 1) return 'Under 1 km';
  return '${formatRupees(km.round())} km';
}

/// Where a ride starts from the rider, in words: "In Chennai" when it starts
/// in their own city, else "12 km away". [short] is for a crowded line:
/// "Nearby" and "12 km". Null when nothing is known.
///
/// A start in the rider's own city is never given in kilometres. Rides are
/// placed by the name of the city they start from, so within a city the
/// number would be a guess.
String? rideWhere(Object? ride, {double? km, String? city, bool short = false}) {
  if (rideStartsIn(ride, city)) return short ? 'Nearby' : 'In ${cityOf(city!)}';
  if (km == null) return null;
  if (km < 1) return short ? 'Nearby' : 'Very close';
  return short ? distanceLabel(km) : '${distanceLabel(km)} away';
}

/// Nearby rides first, each group soonest first.
///
/// [now] is today unless given; a test passes its own so the order does not
/// change as the calendar moves on.
List<T> nearbyThenSoonest<T>(
  Iterable<T> rides,
  bool Function(T ride) nearby, {
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  return rides.toList()
    ..sort((a, b) {
      final nearA = nearby(a), nearB = nearby(b);
      if (nearA != nearB) return nearA ? -1 : 1;
      return compareSoonest(a, b, now: today);
    });
}

// ─── Filters ─────────────────────────────────────────────────────────────────

/// The one-tap filters above a ride list.
enum RideQuick {
  leavingSoon('Leaving soon'),
  nearby('Nearby'),
  oneDay('1 day'),
  weekend('Weekend');

  const RideQuick(this.label);
  final String label;
}

/// "Leaving soon" means within this many days.
const int leavingSoonDays = 7;

enum TripLength {
  day('1 day'),
  short('2 to 3 days'),
  long('4 days or more');

  const TripLength(this.label);
  final String label;

  bool holds(int days) => switch (this) {
        day => days <= 1,
        short => days == 2 || days == 3,
        long => days >= 4,
      };
}

/// Everything a rider has asked a ride list to narrow down to.
class RideFilter {
  const RideFilter({
    this.quick = const {},
    this.lengths = const {},
    this.modes = const {},
    this.maxBudget,
    this.seatsOpen = false,
  });

  final Set<RideQuick> quick;
  final Set<TripLength> lengths;

  /// [rideMode] values. Empty means any vehicle.
  final Set<String> modes;

  /// Rides asking for this much or less. Null means any amount.
  final int? maxBudget;
  final bool seatsOpen;

  /// How many of the choices behind the Filters button are switched on.
  int get sheetCount =>
      lengths.length + modes.length + (maxBudget == null ? 0 : 1) + (seatsOpen ? 1 : 0);

  bool get isEmpty => quick.isEmpty && sheetCount == 0;

  RideFilter toggled(RideQuick chip) {
    final next = {...quick};
    if (!next.remove(chip)) next.add(chip);
    return RideFilter(quick: next, lengths: lengths, modes: modes, maxBudget: maxBudget, seatsOpen: seatsOpen);
  }

  /// The same quick chips with the sheet's choices replaced.
  RideFilter withSheet({
    required Set<TripLength> lengths,
    required Set<String> modes,
    required int? maxBudget,
    required bool seatsOpen,
  }) =>
      RideFilter(quick: quick, lengths: lengths, modes: modes, maxBudget: maxBudget, seatsOpen: seatsOpen);

  /// Whether [ride] passes every choice that is on. [km] is how far away it
  /// starts and [city] the rider's own, for the Nearby chip.
  bool matches(Object? ride, {double? km, String? city, DateTime? now}) {
    final days = rideLengthDays(ride);
    if (quick.contains(RideQuick.leavingSoon) &&
        !(rideIsOnRoad(ride) || rideLeavesWithin(ride, leavingSoonDays, now: now))) {
      return false;
    }
    if (quick.contains(RideQuick.nearby) && !rideIsNearby(ride, km: km, city: city)) return false;
    if (quick.contains(RideQuick.oneDay) && days > 1) return false;
    if (quick.contains(RideQuick.weekend) && !rideLeavesOnWeekend(ride)) return false;

    if (lengths.isNotEmpty && !lengths.any((length) => length.holds(days))) return false;
    if (modes.isNotEmpty && !modes.contains(rideMode(ride))) return false;
    if (maxBudget != null) {
      // A ride with no amount set cannot be said to be within a budget.
      final price = ridePrice(ride);
      if (price <= 0 || price > maxBudget!) return false;
    }
    if (seatsOpen && !(rideSeatsOpen(ride) > 0 && rideTakesRequests(ride))) return false;
    return true;
  }
}

// ─── Search ──────────────────────────────────────────────────────────────────

/// Lower case with everything but letters and digits turned into single
/// spaces, so "Chennai,TN" and "chennai tn" are the same text.
String foldText(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

/// Which part of a ride a search matched.
enum RideField { to, from, name }

/// A ride a search found, and where.
class RideHit {
  const RideHit({
    required this.ride,
    required this.field,
    required this.rank,
    required this.inFrom,
    required this.inTo,
  });

  final Object ride;

  /// The part that matched best.
  final RideField field;

  /// Lower is a closer match.
  final int rank;

  /// Whether the start, and the destination, matched at all.
  final bool inFrom;
  final bool inTo;
}

/// How closely [text] matches [query], both already folded. Null is no match.
int? _closeness(String text, String query) {
  if (text.isEmpty || query.isEmpty) return null;
  if (text == query) return 0;
  if (text.startsWith(query)) return 1;
  if (text.contains(' $query')) return 2;
  if (text.contains(query)) return 3;
  return null;
}

/// The rides [query] finds, closest match first and the soonest to leave
/// first among equals. Where a ride is going counts ahead of where it starts,
/// and both ahead of its name. Several words may be spread over the three:
/// "chennai goa" finds a ride from Chennai to Goa.
List<RideHit> searchRides(Iterable<Object?> rides, String query, {DateTime? now}) {
  final wanted = foldText(query);
  if (wanted.isEmpty) return const [];
  final words = wanted.split(' ');

  final hits = <RideHit>[];
  for (final ride in rides) {
    if (ride is! Map) continue;
    final texts = {
      RideField.to: foldText(_text(ride, 'destination')),
      RideField.from: foldText(_text(ride, 'origin')),
      RideField.name: foldText(_text(ride, 'name')),
    };

    RideField? best;
    int? bestRank;
    for (final field in RideField.values) {
      final rank = _closeness(texts[field]!, wanted);
      if (rank != null && (bestRank == null || rank < bestRank)) {
        best = field;
        bestRank = rank;
      }
    }

    var inFrom = _closeness(texts[RideField.from]!, wanted) != null;
    var inTo = _closeness(texts[RideField.to]!, wanted) != null;

    if (best == null && words.length > 1) {
      // No part holds the whole phrase: accept every word found somewhere.
      final all = texts.values.join(' ');
      if (words.every(all.contains)) {
        inFrom = words.any(texts[RideField.from]!.contains);
        inTo = words.any(texts[RideField.to]!.contains);
        best = inTo ? RideField.to : (inFrom ? RideField.from : RideField.name);
        bestRank = 4;
      }
    }

    if (best == null) continue;
    hits.add(RideHit(ride: ride, field: best, rank: bestRank!, inFrom: inFrom, inTo: inTo));
  }

  int standing(RideHit hit) => rideIsOver(hit.ride) ? 1 : 0;
  hits.sort((a, b) {
    // A finished ride is still findable, but never ahead of one you can join.
    if (standing(a) != standing(b)) return standing(a) - standing(b);
    if (a.rank != b.rank) return a.rank - b.rank;
    return compareSoonest(a.ride, b.ride, now: now);
  });
  return hits;
}

/// A piece of text and whether it is part of what was searched for.
typedef TextPart = ({String text, bool hit});

/// [text] cut into the pieces that match [query] and the pieces between, for
/// showing the match in bold. The words of the query are marked separately.
List<TextPart> highlightParts(String text, String query) {
  final words = query
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((word) => word.isNotEmpty)
      .toSet();
  if (text.isEmpty || words.isEmpty) return [(text: text, hit: false)];

  final pattern = RegExp(
    (words.toList()..sort((a, b) => b.length - a.length)).map(RegExp.escape).join('|'),
    caseSensitive: false,
  );
  final parts = <TextPart>[];
  var at = 0;
  for (final match in pattern.allMatches(text)) {
    if (match.start > at) parts.add((text: text.substring(at, match.start), hit: false));
    parts.add((text: text.substring(match.start, match.end), hit: true));
    at = match.end;
  }
  if (at < text.length) parts.add((text: text.substring(at), hit: false));
  return parts;
}

/// The one place every value names, such as "Chennai" for "Chennai" and
/// "Chennai, Tamil Nadu". Null when they name different places.
String? sharedPlace(Iterable<String> places) {
  String? shared;
  for (final place in places) {
    final city = cityOf(place);
    if (city.isEmpty) continue;
    if (shared == null) {
      shared = city;
    } else if (foldText(shared) != foldText(city)) {
      return null;
    }
  }
  return shared;
}
