import 'package:flettra_mobile/src/utils/push_routing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an SOS opens that ride\'s live map', () {
    expect(pushTargetFor({'type': 'ride_sos', 'relatedId': 'r1'}),
        const PushTarget(PushDestination.liveMap, 'r1'));
    // Even if the push also carried a chat key, an SOS is an SOS.
    expect(pushTargetFor({'type': 'ride_sos', 'relatedId': 'r1', 'rideId': 'r1'}),
        const PushTarget(PushDestination.liveMap, 'r1'));
  });

  test('a settle-up update opens that ride\'s settle-up screen', () {
    expect(pushTargetFor({'type': 'settlement', 'relatedId': 'r2'}),
        const PushTarget(PushDestination.settleUp, 'r2'));
  });

  test('either without an id opens nothing', () {
    for (final type in ['ride_sos', 'settlement']) {
      expect(pushTargetFor({'type': type}),
          const PushTarget(PushDestination.none), reason: type);
      expect(pushTargetFor({'type': type, 'relatedId': '  '}),
          const PushTarget(PushDestination.none), reason: type);
    }
  });
}
