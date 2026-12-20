import 'dart:async';

import 'package:flettra_mobile/src/services/ride_tracker_channel.dart';
import 'package:flettra_mobile/src/utils/ride_tracker_state.dart';

/// The lock-screen tracker without a phone: records every call.
class FakeRideTrackerPlatform implements RideTrackerPlatform {
  bool supported = true;

  /// What `start` answers.
  bool startResult = true;

  /// Every call in order: `isSupported`, `start:<rideId>`, `update`, `end`.
  final List<String> calls = [];
  final List<(String, RideTrackerState)> starts = [];
  final List<RideTrackerState> updates = [];
  int ends = 0;

  /// Synchronous, so a tap lands inside a widget test's fake time.
  final StreamController<String> taps =
      StreamController<String>.broadcast(sync: true);

  @override
  Stream<String> get opened => taps.stream;

  @override
  Future<bool> isSupported() async {
    calls.add('isSupported');
    return supported;
  }

  @override
  Future<bool> start(String rideId, RideTrackerState state) async {
    calls.add('start:$rideId');
    starts.add((rideId, state));
    return startResult;
  }

  @override
  Future<bool> update(RideTrackerState state) async {
    calls.add('update');
    updates.add(state);
    return true;
  }

  @override
  Future<void> end({bool immediate = true}) async {
    calls.add('end');
    ends++;
  }
}
