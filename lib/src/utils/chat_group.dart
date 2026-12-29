import 'circle_row.dart';

/// A chat group: a few buddies talking, the way a group works in a
/// messaging app.
///
/// The server keeps it beside clubs (both are a "group" there) and tells
/// the two apart by `kind`: `'group'` for one of these, `'club'` or nothing
/// at all for a club. A group lives in Messages, under the Groups tab. It is
/// never listed among clubs, nobody can ask to join it, and it has a chat
/// and nothing else: no posts, no rides, no admins.
bool isChatGroup(Object? group) =>
    group is Map && '${group['kind'] ?? ''}' == 'group';

/// The most riders a group holds. Bigger than that is a club.
const int chatGroupLimit = 50;

/// The clubs among what `GET /groups/my-groups` sent.
List<dynamic> clubsOnly(Object? groups) => [
      if (groups is List)
        for (final g in groups)
          if (!isChatGroup(g)) g,
    ];

/// The chat groups among what `GET /groups/my-groups` sent, in the order
/// sent (latest activity first).
List<dynamic> chatGroupsOnly(Object? groups) => [
      if (groups is List)
        for (final g in groups)
          if (isChatGroup(g)) g,
    ];

/// How many chat groups have something unread. A group counts once however
/// many messages wait in it, the same way a buddy chat does.
int unreadChatGroups(Object? groups) =>
    chatGroupsOnly(groups).where((g) => circleUnread(g) > 0).length;

/// What a name field holds once tidied: trimmed, with runs of spaces closed
/// up. Empty when there is nothing to call the group.
String tidyGroupName(String raw) => raw.trim().replaceAll(RegExp(r'\s+'), ' ');
