import 'package:flutter/foundation.dart';

/// Ticks whenever a ride was created, edited, cancelled, deleted, joined or
/// left, or changed status. Any screen that shows a list of rides listens
/// and reloads its own data, so a ride deleted on its own page does not stay
/// in the lists until a pull to refresh. The value means nothing by itself.
final ValueNotifier<int> ridesChanged = ValueNotifier<int>(0);

/// Tells every list of rides to reload.
void notifyRidesChanged() => ridesChanged.value++;

/// Rides this phone has learned are gone since the app started: deleted by
/// their host, or no longer the viewer's to see. A screen that holds a copy
/// of a list made earlier (search results) leaves these out.
final Set<String> _goneRides = <String>{};

/// Whether [rideId] is known to be gone.
bool rideIsGone(Object? rideId) => _goneRides.contains('$rideId');

/// Notes that [rideId] is gone, and tells every list of rides to reload.
void notifyRideGone(String rideId) {
  _goneRides.add(rideId);
  notifyRidesChanged();
}
