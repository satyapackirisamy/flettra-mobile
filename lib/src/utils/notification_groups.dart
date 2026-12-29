import 'notification_target.dart';

/// The filters across the top of the notifications page.
enum NotificationFilter { all, unread, rides, social }

extension NotificationFilterLabel on NotificationFilter {
  String get label => switch (this) {
        NotificationFilter.all => 'All',
        NotificationFilter.unread => 'Unread',
        NotificationFilter.rides => 'Rides',
        NotificationFilter.social => 'Social',
      };

  /// What the page says when this filter has nothing in it.
  String get emptyTitle => switch (this) {
        NotificationFilter.all => 'No notifications yet',
        NotificationFilter.unread => 'Nothing unread',
        NotificationFilter.rides => 'No ride notifications',
        NotificationFilter.social => 'Nothing from riders yet',
      };

  String get emptyBody => switch (this) {
        NotificationFilter.all =>
          'Ride requests, reminders and replies show up here.',
        NotificationFilter.unread => 'You have read everything.',
        NotificationFilter.rides =>
          'Requests, reminders and updates for your rides show up here.',
        NotificationFilter.social =>
          'Buddy requests, comments and club news show up here.',
      };
}

/// What a notification is about, for the Rides and Social filters. Messages
/// from Flettra, paper reminders and passport stamps are neither, and show
/// only under All and Unread.
enum NotificationKind { ride, social, other }

const Set<String> _socialTypes = {
  'buddy_request',
  'buddy_accepted',
  'post_comment',
  'rating_received',
};

/// Whether [n] is unread. A row with no flag counts as unread, as the list
/// has always drawn it.
bool isUnreadNotification(Map<dynamic, dynamic> n) => n['isRead'] != true;

NotificationKind notificationKind(Map<dynamic, dynamic> n) {
  final type = '${n['type'] ?? ''}';
  if (_socialTypes.contains(type)) return NotificationKind.social;

  // A request to join a circle shares its type with a request to join a
  // ride. The server says which it was on newer rows; older ones are told
  // apart the way the tap is, from where the row leads.
  final request = n['request'];
  if (request is Map && request['kind'] == 'circle') {
    return NotificationKind.social;
  }
  final target = notificationTarget(n);
  if (target?.destination == NotificationDestination.circle ||
      target?.destination == NotificationDestination.chatGroup) {
    return NotificationKind.social;
  }

  if (type.startsWith('ride_') ||
      type == 'settlement' ||
      type == 'chat_message') {
    return NotificationKind.ride;
  }
  // "Your request was declined" and "You were removed" arrive as `system`
  // with the ride's id.
  if (target != null &&
      const {
        NotificationDestination.ride,
        NotificationDestination.rideChat,
        NotificationDestination.liveMap,
        NotificationDestination.settleUp,
      }.contains(target.destination)) {
    return NotificationKind.ride;
  }
  return NotificationKind.other;
}

bool matchesFilter(Map<dynamic, dynamic> n, NotificationFilter filter) =>
    switch (filter) {
      NotificationFilter.all => true,
      NotificationFilter.unread => isUnreadNotification(n),
      NotificationFilter.rides => notificationKind(n) == NotificationKind.ride,
      NotificationFilter.social =>
        notificationKind(n) == NotificationKind.social,
    };

// ── The ride reminder at the top ───────────────────────────────────────────

/// How long a ride reminder stays at the top of the page. A "Tomorrow" that
/// is two days old is about a ride that has already left.
const Duration reminderShelfLife = Duration(hours: 24);

const List<String> _reminderOpeners = ['Tomorrow: ', 'Today: ', 'Time to start '];

/// A reminder that a ride is about to leave, as the card at the top of the
/// page shows it.
class RideReminder {
  const RideReminder({
    required this.notification,
    required this.when,
    required this.rideName,
  });

  final Map<dynamic, dynamic> notification;

