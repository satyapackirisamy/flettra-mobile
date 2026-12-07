import 'package:flettra_mobile/src/utils/push_routing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('pushTargetFor', () {
    test('a buddy chat message opens that chat', () {
      expect(
        pushTargetFor({'type': 'chat_message', 'buddyId': 'u1'}),
        const PushTarget(PushDestination.buddyChat, 'u1'),
      );
    });

    test('a ride chat message opens the ride', () {
      expect(
        pushTargetFor({'type': 'chat_message', 'rideId': 'r1'}),
        const PushTarget(PushDestination.ride, 'r1'),
      );
    });

    test('a circle chat message opens the circle', () {
      expect(
        pushTargetFor({'type': 'chat_message', 'groupId': 'g1'}),
        const PushTarget(PushDestination.group, 'g1'),
      );
    });

    test('buddy requests and acceptances open the buddy list', () {
      for (final type in ['buddy_request', 'buddy_accepted']) {
        expect(
          pushTargetFor({'type': type, 'relatedId': 'u9'}),
          const PushTarget(PushDestination.buddies),
        );
      }
    });

    test('ride updates open the ride they are about', () {
      for (final type in ['ride_accepted', 'ride_started', 'ride_cancelled']) {
        expect(
          pushTargetFor({'type': type, 'relatedId': 'r7'}),
          const PushTarget(PushDestination.ride, 'r7'),
        );
      }
    });

    test('a comment on your post opens that post', () {
      expect(
        pushTargetFor({'type': 'post_comment', 'relatedId': 'p1'}),
        const PushTarget(PushDestination.post, 'p1'),
      );
      // Without the post's id there is nothing to open but the list.
      expect(
        pushTargetFor({'type': 'post_comment'}),
        const PushTarget(PushDestination.notifications),
      );
    });

    test('ride_request is ambiguous, so it opens the notification list', () {
      // The server sends this type for ride joins and circle joins alike.
      expect(
        pushTargetFor({'type': 'ride_request', 'relatedId': 'x1'}),
        const PushTarget(PushDestination.notifications),
      );
    });

    test('a ride update without an id opens the notification list', () {
      expect(
        pushTargetFor({'type': 'ride_started'}),
        const PushTarget(PushDestination.notifications),
      );
    });

    test('unknown or empty payloads open the notification list', () {
      expect(pushTargetFor({}), const PushTarget(PushDestination.notifications));
      expect(
        pushTargetFor({'type': 'subscription', 'relatedId': 's1'}),
        const PushTarget(PushDestination.notifications),
      );
      expect(
        pushTargetFor({'rideId': '  ', 'buddyId': ''}),
        const PushTarget(PushDestination.notifications),
      );
    });
  });
}
