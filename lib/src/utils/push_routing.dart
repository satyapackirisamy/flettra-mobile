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

  /// A circle's page; the id is the group.
  group,

  /// A feed post with its comments; the id is the post.
  post,

  /// The buddy list, where requests are answered.
  buddies,

  /// The notification list, the fallback when nothing more specific is known.
  notifications,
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

  final buddyId = read('buddyId');
  if (buddyId != null) return PushTarget(PushDestination.buddyChat, buddyId);

  final rideId = read('rideId');
  if (rideId != null) return PushTarget(PushDestination.ride, rideId);

  final groupId = read('groupId');
  if (groupId != null) return PushTarget(PushDestination.group, groupId);

  final type = read('type') ?? '';
  if (type == 'buddy_request' || type == 'buddy_accepted') {
    return const PushTarget(PushDestination.buddies);
  }

  final relatedId = read('relatedId');
  // "Someone commented on your post" opens that post, at its comments.
  if (relatedId != null && type == 'post_comment') {
    return PushTarget(PushDestination.post, relatedId);
  }
  if (relatedId != null && type.startsWith('ride_') && type != 'ride_request') {
    return PushTarget(PushDestination.ride, relatedId);
  }

  return const PushTarget(PushDestination.notifications);
}
