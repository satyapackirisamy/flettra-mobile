import 'package:flutter/widgets.dart';

import 'chat_merge.dart';
import 'html_entities.dart';

/// One circle as a row of the Circles list shows it, read from a raw
/// `GET /groups/my-groups` entry.
///
/// A server from before the list carried activity sends no `lastMessage` key
/// at all. Such a row keeps the old second line (the description) with no
/// time and no count, and never claims "No messages yet": that is only said
/// when the server says so, with the key present and null.
class CircleRow {
  const CircleRow({
    required this.id,
    required this.name,
    required this.initial,
    required this.preview,
    required this.muted,
    required this.sentAt,
    required this.unread,
  });

  factory CircleRow.fromMap(Map g) {
    final name = (g['name'] ?? '').toString();
    final initial =
        name.isEmpty ? 'C' : name.characters.first.toUpperCase();
    final unread = circleUnread(g);

    if (!g.containsKey('lastMessage')) {
      final description = (g['description'] ?? '').toString().trim();
      final members = circleMemberCount(g);
      return CircleRow(
        id: (g['id'] ?? '').toString(),
        name: name.isEmpty ? 'Circle' : name,
        initial: initial,
        preview: description.isNotEmpty
            ? description
            : '$members ${members == 1 ? "member" : "members"}',
        muted: false,
        sentAt: null,
        unread: 0,
      );
    }

    final last = g['lastMessage'];
    if (last is! Map) {
      return CircleRow(
        id: (g['id'] ?? '').toString(),
        name: name.isEmpty ? 'Circle' : name,
        initial: initial,
        preview: 'No messages yet',
        muted: true,
        sentAt: null,
        unread: unread,
      );
    }

    // The same wording as the Chats tab: entities decoded, and "Photo" for a
    // photo with no caption.
    final text = chatPreviewText(
        decodeHtmlEntities((last['preview'] ?? last['content'] ?? '').toString()),
        messageType: last['messageType']?.toString());
    final sender = (last['senderName'] ?? '').toString().trim();
    final String preview;
    if (last['fromMe'] == true) {
      preview = 'You: $text';
    } else if (sender.isNotEmpty) {
      preview = '$sender: $text';
    } else {
      preview = text;
    }
    return CircleRow(
      id: (g['id'] ?? '').toString(),
      name: name.isEmpty ? 'Circle' : name,
      initial: initial,
      preview: preview,
      muted: false,
      sentAt: DateTime.tryParse('${last['createdAt'] ?? ''}'),
      unread: unread,
    );
  }

  final String id;
  final String name;

  /// The letter on the row's tile.
  final String initial;

  /// The second line: the last message with who sent it, "No messages yet",
  /// or on an old server the description.
  final String preview;

  /// True when [preview] says there is nothing, shown quieter.
  final bool muted;

  /// When the last message was sent; null when there is none to time.
  final DateTime? sentAt;

  final int unread;

  bool get hasUnread => unread > 0;
}

/// A circle's unread count as the server sends it, 0 when it sends none.
int circleUnread(dynamic g) =>
    g is Map ? int.tryParse('${g['unreadCount'] ?? 0}') ?? 0 : 0;

/// How many members a circle has: `memberCount` when sent, else its list.
int circleMemberCount(dynamic g) {
  if (g is! Map) return 0;
  final count = int.tryParse('${g['memberCount'] ?? ''}');
  if (count != null) return count;
  return (g['members'] as List?)?.length ?? 0;
}

/// The number on the "Circles" tab: every unread message across the rider's
/// circles.
int circlesUnreadTotal(Iterable<dynamic> groups) =>
    groups.fold(0, (sum, g) => sum + circleUnread(g));
