import 'package:flutter/material.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:dio/dio.dart';
import 'package:intl/intl.dart';
import 'dart:async';

import '../services/api_live.dart';
import '../services/api_service.dart';
import '../services/live_ride_session.dart';
import '../services/live_socket.dart';
import '../utils/chat_merge.dart';
import '../utils/chat_outbox.dart';
import '../utils/snackbar_helper.dart';
import '../services/auth_service.dart';
import '../utils/user_display.dart';
import '../widgets/avatar.dart';
import '../widgets/chat_composer.dart';
import '../widgets/chat_message_body.dart';
import '../widgets/chat_photo.dart';
import '../widgets/moderation_sheet.dart';
import '../widgets/motion.dart';
import '../widgets/skeleton.dart';
import 'rider_profile_screen.dart';
import '../services/usage_data.dart';

class ChatScreen extends StatefulWidget {
  final Map<String, dynamic> buddy;
  final String? rideId;
  final String? groupId;

  const ChatScreen({
    super.key,
    required this.buddy,
    this.rideId,
    this.groupId,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final ApiService           _apiService   = ApiService();
  final AuthService          _authService  = AuthService();
  final MentionTextController _msgCtrl     = MentionTextController();
  final ScrollController       _scrollCtrl = ScrollController();

  List<dynamic> _messages  = [];
  IO.Socket?    _socket;
  String?       _userId;
  bool          _isLoading  = true;
  bool          _isConnected = false;
  /// Whether the buddy has the app open. Only for one-to-one chats.
  bool          _buddyOnline = false;
  LiveSocket?   _live;

  /// Messages written while the connection was down, sent as soon as it is
  /// back: the fields of each send. Each is also on screen as a pending
  /// bubble.
  final ChatOutbox _outbox = ChatOutbox();
  Timer? _outboxTimeout;

  /// How long a message waits for the connection before it is handed back.
  static const _outboxPatience = Duration(seconds: 12);

  /// Messages added while the chat is open (sent here or received), which
  /// rise in when they first show. Taken out as each one plays.
  final Set<Object> _arrived = Set<Object>.identity();


  // ─── Lifecycle ────────────────────────────────────────────────────────────────

  /// A ride's chat keeps a read marker on the server for the unread count on
  /// the ride page. Buddy and circle chats have their own.
  void _markRideChatRead() {
    final rideId = widget.rideId;
    if (rideId == null) return;
    _apiService.markRideChatRead(rideId).catchError((_) {});
  }

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.chat);
    _markRideChatRead();
    // The floating live map would cover the send button.
    LiveRideSession.instance.blockFloat(this);
    final rideId = widget.rideId;
    if (rideId != null) LiveRideSession.instance.readingChat(this, rideId);
    _setupChat();
  }

