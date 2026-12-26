import 'package:intl/intl.dart';

import 'user_display.dart';

/// A rider this person has blocked, as `GET /moderation/blocks` lists them.
class BlockedRider {
  const BlockedRider({
    required this.id,
    required this.name,
    this.profilePicture,
    this.blockedAt,
  });

  final String id;
  final String name;
  final String? profilePicture;

  /// When they were blocked, in this phone's time. Null when not sent.
  final DateTime? blockedAt;

  /// Null for an entry without an id: nothing could be done with it.
  static BlockedRider? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = '${json['id'] ?? ''}'.trim();
    if (id.isEmpty) return null;
    final at = json['blockedAt'];
    return BlockedRider(
      id: id,
      name: userName(json, fallback: 'Rider'),
      profilePicture: userPicture(json),
      blockedAt: at == null ? null : DateTime.tryParse('$at')?.toLocal(),
    );
  }

  /// The list as the server sent it, entries it cannot use left out.
  static List<BlockedRider> listFrom(Object? raw) {
    final list = raw is List
        ? raw
        : (raw is Map && raw['data'] is List ? raw['data'] as List : const []);
    return [
      for (final item in list)
        if (BlockedRider.fromJson(item) case final rider?) rider,
    ];
  }
}

/// The Account row's second line: "Nobody blocked", "1 rider", "4 riders".
String blockedCountLabel(int count) {
  if (count <= 0) return 'Nobody blocked';
  return count == 1 ? '1 rider' : '$count riders';
}

/// "Blocked 12 Dec", with the year only when it is not this one. Plain
/// "Blocked" when the date is not known.
String blockedOnLabel(DateTime? at, {DateTime? now}) {
  if (at == null) return 'Blocked';
  final today = now ?? DateTime.now();
  final pattern = at.year == today.year ? 'd MMM' : 'd MMM y';
  return 'Blocked ${DateFormat(pattern).format(at)}';
}
