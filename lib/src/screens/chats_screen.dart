import 'dart:async';

import 'package:flutter/material.dart';
// ignore: library_prefixes
import 'package:socket_io_client/socket_io_client.dart' as IO;

import '../services/api_service.dart';
import '../services/live_socket.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/chat_time.dart';
import '../utils/chat_merge.dart';
import '../utils/html_entities.dart';
import '../utils/user_display.dart';
import '../widgets/avatar.dart';
import '../widgets/motion.dart';
import '../widgets/skeleton.dart';
import 'buddies_screen.dart';
import 'chat_screen.dart';

/// The Chats tab: one row per conversation, newest first.
///
/// Each row carries the last message and when it was sent, and a conversation
/// with something unread is bold with a count beside it. This tab used to be
/// the buddy list, which never changed when a message was sent or received:
/// it showed who you *could* talk to, not what had been said.
///
/// The list keeps itself current three ways: it reloads when you come back
/// from a chat, when you pull down, and when the server says a conversation
/// moved (`conversationUpdated`, sent to both people on every message).
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, this.onUnreadChats});

  /// Reports how many conversations have unread messages, for the tab badge.
  final ValueChanged<int>? onUnreadChats;

  @override
  State<ChatsScreen> createState() => ChatsScreenState();
}

class ChatsScreenState extends State<ChatsScreen>
    with AutomaticKeepAliveClientMixin {
  // Keep the loaded list while the Circles tab is showing.
  @override
  bool get wantKeepAlive => true;

  final ApiService _api = ApiService();

  List<dynamic> _conversations = [];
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

  /// Reloads the list in place. Called by the page when a chat is started from
  /// somewhere else, such as the new-chat button.
  Future<void> refresh() => _load(showSkeleton: false);

  Future<void> _load({bool showSkeleton = true}) async {
    if (showSkeleton && mounted) setState(() => _isLoading = true);
    try {
      final res = await _api.getConversations();
      if (!mounted) return;
      final list = res.data is List ? res.data as List : const [];
      setState(() {
        _conversations = list;
        _isLoading = false;
        _failed = false;
      });
      widget.onUnreadChats?.call(list.where((c) => _unread(c) > 0).length);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        // Only an empty screen needs to say so; a list already showing stays.
        _failed = _conversations.isEmpty;
      });
    }
  }

  /// A socket of its own, joined to no chat room. The server puts every
  /// connection in the member's personal room, which is where it announces
  /// that one of their conversations has a new message.
  Future<void> _listen() async {
    final live = await LiveSocket.open();
    if (live == null) return;
    if (!mounted) {
      live.close();
      return;
    }
    final socket = live.socket;
    socket.on('conversationUpdated', (_) {
      // A burst of messages should cost one reload, not one each.
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 400), () {
        if (mounted) _load(showSkeleton: false);
      });
    });
    // A buddy opened or closed the app: move their dot without a reload.
    socket.on('presence', (data) {
      if (!mounted || data is! Map) return;
      final userId = data['userId']?.toString();
      final online = data['online'] == true;
      var changed = false;
      for (final conversation in _conversations) {
        if (conversation is! Map) continue;
        final buddy = conversation['buddy'];
        if (buddy is Map && buddy['id']?.toString() == userId && (conversation['online'] == true) != online) {
          conversation['online'] = online;
          changed = true;
        }
      }
      if (changed) setState(() {});
    });
    // Anything missed while disconnected shows up as soon as the link is back.
    var connectedBefore = false;
    socket.onConnect((_) {
      if (connectedBefore && mounted) _load(showSkeleton: false);
      connectedBefore = true;
    });
    live.start();
    _live = live;
  }

  static int _unread(dynamic conversation) =>
      int.tryParse('${conversation['unreadCount'] ?? 0}') ?? 0;

  Future<void> _open(dynamic conversation) async {
    final buddy = conversation['buddy'];
    if (buddy is! Map) return;
    await Navigator.push(
      context,
      fadeThroughRoute(ChatScreen(buddy: Map<String, dynamic>.from(buddy))),
    );
    // Opening the chat read it, and anything sent there is the new last line.
    if (mounted) _load(showSkeleton: false);
  }

  Future<void> _startChat() async {
    await Navigator.push(context, fadeThroughRoute(const BuddiesScreen()));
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
          ? const ListSkeleton(count: 7)
          : RouteRefresh(
              onRefresh: () => _load(showSkeleton: false),
              color: c.brand,
              backgroundColor: c.surfaceRaised,
              child: _conversations.isEmpty
                  ? _buildEmpty(c)
                  : ListView.builder(
                      physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics()),
                      padding: const EdgeInsets.only(bottom: 120),
                      itemCount: _conversations.length,
                      itemBuilder: (context, i) => FadeSlideIn(
                        index: i.clamp(0, 8),
                        child: _buildRow(_conversations[i], c),
                      ),
                    ),
            ),
      ),
    );
  }

  Widget _buildRow(dynamic conversation, FlettraColors c) {
    final buddy = conversation['buddy'];
    final last = conversation['lastMessage'];
    final name = userName(buddy);
    final unread = _unread(conversation);
    final hasUnread = unread > 0;

    final fromMe = last is Map && last['fromMe'] == true;
    // A photo with no caption has no words to preview.
    final text = last is Map
        ? chatPreviewText(
            decodeHtmlEntities((last['preview'] ?? last['content'] ?? '').toString()),
            messageType: last['messageType']?.toString())
        : '';
    final preview = fromMe ? 'You: $text' : text;
    final sentAt =
        last is Map ? DateTime.tryParse('${last['createdAt'] ?? ''}') : null;
    final when = sentAt == null ? '' : chatListTime(sentAt);
    final online = conversation['online'] == true;
    final who = online ? '$name, online' : name;

    return Semantics(
      button: true,
      label: hasUnread
          ? '$who, $unread unread. $preview. $when'
          : '$who. $preview. $when',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _open(conversation),
        child: Container(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.ruleSoft)),
          ),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Avatar(
                    imageUrl: buddy is Map
                        ? buddy['profilePicture']?.toString()
                        : null,
                    name: name,
                    size: 48,
                  ),
                  // Has the app open right now. Ringed in the row's own
                  // colour so it reads as sitting on the avatar's edge.
                  if (online)
                    Positioned(
                      right: -1,
                      bottom: -1,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: c.ok,
                          shape: BoxShape.circle,
                          border: Border.all(color: c.surface, width: 2),
                        ),
                      ),
                    ),
                ],
              ),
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
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.callout.copyWith(
                        color: hasUnread ? c.ink : c.ink2,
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
                    child: hasUnread ? UnreadBadge(count: unread) : null,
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
        Icon(Icons.forum_outlined, size: 48, color: c.ink3),
        const SizedBox(height: AppSpacing.md),
        Text(
          _failed ? "Couldn't load your chats" : 'Start a conversation',
          textAlign: TextAlign.center,
          style: AppTypography.title.copyWith(color: c.ink),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          _failed
              ? 'Check your connection and pull down to try again.'
              : 'Messages with your buddies show up here, newest first.',
          textAlign: TextAlign.center,
          style: AppTypography.body.copyWith(color: c.ink2),
        ),
        if (!_failed) ...[
          const SizedBox(height: AppSpacing.lg),
          Center(
            child: FilledButton(
              onPressed: _startChat,
              child: const Text('Message a buddy'),
            ),
          ),
        ],
      ],
    );
  }
}

/// The count on a row or tab with something unread: a lime pill, so it reads
/// as "new" at a glance and never as a button.
class UnreadBadge extends StatelessWidget {
  const UnreadBadge({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration:
          BoxDecoration(color: c.highlight, borderRadius: AppRadius.pillR),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: AppTypography.caption
            .copyWith(color: c.onHighlight, fontWeight: FontWeight.w800),
      ),
    );
  }
}
