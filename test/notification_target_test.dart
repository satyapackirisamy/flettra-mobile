import 'package:flettra_mobile/src/utils/notification_target.dart';
import 'package:flutter_test/flutter_test.dart';

NotificationTarget? _target(String type,
        {Object? relatedId = 'id-1', String title = '', String message = ''}) =>
    notificationTarget(
        {'type': type, 'relatedId': relatedId, 'title': title, 'message': message});

void main() {
  const ride = NotificationTarget(NotificationDestination.ride, 'id-1');

  test('nothing to open without a related id, whatever the type', () {
    expect(_target('ride_joined', relatedId: null), isNull);
    expect(_target('ride_cancelled', relatedId: ''), isNull);
    expect(_target('post_comment', relatedId: '  '), isNull);
  });

  test('broadcasts, payments and ratings go nowhere', () {
    expect(_target('system', relatedId: null, title: 'A note from Flettra'), isNull);
    expect(_target('payment'), isNull);
    expect(_target('rating_received'), isNull);
    expect(_target('something_new'), isNull);
  });

  test('a circle\'s system notification still opens the circle', () {
    // Circles send `system` rows with their id; the title guess picks them up
    // as it always has.
    expect(_target('system', relatedId: 'g-1', title: 'Added to a circle'),
        const NotificationTarget(NotificationDestination.circle, 'g-1'));
    expect(_target('system', relatedId: 'g-1', title: 'Circle request'),
        const NotificationTarget(NotificationDestination.circle, 'g-1'));
  });

  test('only a system row with no id is a message from Flettra', () {
    expect(isFlettraBroadcast({'type': 'system', 'relatedId': null}), isTrue);
    expect(isFlettraBroadcast({'type': 'system', 'relatedId': ''}), isTrue);
    expect(isFlettraBroadcast({'type': 'system', 'relatedId': 'g-1'}), isFalse);
    expect(isFlettraBroadcast({'type': 'payment', 'relatedId': null}), isFalse);
  });

  test('typed destinations', () {
    expect(_target('post_comment', title: 'A comment in the group'),
        const NotificationTarget(NotificationDestination.post, 'id-1'));
    expect(_target('ride_sos'),
        const NotificationTarget(NotificationDestination.liveMap, 'id-1'));
    expect(_target('settlement'),
        const NotificationTarget(NotificationDestination.settleUp, 'id-1'));
    expect(_target('chat_message', title: 'Group ride to Ooty'),
        const NotificationTarget(NotificationDestination.rideChat, 'id-1'));
    expect(_target('buddy_request'),
        const NotificationTarget(NotificationDestination.buddies));
    expect(_target('buddy_accepted'),
        const NotificationTarget(NotificationDestination.buddies));
  });

  test('rest prompts and ride updates open the ride, even with "group" in the name', () {
    for (final type in [
      'ride_rest', 'ride_day_start', 'ride_rest_reminder', 'ride_finish_prompt',
      'ride_joined', 'ride_accepted', 'ride_cancelled', 'ride_completed', 'ride_started',
    ]) {
      expect(_target(type, title: 'Group ride to Ooty'), ride, reason: type);
    }
  });

  test('a ride request goes to the ride, or the circle when it is about one', () {
    expect(_target('ride_request', title: 'Asked to join your ride'), ride);
    expect(_target('ride_request', title: 'Wants to join Hill Wanderers'),
        const NotificationTarget(NotificationDestination.circle, 'id-1'));
    expect(_target('ride_request', title: 'Request', message: 'for your group'),
        const NotificationTarget(NotificationDestination.circle, 'id-1'));
  });

  test('an untyped row with "circle" in the title opens the circle', () {
    expect(_target('', title: 'Added to a circle'),
        const NotificationTarget(NotificationDestination.circle, 'id-1'));
  });

  test('labels', () {
    String label(NotificationDestination d) => NotificationTarget(d, 'x').label;
    expect(label(NotificationDestination.ride), 'Open ride');
    expect(label(NotificationDestination.rideChat), 'Open chat');
    expect(label(NotificationDestination.post), 'Open post');
    expect(label(NotificationDestination.circle), 'Open circle');
    expect(label(NotificationDestination.settleUp), 'Settle up');
    expect(label(NotificationDestination.buddies), 'View buddies');
    expect(label(NotificationDestination.liveMap), 'Open live map');
  });

  test('body: entities decoded, a captionless chat photo named', () {
    expect(notificationBody({'type': 'system', 'message': 'Tea &amp; snacks'}), 'Tea & snacks');
    expect(notificationBody({'type': 'chat_message', 'message': 'Priya:'}), 'Priya: Photo');
  });
}