  /// "Tomorrow", "Today" or "Time to start".
  final String when;
  final String rideName;
}

/// Reads [n] as a reminder that a ride is about to leave, or null when it is
/// anything else. "Riding today?" (a rest-day question) shares the type and
/// is not one.
RideReminder? rideReminderOf(Map<dynamic, dynamic> n) {
  if (n['type'] != 'ride_rest_reminder') return null;
  final title = '${n['title'] ?? ''}';
  for (final opener in _reminderOpeners) {
    if (!title.startsWith(opener)) continue;
    final fromTitle = title.substring(opener.length).trim();
    final ride = n['ride'];
    final named = ride is Map ? '${ride['name'] ?? ''}'.trim() : '';
    final name = named.isNotEmpty ? named : fromTitle;
    if (name.isEmpty) return null;
    return RideReminder(
      notification: n,
      when: opener.replaceAll(':', '').trim(),
      rideName: name,
    );
  }
  return null;
}

/// The reminder to show at the top: the newest one that is still fresh.
/// [rows] are newest first, as the server sends them.
RideReminder? featuredReminder(Iterable<dynamic> rows, {DateTime? now}) {
  final today = now ?? DateTime.now();
  for (final row in rows) {
    if (row is! Map) continue;
    final reminder = rideReminderOf(row);
    if (reminder == null) continue;
    final at = notificationCreatedAt(row);
    if (at == null) continue;
    final age = today.difference(at.toLocal());
    // The newest reminder decides: an older one is never shown in its place.
    return age <= reminderShelfLife ? reminder : null;
  }
  return null;
}

// ── Sections ───────────────────────────────────────────────────────────────

class NotificationSection {
  const NotificationSection(this.title, this.rows);

  final String title;
  final List<Map<dynamic, dynamic>> rows;
}

/// Which heading a notification sits under.
String sectionTitle(DateTime? createdAt, {DateTime? now}) {
  if (createdAt == null) return 'Earlier';
  final local = createdAt.toLocal();
  final today = now ?? DateTime.now();
  final days = DateTime(today.year, today.month, today.day)
      .difference(DateTime(local.year, local.month, local.day))
      .inDays;
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days < 7) return 'This week';
  return 'Earlier';
}

/// [rows] under their headings, in the order they came (newest first).
List<NotificationSection> notificationSections(
  Iterable<Map<dynamic, dynamic>> rows, {
  DateTime? now,
}) {
  final sections = <NotificationSection>[];
  for (final row in rows) {
    final title = sectionTitle(notificationCreatedAt(row), now: now);
    if (sections.isEmpty || sections.last.title != title) {
      sections.add(NotificationSection(title, [row]));
    } else {
      sections.last.rows.add(row);
    }
  }
  return sections;
}

// ── Requests answered from the row ─────────────────────────────────────────

/// A request a notification carries that can be answered where it stands.
class NotificationRequest {
  const NotificationRequest(this.kind, this.id, this.status);

  /// 'ride', 'circle' or 'buddy'.
  final String kind;
  final String id;

  /// 'pending', 'accepted' or 'rejected'.
  final String status;

  bool get isPending => status == 'pending';

  /// What the row says once it has been answered, by anyone.
  String? get answeredLabel => switch (status) {
        'accepted' => 'Accepted',
        'rejected' => 'Declined',
        _ => null,
      };
}

/// The request on [n], or null: older rows, and rows that are not a request,
/// have none and open the page where it can be answered instead.
NotificationRequest? notificationRequest(Map<dynamic, dynamic> n) {
  final raw = n['request'];
  if (raw is! Map) return null;
  final kind = '${raw['kind'] ?? ''}';
  final id = '${raw['id'] ?? ''}';
  if (id.isEmpty || !const {'ride', 'circle', 'buddy'}.contains(kind)) {
    return null;
  }
  return NotificationRequest(kind, id, '${raw['status'] ?? ''}');
}
