import 'dart:async';

import 'package:flutter/foundation.dart';

import '../utils/chat_group.dart';
import 'api_service.dart';
import 'live_socket.dart';

/// How many of [conversations] have something unread.
///
/// A conversation counts once however many messages wait in it, the same way
/// the Messages list marks a row.
int unreadConversations(dynamic conversations) {
  if (conversations is! List) return 0;
  var count = 0;
  for (final conversation in conversations) {
    if (conversation is! Map) continue;
    final unread = int.tryParse('${conversation['unreadCount'] ?? 0}') ?? 0;
    if (unread > 0) count++;
  }
  return count;
}

/// The number on the message button: buddy chats and chat groups with
/// something unread.
///
/// Chats used to be a tab of the Community page, which kept this count for
/// its own tab. The lists now sit behind a button on Rides, Feed and Clubs,
/// and the three buttons read the one count kept here. The Messages page
/// reads the two halves, [buddies] and [groups], for its tabs.
///
/// It runs for as long as a rider is signed in: [start] when the main screen
/// opens, [stop] when it goes.
class ChatUnread {
  ChatUnread._();

  static final ChatUnread instance = ChatUnread._();

  /// Buddy chats and groups with unread messages, together. Zero when
  /// signed out or not loaded.
  final ValueNotifier<int> count = ValueNotifier<int>(0);

  /// Buddy chats with unread messages: the Messages tab's count.
  final ValueNotifier<int> buddies = ValueNotifier<int>(0);

  /// Chat groups with unread messages: the Groups tab's count.
  final ValueNotifier<int> groups = ValueNotifier<int>(0);

  void _set({int? buddyChats, int? chatGroups}) {
    if (buddyChats != null) buddies.value = buddyChats;
    if (chatGroups != null) groups.value = chatGroups;
    count.value = buddies.value + groups.value;
  }

  final ApiService _api = ApiService();
  LiveSocket? _live;
  Timer? _debounce;
  bool _running = false;

  /// Each start and stop gets a number, so an answer that comes back after a
  /// sign-out is not written over the next rider's count.
  int _run = 0;

  Future<void> start() async {
    if (_running) return;
    _running = true;
    final run = ++_run;
    unawaited(refresh());

    final live = await LiveSocket.open();
    if (live == null) return;
    if (run != _run) {
      live.close();
      return;
    }
    // The server tells a rider's own room when one of their conversations
    // has a new message. A burst costs one reload, not one each.
    void soon(dynamic _) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 400), refresh);
    }

    live.socket.on('conversationUpdated', soon);
    // The same room hears when a club or group the rider is in has a new
    // message. Only groups count here; a club's count stays on the club.
    live.socket.on('circleUpdated', soon);
    var connectedBefore = false;
    live.socket.on('connect', (_) {
      if (connectedBefore) refresh();
      connectedBefore = true;
    });
    live.start();
    _live = live;
  }

  /// Asks the server again. A failure keeps the count already showing.
  Future<void> refresh() async {
    if (!_running) return;
    final run = _run;
    // Each half on its own: one failing leaves the other's count right.
    await Future.wait([
      () async {
        try {
          final res = await _api.getConversations();
          if (run == _run) _set(buddyChats: unreadConversations(res.data));
        } catch (_) {}
      }(),
      () async {
        try {
          final res = await _api.getMyGroups();
          if (run == _run) _set(chatGroups: unreadChatGroups(res.data));
        } catch (_) {}
      }(),
    ]);
  }

  /// The count the Messages list has just worked out from its own load, so
  /// the button agrees with the list without a second request.
  void report(int unread) {
    if (_running) _set(buddyChats: unread);
  }

  /// The same, from the Groups list.
  void reportGroups(int unread) {
    if (_running) _set(chatGroups: unread);
  }

  void stop() {
    _running = false;
    _run++;
    _debounce?.cancel();
    _debounce = null;
    _live?.close();
    _live = null;
    _set(buddyChats: 0, chatGroups: 0);
  }
}
