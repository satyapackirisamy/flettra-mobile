/// Reading a feed post as the server sends it.
///
/// Kept free of Flutter imports so the rules can be tested on their own. The
/// feed, the opened post and the You page all read posts through here, so a
/// post shows the same time, place, photos and counts wherever it appears.
library;

import 'package:intl/intl.dart';

import 'deep_links.dart';

/// When a post or comment was written, or null if the value is unreadable.
///
/// The server stores these in UTC. A value that arrives without a zone marker
/// would be read by Dart as local time, which put every post 5½ hours in the
/// future for a reader in India, so an unmarked value is read as UTC.
DateTime? postDate(Object? raw) {
  final text = raw?.toString().trim() ?? '';
  if (text.isEmpty) return null;
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  if (parsed.isUtc) return parsed;
  final hasOffset = RegExp(r'[+-]\d{2}:?\d{2}$').hasMatch(text);
  if (hasOffset) return parsed.toUtc();
  return DateTime.utc(parsed.year, parsed.month, parsed.day, parsed.hour,
      parsed.minute, parsed.second, parsed.millisecond);
}

/// How long ago, in the short form a feed uses beside a name: "now", "5m",
/// "2h", "3d", then the date.
String postTimeAgo(Object? raw, {DateTime? now}) {
  final date = postDate(raw);
  if (date == null) return '';
  final current = (now ?? DateTime.now()).toUtc();
  final age = current.difference(date);

  // A phone clock a little behind the server must not show "-1m".
  if (age.inMinutes < 1) return 'now';
  if (age.inMinutes < 60) return '${age.inMinutes}m';
  if (age.inHours < 24) return '${age.inHours}h';
  if (age.inDays < 7) return '${age.inDays}d';

  final local = date.toLocal();
  final sameYear = local.year == current.toLocal().year;
  return DateFormat(sameYear ? 'd MMM' : 'd MMM yy').format(local);
}

/// The post's photos as the server stored them (relative paths or full URLs).
///
/// Posts carry a list, `imageUrls`. Older code read a single `imageUrl` that
/// the server never sends, which is why photos were missing from the You page.
List<String> postImagePaths(Object? post) {
  if (post is! Map) return const [];
  final paths = <String>[];
  final list = post['imageUrls'];
  if (list is List) {
    for (final item in list) {
      final path = item?.toString().trim() ?? '';
      if (path.isNotEmpty) paths.add(path);
    }
  }
  final single = post['imageUrl']?.toString().trim() ?? '';
  if (single.isNotEmpty && !paths.contains(single)) paths.insert(0, single);
  return paths;
}

/// Where the author said the post is from, or null when they named no place.
String? postLocation(Object? post) {
  if (post is! Map) return null;
  final place = post['locationName']?.toString().trim() ?? '';
  return place.isEmpty || place == 'null' ? null : place;
}

int postLikeCount(Object? post) {
  if (post is! Map) return 0;
  final likes = post['likes'];
  return likes is List ? likes.length : 0;
}

int postCommentCount(Object? post) {
  if (post is! Map) return 0;
  return int.tryParse('${post['commentsCount'] ?? 0}') ?? 0;
}

bool postLikedBy(Object? post, String? userId) {
  if (post is! Map || userId == null) return false;
  final likes = post['likes'];
  return likes is List && likes.any((l) => l is Map && l['userId'] == userId);
}

/// The post as it will look once [userId]'s like has been flipped.
///
/// Shown at once when the heart is tapped, before the server answers. The
/// original map is left untouched so it can be put back if the request fails.
Map<String, dynamic> postWithLikeToggled(Map post, String userId) {
  final likes = List<dynamic>.from((post['likes'] as List?) ?? const []);
  if (postLikedBy(post, userId)) {
    likes.removeWhere((l) => l is Map && l['userId'] == userId);
  } else {
    likes.add({'postId': post['id'], 'userId': userId});
  }
  return {...Map<String, dynamic>.from(post), 'likes': likes};
}

/// A count short enough to sit beside an icon: 950, 1.2k, 15k, 2.4m.
String compactCount(int count) {
  if (count < 1000) return '$count';
  String short(double value, String unit) {
    final text = value >= 10 ? value.floor().toString() : value.toStringAsFixed(1);
    return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text}$unit';
  }

  if (count < 1000000) return short((count / 100).floor() / 10, 'k');
  return short((count / 100000).floor() / 10, 'm');
}

/// What goes out when a post is shared to another app: its words, who
/// posted it, and the link that opens that post.
String postShareText(Object? post, String authorName) {
  final content = post is Map ? (post['content'] ?? '').toString().trim() : '';
  final id = post is Map ? (post['id'] ?? '').toString().trim() : '';
  final place = postLocation(post);
  final from = place == null ? authorName : '$authorName in $place';
  final link = id.isEmpty ? webOrigin : postShareUrl(id);
  return '$content\n\n$from on Flettra\n$link';
}
