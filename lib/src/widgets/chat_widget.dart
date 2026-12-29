import 'dart:async';

import 'package:flutter/material.dart';
import '../theme/app_spacing.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import '../services/offline_outbox.dart';
import '../services/api_live.dart';
import '../services/api_polls.dart';
import '../services/api_service.dart';
import '../services/live_ride_session.dart';
import '../services/live_socket.dart';
import '../services/auth_service.dart';
import 'package:intl/intl.dart';
import '../screens/rider_profile_screen.dart';
import '../utils/chat_merge.dart';
import '../utils/chat_outbox.dart';
import '../utils/chat_poll.dart';
import '../utils/api_errors.dart';
import '../utils/snackbar_helper.dart';
import '../utils/mentions.dart';
import '../utils/user_display.dart';
import 'chat_composer.dart';
import 'chat_message_body.dart';
import 'chat_photo.dart';
import 'chat_poll_card.dart';
import 'chat_poll_sheets.dart';
import 'mention_text.dart';
import 'motion.dart';

class ChatWidget extends StatefulWidget {
  final String? rideId;
  final String? buddyId;
  final String? groupId;
  final String title;

  const ChatWidget({super.key, this.rideId, this.buddyId, this.groupId, required this.title});

  @override
  State<ChatWidget> createState() => _ChatWidgetState();
}

class _ChatWidgetState extends State<ChatWidget> {
  final ApiService           _apiService  = ApiService();
  final AuthService          _authService = AuthService();
  final MentionTextController _msgCtrl    = MentionTextController();
  final ScrollController      _scrollCtrl = ScrollController();

  List<dynamic> _messages = [];
  IO.Socket?    _socket;
  LiveSocket?   _live;
  String?       _userId;

  /// Messages written while the connection was down; see [ChatOutbox].
  final ChatOutbox _outbox = ChatOutbox();
  Timer? _outboxTimeout;

  /// How long a held message waits for the connection before it is handed
  /// back.
  static const _outboxPatience = Duration(seconds: 12);

  /// Polls as they stand now, by poll id: a vote made here, or one that came
  /// over the socket, since the history was fetched. A poll not in here is
  /// as its message has it.
  final Map<String, ChatPoll> _polls = {};

  /// Polls with a vote of this rider's on its way to the server.
  final Set<String> _voting = {};

  /// Messages added while the chat is open (sent here or received), which
  /// rise in when they first show. Taken out as each one plays.
  final Set<Object> _arrived = Set<Object>.identity();

  @override
  void initState() {
    super.initState();
    // The floating live map would cover the send button.
    LiveRideSession.instance.blockFloat(this);
    final rideId = widget.rideId;
    if (rideId != null) {
      // Messages that arrive while it is open are read, not unread.
      LiveRideSession.instance.readingChat(this, rideId);
      _markRead();
    }
    if (widget.groupId != null) _markRead();
    _setupChat();
  }