  @override
  void dispose() {
    // What arrived while the ride chat was open has been read as well.
    _markRideChatRead();
    LiveRideSession.instance.readingChat(this, null);
    LiveRideSession.instance.unblockFloat(this);
    _outboxTimeout?.cancel();
    _live?.close();
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  // ─── Setup ────────────────────────────────────────────────────────────────────

  Future<void> _setupChat() async {
    try {
      final user = await _authService.getUser();
      _userId = user['id']?.toString();
    } catch (_) {}
    await _fetchHistory();
    await _connectSocket();
  }

  Future<void> _fetchHistory() async {
    try {
      final Response<dynamic> response;
      if (widget.rideId != null) {
        response = await _apiService.getRideMessages(widget.rideId!);
      } else if (widget.groupId != null) {
        response = await _apiService.getGroupMessages(widget.groupId!);
      } else {
        final buddyId = widget.buddy['id']?.toString() ?? '';
        response = await _apiService.getBuddyMessages(buddyId);
      }
      if (mounted) {
        // Someone reading older messages stays where they are.
        final stick = _messages.isEmpty || _atBottom;
        setState(() {
          final history = (response.data is List)
              ? List<dynamic>.from(response.data)
              : <dynamic>[];
          // A message still waiting for the connection is not on the server
          // yet, so the server's list must not wipe its bubble.
          // Nor a photo still uploading, or one that failed and can be
          // tried again.
          final waiting = pendingStillWaiting(_messages, history).where((m) =>
              isImageMessage(m) || _isInOutbox(m));
          _messages  = [...mergeChatHistory(history, _messages), ...waiting];
          _isLoading = false;
        });
        if (stick) _scrollToBottom();
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _connectSocket() async {
    final live = await LiveSocket.open();
    if (live == null) return;
    if (!mounted) {
      live.close();
      return;
    }
    _live = live;
    _socket = live.socket;

    _socket!.onConnect((_) {
      if (mounted) setState(() => _isConnected = true);
      if (widget.rideId != null) {
        _socket!.emit('joinRide', widget.rideId);
      } else if (widget.groupId != null) {
        _socket!.emit('joinGroup', widget.groupId);
      } else {
        _socket!.emit('joinBuddyChat', {
          'userId': _userId,
          'buddyId': widget.buddy['id']?.toString(),
        });
        _loadBuddyPresence();
      }
      _flushOutbox();
    });

    if (_isBuddyChat) {
      // The server says when a buddy opens or closes the app.
      _socket!.on('presence', (data) {
        if (!mounted || data is! Map) return;
        if (data['userId']?.toString() != widget.buddy['id']?.toString()) return;
        setState(() => _buddyOnline = data['online'] == true);
      });
    }

    if (widget.rideId != null) {
      _socket!.on('rideMessage', _onMessage);
    } else if (widget.groupId != null) {
      _socket!.on('groupMessage', _onMessage);
    } else {
      _socket!.on('buddyMessage', _onMessage);
    }

    _socket!.onDisconnect((_) {
      if (mounted) setState(() => _isConnected = false);
    });

    // The gateway answers a rejected join or send with an error event. Nothing
    // listened for it, so "not buddies with this user" was indistinguishable
    // from a message that simply never arrived.
    _socket!.on('error', (data) {
      if (mounted) showError(context, data?.toString() ?? 'Chat error');
    });
    _socket!.onConnectError((_) {
      if (mounted) setState(() => _isConnected = false);
    });
    // Out of the room while the app is in the background, so the server
    // sends this rider a push; back in, with what was missed, on return.
    // LiveSocket also reconnects on return, which this screen used to ask for.
    live.leaveWhileAway(onBack: _fetchHistory);
    live.start();
  }

  void _onMessage(dynamic data) {
    if (!mounted || data is! Map) return;

    // A buddy's message that lands while this chat is open has been seen.
    // Saying so now keeps it from counting as unread in the chat list.
    if (widget.rideId == null && widget.groupId == null) {
      final id = data['id']?.toString();
      if (id != null && _senderIdOf(data) != _userId) {
        _socket?.emit('markAsRead', {'messageId': id});
      }
    }

    final stick = _atBottom || _senderIdOf(data) == _userId;
    setState(() {
      final id = data['id']?.toString();

      // Replace the optimistic copy rather than showing the message twice. It
      // matches on content, photo and sender because the pending copy has no
      // server id.
      final pending = indexOfPendingEcho(_messages, data);
      if (pending != -1) {
        _messages[pending] = data;
        return;
      }

      // Guard a genuine duplicate (a reconnect can replay the room).
      if (id != null &&
          _messages.any((m) => m is Map && m['id']?.toString() == id)) {
        return;
      }
      _messages.add(data);
      _arrived.add(data);
    });
    if (stick) _scrollToBottom();
  }

  static String? _senderIdOf(dynamic m) => chatSenderId(m);

  bool get _atBottom {
    if (!_scrollCtrl.hasClients || _scrollCtrl.positions.length != 1) return true;
    final p = _scrollCtrl.position;
    return shouldStickToBottom(p.pixels, p.maxScrollExtent);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients && _scrollCtrl.positions.length == 1) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _sendMessage() {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;
    // Show it straight away. The sender's own message previously appeared only
    // once the server echoed it back to the room, so if the room join had been
    // rejected or the echo was lost, the message was saved on the server and
    // invisible to the person who sent it. That is exactly what "sent but not
    // showing" looks like.
    setState(() {
      final message = <String, dynamic>{
        '_pending': true,
        'content': text,
        'createdAt': DateTime.now().toIso8601String(),
        'sender': {'id': _userId},
        'senderId': _userId,
      };
      _messages.add(message);
      _arrived.add(message);
    });
    _scrollToBottom();

    _msgCtrl.reset();

    // Down for the moment (the phone just woke, the network blinked, the
    // server restarted): hold the message and bring the connection back,
    // instead of refusing it on the spot.
    if (!_sendOrHold({'content': text})) return;

    // Safety net: if the echo never lands, reconcile with the server so the
    // list ends up correct instead of stuck on a pending bubble.
    Future.delayed(const Duration(seconds: 4), () {
      if (!mounted) return;
      if (_messages.any((m) => m is Map && m['_pending'] == true)) {
        _fetchHistory();
      }
    });
  }

  /// Sends [fields] now, or holds them until the connection is back. True
  /// when it went straight out.
  bool _sendOrHold(Map<String, dynamic> fields, {Map<String, dynamic>? photo}) {
    final sent = _outbox.sendOrHold(
      fields,
      connected: _socket != null && _isConnected,
      emit: _emitMessage,
      photo: photo,
    );
    if (!sent) {
      _live?.reconnectNow();
      _outboxTimeout ??= Timer(_outboxPatience, _giveUpOnOutbox);
    }
    return sent;
  }

  bool _isInOutbox(dynamic m) =>
      m is Map && (_outbox.holdsPhoto(m) || _outbox.holdsText(m['content']));

  void _emitMessage(Map<String, dynamic> fields) {
    if (widget.rideId != null) {
      _socket!.emit('sendRideMessage', {'rideId': widget.rideId, 'userId': _userId, ...fields});
    } else if (widget.groupId != null) {
      _socket!.emit('sendGroupMessage', {'groupId': widget.groupId, 'userId': _userId, ...fields});
    } else {
      _socket!.emit('sendBuddyMessage', {'senderId': _userId, 'receiverId': widget.buddy['id']?.toString(), ...fields});
    }
  }

  /// The connection is back: send what was waiting, in the order written.
  void _flushOutbox() {
    _outboxTimeout?.cancel();
    _outboxTimeout = null;
    if (_outbox.isEmpty || _socket == null) return;
    for (final held in _outbox.takeAll()) {
      _emitMessage(held.fields);
      final photo = held.photo;
      if (photo != null) _watchForEcho(photo);
    }
  }

  /// The connection did not come back in time. Take the text bubbles down and
  /// put the words back in the box, so nothing looks sent that was not. A
  /// photo stays, marked so it can be tried again.
  void _giveUpOnOutbox() {
    _outboxTimeout = null;
    if (!mounted || _outbox.isEmpty) return;
    final unsent = _outbox.takeAll();
    final words = [
      for (final h in unsent)
        if (h.photo == null) '${h.fields['content']}',
    ];
    setState(() {
      for (final h in unsent) {
        h.photo?['_failed'] = true;
      }
      _messages.removeWhere((m) =>
          m is Map &&
          m['_pending'] == true &&
          !isImageMessage(m) &&
          words.contains(m['content']));
    });
    if (words.isNotEmpty && _msgCtrl.text.trim().isEmpty) {
      _msgCtrl.text = words.join('\n');
    }
    showError(context, 'Not connected. Your message was not sent.');
  }

  // ─── Photos ───────────────────────────────────────────────────────────────────

  /// Picks a photo and sends it, with whatever is in the box as its caption.
  /// It shows at once as a sending bubble, and stays there with a way to
  /// retry if it cannot be sent.
  Future<void> _addPhoto() async {
    final picked = await pickChatPhoto(context);
    if (picked == null || !mounted) return;
    final caption = _msgCtrl.text.trim();
    _msgCtrl.reset();
    final message = <String, dynamic>{
      '_pending': true,
      '_uploading': false, // set by _sendPhoto
      '_file': picked.file,
      '_bytes': picked.bytes,
      'messageType': 'image',
      'content': caption,
      'createdAt': DateTime.now().toIso8601String(),
      'sender': {'id': _userId},
      'senderId': _userId,
    };
    setState(() {
      _messages.add(message);
      _arrived.add(message);
    });
    _scrollToBottom();
    await _sendPhoto(message);
  }

  /// Uploads the photo, unless that already worked, then sends the message.
  Future<void> _sendPhoto(Map<String, dynamic> message) async {
    // Already on its way: a second tap must not send it twice.
    if (message['_uploading'] == true || _outbox.holdsPhoto(message)) return;
    setState(() {
      message['_failed'] = false;
      message['_uploading'] = chatMediaUrl(message).isEmpty;
    });
    try {
      if (chatMediaUrl(message).isEmpty) {
        final url = await _apiService.uploadImage(message['_file']);
        if (!mounted) return;
        setState(() {
          message['mediaUrl'] = url;
          message['_uploading'] = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          message['_uploading'] = false;
          message['_failed'] = true;
        });
      }
      return;
    }
    final sent = _sendOrHold({
      'messageType': 'image',
      'mediaUrl': message['mediaUrl'],
      'content': message['content'] ?? '',
    }, photo: message);
    // Held: the check starts when it goes out, from the outbox.
    if (sent) _watchForEcho(message);
  }

  /// The server's copy normally replaces the bubble within a moment. If it
  /// has not, ask for the history; a photo still missing from it was not
  /// sent, and can be tried again.
  void _watchForEcho(Map<String, dynamic> message) {
    Future.delayed(const Duration(seconds: 10), () async {
      if (!mounted || !_messages.contains(message)) return;
      await _fetchHistory();
      if (mounted && _messages.contains(message) && message['_failed'] != true) {
        setState(() => message['_failed'] = true);
      }
    });
  }

  // ─── Helpers ─────────────────────────────────────────────────────────────────

  /// A chat between two riders, as opposed to a ride's or a group's.
  bool get _isDirect => widget.rideId == null && widget.groupId == null;

  /// Opens a rider's page. [fromThisChat] is set when it is the rider this
  /// chat is with, so their Message button comes back here.
  void _openRider(String? id, String name, {bool fromThisChat = false}) {
    if (id == null || id.isEmpty || id == _userId) return;
    Navigator.push(
      context,
      fadeThroughRoute(RiderProfileScreen(
        userId: id,
        knownName: name,
        fromChat: fromThisChat,
      )),
    );
  }

  bool get _isBuddyChat => widget.rideId == null && widget.groupId == null;

  /// Asked on every connect: the socket only reports changes from then on.
  Future<void> _loadBuddyPresence() async {
    final buddyId = widget.buddy['id']?.toString();
    if (buddyId == null) return;
    try {
      final res = await _apiService.getBuddyPresence(buddyId);
      if (mounted && res.data is Map) {
        setState(() => _buddyOnline = res.data['online'] == true);
      }
    } catch (_) {
      // Older servers have no presence; the header then just says nothing.
    }
  }

  String get _chatTitle {
    if (widget.rideId != null)  return widget.buddy['name'] ?? 'Ride Chat';
    if (widget.groupId != null) return widget.buddy['name'] ?? 'Group Chat';
    return _buddyName;
  }

  String get _buddyName => userName(widget.buddy, fallback: 'Chat');

  String get _chatSubtitle {
    if (widget.rideId != null)  return '${_messages.length} messages • Ride';
    if (widget.groupId != null) return '${_messages.length} messages • Group';
    // This line is about the buddy. It used to follow this phone's own
    // connection, so it said "Online now" about someone who was not there.
    if (!_isConnected) return 'Connecting…';
    return _buddyOnline ? 'Online now' : 'Offline';
  }

  bool _isDifferentDay(dynamic a, dynamic b) {
    try {
      final da = DateTime.parse(a.toString()).toLocal();
      final db = DateTime.parse(b.toString()).toLocal();
      return da.day != db.day || da.month != db.month || da.year != db.year;
    } catch (_) {
      return false;
    }
  }

  // ─── Build ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.c.surface,
      body: Column(
        children: [
          _buildHeader(),
          Expanded(child: StateSwitcher(child: _buildMessageList())),
          _buildInputBar(),
        ],
      ),
    );
  }

  // ─── Header ───────────────────────────────────────────────────────────────────

  /// The lime header.
  ///
  /// Every element on it was drawn in white: the back chevron, the overflow
  /// glyph, and `Colors.white70` for the subtitle. White on `#B9F227` is about
  /// 1.3:1 — which is why the name and "Online now" read as one smudged block.
  /// Everything now uses `onBrand` (the near-black the palette defines as the
  /// foreground for brand fills), so the header holds its contrast in both
  /// themes, and the two lines are separated by weight and opacity rather than
  /// by colour alone.
  Widget _buildHeader() {
    final c = context.c;
    // A whole header in lime is too loud in Nightshift and hides the status
    // bar, so there it sits on the page colour with ordinary text.
    final dark = Theme.of(context).brightness == Brightness.dark;
    final onBrand = dark ? c.ink : c.onBrand;

    return Container(
      decoration: BoxDecoration(
        color: dark ? c.surface : c.brand,
        border: dark ? Border(bottom: BorderSide(color: c.rule)) : null,
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs, AppSpacing.xs, AppSpacing.md, AppSpacing.sm),
          child: Row(
            children: [
              // Back
              Pressable(
                onTap: () => Navigator.pop(context),
                scale: 0.9,
                child: Container(
                  width: AppTouch.iosMin,
                  height: AppTouch.iosMin,
                  alignment: Alignment.center,
                  child: Icon(Icons.arrow_back_ios_new_rounded,
                      color: onBrand, size: 18),
                ),
              ),
              const SizedBox(width: AppSpacing.xxs),

              // Avatar, presence dot and name. In a chat between two riders
              // this whole block opens the other rider's page.
              Expanded(
                child: Semantics(
                  button: _isDirect,
                  excludeSemantics: _isDirect,
                  label: _isDirect ? '$_buddyName, opens their profile' : null,
                  child: Pressable(
                    onTap: _isDirect
                        ? () => _openRider(
                              widget.buddy['id']?.toString(),
                              _buddyName,
                              fromThisChat: true,
                            )
                        : null,
                    scale: 0.985,
                    child: Row(
                      children: [
              Stack(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: onBrand.withValues(alpha: 0.18), width: 2),
                    ),
                    child: Avatar(
                      size: 40,
                      imageUrl: userPicture(widget.buddy),
                      name: _buddyName,
                    ),
                  ),
                  if (_isBuddyChat && _buddyOnline)
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: c.ok,
                          shape: BoxShape.circle,
                          border: Border.all(color: c.brand, width: 2),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: AppSpacing.sm),

              // Title + subtitle
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _chatTitle,
                      style: AppTypography.heading.copyWith(
                        color: onBrand,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _chatSubtitle,
                      style: AppTypography.caption.copyWith(
                        // 0.7 alpha over lime still clears 4.5:1, unlike white.
                        color: onBrand.withValues(alpha: 0.7),
                        letterSpacing: 0,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
                      ],
                    ),
                  ),
                ),
              ),

              // Overflow
              Pressable(
                onTap: () => showModerationSheet(
                  context,
                  targetUserId: widget.buddy['id']?.toString() ?? '',
                  targetName: _buddyName,
                ),
                scale: 0.9,
                child: Container(
                  width: AppTouch.iosMin,
                  height: AppTouch.iosMin,
                  alignment: Alignment.center,
                  child: Icon(Icons.more_horiz_rounded, color: onBrand, size: 22),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Message list ─────────────────────────────────────────────────────────────

  Widget _buildMessageList() {
    if (_isLoading) {
      return const ChatSkeleton();
    }

    if (_messages.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: context.c.brand.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.chat_bubble_outline_rounded, size: 48, color: context.c.brand),
            ),
            const SizedBox(height: 16),
            Text(
              'No messages yet',
              style: AppTypography.dmSans(fontSize: 16, fontWeight: FontWeight.w800, color: context.c.ink),
            ),
            const SizedBox(height: 6),
            Text(
              'Say hello to $_chatTitle.',
              style: AppTypography.dmSans(fontSize: 13, color: context.c.ink3),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      physics: const BouncingScrollPhysics(),
      itemCount: _messages.length,
      itemBuilder: (context, i) {
        final msg          = _messages[i];
        final showDivider  = i == 0 ||
            _isDifferentDay(_messages[i - 1]['createdAt'], msg['createdAt']);
        return ChatArrival(
          animate: _arrived.remove(msg),
          child: Column(
            children: [
              if (showDivider) _buildDateDivider(msg['createdAt']),
              _buildBubble(msg, i),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDateDivider(dynamic raw) {
    String label = 'TODAY';
    try {
      final dt  = DateTime.parse(raw.toString()).toLocal();
      final now = DateTime.now();
      label = dt.day == now.day && dt.month == now.month && dt.year == now.year
          ? 'TODAY, ${DateFormat('h:mm a').format(dt).toUpperCase()}'
          : DateFormat('MMM d, h:mm a').format(dt).toUpperCase();
    } catch (_) {}

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: context.c.ruleSoft,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            style: AppTypography.dmSans(fontSize: 10, fontWeight: FontWeight.w700, color: context.c.ink2),
          ),
        ),
      ),
    );
  }

  Widget _buildBubble(dynamic msg, int index) {
    final sender     = msg['sender'];
    final senderId   = sender is Map
        ? sender['id']?.toString()
        : msg['senderId']?.toString();
    // userName() ignores a value that is still AES ciphertext, so a response
    // from an older server never puts a hex blob above the bubble.
    final displayName = userName(sender, fallback: _buddyName);

    final isMe       = senderId == _userId;
    final isPhoto    = isImageMessage(msg);
    String timeStr   = '';
    try {
      timeStr = DateFormat('h:mm a').format(
        DateTime.parse(msg['createdAt'].toString()).toLocal(),
      );
    } catch (_) {}

    final prevSenderId = index > 0
        ? ((_messages[index - 1]['sender'] is Map
              ? _messages[index - 1]['sender']['id']
              : _messages[index - 1]['senderId'])
            ?.toString())
        : null;
    final isFirstFromSender = prevSenderId != senderId;

    return Padding(
      padding: EdgeInsets.only(
        top: isFirstFromSender ? AppSpacing.sm : 0,
        bottom: AppSpacing.xxs + 2,
      ),
      child: Row(
        mainAxisAlignment: isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // Other user avatar
          if (!isMe) ...[
            isFirstFromSender
                ? Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Avatar(
                      size: 32,
                      imageUrl: userPicture(sender),
                      name: displayName,
                      onTap: () => _openRider(senderId, displayName,
                          fromThisChat: _isDirect),
                    ),
                  )
                : const SizedBox(width: 40),
          ],

          // Bubble
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.65),
            child: Column(
              crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                // Sender name (first message in group)
                if (!isMe && isFirstFromSender)
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 4),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _openRider(senderId, displayName,
                          fromThisChat: _isDirect),
                      child: Text(
                        displayName,
                        style: AppTypography.dmSans(
                          fontSize: 12, fontWeight: FontWeight.w500, color: context.c.ink3,
                        ),
                      ),
                    ),
                  ),

                // Message bubble
                Container(
                  padding: isPhoto
                      ? ChatMessageBody.photoPadding
                      : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  // Yours on the brand colour, theirs on grey: told apart
                  // by fill. Both used to be white with a hairline.
                  decoration: BoxDecoration(
                    color: isMe
                        ? context.c.brand
                        : (Theme.of(context).brightness == Brightness.dark ? context.c.rule : context.c.surfaceSunken),
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(16),
                      topRight: const Radius.circular(16),
                      bottomLeft: Radius.circular(isMe ? 16 : 5),
                      bottomRight: Radius.circular(isMe ? 5 : 16),
                    ),
                  ),
                  child: ChatMessageBody(
                    message: msg,
                    isMe: isMe,
                    myId: _userId,
                    textStyle: AppTypography.dmSans(
                      fontSize: 14,
                      color: isMe ? context.c.onBrand : context.c.ink,
                      height: 1.45,
                    ),
                    onRetry: msg is Map<String, dynamic> && msg['_failed'] == true
                        ? () => _sendPhoto(msg)
                        : null,
                  ),
                ),

                // Timestamp + read receipt
                Padding(
                  padding: const EdgeInsets.only(top: 3, left: 4, right: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        timeStr,
                        style: AppTypography.dmSans(
                          fontSize: 9, color: context.c.ink3, fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (isMe) ...[
                        const SizedBox(width: 4),
                        // A message still waiting to go out has not been
                        // delivered, so it does not get the delivered ticks.
                        Icon(
                          msg['_pending'] == true ? Icons.schedule_rounded : Icons.done_all_rounded,
                          size: 12,
                          color: msg['_pending'] == true ? context.c.ink3 : context.c.brand,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (isMe) const SizedBox(width: 4),
        ],
      ),
    );
  }

  // ─── Input bar ────────────────────────────────────────────────────────────────

  Widget _buildInputBar() {
    // Mentions are for ride and group chats; this one is between two riders.
    return ChatComposer(
      controller: _msgCtrl,
      onSend: _sendMessage,
      onAddPhoto: _addPhoto,
    );
  }
}
