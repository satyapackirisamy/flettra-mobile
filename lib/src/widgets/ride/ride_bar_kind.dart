import '../../utils/car_ride.dart';
import '../../utils/rider_gender.dart';
import '../../utils/ride_status.dart';

/// What the bar at the foot of the ride page offers, by who is looking.
enum RideBarKind {
  /// A stranger who can still ask: price on the left, "Request to join".
  request,

  /// A stranger whose request is waiting: "Request sent", who has not
  /// answered yet, and the way to take it back.
  requestSent,

  /// Someone the host took off this ride: one line saying so, no button.
  removed,

  /// A women-only or men-only ride the viewer's own answer does not fit: one
  /// line saying who the ride is for, no button.
  notForYou,

  /// A women-only or men-only ride, and the viewer was never asked which fits
  /// them: who the ride is for, and the way to answer.
  askGender,

  /// A stranger the host said no to: one quiet line, no button.
  declined,

  /// A stranger, no seats left: "Ride is full".
  full,

  /// A stranger on a ride that started, ended or was called off.
  closed,

  /// The host, before setting off.
  start,

  /// The host, stopped on the way.
  resume,

  /// The host, after the ride, with a rider still to rate.
  rateRiders,

  /// A member, after the ride, the host not rated yet.
  rateHost,

  /// Nothing to show: a member before or during the ride, the host on the road,
  /// or anyone in the ride once they have rated everyone they can.
  none,
}

/// The request the viewer has on this ride: the one the page fetched or just
/// sent wins, then the `myRequestStatus` the ride itself carries.
String? rideRequestStatus(Map ride, Map? myRequest) {
  final fetched = myRequest?['status']?.toString().toLowerCase();
  if (fetched != null && fetched.isNotEmpty) return fetched;
  // A request was just sent and the server answered without a status.
  if (myRequest != null) return 'pending';
  final carried = ride['myRequestStatus']?.toString().toLowerCase();
  return (carried == null || carried.isEmpty || carried == 'null')
      ? null
      : carried;
}

int rideSeatsLeft(Map ride) {
  final raw = ride['seatsAvailable'];
  if (raw is num) return raw.toInt();
  return int.tryParse('${raw ?? ''}') ?? 0;
}

/// Which bar the ride page shows.
///
/// [ratedEveryone] is true once the viewer of a completed ride has nobody left
/// to rate (read from the ride's ratings); the bar then stops asking.
RideBarKind rideBarKind(
  Map ride, {
  required bool isHost,
  required bool isMember,
  String? requestStatus,
  bool ratedEveryone = false,
}) {
  final status = (ride['status'] ?? 'scheduled').toString().toLowerCase();

  if (isHost) {
    return switch (status) {
      'scheduled' => RideBarKind.start,
      'paused' => RideBarKind.resume,
      'completed' =>
        ratedEveryone ? RideBarKind.none : RideBarKind.rateRiders,
      _ => RideBarKind.none,
    };
  }
  if (isMember) {
    return status == 'completed' && !ratedEveryone
        ? RideBarKind.rateHost
        : RideBarKind.none;
  }

  // Removed first: it is about the viewer, and stays true when the ride ends.
  if (rideRemovedMe(ride)) return RideBarKind.removed;
  if (rideJoinClosed(ride) != null) return RideBarKind.closed;
  switch (rideJoinGateOf(ride)) {
    case RideJoinGate.notForYou:
      return RideBarKind.notForYou;
    case RideJoinGate.askGender:
      return RideBarKind.askGender;
    case null:
      break;
  }
  if (requestStatus == 'rejected' || requestStatus == 'declined') {
    return RideBarKind.declined;
  }
  if (requestStatus == 'pending') return RideBarKind.requestSent;
  // A car trip with no seat left still takes people who bring a car.
  final carsWelcome = isCarRide(ride) && joinModeOf(ride).takesCars;
  if (rideSeatsLeft(ride) <= 0 && !carsWelcome) return RideBarKind.full;
  return RideBarKind.request;
}
