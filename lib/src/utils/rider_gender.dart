/// Women-only and men-only rides: what a rider told us about themselves, and
/// the words the app uses around it.
///
/// A rider's answer is private. It is shown to its owner only (the Gender row
/// in Edit profile and the question sheet) and sent in one request only: the
/// profile save that sets it. Nothing here draws anyone else's.
library;

/// What a rider answered to "Which fits you?".
enum RiderGender {
  female('female'),
  male('male'),
  undisclosed('undisclosed');

  const RiderGender(this.apiValue);

  /// What `PATCH /users/profile` takes and `GET /users/profile` sends.
  final String apiValue;

  /// Null for a rider who was never asked, and for anything unknown.
  static RiderGender? fromApi(Object? raw) {
    final value = '${raw ?? ''}'.trim().toLowerCase();
    for (final g in RiderGender.values) {
      if (g.apiValue == value) return g;
    }
    return null;
  }
}

/// The option's words in the question sheet.
String riderGenderOption(RiderGender gender) => switch (gender) {
      RiderGender.female => 'Woman',
      RiderGender.male => 'Man',
      RiderGender.undisclosed => "I'd rather not say",
    };

/// The value on the Gender row in Edit profile.
String riderGenderLabel(RiderGender? gender) => switch (gender) {
      RiderGender.female => 'Woman',
      RiderGender.male => 'Man',
      RiderGender.undisclosed => 'Rather not say',
      null => 'Not set',
    };

/// Who a ride is only for, from its `genderPreference`: women for
/// `female_only`, men for `male_only`, null for a ride open to anyone.
RiderGender? rideOnlyFor(Object? genderPreference) =>
    switch ('${genderPreference ?? ''}'.trim().toLowerCase()) {
      'female_only' => RiderGender.female,
      'male_only' => RiderGender.male,
      _ => null,
    };

/// [rideOnlyFor] of a ride as the API sends it.
RiderGender? rideOnlyForOf(Object? ride) =>
    ride is Map ? rideOnlyFor(ride['genderPreference']) : null;

String _plural(RiderGender only) =>
    only == RiderGender.female ? 'women' : 'men';

/// "Women only" or "Men only": the chip on the ride page.
String rideOnlyChipLabel(RiderGender only) =>
    only == RiderGender.female ? 'Women only' : 'Men only';

/// "This ride is for women riders". With [only] null the ride did not say
/// which, so the line does not either.
String rideForRidersLine(RiderGender? only) => only == null
    ? 'This ride is for some riders only'
    : 'This ride is for ${_plural(only)} riders';

/// Whether a rider who answered [mine] may host a ride only for [only].
bool mayHostRideFor(RiderGender only, RiderGender? mine) => mine == only;

/// What the host is told when their own answer does not fit the ride.
String hostMustMatchLine(RiderGender only) => only == RiderGender.female
    ? 'Only a woman can host a women-only ride.'
    : 'Only a man can host a men-only ride.';

/// The note under the who-can-join control while a ride is restricted.
String restrictedRideNote(RiderGender only) =>
    'Only ${_plural(only)} riders will see this ride and be able to ask to '
    'join. Riders tell us this themselves. Flettra does not check ID.';

/// Why riders cannot be added up front to a restricted ride.
String ridersAskThemselvesHint(RiderGender only) =>
    'Riders ask to join a ${_plural(only)}-only ride themselves.';

/// Why the ride page holds things back from this viewer.
enum RideJoinGate {
  /// The viewer was never asked: answering may open the ride.
  askGender,

  /// The viewer's answer does not fit the ride.
  notForYou,
}

/// The ride's `joinGate`. A server that predates it sends none: no gate.
RideJoinGate? rideJoinGateOf(Object? ride) {
  if (ride is! Map) return null;
  return switch ('${ride['joinGate'] ?? ''}'.trim().toLowerCase()) {
    'ask_gender' => RideJoinGate.askGender,
    'not_for_you' => RideJoinGate.notForYou,
    _ => null,
  };
}
