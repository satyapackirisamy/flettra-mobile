import 'dart:async';

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/live_socket.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/chat_group.dart';
import '../utils/chat_time.dart';
import '../utils/circle_row.dart';
import '../widgets/avatar.dart';
import '../widgets/group_chat_page.dart';
import '../widgets/motion.dart';
import '../widgets/skeleton.dart';
import '../widgets/unread_badge.dart';
import 'new_group_screen.dart';

/// The Groups tab of Messages: one row per chat group, latest activity
/// first.
///
/// A row carries the last message with who sent it and when, and a group
/// with something unread is bold with a count beside it, the same as a buddy
/// chat on the tab next door. The list keeps itself current the way that one
/// does: on the way back from a chat, on a pull down, and when the server
/// says one of the rider's groups moved (`circleUpdated`).
class ChatGroupsScreen extends StatefulWidget {
  const ChatGroupsScreen({super.key, this.onUnreadGroups});

  /// Reports how many groups have unread messages, for the tab's count.
  final ValueChanged<int>? onUnreadGroups;

  static const Key newGroupKey = ValueKey('groups-new-group');

  @override
  State<ChatGroupsScreen> createState() => ChatGroupsScreenState();
}

class ChatGroupsScreenState extends State<ChatGroupsScreen>
    with AutomaticKeepAliveClientMixin {
  // Keep the loaded list while the Messages tab is showing.
  @override
  bool get wantKeepAlive => true;

  final ApiService _api = ApiService();

  List<dynamic> _groups = [];
  bool _isLoading = true;
  bool _failed = false;
  LiveSocket? _live;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
    _listen();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _live?.close();
    super.dispose();
  }

  /// Reloads the list in place.
  Future<void> refresh() => _load(showSkeleton: false);

  Future<void> _load({bool showSkeleton = true}) async {
    if (showSkeleton && mounted) setState(() => _isLoading = true);
    try {
      final res = await _api.getMyGroups();
      if (!mounted) return;
      final list = chatGroupsOnly(res.data);
      setState(() {
        _groups = list;
        _isLoading = false;
        _failed = false;
      });
      widget.onUnreadGroups?.call(unreadChatGroups(list));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        // Only an empty screen needs to say so; a list already showing stays.
        _failed = _groups.isEmpty;
      });
    }
  }

  /// A socket of its own, joined to no chat room: the rider's personal room
  /// is where the server says a group of theirs has a new message.
  Future<void> _listen() async {
    final live = await LiveSocket.open();
    if (live == null) return;
    if (!mounted) {
      live.close();
      return;
    }
    final socket = live.socket;
    socket.on('circleUpdated', (_) {
      // A burst of messages should cost one reload, not one each.
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 400), () {
        if (mounted) _load(showSkeleton: false);
      });
    });
    var connectedBefore = false;
    socket.on('connect', (_) {
      if (connectedBefore && mounted) _load(showSkeleton: false);
      connectedBefore = true;
    });
    live.start();
    _live = live;
  }

  Future<void> _open(dynamic group) async {
    final id = '${group['id'] ?? ''}';
    if (id.isEmpty) return;
    await Navigator.push<bool>(
      context,
      GroupChatPage.route(id,
          name: '${group['name'] ?? ''}', circleBelow: false, chatGroup: true),
    );
    // Opening the chat read it, anything sent there is the new last line,
    // and the rider may have left the group.
    if (mounted) _load(showSkeleton: false);
  }

  /// Opens the page that makes a group. Also what the Messages page's pencil
  /// does while this tab is showing.
  Future<void> startGroup() async {
    await Navigator.push(context, fadeThroughRoute(const NewGroupScreen()));
    if (mounted) _load(showSkeleton: false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.c;

    return ColoredBox(
      color: c.surface,
      child: StateSwitcher(
        child: _isLoading
            ? const ListSkeleton(count: 5)
            : RouteRefresh(
                onRefresh: () => _load(showSkeleton: false),
                color: c.brand,
                backgroundColor: c.surfaceRaised,
                child: _groups.isEmpty
                    ? _buildEmpty(c)
                    : ListView.builder(
                        physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics()),
                        padding: const EdgeInsets.only(bottom: 120),
                        itemCount: _groups.length,
                        itemBuilder: (context, i) => FadeSlideIn(
                          index: i.clamp(0, 8),
                          child: _buildRow(_groups[i], c),
                        ),
                      ),
              ),
      ),
    );
  }

  Widget _buildRow(dynamic group, FlettraColors c) {
    final row = CircleRow.fromMap(group as Map);
    final name = row.name == 'Club' ? 'Group' : row.name;
    final hasUnread = row.hasUnread;
    final sentAt = row.sentAt;
    final when = sentAt == null ? '' : chatListTime(sentAt);

    return Semantics(
      button: true,
      label: hasUnread
          ? '$name, group, ${row.unread} unread. ${row.preview}. $when'
          : '$name, group. ${row.preview}. $when',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _open(group),
        child: Container(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.ruleSoft)),
          ),
          child: Row(
            children: [
              GroupPicture(
                  photoUrl: group['photoUrl']?.toString(), size: 48),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong.copyWith(
                        color: c.ink,
                        fontWeight:
                            hasUnread ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      row.preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.callout.copyWith(
                        color: row.muted
                            ? c.ink3
                            : hasUnread
                                ? c.ink
                                : c.ink2,
                        fontWeight:
                            hasUnread ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    when,
                    style: AppTypography.footnote.copyWith(
                      color: hasUnread ? c.brand : c.ink3,
                      fontWeight:
                          hasUnread ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  // Holds its height when there is nothing unread, so the
                  // time sits at the same level on every row.
                  SizedBox(
                    height: 20,
                    child: hasUnread ? UnreadBadge(count: row.unread) : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty(FlettraColors c) {
    // Scrollable, so pull-to-refresh still works with nothing in the list.
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl, AppSpacing.xxxl, AppSpacing.xl, 120),
      children: [
        Icon(Icons.groups_outlined, size: 48, color: c.ink3),
        const SizedBox(height: AppSpacing.md),
        Text(
          _failed ? "Couldn't load your groups" : 'Make a group',
          textAlign: TextAlign.center,
          style: AppTypography.title.copyWith(color: c.ink),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          _failed
              ? 'Check your connection and pull down to try again.'
              : 'A group is a private chat with a few of your buddies. '
                  'Only the riders in it can see it.',
          textAlign: TextAlign.center,
          style: AppTypography.body.copyWith(color: c.ink2),
        ),
        if (!_failed) ...[
          const SizedBox(height: AppSpacing.lg),
          Center(
            child: FilledButton(
              key: ChatGroupsScreen.newGroupKey,
              onPressed: startGroup,
              child: const Text('New group'),
            ),
          ),
        ],
      ],
    );
  }
}

/// A group's picture: its photo when it has one, else the group glyph on a
/// soft tile. Square with rounded corners, so a group never reads as a
/// person in a list where people are round.
class GroupPicture extends StatelessWidget {
  const GroupPicture({super.key, this.photoUrl, this.size = 48});

  final String? photoUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final radius = BorderRadius.circular(size * 0.28);
    final url = Avatar.resolveUrl(photoUrl);
    final glyph = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: c.brandWash, borderRadius: radius),
      alignment: Alignment.center,
      child: Icon(Icons.groups_rounded, size: size * 0.5, color: c.brand),
    );
    if (url == null) return glyph;
    return ClipRRect(
      borderRadius: radius,
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => glyph,
      ),
    );
  }
}
