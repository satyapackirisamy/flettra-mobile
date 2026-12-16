/// Decides which screen a tapped push notification opens.
///
/// Kept free of Flutter and Firebase imports so the mapping can be tested on
/// its own: the server's payload is the contract, and a wrong guess here sends
/// someone to an unrelated screen.
library;

/// The screens a push can open.
enum PushDestination {
  /// A one-to-one chat; the id is the other rider.
  buddyChat,

  /// A ride's page; the id is the ride.
  ride,

  /// A ride's page with its group chat open on top; the id is the ride.
  rideChat,

  /// A circle's page; the id is the group.
  group,

  /// A circle's page with its group chat open on top; the id is the group.
  groupChat,

  /// A feed post with its comments; the id is the post.
  post,

  /// The buddy list, where requests are answered.
  buddies,

  /// A ride's full live map; the id is the ride. For an SOS.
  liveMap,

  /// A ride's settle-up screen: who owes whom, and the Confirm button.
  settleUp,

  /// The notification list, the fallback when nothing more specific is known.
  notifications,

  /// Nothing to open: a push of a known kind that lost its id.
  none,
}

/// A destination together with the record it refers to, if any.
class PushTarget {
  const PushTarget(this.destination, [this.id]);

  final PushDestination destination;

  /// The ride, group or rider to open. Null for list screens.
  final String? id;

  @override
  bool operator ==(Object other) =>
      other is PushTarget && other.destination == destination && other.id == id;

  @override
  int get hashCode => Object.hash(destination, id);

  @override
  String toString() => 'PushTarget($destination, $id)';
}

/// The pushes about a ride resting overnight and starting again.
const Set<String> restPushTypes = {
  'ride_rest',
  'ride_day_start',
  'ride_rest_reminder',
  'ride_finish_prompt',
};

/// Maps the `data` block of a push to the screen it should open.
///
/// Chat pushes carry exactly one of `buddyId`, `rideId` or `groupId`. Every
/// other push mirrors a row in the notification list and carries `type` and
/// `relatedId`.
///
/// `ride_request` deliberately falls through to the notification list: the
/// server uses that one type for a request to join a ride *and* a request to
/// join a circle, so `relatedId` may be either kind of id and cannot be opened
/// blind.
PushTarget pushTargetFor(Map<String, dynamic> data) {
  String? read(String key) {
    final value = data[key]?.toString().trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  // An SOS opens the live map where the rider is; a settle-up update opens
  // that ride's settle-up screen. Without the ride there is nowhere to go.
  final kind = read('type') ?? '';
  if (kind == 'ride_sos' || kind == 'settlement') {
    final ride = read('relatedId') ?? read('rideId');
    if (ride == null) return const PushTarget(PushDestination.none);
    return PushTarget(
        kind == 'ride_sos' ? PushDestination.liveMap : PushDestination.settleUp,
        ride);
  }

  // Resting for the night, the day starting, "Riding today?" and "Finish the
  // ride?" all open the ride's page, where the resting card and the host's
  // actions are. A `rideId` in the data must not turn them into a chat.
  if (restPushTypes.contains(kind)) {
    final ride = read('relatedId') ?? read('rideId');
    return ride == null
        ? const PushTarget(PushDestination.none)
        : PushTarget(PushDestination.ride, ride);
  }

  final buddyId = read('buddyId');
  if (buddyId != null) return PushTarget(PushDestination.buddyChat, buddyId);

  final rideId = read('rideId');
  if (rideId != null) return PushTarget(PushDestination.rideChat, rideId);

  final type = read('type') ?? '';

  // A circle chat message opens that circle's chat; anything else naming a
  // circle opens the circle's page.
  final groupId = read('groupId');
  if (groupId != null) {
    return PushTarget(
        type == 'chat_message' ? PushDestination.groupChat : PushDestination.group,
        groupId);
  }

  if (type == 'buddy_request' || type == 'buddy_accepted') {
    return const PushTarget(PushDestination.buddies);
  }

  final relatedId = read('relatedId');
  // The in-app row for a ride chat message: its related id is the ride.
  if (relatedId != null && type == 'chat_message') {
    return PushTarget(PushDestination.rideChat, relatedId);
  }
  // "Someone commented on your post" opens that post, at its comments.
  if (relatedId != null && type == 'post_comment') {
    return PushTarget(PushDestination.post, relatedId);
  }
  if (relatedId != null && type.startsWith('ride_') && type != 'ride_request') {
    return PushTarget(PushDestination.ride, relatedId);
  }

  return const PushTarget(PushDestination.notifications);
}
