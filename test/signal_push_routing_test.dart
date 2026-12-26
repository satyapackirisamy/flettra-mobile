import 'package:flettra_mobile/src/utils/push_routing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A quick signal on a live ride reaches riders who are not looking at
/// Flettra as a push of type `ride_signal` whose related id is the ride.
void main() {
  group('a push about a quick signal', () {
    test("opens that ride's live map", () {
      expect(
          pushTargetFor({
            'type': 'ride_signal',
            'relatedId': 'r1',
            'signalId': 's1',
            'kind': 'fuel_stop',
            'senderName': 'Arjun',
          }),
          const PushTarget(PushDestination.liveMap, 'r1'));
      expect(rideSignalType, 'ride_signal');
    });

    test('is not taken for a ride chat when it also carries the ride id', () {
      expect(
          pushTargetFor(
              {'type': 'ride_signal', 'relatedId': 'r1', 'rideId': 'r1'}),
          const PushTarget(PushDestination.liveMap, 'r1'));
      expect(pushTargetFor({'type': 'ride_signal', 'rideId': 'r1'}),
          const PushTarget(PushDestination.liveMap, 'r1'));
    });

    test('goes nowhere without a ride', () {
      expect(pushTargetFor({'type': 'ride_signal'}),
          const PushTarget(PushDestination.none));
      expect(pushTargetFor({'type': 'ride_signal', 'relatedId': '  '}).destination,
          PushDestination.none);
    });

    test('leaves the other ride pushes where they were', () {
      expect(pushTargetFor({'type': 'ride_hazard', 'relatedId': 'r1'}),
          const PushTarget(PushDestination.liveMap, 'r1'));
      expect(pushTargetFor({'type': 'ride_sos', 'relatedId': 'r1'}),
          const PushTarget(PushDestination.liveMap, 'r1'));
      expect(pushTargetFor({'type': 'ride_started', 'relatedId': 'r1'}),
          const PushTarget(PushDestination.ride, 'r1'));
    });
  });
}