  @override
  void dispose() {
    LiveRideSession.instance.unblockFloat(this);
    if (widget.rideId != null) {
      LiveRideSession.instance.readingChat(this, null);
      // Messages that came in while this was open have been read too.
      _markRead();
    }
    // A circle's too: what came in while it was open has been read.
    _groupReadTimer?.cancel();
    if (widget.groupId != null) _markRead();
    _outboxTimeout?.cancel();
    _live?.close();
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  /// Moves the ride chat's read marker to now, so the unread count on the
  /// ride page starts again from zero. Quietly: a miss only leaves a count.
  void _markRead() {
    final rideId = widget.rideId;
    if (rideId != null) {
      _apiService.markRideChatRead(rideId).catchError((_) {});
      return;
    }
    // A circle's chat keeps its own marker, for the count on the Circles
    // list. Just as quiet: an old server without the route only leaves it.
    final groupId = widget.groupId;
    if (groupId == null) return;
    _apiService.markGroupChatRead(groupId).then((_) {}, onError: (_) {});
  }

  Timer? _groupReadTimer;

  /// Someone wrote in the circle while its chat is open and in front: read,
  /// so the list behind it shows no count for it. A burst costs one call.
  void _markGroupReadSoon() {
    if (widget.groupId == null) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    if (WidgetsBinding.instance.lifecycleState != null &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _groupReadTimer?.cancel();
    _groupReadTimer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) _markRead();
    });
  }

  Future<void> _setupChat() async {
    try {
      final user = await _authService.getUser();
      _userId = user['id']?.toString();
    } catch (_) {}

    await _fetchHistory();

    // Connect socket
    final live = await LiveSocket.open();
    if (live == null) return;
    if (!mounted) {
      live.close();
      return;
    }
    _live = live;
    _socket = live.socket;

    // Listen once, join on every connect. Adding the listener inside
    // onConnect would add another on each reconnect and show a message once
    // per reconnect.
    if (_hasPolls) _socket!.on('pollUpdated', _onPollUpdated);
    if (widget.rideId != null) {
      _socket!.on('rideMessage', _onMsg);
    } else if (widget.groupId != null) {
      _socket!.on('groupMessage', _onMsg);
    } else if (widget.buddyId != null) {
      _socket!.on('buddyMessage', _onMsg);
    }
    _socket!.onConnect((_) {
      if (widget.rideId != null) {
        _socket!.emit('joinRide', widget.rideId);
      } else if (widget.groupId != null) {
        _socket!.emit('joinGroup', widget.groupId);
      } else if (widget.buddyId != null) {
        _socket!.emit('joinBuddyChat', {'userId': _userId, 'buddyId': widget.buddyId});
      }
      _flushOutbox();
    });
    // Out of the room while the app is in the background, so the server
    // sends this rider a push; back in, with what was missed, on return.
    live.leaveWhileAway(onBack: _fetchHistory);
    live.start();
  }

  Future<void> _fetchHistory() async {
    try {
      final dynamic response;
      if (widget.rideId != null) {
        response = await _apiService.getRideMessages(widget.rideId!);
      } else if (widget.groupId != null) {
        response = await _apiService.getGroupMessages(widget.groupId!);
      } else {
        response = await _apiService.getBuddyMessages(widget.buddyId!);
      }
      if (mounted) {
        final history = (response.data is List)
            ? List<dynamic>.from(response.data)
            : <dynamic>[];
        // Someone reading older messages stays where they are.
        final stick = _messages.isEmpty || _atBottom;
        setState(() {
          _messages = [
            ...mergeChatHistory(history, _messages),
            ...pendingStillWaiting(_messages, history),
          ];
          // The history has every poll as it stands now.
          _polls.clear();
        });
        if (stick) _scrollToBottom();
      }
    } catch (_) {}
  }

  void _onMsg(dynamic data) {
    if (!mounted || data is! Map) return;
    // A message fetched with the history after a return from the background
    // can also come over the socket.
    if (chatHasMessage(_messages, data)) return;
    final stick = _atBottom || chatSenderId(data) == _userId;
    setState(() {
      // The server's copy of a photo sent from here takes the place of the
      // bubble that showed it while it was sending.
      final pending = indexOfPendingEcho(_messages, data);
      if (pending != -1) {
        _messages[pending] = data;
      } else {
        _messages.add(data);
        _arrived.add(data);
      }
    });
    if (stick) _scrollToBottom();
    if (chatSenderId(data) != _userId) _markGroupReadSoon();
  }

  bool get _atBottom {
    if (!_scrollCtrl.hasClients || _scrollCtrl.positions.length != 1) return true;
    final p = _scrollCtrl.position;
    return shouldStickToBottom(p.pixels, p.maxScrollExtent);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients && _scrollCtrl.positions.length == 1) {
        _scrollCtrl.animateTo(_scrollCtrl.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    });
  }

  /// Mentions belong to ride and group chats; a chat between two has none.
  bool get _hasMentions => widget.rideId != null || widget.groupId != null;

  void _sendMessage() {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty || _socket == null) return;
    _sendOrHold({
      'content': text,
      if (_hasMentions) ..._mentionsField(_msgCtrl.mentions),
    });
    _msgCtrl.reset();
    _scrollToBottom();
  }

  /// Sends now on a live connection, or holds the message until it is back.
  /// True when it went out now.
  bool _sendOrHold(Map<String, dynamic> fields, {Map<String, dynamic>? photo}) {
    final sent = _outbox.sendOrHold(
      fields,
      connected: _socket?.connected == true,
      emit: _emit,
      photo: photo,
    );
    if (!sent) {
      _live?.reconnectNow();
      _outboxTimeout ??= Timer(_outboxPatience, _giveUpOnOutbox);
    }
    return sent;
  }

  /// The connection is back: send what was waiting, in the order written.
  void _flushOutbox() {
    _outboxTimeout?.cancel();
    _outboxTimeout = null;
    if (_outbox.isEmpty || _socket == null) return;
    for (final held in _outbox.takeAll()) {
      _emit(held.fields);
      final photo = held.photo;
      if (photo != null) _watchForEcho(photo);
    }
  }

  /// The connection did not come back in time. Words go back into the box
  /// and a photo is marked so it can be tried again; nothing looks sent that
  /// was not.
  Future<void> _giveUpOnOutbox() async {
    _outboxTimeout = null;
    if (!mounted || _outbox.isEmpty) return;
    final unsent = _outbox.takeAll();
    final texts = [
      for (final h in unsent)
        if (h.photo == null) h.fields,
    ];
    setState(() {
      for (final h in unsent) {
        h.photo?['_failed'] = true;
      }
    });
    // A ride saved for offline keeps the words on the phone and sends them
    // once the server can be reached, whether or not this chat is open then.
    final kept = await OfflineOutbox.instance.holdRideChat(widget.rideId, texts);
    if (!mounted) return;
    if (kept) {
      showSuccess(context,
          "No signal. Your message goes out when you're back online.");
      return;
    }
    final words = [for (final t in texts) '${t['content']}'];
    if (words.isNotEmpty && _msgCtrl.text.trim().isEmpty) {
      _msgCtrl.text = words.join('\n');
    }
    showError(context, 'Not connected. Your message was not sent.');
  }

  static Map<String, dynamic> _mentionsField(List<Mention> mentions) => mentions.isEmpty
      ? const {}
      : {'mentions': [for (final m in mentions) m.toJson()]};

  /// Sends one message to this chat; [fields] carries its content and
  /// anything else, such as a photo or mentions. Only on a live connection:
  /// see [_sendOrHold].
  void _emit(Map<String, dynamic> fields) {
    final socket = _socket;
    if (socket == null) return;
    if (widget.rideId != null) {
      socket.emit('sendRideMessage', {'rideId': widget.rideId, 'userId': _userId, ...fields});
    } else if (widget.groupId != null) {
      socket.emit('sendGroupMessage', {'groupId': widget.groupId, 'userId': _userId, ...fields});
    } else if (widget.buddyId != null) {
      socket.emit('sendBuddyMessage', {'senderId': _userId, 'receiverId': widget.buddyId, ...fields});
    }
  }

  // ─── Polls ───────────────────────────────────────────────────────────────

  /// Polls belong to ride and circle chats; a chat between two has none.
  bool get _hasPolls => widget.rideId != null || widget.groupId != null;

  /// The poll of [message] as it stands now, or null when it has none (an
  /// ordinary message, or a poll this app cannot read, which shows as text).
  ChatPoll? _pollOf(dynamic message) {
    final poll = ChatPoll.ofMessage(message);
    return poll == null ? null : _polls[poll.id] ?? poll;
  }

  /// A vote, or the poll was closed: the server sends it as this rider sees it.
  void _onPollUpdated(dynamic data) {
    if (!mounted) return;
    final poll = ChatPoll.fromJson(data);
    // A vote of this rider's that is on its way is answered by its own call.
    if (poll == null || _voting.contains(poll.id)) return;
    setState(() => _polls[poll.id] = poll);
  }

  Future<void> _askPoll() async {
    final message = await showAskPollSheet(
      context,
      send: (draft) => _apiService.askPoll(
        rideId: widget.rideId,
        groupId: widget.groupId,
        question: draft.question,
        answers: draft.answers,
        multiple: draft.multiple,
      ),
    );
    // Already in the chat when the socket was quicker than the answer.
    if (message != null) _onMsg(message);
  }

  /// The rider tapped an answer. It shows at once, and goes back if the
  /// server refuses it.
  Future<void> _votePoll(ChatPoll poll, String optionId) async {
    if (poll.closed || !_voting.add(poll.id)) return;
    final picked = poll.afterTap(optionId);
    setState(() => _polls[poll.id] = poll.withMyVote(picked));
    try {
      final saved = await _apiService.votePoll(poll.id, picked);
      if (mounted) setState(() => _polls[poll.id] = saved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _polls[poll.id] = poll);
      showError(context, serverMessage(e, fallback: 'Could not save your answer. Please try again.'));
      // It may have closed, or changed, since this chat last heard.
      _fetchHistory();
    } finally {
      _voting.remove(poll.id);
    }
  }

  void _seeVoters(ChatPoll poll) {
    showPollVotersSheet(
      context,
      poll: poll,
      load: () => _apiService.pollVoters(poll.id),
      close: () async {
        final closed = await _apiService.closePoll(poll.id);
        if (mounted) setState(() => _polls[poll.id] = closed);
      },
    );
  }

  // ─── Photos ──────────────────────────────────────────────────────────────

  /// Picks a photo and sends it, with whatever is in the box as its caption.
  /// It shows at once as a sending bubble, and stays there with a way to
  /// retry if it cannot be sent.
  Future<void> _addPhoto() async {
    final picked = await pickChatPhoto(context, onAskPoll: _hasPolls ? _askPoll : null);
    if (picked == null || !mounted) return;
    final caption = _msgCtrl.text.trim();
    final mentions = _hasMentions ? _msgCtrl.mentions : const <Mention>[];
    _msgCtrl.reset();
    final message = <String, dynamic>{
      '_pending': true,
      '_uploading': false, // set by _sendPhoto
      '_file': picked.file,
      '_bytes': picked.bytes,
      'messageType': 'image',
      'content': caption,
      if (mentions.isNotEmpty) 'mentions': [for (final m in mentions) m.toJson()],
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
      if (_socket == null) throw StateError('not connected');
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
      if (message['mentions'] != null) 'mentions': message['mentions'],
    }, photo: message);
    // Held: the check starts when it actually goes out.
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

  // ─── Mentions ────────────────────────────────────────────────────────────

  /// Who can be mentioned here: the ride's host and riders, or the group's
  /// members, never the one writing. Asked once, at the first "@".
  Future<List<MentionCandidate>> _loadPeople() async {
    // Without knowing who is writing, they could be offered themself. Ask
    // again; if still unknown, offer nobody this time.
    if (_userId == null) {
      final user = await _authService.getUser();
      _userId = user['id']?.toString();
    }
    final myId = _userId;
    if (myId == null || myId.isEmpty) throw StateError('signed-in rider unknown');
    final people = <MentionCandidate>[];
    void add(dynamic user, {String? tag}) {
      if (user is! Map) return;
      final id = user['id']?.toString() ?? '';
      if (id.isEmpty || id == myId || people.any((p) => p.id == id)) return;
      final name = userName(user, fallback: '');
      if (name.isEmpty) return;
      people.add(MentionCandidate(
          id: id, name: name, picture: userPicture(user), tag: tag));
    }

    if (widget.rideId != null) {
      final res = await _apiService.getRideDetails(widget.rideId!);
      final ride = res.data;
      if (ride is Map) {
        add(ride['driver'], tag: 'Host');
        final riders = ride['passengers'];
        if (riders is List) riders.forEach(add);
      }
    } else if (widget.groupId != null) {
      final res = await _apiService.getGroupDetails(widget.groupId!);
      final group = res.data;
      if (group is Map) {
        add(group['admin'], tag: 'Admin');
        final members = group['members'];
        if (members is List) members.forEach(add);
      }
    }
    return people;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(child: _buildMessageList()),
        ChatComposer(
          controller: _msgCtrl,
          onSend: _sendMessage,
          onAddPhoto: _addPhoto,
          addTooltip: _hasPolls ? 'Add a photo or a poll' : 'Add a photo',
          loadMentionCandidates: _hasMentions ? _loadPeople : null,
        ),
      ],
    );
  }

  Widget _buildMessageList() {
    if (_messages.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: context.c.brand.withOpacity(0.08), shape: BoxShape.circle),
              child: Icon(Icons.chat_bubble_outline_rounded, size: 40, color: context.c.brand),
            ),
            const SizedBox(height: 14),
            Text('No messages yet', style: AppTypography.dmSans(fontWeight: FontWeight.w700, color: context.c.ink3)),
            const SizedBox(height: 4),
            Text('Be the first to say hello.', style: AppTypography.dmSans(fontSize: 12, color: context.c.ink3)),
          ],
        ),
      );
    }

    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, AppSpacing.xs),
      physics: const BouncingScrollPhysics(),
      itemCount: _messages.length,
      itemBuilder: (context, i) => ChatArrival(
        animate: _arrived.remove(_messages[i]),
        child: _buildBubble(_messages[i], i),
      ),
    );
  }

  /// True when this message starts a new calendar day relative to the previous.
  bool _startsNewDay(int index) {
    DateTime? at(int i) {
      if (i < 0 || i >= _messages.length) return null;
      try {
        return DateTime.parse(_messages[i]['createdAt'].toString()).toLocal();
      } catch (_) {
        return null;
      }
    }

    final current = at(index);
    if (current == null) return false;
    if (index == 0) return true;
    final previous = at(index - 1);
    if (previous == null) return true;
    return current.year != previous.year ||
        current.month != previous.month ||
        current.day != previous.day;
  }

  /// A dated pill between days, so a long thread stays readable without every
  /// bubble carrying a full date.
  Widget _buildDaySeparator(DateTime day) {
    final c = context.c;
    final now = DateTime.now();
    final isToday = day.year == now.year && day.month == now.month && day.day == now.day;
    final yesterday = now.subtract(const Duration(days: 1));
    final isYesterday = day.year == yesterday.year &&
        day.month == yesterday.month &&
        day.day == yesterday.day;
    final label = isToday
        ? 'Today'
        : isYesterday
            ? 'Yesterday'
            : DateFormat('d MMM yyyy').format(day);

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.sm),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm, vertical: AppSpacing.xxs + 1),
          decoration: BoxDecoration(
            color: c.brandWash,
            borderRadius: AppRadius.pillR,
            border: Border.all(color: c.brand.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.calendar_today_rounded, size: 11, color: c.brand),
              const SizedBox(width: AppSpacing.xxs + 2),
              Text(label,
                  style: AppTypography.caption.copyWith(color: c.brand)),
            ],
          ),
        ),
      ),
    );
  }

  /// Opens the page of whoever sent a message.
  void _openRider(String? id, String name) {
    if (id == null || id.isEmpty || id == _userId) return;
    Navigator.push(
      context,
      fadeThroughRoute(RiderProfileScreen(userId: id, knownName: name)),
    );
  }

  Widget _buildBubble(dynamic msg, int index) {
    final c          = context.c;
    final sender     = msg['sender'];
    final senderId   = sender is Map ? sender['id']?.toString() : msg['senderId']?.toString();
    final senderName = sender is Map
        ? (sender['name'] ?? sender['firstName'] ?? 'User').toString()
        : 'User';
    final isMe       = senderId == _userId;
    final pending    = msg['_pending'] == true;
    final isPhoto    = isImageMessage(msg);
    final poll       = _pollOf(msg);

    String timeStr = '';
    DateTime? sentAt;
    try {
      sentAt = DateTime.parse(msg['createdAt'].toString()).toLocal();
      timeStr = DateFormat('HH:mm').format(sentAt);
    } catch (_) {}

    final prevSenderId = index > 0
        ? ((_messages[index - 1]['sender'] is Map
                ? _messages[index - 1]['sender']['id']
                : _messages[index - 1]['senderId'])
            ?.toString())
        : null;
    final newDay = _startsNewDay(index);
    // A run of messages from one person shows their name and avatar once.
    final isFirstFromSender = prevSenderId != senderId || newDay;

    // Sent and received are told apart by fill, not by a hairline: your own
    // messages sit on the brand colour with its on-colour text, everyone
    // else's on the recessed grey. An outline of the same white as the other
    // bubbles left the two looking alike.
    final bubbleInk = isMe ? c.onBrand : c.ink;
    final bubbleMeta = isMe ? c.onBrand.withValues(alpha: 0.78) : c.ink3;
    final bubble = Container(
      padding: isPhoto
          ? ChatMessageBody.photoPadding
          : const EdgeInsets.fromLTRB(
              AppSpacing.sm + 1, AppSpacing.xs + 1, AppSpacing.sm + 1, AppSpacing.xs),
      decoration: BoxDecoration(
        // The recessed grey is the page itself in Nightshift, so the bubble
        // takes the lighter hairline tone there to stay visible.
        color: isMe
            ? c.brand
            : (Theme.of(context).brightness == Brightness.dark ? c.rule : c.surfaceSunken),
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(16),
          topRight: const Radius.circular(16),
          bottomLeft: Radius.circular(isMe ? 16 : 5),
          bottomRight: Radius.circular(isMe ? 5 : 16),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ChatMessageBody(
            message: msg,
            isMe: isMe,
            myId: _userId,
            textStyle: AppTypography.body.copyWith(color: bubbleInk, height: 1.35),
            onRetry: msg is Map<String, dynamic> && msg['_failed'] == true
                ? () => _sendPhoto(msg)
                : null,
          ),
          const SizedBox(height: 2),
          if (!(isPhoto && msg['_failed'] == true))
          Padding(
            padding: isPhoto
                ? const EdgeInsets.fromLTRB(
                    AppSpacing.xs, 0, AppSpacing.xs, AppSpacing.xxs)
                : EdgeInsets.zero,
            child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                pending ? 'Sending…' : timeStr,
                style: AppTypography.caption.copyWith(
                  color: bubbleMeta,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (isMe && !pending) ...[
                const SizedBox(width: AppSpacing.xxs),
                Icon(Icons.done_all_rounded, size: 12, color: bubbleMeta),
              ],
            ],
          ),
          ),
        ],
      ),
    );

    // A poll is a card of its own, not words in a coloured bubble, and wider:
    // its answers need the room.
    final screenWidth = MediaQuery.of(context).size.width;
    final Widget shown = poll == null
        ? bubble
        : SizedBox(
            width: screenWidth * 0.8,
            child: Column(
              crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                ChatPollCard(
                  poll: poll,
                  onVote: (optionId) => _votePoll(poll, optionId),
                  onSeeVoters: () => _seeVoters(poll),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.xxs, 3, AppSpacing.xxs, 0),
                  child: Text(timeStr,
                      style: AppTypography.caption.copyWith(color: c.ink3, fontWeight: FontWeight.w500)),
                ),
              ],
            ),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (newDay && sentAt != null) _buildDaySeparator(sentAt),
        Padding(
          // 6pt inside a run, 18pt when a new speaker or a new day starts.
          padding: EdgeInsets.only(
            top: isFirstFromSender ? AppSpacing.sm : 0,
            bottom: AppSpacing.xxs + 2,
          ),
          child: Row(
            mainAxisAlignment: isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!isMe)
                isFirstFromSender
                    ? GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _openRider(senderId, senderName),
                        child: Container(
                        width: 30,
                        height: 30,
                        margin: const EdgeInsets.only(right: AppSpacing.xs),
                        decoration: BoxDecoration(
                          color: c.brandWash,
                          shape: BoxShape.circle,
                          border: Border.all(color: c.brand.withValues(alpha: 0.4)),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          senderName.isNotEmpty
                              ? senderName.characters.first.toUpperCase()
                              : 'U',
                          style: AppTypography.caption.copyWith(color: c.brand),
                        ),
                        ),
                      )
                    : const SizedBox(width: 38),
              ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: screenWidth * (poll == null ? 0.72 : 0.8)),
                child: Column(
                  crossAxisAlignment:
                      isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  children: [
                    if (!isMe && isFirstFromSender)
                      Padding(
                        padding: const EdgeInsets.only(
                            left: AppSpacing.xxs, bottom: 3),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _openRider(senderId, senderName),
                          child: Text(senderName,
                              style: AppTypography.footnote
                                  .copyWith(color: c.ink3)),
                        ),
                      ),
                    // A photo shows its own sending state on the picture.
                    Opacity(opacity: pending && !isPhoto ? 0.6 : 1, child: shown),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
