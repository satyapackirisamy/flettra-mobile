import 'chat_merge.dart';
import 'html_entities.dart';
import 'push_routing.dart'
    show paperReminderType, passportStampType, restPushTypes, rideHazardType;

/// Where a row of the notifications list can take the rider.
enum NotificationDestination {
  post,
  liveMap,
  settleUp,
  ride,
  rideChat,
  buddies,
  circle,

  /// A chat group's chat: for "You were added to a group".
  chatGroup,
  garage,
  passport,
}

/// A notification's destination and the id it opens with.
class NotificationTarget {
  const NotificationTarget(this.destination, [this.id = '']);

  final NotificationDestination destination;

  /// The post's, ride's or circle's id. Empty for the buddies list and the
  /// Garage.
  final String id;

  /// What the sheet's button says, in the app's own words for each place:
  /// "Settle up" and "Open live map" are the buttons that already open those
  /// screens; the rest follow the app's "Open …" / "View …" pattern.
  String get label {
    switch (destination) {
      case NotificationDestination.post:
        return 'Open post';
      case NotificationDestination.liveMap:
        return 'Open live map';
      case NotificationDestination.settleUp:
        return 'Settle up';
      case NotificationDestination.ride:
        return 'Open ride';
      case NotificationDestination.rideChat:
        return 'Open chat';
      case NotificationDestination.buddies:
        return 'View buddies';
      case NotificationDestination.circle:
        return 'Open club';
      case NotificationDestination.chatGroup:
        return 'Open group';
      case NotificationDestination.garage:
        return 'Open garage';
      case NotificationDestination.passport:
        return 'Open passport';
    }
  }

  @override
  bool operator ==(Object other) =>
      other is NotificationTarget &&
      other.destination == destination &&
      other.id == id;

  @override
  int get hashCode => Object.hash(destination, id);

  @override
  String toString() => 'NotificationTarget($destination, $id)';
}

const Set<String> _rideUpdateTypes = {
  'ride_joined',
  'ride_accepted',
  'ride_cancelled',
  'ride_completed',
  'ride_started',
};

/// Where tapping the notification row [n] goes, or null when it has nowhere
/// to go (an admin broadcast, a payment or rating note, a deleted ride).
///
/// The one source of truth for the list's tap, the sheet's button and its
/// label.
NotificationTarget? notificationTarget(Map<dynamic, dynamic> n) {
  final type = '${n['type'] ?? ''}';
  final relatedId = n['relatedId'];
  final title = (n['title'] ?? '').toString().toLowerCase();
  final message = (n['message'] ?? '').toString().toLowerCase();

  // A paper reminder opens the rider's own Garage. It carries no related
  // id (the Garage is one page), so it is read before the check below.
  if (type == paperReminderType) {
    return const NotificationTarget(NotificationDestination.garage);
  }

  // New stamps open the rider's own passport. No related id here either,
  // and a place's name must not send it anywhere else.
  if (type == passportStampType) {
    return const NotificationTarget(NotificationDestination.passport);
  }

  // Nothing to open, as for a ride that was deleted.
  if (relatedId == null || '$relatedId'.trim().isEmpty) return null;
  final id = '$relatedId';

  // Checked before the group guess below, which reads the words of the
  // notification: a comment that happens to mention a group is still a
  // comment, and its id is a post's, not a group's.
  if (type == 'post_comment') {
    return NotificationTarget(NotificationDestination.post, id);
  }

  // An SOS from someone on a ride: straight to the live map, where they
  // are.
  if (type == 'ride_sos') {
    return NotificationTarget(NotificationDestination.liveMap, id);
  }

  // A hazard reported on the road ahead by someone on the ride: that
  // ride's live map, where its marker is.
  if (type == rideHazardType) {
    return NotificationTarget(NotificationDestination.liveMap, id);
  }

  // Settling up: that ride's settle-up screen, where Confirm lives.
  if (type == 'settlement') {
    return NotificationTarget(NotificationDestination.settleUp, id);
  }

  // Resting for the night, the day starting, "Riding today?" and "Finish
  // the ride?": the ride's page has the resting card and the host's
  // actions.
  if (restPushTypes.contains(type)) {
    return NotificationTarget(NotificationDestination.ride, id);
  }

  // A message in a ride's chat: its id is the ride's, and the chat opens
  // on top of it. The title is the ride's name, so the guess below must
  // not get to read it.
  if (type == 'chat_message') {
    return NotificationTarget(NotificationDestination.rideChat, id);
  }

  // Ride updates always refer to a ride, and their title carries the ride's
  // name, which may well contain "group". Only ride_request is shared with
  // circles, so it is left to the guess below. A deleted ride's
  // ride_cancelled has no related id and stopped at the check above.
  if (_rideUpdateTypes.contains(type)) {
    return NotificationTarget(NotificationDestination.ride, id);
  }

  // Determine if this is a group notification by checking title/message
  final isGroupNotification = title.contains('group') || message.contains('group') ||
      title.contains('circle') ||
      // A club's own news ("A club is now yours", "You are now an admin")
      // is a `system` notification carrying the club's id.
      title.contains('club') ||
      (type == 'system' && title.contains('admin')) ||
      title.contains('join') && !title.contains('ride');

  if (type == 'buddy_request' || type == 'buddy_accepted') {
    return const NotificationTarget(NotificationDestination.buddies);
  }
  // A chat group's one notification. Its id is the group's, and the group
  // has a chat and no club page.
  if (type == 'system' && title == 'you were added to a group') {
    return NotificationTarget(NotificationDestination.chatGroup, id);
  }
  if (isGroupNotification) {
    return NotificationTarget(NotificationDestination.circle, id);
  }
  if (type == 'ride_request') {
    return NotificationTarget(NotificationDestination.ride, id);
  }
  return null;
}

/// Whether [n] is a message from Flettra itself, sent to riders from the
/// admin console. Circles also send `system` notifications ("Added to a
/// circle"), but those carry the circle's id and are not from Flettra.
bool isFlettraBroadcast(Map<dynamic, dynamic> n) {
  final relatedId = n['relatedId'];
  return n['type'] == 'system' && (relatedId == null || '$relatedId'.trim().isEmpty);
}

/// The words of notification [n] as the rider reads them: entities decoded,
/// and a chat photo with no caption called a photo.
String notificationBody(Map<dynamic, dynamic> n) {
  final text = decodeHtmlEntities('${n['message'] ?? ''}');
  return n['type'] == 'chat_message' ? chatNotificationText(text) : text;
}

/// When notification [n] arrived, or null when the row has no usable time.
DateTime? notificationCreatedAt(Map<dynamic, dynamic> n) {
  final raw = n['createdAt'];
  if (raw is DateTime) return raw;
  if (raw == null) return null;
  return DateTime.tryParse('$raw');
}
