import 'package:flutter/material.dart';

import '../services/chat_unread.dart';
import '../services/usage_data.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../widgets/motion.dart';
import '../widgets/unread_badge.dart';
import 'buddies_screen.dart';
import 'chat_groups_screen.dart';
import 'chats_screen.dart';

/// The two lists of the Messages page.
enum MessagesTab {
  /// One-to-one chats with buddies.
  messages('Messages'),

  /// Chat groups: a few buddies talking.
  groups('Groups');

  const MessagesTab(this.label);

  final String label;
}

/// What the page's pencil says on [tab]: it starts whatever that tab lists.
String messagesPencilLabel(MessagesTab tab) =>
    tab == MessagesTab.groups ? 'New group' : 'New chat';

/// What a tab says to a screen reader: its name, and what waits on it.
String messagesTabLabel(MessagesTab tab, int unread) {
  if (unread <= 0) return tab.label;
  final what = tab == MessagesTab.groups
      ? (unread == 1 ? 'group' : 'groups')
      : (unread == 1 ? 'chat' : 'chats');
  return '${tab.label}, $unread unread $what';
}

/// Messages: everyone the rider talks to, in two tabs.
///
/// "Messages" lists the chats with their buddies and "Groups" the chat
/// groups they are in, each newest first and each with a count of what is
/// unread. The page opens from the message button at the top of Rides, Feed
/// and Clubs. A club's chat stays inside the club and a ride's inside the
/// ride.
///
/// The pencil starts what the showing tab lists: a chat with a buddy, or a
/// new group.
class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key, this.initialTab = MessagesTab.messages});

  final MessagesTab initialTab;

  static Key tabKey(MessagesTab tab) => ValueKey('messages-tab-${tab.name}');
  static const Key pencilKey = ValueKey('messages-pencil');

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen>
    with SingleTickerProviderStateMixin {
  final GlobalKey<ChatsScreenState> _chatsKey = GlobalKey<ChatsScreenState>();
  final GlobalKey<ChatGroupsScreenState> _groupsKey =
      GlobalKey<ChatGroupsScreenState>();

  late final TabController _tabs = TabController(
    length: MessagesTab.values.length,
    vsync: this,
    initialIndex: widget.initialTab.index,
  );

  MessagesTab get _tab => MessagesTab.values[_tabs.index];

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.messages);
    // The pencil changes with the tab, by a tap or a swipe.
    _tabs.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _pencil() async {
    if (_tab == MessagesTab.groups) {
      // The list is only built once its tab has been shown.
      final groups = _groupsKey.currentState;
      if (groups != null) await groups.startGroup();
      return;
    }
    // Pick a buddy to message; whatever is sent there belongs at the top of
    // the list on the way back.
    await Navigator.push(context, fadeThroughRoute(const BuddiesScreen()));
    _chatsKey.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final unread = ChatUnread.instance;
    return Scaffold(
      backgroundColor: c.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xxs, AppSpacing.xs, AppSpacing.xs, 0),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.maybePop(context),
                    tooltip: 'Back',
                    iconSize: 22,
                    color: c.ink,
                    constraints: const BoxConstraints(
                        minWidth: AppTouch.iosMin, minHeight: AppTouch.iosMin),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  Expanded(
                    child: Text('Messages',
                        style: AppTypography.display.copyWith(color: c.ink)),
                  ),
                  IconButton(
                    key: MessagesScreen.pencilKey,
                    onPressed: _pencil,
                    tooltip: messagesPencilLabel(_tab),
                    iconSize: 22,
                    color: c.ink,
                    constraints: const BoxConstraints(
                        minWidth: AppTouch.iosMin, minHeight: AppTouch.iosMin),
                    // The same pencil on both tabs, as drawn: only what it
                    // starts changes.
                    icon: const Icon(Icons.edit_square),
                  ),
                ],
              ),
            ),
            TabBar(
              controller: _tabs,
              labelColor: c.ink,
              unselectedLabelColor: c.ink2,
              labelStyle: AppTypography.bodyStrong,
              unselectedLabelStyle: AppTypography.body,
              indicatorColor: c.ink,
              indicatorWeight: 2,
              indicatorSize: TabBarIndicatorSize.tab,
              dividerColor: c.rule,
              dividerHeight: 1,
              tabs: [
                _MessagesTabLabel(
                    tab: MessagesTab.messages, unread: unread.buddies),
                _MessagesTabLabel(
                    tab: MessagesTab.groups, unread: unread.groups),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  ChatsScreen(key: _chatsKey, onUnreadChats: unread.report),
                  ChatGroupsScreen(
                      key: _groupsKey, onUnreadGroups: unread.reportGroups),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A tab's name with the count of what is unread on it.
class _MessagesTabLabel extends StatelessWidget {
  const _MessagesTabLabel({required this.tab, required this.unread});

  final MessagesTab tab;
  final ValueNotifier<int> unread;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: unread,
      builder: (context, count, _) => Semantics(
        label: messagesTabLabel(tab, count),
        excludeSemantics: true,
        child: Tab(
          key: MessagesScreen.tabKey(tab),
          height: AppTouch.min,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(tab.label,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              if (count > 0) ...[
                const SizedBox(width: AppSpacing.xs),
                MediaQuery.withNoTextScaling(child: UnreadBadge(count: count)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
