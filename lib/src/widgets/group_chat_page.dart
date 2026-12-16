import 'package:flutter/material.dart';

import '../screens/group_details_screen.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import 'chat_widget.dart';
import 'motion.dart';

/// A circle's group chat on its own page. Opened from a row of the Circles
/// list, from the circle's "Group Chat" card and from a tapped circle chat
/// push.
///
/// The header leads to the circle's page. When that page is already right
/// underneath ([circleBelow]: the card and the push both put the chat on top
/// of it), the header goes back to it rather than stacking another copy.
class GroupChatPage extends StatelessWidget {
  const GroupChatPage({
    super.key,
    required this.groupId,
    this.name,
    this.circleBelow = true,
  });

  final String groupId;

  /// The circle's name for the title; "Group Chat" when not known.
  final String? name;

  /// True when the circle's page is the one underneath this chat.
  final bool circleBelow;

  /// The route's name, so a push can tell this circle's chat is already in
  /// front and not stack a second copy.
  static String routeNameFor(String groupId) => '/group-chat/$groupId';

  /// The chat as a page route, named with [routeNameFor]. Pops `true` when
  /// the rider left the circle from its page opened here.
  static Route<bool> route(String groupId,
          {String? name, bool circleBelow = true}) =>
      FadeThroughPageRoute<bool>(
        GroupChatPage(groupId: groupId, name: name, circleBelow: circleBelow),
        settings: RouteSettings(name: routeNameFor(groupId)),
      );

  Future<void> _openInfo(BuildContext context) async {
    if (circleBelow) {
      Navigator.pop(context);
      return;
    }
    final left = await Navigator.push<bool>(
      context,
      fadeThroughRoute(GroupDetailsScreen(groupId: groupId, chatBelow: true)),
    );
    // Left the circle there: this chat is no longer theirs to read.
    if (left == true && context.mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final known = (name ?? '').trim();
    final title = known.isEmpty ? 'Group Chat' : known;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        title: Semantics(
          button: true,
          label: '$title, circle info',
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openInfo(context),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.dmSans(fontWeight: FontWeight.w800),
            ),
          ),
        ),
        actions: [
          IconButton(
            onPressed: () => _openInfo(context),
            tooltip: 'Circle info',
            icon: const Icon(Icons.info_outline_rounded),
          ),
        ],
        backgroundColor: c.surface,
        elevation: 0,
      ),
      body: ChatWidget(groupId: groupId, title: 'Chat'),
    );
  }
}
