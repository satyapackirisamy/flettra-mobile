import 'dart:async';

import '../utils/ride_price.dart';
import '../utils/ride_visibility.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../utils/money.dart';
import '../theme/app_typography.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../utils/share_sheet.dart';
import 'package:dio/dio.dart' show DioException, Options;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../services/api_live.dart';
import '../services/api_medical_card.dart';
import '../services/api_service.dart';
import '../services/live_ride_session.dart';
import '../services/live_socket.dart';
import '../services/my_gender.dart';
import '../services/offline_ride_saver.dart';
import '../services/offline_rides.dart';
import '../services/ride_talk.dart';
import '../services/rides_changed.dart';
import '../services/session.dart';
import '../theme/app_spacing.dart';
import '../theme/flettra_colors.dart';
import '../services/auth_service.dart';
import '../widgets/rating_dialog.dart';
import '../widgets/network_image_widget.dart';
import '../widgets/ride_cover.dart';
import '../widgets/test_ride_mark.dart';
import '../utils/snackbar_helper.dart';
import '../utils/api_errors.dart';
import 'edit_ride_screen.dart';
import 'rider_profile_screen.dart';
import 'group_live_map_screen.dart';
import 'ride_route_screen.dart';
import '../widgets/moderation_sheet.dart';
import '../widgets/avatar.dart';
import '../widgets/confirm_action_sheet.dart';
import '../widgets/gender_question_sheet.dart';
import '../widgets/settle/pill_button.dart';
import '../widgets/garage/vehicle_card.dart' show RiderVehicleLine;
import '../widgets/motion.dart';
import '../widgets/skeleton.dart';
import '../widgets/ride_rules.dart';
import '../widgets/ride/ride_bar_kind.dart';
import '../widgets/ride/rate_riders_sheet.dart';
import '../widgets/ride/ride_complete_sheet.dart';
import '../widgets/ride/ride_action_buttons.dart';
import '../widgets/ride/ride_page_parts.dart';
import '../widgets/ride/ride_weather_entry.dart';
import '../widgets/live/live_ride_panel.dart';
import '../widgets/live/ride_chat_page.dart';
import '../widgets/live/resting_card.dart';
import '../utils/itinerary_titles.dart';
import '../utils/ride_filters.dart' show rideDeparture;
import '../utils/ride_schedule.dart';
import '../utils/ride_start_check.dart';
import '../utils/car_ride.dart';
import '../widgets/car_join_sheet.dart';
import '../utils/ride_rest.dart';
import '../utils/ride_status.dart';
import '../utils/rider_gender.dart';
import '../utils/user_display.dart';
import '../utils/deep_links.dart';
import 'chat_screen.dart';
import 'expenses_screen.dart';
import 'ride_recap_screen.dart';
import 'medical_card_screen.dart';
import '../widgets/medical/rider_medical_card_sheet.dart';
import '../widgets/offline/offline_notices.dart';
import '../widgets/offline/saved_for_offline.dart';
import '../widgets/packing/packing_entry.dart';
import '../services/usage_data.dart';

class RideDetailsScreen extends StatefulWidget {
  final String rideId;

  /// Opens the ride's chat on top once the ride has loaded, for a host or a
  /// member. Used when a chat notification or push is tapped.
  final bool openChat;

  /// The `Hero` tag of the cover, matching the card that opened this page
  /// (see `openCardRoute`). Null for the page's own tag.
  final String? heroTag;

  /// The ride as the card that opened the page knew it. Only its cover is
  /// used, to draw the picture in place while the page loads; everything
  /// else waits for the server.
  final Map? preview;

  /// The ride's share token when the page was opened from its share link.
  /// Sent with every load, so a "My circle" ride shared on purpose opens for
  /// someone outside the circle. Never opens a "Just me" ride.
  final String? shareToken;

  const RideDetailsScreen({
    super.key,
    required this.rideId,
    this.openChat = false,
    this.heroTag,
    this.preview,
    this.shareToken,
  });

  @override
  State<RideDetailsScreen> createState() => _RideDetailsScreenState();
}

/// Height of the cover before the ride, under the status bar.
const double _heroHeight = 196;

/// Height of the cover once the ride is on the road: the live card matters
/// more than the photo then.
const double _liveHeroHeight = 112;

/// How far the white card rides up over the cover.
const double _cardOverlap = 24;

/// The pinned row of round buttons, below the status bar.
const double _barRow = AppTouch.min + AppSpacing.xs;

/// A cover chip's height, rounded up, for working out when it would reach the
/// pinned buttons.
const double _chipHeight = 28;

/// Scroll offsets, independent of the status bar (it adds to both the cover
/// and the pinned bar): where the bar turns solid, and where the cover chips
/// have finished fading, just before they would pass under the buttons.
const double _beforeSolidAt = _heroHeight - _cardOverlap - _barRow;
const double _liveSolidAt = _liveHeroHeight - _barRow;
const double _beforeChipsGoneAt =
    _heroHeight - _cardOverlap - AppSpacing.sm - _chipHeight - _barRow;
const double _liveChipGoneAt =
    _liveHeroHeight - AppSpacing.sm - _chipHeight - _barRow;

class _RideDetailsScreenState extends State<RideDetailsScreen>
    with WidgetsBindingObserver {
  final ApiService _apiService = ApiService();
  final AuthService _authService = AuthService();

  Map<String, dynamic>? _ride;

  /// The ride as the opening card knew it, until the server's copy arrives:
  /// the page's header is drawn from it on the first frame and never redrawn
  /// from a placeholder.
  Map<String, dynamic>? _preview;
  List<dynamic> _requests = [];
  Map<String, dynamic>? _userRequest;
  bool _isLoading = true;
  bool _isGenerating = false;
  String? _userId;

  /// Whose medical card I can open on this ride right now. Asked once the
  /// page knows I am on the ride; closed until the server says otherwise.
  RideMedicalCards _medicalCards = const RideMedicalCards();
  bool _medicalCardsAsked = false;

  /// Who the viewer has rated on this ride (ratee id to stars, 0 when the
  /// stars are not known), once the ride is completed. Null until loaded, or
  /// when the ratings could not be read: the rate buttons then stay offered.
  Map<String, int>? _myRatings;

  final ScrollController _scroll = ScrollController();

  /// The page's scroll offset, for the pinned bar and the cover chips.
  final ValueNotifier<double> _offset = ValueNotifier<double>(0);

  // ─── Live ride ties ───────────────────────────────────────────────────────

  final LiveRideSession _live = LiveRideSession.instance;

  /// Ride-chat messages by others the viewer has not read, from the server
  /// and then counted up from the socket while this page is open.
  int _unreadChat = 0;

  /// The ride chat is open on top: its messages are being read.
  bool _chatOpen = false;

  /// The full live map is open on top: the card's small map steps aside, so
  /// only one Google map is alive.
  bool _fullMapOpen = false;

  /// Counts chat messages while the page is open. Members only.
  LiveSocket? _chatSocket;
  bool _chatSocketAsked = false;

  /// Whether this page can be seen: false under another full page.
  bool _visible = true;

  /// The chat was asked for ([RideDetailsScreen.openChat]) and has not been
  /// opened yet. Kept through failed loads; see [_openChatIfAsked].
  late bool _chatPending = widget.openChat;

  /// Reloads after a failed first load while the chat is still asked for.
  static const List<Duration> _chatRetryDelays = [
    Duration(milliseconds: 1500),
    Duration(seconds: 4),
  ];
  int _chatRetries = 0;
  Timer? _chatRetry;

  /// "Withdraw request" is on its way: the button shows it and takes no tap.
  bool _withdrawing = false;

  /// "Leave ride" went through and the page is closing: what the socket says
  /// about it meanwhile needs no reload.
  bool _leaving = false;

  /// The viewer was the host or a rider at the last load. When a later load
  /// says otherwise they left, or the host removed them.
  bool _wasInRide = false;

  String _displayName(Map<String, dynamic>? user, [String fallback = 'User']) =>
      userName(user, fallback: fallback);

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.rideDetails);
    final preview = widget.preview;
    _preview = preview == null ? null : Map<String, dynamic>.from(preview);
    _scroll.addListener(() {
      if (_scroll.hasClients) _offset.value = _scroll.offset;
    });
    _live.addListener(_tieToLive);
    // Opening the ride's page brings back a floating window closed earlier.
    _live.restoreFloat(widget.rideId);
    WidgetsBinding.instance.addObserver(this);
    myGender.addListener(_onMyGenderChanged);
    _savedShowing = OfflineRides.instance.serving.value != null;
    OfflineRides.instance.serving.addListener(_onServing);
    _loadInitialData();
  }

  /// A saved copy of the ride was on screen at the last look.
  bool _savedShowing = false;

  /// The server answers again after a spell without it: the saved copy on
  /// screen is replaced with the ride as it stands now.
  void _onServing() {
    final saved = OfflineRides.instance.serving.value != null;
    final back = _savedShowing && !saved;
    _savedShowing = saved;
    if (back && mounted && _ride != null) _reloadRide();
  }

  /// My answer changed somewhere else (another ride page, Edit profile, the
  /// rides list): a women-only or men-only ride I am not on is read again, so
  /// its bar never asks a question already answered.
  void _onMyGenderChanged() {
    if (!mounted || _answering) return;
    final ride = _ride;
    if (ride == null || rideOnlyForOf(ride) == null) return;
    // Signed out or session ended: nothing to read the ride with.
    if (!myGender.value.known) return;
    _reloadRide();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Turns false once another page covers this one, true when it is back.
    final visible = TickerMode.of(context);
    // Back on the ride's page: so is a floating window closed meanwhile.
    if (visible && !_visible) _live.restoreFloat(widget.rideId);
    _visible = visible;
    _tieToLive();
  }

  @override
  void dispose() {
    _chatRetry?.cancel();
    _live.removeListener(_tieToLive);
    myGender.removeListener(_onMyGenderChanged);
    OfflineRides.instance.serving.removeListener(_onServing);
    WidgetsBinding.instance.removeObserver(this);
    _live.unblockFloat(this);
    _chatSocket?.socket.emit('leaveRideLive', widget.rideId);
    _chatSocket?.close();
    _scroll.dispose();
    _offset.dispose();
    super.dispose();
  }

  /// While this page is in front: no floating map window over it when it is
  /// the live ride's page or shows its own small map.
  void _tieToLive() {
    final ride = _ride;
    // The session heard a newer status than this page shows (the host
    // paused or resumed): read the ride again.
    final status = _live.statusOf(widget.rideId);
    // A paused ride is either the host's pause or the night's rest.
    String? key(String? status, Object? reason) => status == 'paused'
        ? 'paused:${reason == 'day_end' ? 'day_end' : 'host'}'
        : status;
    final heard = key(status, _live.pauseReasonOf(widget.rideId));
    if (ride != null &&
        heard != null &&
        heard != _reloadedFor &&
        heard !=
            key('${ride['status'] ?? ''}'.toLowerCase(),
                '${ride['pauseReason'] ?? ''}'.toLowerCase())) {
      // Once per status heard, so a server that still says otherwise
      // cannot set off a loop of reloads.
      _reloadedFor = heard;
      _reloadRide();
    }
    final inRide = _isHost || _isMember;
    final ownMap = ride != null && inRide && _isMoving(ride);
    if (_visible && (ownMap || _live.rideId == widget.rideId)) {
      _live.blockFloat(this);
    } else {
      _live.unblockFloat(this);
    }
  }

  static bool _isMoving(Map ride) => const {'ongoing', 'in_progress', 'started'}
      .contains('${ride['status'] ?? ''}'.toLowerCase());

  /// Listens for new ride-chat messages, to count them on the Chat tile.
  Future<void> _watchChat() async {
    if (_chatSocketAsked) return;
    _chatSocketAsked = true;
    final live = await LiveSocket.open();
    if (live == null) return;
    if (!mounted) {
      live.close();
      return;
    }
    _chatSocket = live;
    // The live room, not the chat's: joining the chat room would count this
    // phone as reading the chat, and the server would send no chat pushes.
    live.socket.on('connect', (_) => live.socket.emit('joinRideLive', widget.rideId));
    live.socket.on('rideMessage', _onChatMessage);
    live.socket.on('rideStatus', _onRideStatus);
    live.socket.on('rideMembersChanged', _onMembersChanged);
    // Back from the background: the ride may have been paused or resumed,
    // and what came meanwhile is in the server's count.
    live.leaveWhileAway();
    live.start();
  }

  /// Back from the background: the ride may have been paused or resumed
  /// meanwhile, and messages counted on the server.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _ride != null) _reloadRide();
  }

  /// The host paused, resumed, finished or called off the ride: the pill,
  /// the live card, the bottom bar and the host's actions all follow.
  void _onRideStatus(dynamic data) {
    if (!mounted || data is! Map) return;
    if ('${data['rideId'] ?? ''}' != widget.rideId) return;
    final status = '${data['status'] ?? ''}';
    if (status.isNotEmpty) {
      _live.noteStatus(widget.rideId, status, pauseReason: data['pauseReason']);
    }
    _reloadRide();
  }

  /// Someone left the ride or the host removed a rider: who is coming, the
  /// seats and the bar all follow. When the rider removed is the viewer, the
  /// load that follows shows the page as someone not on the ride sees it.
  void _onMembersChanged(dynamic data) {
    if (!mounted || _leaving || data is! Map) return;
    if ('${data['rideId'] ?? ''}' != widget.rideId) return;
    _reloadRide();
  }

  /// The viewer was on this ride and no longer is: ride talk for it stops
  /// with the live ride (see [LiveRideSession.considerRide], which the load
  /// that noticed calls next), and every list of rides reads again.
  void _noLongerOnRide() {
    final talk = RideTalk.instance;
    if (talk.rideId == widget.rideId) talk.leave();
    notifyRidesChanged();
  }

  /// The morning "moved" check (see [LiveRideSession.wakeIfMoved]): reads
  /// the ride again when the server started the day.
  Future<void> _wakeIfMoved() async {
    final started = await _live.wakeIfMoved(rideId: widget.rideId);
    if (started && mounted) await _reloadRide();
  }

  /// "Still riding" or "Start day N now" on the resting card.
  Future<RestEndResult> _endRest(String reason) =>
      _apiService.endRest(widget.rideId, reason: reason);

  bool _reloading = false;
  bool _reloadAgain = false;
  String? _reloadedFor;

  /// Reads the ride again, one load at a time.
  Future<void> _reloadRide() async {
    if (_reloading) {
      _reloadAgain = true;
      return;
    }
    _reloading = true;
    try {
      do {
        _reloadAgain = false;
        await _fetchRideDetails();
      } while (_reloadAgain && mounted);
    } finally {
      _reloading = false;
    }
  }

  void _onChatMessage(dynamic data) {
    if (!mounted || data is! Map || _chatOpen) return;
    // Reading this ride's chat, wherever it was opened from (the full map
    // too): nothing is unread.
    if (_live.isReadingChat(widget.rideId)) return;
    final rideId = data['rideId']?.toString();
    if (rideId != null && rideId != widget.rideId) return;
    final sender = data['sender'];
    final senderId = (sender is Map ? sender['id'] : data['senderId'])?.toString();
    if (senderId == null || senderId == _userId) return;
    setState(() => _unreadChat++);
  }

  Future<void> _refreshUnread() async {
    try {
      final res = await _apiService.getRideDetails(widget.rideId, shareToken: widget.shareToken);
      if (mounted && !_chatOpen) {
        setState(() => _unreadChat = unreadChatCountOf(res.data));
      }
    } catch (_) {}
  }

  /// A ride kept on the phone is on screen at once, whatever the signal;
  /// the server's answer replaces it when it comes.
  Future<void> _showSavedFirst() async {
    if (!OfflineRides.active) return;
    final saved =
        await OfflineRides.instance.saved('/rides/${widget.rideId}');
    final ride = saved?.data;
    if (ride is! Map<String, dynamic> || !mounted || _ride != null) return;
    // Who is signed in decides what the page shows of it.
    var me = _userId ?? _live.myId;
    if (me == null) {
      try {
        me = await const FlutterSecureStorage().read(key: Session.userIdKey);
      } catch (_) {}
    }
    if (!mounted || _ride != null) return;
    setState(() {
      _userId ??= me;
      _ride = ride;
    });
  }

  Future<void> _loadInitialData() async {
    await _showSavedFirst();
    // The ride must still load if the profile request fails.
    try {
      final user = await _authService.getUser();
      _userId = user['id']?.toString();
      noteMyProfile(user);
    } catch (_) {
      // Offline or the profile call failed: who is signed in is still known.
      _userId = _live.myId;
      if (_userId == null) {
        try {
          _userId = await const FlutterSecureStorage().read(key: Session.userIdKey);
        } catch (_) {}
      }
    }
    await _fetchRideDetails();
  }

  /// Runs after every load that reached the ride, until the chat has been
  /// opened once. Only someone in the ride gets its chat, the same people
  /// the Chat tile is shown to.
  void _openChatIfAsked() {
    if (!_chatPending || !mounted) return;
    if (_ride == null) return;
    if (!_isHost && !_isMember) {
      // Signed in and not in the ride: the chat is not theirs. Without
      // knowing who is signed in, a later load may still tell.
      if (_userId != null) _chatPending = false;
      return;
    }
    _chatPending = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_chatOpen) _openRideChat();
    });
  }

  /// The ride never loaded and the chat is still asked for: try again a
  /// couple of times, a little later each time, while the page is open.
  void _retryForChat() {
    if (!_chatPending || !mounted || _ride != null) return;
    if (_chatRetry?.isActive ?? false) return;
    if (_chatRetries >= _chatRetryDelays.length) return;
    _chatRetry = Timer(_chatRetryDelays[_chatRetries++], () {
      if (mounted && _chatPending && _ride == null) _reloadRide();
    });
  }

  Future<void> _fetchRideDetails() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    var loaded = false;
    try {
      final response = await _apiService.getRideDetails(widget.rideId, shareToken: widget.shareToken);
      final ride = response.data;
      if (!mounted) return;

      setState(() {
        _ride = ride;
        if (!_chatOpen) _unreadChat = unreadChatCountOf(ride);
      });
      loaded = true;

      final inRide = _isHost || _isMember;
      if (_wasInRide && !inRide && _userId != null) _noLongerOnRide();
      _wasInRide = inRide;
      // Without knowing who I am, "not a member" means nothing: say nothing
      // rather than drop a ride the session is running.
      if (ride is Map<String, dynamic> && _userId != null) {
        _live.considerRide(ride, member: inRide);
        // Resting overnight and I may have set off: ask the server once.
        if (inRide && rideIsResting(ride)) unawaited(_wakeIfMoved());
      }
      _tieToLive();
      if (inRide) _watchChat();
      if (inRide && !_medicalCardsAsked) unawaited(_loadMedicalCards());
      // Offline rides: a ride I am on is kept on the phone. An answer that
      // is itself the phone's copy changes nothing.
      if (ride is Map<String, dynamic> &&
          _userId != null &&
          response.extra[ApiService.savedAtKey] == null) {
        if (inRide) {
          unawaited(OfflineRideSaver.opened(widget.rideId, ride));
        } else {
          unawaited(OfflineRides.instance.forget(widget.rideId));
        }
      }

      if ('${ride['status'] ?? ''}'.toLowerCase() == 'completed') {
        await _fetchMyRatings();
      }

      if (ride['driver']['id'] == _userId) {
        final reqResponse = await _apiService.getRideRequests(widget.rideId);
        if (mounted) setState(() => _requests = reqResponse.data);
      } else {
        try {
          final myReqResponse = await _apiService.getMyRequestForRide(widget.rideId);
          final myReqData = myReqResponse.data;
          if (!mounted) return;
          setState(() {
            if (myReqData != null && myReqData is Map<String, dynamic> && myReqData.containsKey('id')) {
              _userRequest = myReqData;
            } else if (_userRequest == null) {
              // Keep existing state if we already have a pending request
              _userRequest = null;
            }
          });
        } catch (_) {
          // If the endpoint fails, keep existing state
        }
      }
    } on DioException catch (e) {
      debugPrint('Error fetching ride details: $e');
      // The server says there is no such ride (for this viewer).
      if (e.response?.statusCode == 404) {
        unawaited(OfflineRides.instance.forget(widget.rideId));
        _rideGone();
      }
    } catch (e) {
      debugPrint('Error fetching ride details: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
      // A chat push or notification row asked for the chat.
      if (loaded) {
        _openChatIfAsked();
      } else {
        _retryForChat();
      }
    }
  }

  /// The host's own delete is on its way: the page is closed by that, not by
  /// the "ride is gone" the server announces meanwhile.
  bool _removing = false;
  bool _goneHandled = false;

  /// The ride was deleted, or is no longer the viewer's to see, and this page
  /// is showing a copy of it: the card it was opened from, or what it loaded
  /// earlier. A copy looks alive and does nothing, so the page closes, says
  /// why, and the lists read again.
  ///
  /// Opened with nothing to show (a notification or a link), the page says
  /// "Ride not found" by itself and stays.
  void _rideGone() {
    if (!mounted || _removing || _goneHandled) return;
    if (_ride == null && _preview == null) return;
    _goneHandled = true;
    notifyRideGone(widget.rideId);
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    if (route.isCurrent) {
      navigator.pop();
      showError(context, 'This ride is no longer available.');
    } else {
      // Something is open on top (the edit page, a sheet): leave that alone
      // and take only this page out from under it.
      navigator.removeRoute(route);
    }
  }

  /// Reads who the viewer already rated on this ride, so the page never asks
  /// to rate someone twice. A failure leaves what is known as it was.
  Future<void> _fetchMyRatings() async {
    try {
      final response = await _apiService.getRideRatings(widget.rideId);
      final mine = myRatingsByRatee(response.data, _userId);
      if (!mounted) return;
      setState(() {
        // Keep ratings given in this session that the read may not show yet.
        _myRatings = {...?_myRatings, ...mine};
      });
    } catch (_) {}
  }

  /// A rating landed, or the server said it was already there.
  void _markRated(String rateeId, int stars) {
    if (!mounted) return;
    setState(() {
      final known = _myRatings?[rateeId];
      _myRatings = {
        ...?_myRatings,
        rateeId: stars > 0 ? stars : (known ?? 0),
      };
    });
  }

  /// Whether the viewer has nobody left to rate on this completed ride.
  bool get _ratedEveryone {
    final mine = _myRatings;
    if (_isHost) {
      final ids = [
        for (final p in _passengers)
          if ('${p['id'] ?? ''}'.isNotEmpty) '${p['id']}',
      ];
      if (ids.isEmpty) return true;
      return mine != null && ids.every(mine.containsKey);
    }
    final host = '${_driver['id'] ?? ''}';
    return mine != null && host.isNotEmpty && mine.containsKey(host);
  }

  Future<void> _showRegenerateDialog() async {
    final TextEditingController instructionsController = TextEditingController();

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Regenerate itinerary'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Add instructions to shape the new plan.',
              style: AppTypography.callout.copyWith(color: context.c.ink2),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: instructionsController,
              maxLines: 4,
              style: AppTypography.body.copyWith(color: context.c.ink),
              decoration: InputDecoration(
                labelText: 'Instructions',
                hintText: 'For example: vegetarian food, a rest stop every 2 hours',
                filled: true,
                fillColor: context.c.surfaceSunken,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              _generateItinerary(instructionsController.text);
            },
            child: const Text('Generate'),
          ),
        ],
      ),
    );
  }

  Future<void> _generateItinerary([String? customInstructions]) async {
    setState(() => _isGenerating = true);
    try {
      await _apiService.client.post(
        '/itinerary/ride/${widget.rideId}',
        data: {'customInstructions': customInstructions},
        options: Options(receiveTimeout: const Duration(seconds: 90)),
      );
      await _fetchRideDetails();
      if (mounted) {
        showSuccess(context, 'Itinerary ready');
      }
    } catch (e) {
      if (mounted) {
        showError(
          context,
          serverMessage(
            e,
            fallback:
                "Couldn't write the itinerary just now. Please try again in a minute.",
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  /// Sends the request and says whether it went. On failure the bar stays on
  /// "Request to join" and only the error is shown. A signed-out viewer's 401
  /// ends the session, which already takes the app back to sign-in.
  /// Sends the request and marks it sent on the page. Throws what the
  /// server answered when it refused.
  Future<void> _postJoinRequest({Map<String, dynamic>? details}) async {
    final res =
        await _apiService.requestJoinRide(widget.rideId, details: details);
    notifyRidesChanged();
    if (!mounted) return;
    // Optimistically mark as sent so button updates immediately
    setState(() => _userRequest = (res.data is Map) ? (res.data as Map).cast<String, dynamic>() : {'status': 'pending'});
    _fetchRideDetails();
  }

  Future<bool> _sendJoinRequest() async {
    try {
      await _postJoinRequest();
      return true;
    } catch (e) {
      if (mounted) {
        showError(context,
            serverMessage(e, fallback: "Couldn't send the request. Try again."));
      }
      return false;
    }
  }

  Future<void> _handleRequest(String requestId, String status) async {
    try {
      await _apiService.handleRideRequest(requestId, status);
      notifyRidesChanged();
      _fetchRideDetails();
    } catch (e) {
      if (!mounted) return;
      // In the server's words: "Not enough seats left for this group."
      showError(context,
          serverMessage(e, fallback: "Couldn't answer the request. Try again."));
    }
  }

  /// Takes back the viewer's own request while the host has not answered.
  /// The bar goes back to "Request to join".
  Future<void> _withdrawRequest() async {
    if (_withdrawing) return;
    setState(() => _withdrawing = true);
    try {
      await _apiService.withdrawJoinRequest(widget.rideId);
      notifyRidesChanged();
      if (!mounted) return;
      setState(() {
        _withdrawing = false;
        _userRequest = null;
        // The ride as last read still says "pending": it no longer is.
        final ride = _ride;
        if (ride != null) _ride = {...ride, 'myRequestStatus': null};
      });
      showSuccess(context, 'Request withdrawn');
      unawaited(_reloadRide());
    } catch (e) {
      if (!mounted) return;
      setState(() => _withdrawing = false);
      showError(context,
          serverMessage(e, fallback: "Couldn't withdraw the request. Try again."));
    }
  }

  /// "Leave ride", for a rider who is not the host: asks first, and on a yes
  /// that went through stops the live ride and ride talk for this ride, goes
  /// back to where the rider came from, and says so there.
  Future<void> _leaveRide() async {
    final ride = _ride;
    if (ride == null || _leaving) return;
    final host = _firstName(_driver);
    final name = rideTitle(ride, fallback: 'the ride');
    final left = await showConfirmActionSheet(
      context,
      title: 'Leave this ride?',
      lines: [
        'Your seat opens up for another rider and $host is told you left.',
        // Whether the ride has expenses is not known on this page, so the
        // line is always there.
        'Expenses you already share stay in Settle up.',
        if (rideIsOnRoad(ride))
          'Your location stops being shared with the group.',
      ],
      confirmLabel: 'Leave ride',
      cancelLabel: 'Stay on the ride',
      failure: "Couldn't leave the ride. Try again.",
      onConfirm: () async {
        await _apiService.leaveRide(widget.rideId);
        // From here the rider is off the ride whatever the page does next.
        _leaving = true;
        _wasInRide = false;
        // The same path a finished or cancelled ride takes: the session lets
        // go of it, so the position stops going out and the socket leaves.
        _live.considerRide(ride, member: false);
        _noLongerOnRide();
      },
    );
    if (!left || !mounted) return;
    // As after a delete: back to where the rider came from, and said there.
    Navigator.pop(context);
    showSuccess(context, 'You left $name');
  }

  /// "Remove from ride", for the host, on one rider: asks first. The rider
  /// is told by the server; no reason is asked for or shown.
  Future<void> _removeRider(Map<String, dynamic> rider) async {
    final id = rider['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final first = _firstName(rider);
    final removed = await showConfirmActionSheet(
      context,
      title: 'Remove $first from this ride?',
      lines: [
        "$first is told they were removed. No reason is shown, and they can't ask to join this ride again.",
      ],
      confirmLabel: 'Remove from ride',
      cancelLabel: 'Keep on the ride',
      failure: "Couldn't remove $first. Try again.",
      onConfirm: () => _apiService.removeRider(widget.rideId, id),
    );
    if (!removed) return;
    notifyRidesChanged();
    if (!mounted) return;
    showSuccess(context, '$first removed');
    unawaited(_reloadRide());
  }

  /// Starts the ride. Well before its leaving time the host is asked first:
  /// starting tells every rider the ride has begun, so one stray tap hours
  /// early must not do it. Null when the host said not yet.
  Future<bool?> _startRide() async {
    final ride = _ride;
    final leaves = rideDeparture(ride);
    final now = DateTime.now();
    if (leaves == null || !rideStartIsEarly(ride, now)) {
      return _updateRideStatus('start');
    }
    final started = await showConfirmActionSheet(
      context,
      title: 'Start this ride now?',
      fact: rideLeavesLabel(leaves, now),
      factIcon: Icons.schedule_rounded,
      lines: [
        // A car trip has no live map to open: its map is the route.
        isCarRide(ride)
            ? 'That is ${rideWaitLabel(leaves.difference(now))} from now. '
                'Starting tells everyone on the trip that it has begun.'
            : 'That is ${rideWaitLabel(leaves.difference(now))} from now. Starting '
                'tells every rider the ride has begun and opens the live map.',
      ],
      confirmLabel: 'Start now',
      cancelLabel: 'Not yet',
      tone: ConfirmTone.go,
      failure: "Couldn't start the ride. Try again.",
      onConfirm: () => _apiService.startRide(widget.rideId),
    );
    if (!started) return null;
    notifyRidesChanged();
    if (mounted) unawaited(_fetchRideDetails());
    return true;
  }

  /// Cancelling sits in a menu beside Edit and cannot be taken back: ask
  /// first, and say how many riders it reaches.
  Future<void> _cancelRide() async {
    final riders =
        _passengers.where((p) => p['id']?.toString() != _driver['id']?.toString()).length;
    final cancelled = await showConfirmActionSheet(
      context,
      title: 'Cancel this ride?',
      fact: switch (riders) {
        0 => null,
        1 => '1 rider has joined',
        _ => '$riders riders have joined',
      },
      factIcon: Icons.group_outlined,
      lines: [
        if (riders > 0) 'Everyone on it is told the ride is cancelled.',
        "You can't bring a cancelled ride back.",
      ],
      confirmLabel: 'Cancel ride',
      cancelLabel: 'Keep the ride',
      failure: "Couldn't cancel the ride. Try again.",
      onConfirm: () => _apiService.cancelRide(widget.rideId),
    );
    if (!cancelled) return;
    notifyRidesChanged();
    if (mounted) unawaited(_fetchRideDetails());
  }

  /// Completing sits in a menu beside Edit, so a slip of the thumb must not
  /// end the ride: ask first.
  Future<bool> _confirmComplete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Complete this ride?'),
        content: const Text(
            'The ride ends for everyone, and riders can rate each other.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Not yet')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Complete ride')),
        ],
      ),
    );
    return yes == true;
  }

  /// Runs [action] and says whether it went through (false after an error,
  /// which has been shown, or a delete that was not confirmed).
  Future<bool> _updateRideStatus(String action) async {
    try {
      if (action == 'start') await _apiService.startRide(widget.rideId);
      if (action == 'complete') {
        final done = await _apiService.completeRide(widget.rideId);
        if (mounted) {
           await showDialog(
             context: context,
             builder: (_) =>
                 RideCompleteSheet(points: ridePointsAwarded(done.data)),
           );
        }
        if (mounted) await _openRecap();
        // Show rating dialog for driver (if user is passenger) or passengers (if user is driver)
        _fetchRideDetails(); // refresh ride data
      }
      if (action == 'cancel') await _apiService.cancelRide(widget.rideId);
      if (action == 'pause') await _apiService.pauseRide(widget.rideId);
      if (action == 'resume') await _apiService.resumeRide(widget.rideId);
      if (action == 'reset') await _apiService.resetRide(widget.rideId);
      if (action == 'delete') {
        if (!mounted) return false;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Delete this ride?'),
            content: const Text('This permanently deletes the ride and tells everyone on it.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep ride')),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                style: TextButton.styleFrom(foregroundColor: context.c.bad),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
        if (confirmed == true) {
          _removing = true;
          try {
            await _apiService.deleteRide(widget.rideId);
          } on DioException catch (e) {
            _removing = false;
            // Already deleted, from another phone or a moment ago: the page
            // was a copy. Close it the same way.
            if (e.response?.statusCode == 404) {
              _rideGone();
              return false;
            }
            rethrow;
          } catch (_) {
            _removing = false;
            rethrow;
          }
          notifyRideGone(widget.rideId);
          if (mounted) {
            Navigator.pop(context);
            showSuccess(context, 'Ride deleted');
          }
          return true;
        } else {
          return false;
        }
      }
      notifyRidesChanged();
      _fetchRideDetails();
      return true;
    } catch (e) {
      if (mounted) showError(context, 'Failed to $action ride');
      return false;
    }
  }

  // ─── Who is looking ───────────────────────────────────────────────────────

  Map<String, dynamic> get _driver {
    final d = (_ride ?? _preview)?['driver'];
    return d is Map ? d.cast<String, dynamic>() : const <String, dynamic>{};
  }

  List<Map<String, dynamic>> get _passengers {
    final list = (_ride ?? _preview)?['passengers'];
    if (list is! List) return const [];
    return [for (final p in list) if (p is Map) p.cast<String, dynamic>()];
  }

  /// Who is looking. Until the ride has loaded, the live session's rider
  /// stands in for the profile call, so the header picks the same layout
  /// (live or not) on its first frame as after loading.
  String? get _me => _userId ?? (_ride == null ? _live.myId : null);

  bool get _isHost {
    final me = _me;
    if (me == null || me.isEmpty) return false;
    return _driver['id'] != null && '${_driver['id']}' == me;
  }

  bool get _isMember {
    final me = _me;
    if (me == null || me.isEmpty) return false;
    return _passengers.any((p) => p['id'] != null && '${p['id']}' == me);
  }

  String _firstName(Map<String, dynamic> user) {
    final name = _displayName(user, 'Rider');
    return name.split(RegExp(r'\s+')).first;
  }

  // ─── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final display = _ride ?? _preview;
    if (display == null && !_isLoading) {
      return Scaffold(
        backgroundColor: c.surface,
        appBar: AppBar(backgroundColor: c.surface, elevation: 0),
        body: Center(
          child: Text('Ride not found',
              style: AppTypography.body.copyWith(color: c.ink2)),
        ),
      );
    }
    // Opened from a card, the page is drawn at once from the card's copy of
    // the ride: cover, status, title, route and budget are in their final
    // places from the first frame. Only the sections below wait (see
    // [_sections]). Opened from anywhere else, a skeleton cross-fades into
    // the page once it has loaded.
    return StateSwitcher(
      child: display == null
          ? KeyedSubtree(
              key: const ValueKey('ride-loading'), child: _loadingPage(null))
          : KeyedSubtree(
              key: const ValueKey('ride-page'),
              child: _loadedPage(context, display)),
    );
  }

  /// The sections under the header. While the page is still coming in they
  /// are a still skeleton laid out where they will land (nothing ticks, so
  /// the growing page is not repainted); once it is in they cross-fade from
  /// the skeleton to the real sections, which are built only then, the
  /// ride's map last of all.
  Widget _sections(Widget skeleton, Widget Function() real) {
    return AfterRouteTransition(
      placeholder: TickerMode(enabled: false, child: skeleton),
      child: StateSwitcher(
        child: _ride == null
            ? KeyedSubtree(
                key: const ValueKey('sections-loading'), child: skeleton)
            : KeyedSubtree(key: const ValueKey('sections'), child: real()),
      ),
    );
  }

  /// The page's shape while it loads, with the cover already in place when
  /// the card that opened it passed its ride along.
  Widget _loadingPage(Map? preview) {
    final c = context.c;
    final coverH = MediaQuery.paddingOf(context).top + _heroHeight;
    return Scaffold(
      backgroundColor: c.surface,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: Semantics(
        label: 'Loading',
        child: RidePageSkeleton(
          coverHeight: coverH,
          overlap: _cardOverlap,
          cover: preview == null
              ? null
              : cardCoverHero(
                  tag: _coverTag,
                  child: RideCover(
                      ride: preview, height: coverH, width: double.infinity),
                ),
        ),
      ),
    );
  }

  Widget _loadedPage(BuildContext context, Map<String, dynamic> ride) {
    final c = context.c;
    final isHost = _isHost;
    final isMember = _isMember;
    final inRide = isHost || isMember;
    final isRejected = (ride['adminStatus']?.toString() ?? 'active') == 'rejected';
    final live = inRide && rideIsOnRoad(ride);
    final top = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: c.surface,
      body: Opacity(
        opacity: isRejected ? 0.75 : 1.0,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  RouteRefresh(
                    onRefresh: _fetchRideDetails,
                    child: SingleChildScrollView(
                      controller: _scroll,
                      physics: const AlwaysScrollableScrollPhysics(
                          parent: BouncingScrollPhysics()),
                      child: live
                          ? _buildLive(context, ride, isHost: isHost, isRejected: isRejected)
                          : _buildBefore(context, ride,
                              isHost: isHost, isMember: isMember, isRejected: isRejected),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: _topBar(ride, isHost: isHost, live: live, top: top),
                  ),
                ],
              ),
            ),
            StateSwitcher(
              child: _ride == null
                  ? const SizedBox.shrink(key: ValueKey('no-bar'))
                  : KeyedSubtree(
                      key: const ValueKey('bar'),
                      // The bar changes height when a request is sent or
                      // taken back: it glides rather than jumps.
                      child: prefersReducedMotion(context)
                          ? _buildBottomBar(isHost, isMember)
                          : AnimatedSize(
                              duration: AppDuration.base,
                              curve: Curves.easeOut,
                              alignment: Alignment.topCenter,
                              child: _buildBottomBar(isHost, isMember),
                            ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// The bar pinned over the top of the page.
  ///
  /// Clear while the cover is behind it, so the buttons sit on the photo.
  /// Once the white card reaches it, it fades to a solid surface with a
  /// hairline, shows the ride's name, and the buttons take the quiet style:
  /// nothing scrolls visibly under the status bar or the buttons after that.
  Widget _topBar(Map<String, dynamic> ride,
      {required bool isHost, required bool live, required double top}) {
    final c = context.c;
    final reduced = prefersReducedMotion(context);
    final darkTheme = Theme.of(context).brightness == Brightness.dark;
    // A real photo gets a scrim at its top (see [_hero]), so light icons read
    // on it. The drawn placeholder follows the theme, as does the solid bar.
    final overPhoto = rideCoverUrl(ride).isNotEmpty;
    return ValueListenableBuilder<double>(
      valueListenable: _offset,
      builder: (context, offset, _) {
        final solid = offset >= (live ? _liveSolidAt : _beforeSolidAt);
        final lightIcons = solid ? darkTheme : (overPhoto || darkTheme);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: lightIcons
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          child: SizedBox(
            height: top + _barRow,
            child: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: !solid,
                    child: AnimatedOpacity(
                      key: const Key('ride-top-bar-fill'),
                      opacity: solid ? 1 : 0,
                      duration: reduced ? Duration.zero : AppDuration.fast,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.surface,
                          border: Border(bottom: BorderSide(color: c.rule)),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: top + AppSpacing.xxs,
                  left: AppSpacing.xs,
                  right: AppSpacing.xs,
                  child: _heroButtons(isHost,
                      quiet: solid, title: solid ? rideTitle(ride) : null),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Fades [child] out as the page scrolls towards [goneAt], so a cover chip
  /// is invisible before it could pass under the pinned buttons.
  Widget _fadeOnScroll(double goneAt, Widget child) {
    const span = 32.0;
    final start = goneAt - span < 0 ? 0.0 : goneAt - span;
    return ValueListenableBuilder<double>(
      valueListenable: _offset,
      builder: (context, offset, child) {
        final double t = goneAt <= start
            ? (offset >= goneAt ? 0.0 : 1.0)
            : ((goneAt - offset) / (goneAt - start)).clamp(0.0, 1.0);
        return Opacity(opacity: t, child: child);
      },
      child: child,
    );
  }

  /// Back on the left; share and "…" on the right. "…" is the host's menu for
  /// the host, a rider's menu (report, leave) for someone on the ride, and
  /// the report sheet for everyone else. With [title], the ride's name sits
  /// between them.
  Widget _heroButtons(bool isHost, {bool quiet = false, String? title}) {
    final c = context.c;
    return Row(
      children: [
        RideRoundButton(
          icon: Icons.arrow_back_rounded,
          tooltip: 'Back',
          quiet: quiet,
          onTap: () => Navigator.of(context).maybePop(),
        ),
        if (title != null)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
              child: Text(title,
                  key: const Key('ride-top-bar-title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.heading.copyWith(color: c.ink)),
            ),
          )
        else
          const Spacer(),
        // A ride just for you has nobody to share it with.
        if (_ride?['shareToken'] != null && !_isSolo)
          Builder(
            // Its own context: iOS anchors the share sheet to this button.
            builder: (button) => RideRoundButton(
              icon: Icons.share_rounded,
              tooltip: 'Share ride',
              quiet: quiet,
              onTap: () => _shareRide(shareOriginOf(button)),
            ),
          ),
        if (isHost)
          _hostMenu(quiet: quiet)
        else if (_canLeave)
          _memberMenu(quiet: quiet)
        else
          RideRoundButton(
            icon: Icons.more_horiz_rounded,
            quiet: quiet,
            tooltip: 'Report or block',
            onTap: _reportHost,
          ),
      ],
    );
  }

  void _reportHost() => showModerationSheet(
        context,
        targetUserId: '${_driver['id']}',
        targetName: _displayName(_driver),
        onActionDone: _fetchRideDetails,
      );

  /// A rider who is not the host may leave until the ride is completed or
  /// cancelled, on the road included.
  bool get _canLeave {
    final ride = _ride;
    return ride != null && _isMember && !_isHost && !rideIsOver(ride);
  }

  /// A row of a "…" menu. [tone] colours the one that cannot be undone.
  PopupMenuItem<String> _menuItem(String value, IconData icon, String label,
      {Color? tone}) {
    final c = context.c;
    return PopupMenuItem(
      value: value,
      child: Row(children: [
        Icon(icon, size: 18, color: tone ?? c.ink2),
        const SizedBox(width: AppSpacing.sm - 2),
        Text(label, style: AppTypography.body.copyWith(color: tone ?? c.ink)),
      ]),
    );
  }

  /// "…" for a rider on the ride: what everyone else gets (report or block
  /// the host), and the way off the ride.
  Widget _memberMenu({bool quiet = false}) {
    final c = context.c;
    return PopupMenuButton<String>(
      tooltip: 'Ride options',
      padding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardR, side: BorderSide(color: c.rule)),
      color: c.surfaceRaised,
      onSelected: (value) {
        if (value == 'leave') {
          _leaveRide();
        } else {
          _reportHost();
        }
      },
      itemBuilder: (_) => [
        _menuItem('report', Icons.flag_outlined, 'Report or block'),
        _menuItem('leave', Icons.logout_rounded, 'Leave ride', tone: c.bad),
      ],
      // The menu's own button handles the tap; this only draws it.
      child: RideRoundButton(
          icon: Icons.more_horiz_rounded, tooltip: 'Ride options', quiet: quiet),
    );
  }

  Widget _hostMenu({bool quiet = false}) {
    final c = context.c;
    final status = (_ride ?? _preview)?['status'];
    return PopupMenuButton<String>(
      tooltip: 'Ride options',
      padding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardR, side: BorderSide(color: c.rule)),
      color: c.surfaceRaised,
      onSelected: (value) async {
        // Opened from a card, the menu is there before the ride has loaded.
        // Say so rather than do nothing: a menu that ignores a tap reads as
        // a frozen app.
        if (_ride == null) {
          showError(context,
              "This ride hasn't loaded yet. Check your connection and try again.");
          return;
        }
        if (value == 'edit') {
          final result = await Navigator.push(context, fadeThroughRoute(EditRideScreen(ride: _ride!)));
          if (result == true) _fetchRideDetails();
        } else if (value == 'complete') {
          if (await _confirmComplete() && mounted) {
            _updateRideStatus('complete');
          }
        } else if (value == 'cancel') {
          await _cancelRide();
        } else {
          _updateRideStatus(value);
        }
      },
      itemBuilder: (_) => [
        // Ending the ride lives here, not on a button under the thumb all
        // day: it is used once, at the end.
        if (status == 'ongoing')
          _menuItem('complete', Icons.check_circle_outline_rounded, 'Complete ride'),
        _menuItem('edit', Icons.edit_outlined, 'Edit ride'),
        if (status == 'ongoing' || status == 'paused')
          _menuItem('reset', Icons.restart_alt_rounded, 'Reset ride'),
        if (status != 'cancelled' && status != 'completed')
          _menuItem('cancel', Icons.cancel_outlined, 'Cancel ride', tone: c.warn),
        _menuItem('delete', Icons.delete_outline_rounded, 'Delete ride', tone: c.bad),
      ],
      // The menu's own button handles the tap; this only draws it.
      child: RideRoundButton(
          icon: Icons.more_horiz_rounded, tooltip: 'Ride options', quiet: quiet),
    );
  }

  // ─── Before the ride ──────────────────────────────────────────────────────

  Widget _buildBefore(BuildContext context, Map<String, dynamic> ride,
      {required bool isHost, required bool isMember, required bool isRejected}) {
    final c = context.c;
    final inRide = isHost || isMember;
    final top = MediaQuery.paddingOf(context).top;
    final heroH = top + _heroHeight;
    final description = (ride['description'] ?? '').toString().trim();
    final rules = rideRules(ride['rules']);
    final pending = _requests.where((r) => r is Map && r['status'] == 'pending').toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: heroH,
              child: _hero(ride, heroH, chips: _heroChips(ride)),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(AppSpacing.sm,
                  heroH - _cardOverlap, AppSpacing.sm, 0),
              child: _headlineCard(ride, isHost: isHost, isMember: isMember),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, 0, AppSpacing.md, AppSpacing.xxl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isRejected) ...[
                const SizedBox(height: AppSpacing.sm),
                _rejectedBanner(ride),
              ],
              // No signal, or what waited on the phone just went out.
              if (inRide)
                const OfflineNotices(
                    padding: EdgeInsets.only(top: AppSpacing.sm)),
              const SizedBox(height: AppSpacing.xs),
              _factChips(ride, inRide: inRide),
              _sections(
                _sectionsSkeleton(tiles: inRide),
                () => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (inRide) ...[
                      const SizedBox(height: AppSpacing.sm),
                      _tiles(),
                      if ('${ride['status'] ?? ''}'.toLowerCase() == 'completed') ...[
                        const SizedBox(height: AppSpacing.xs),
                        _recapRow(),
                      ],
                      // Hidden until the list answers; loads after first paint.
                      _packingEntry(ride),
                      _offlineEntry(ride),
                    ] else if (rideYouLeft(ride)) ...[
                      const SizedBox(height: AppSpacing.sm),
                      _leftRideRow(),
                    ],
                    // Hidden until it has a forecast; loads after first paint.
                    RideWeatherEntry(
                        key: const ValueKey('ride-weather'),
                        rideId: widget.rideId,
                        ride: ride),
                    if (description.isNotEmpty) ...[
                      const RideSectionHeader(title: 'About this trip'),
                      Text(description,
                          style: AppTypography.body.copyWith(color: c.ink2)),
                    ],
                    ..._itinerarySection(ride, isHost: isHost),
                    ..._whoIsComing(isHost: isHost),
                    if (isHost && pending.isNotEmpty) ..._joinRequests(pending),
                    if (rules.isNotEmpty) ...[
                      RideSectionHeader(
                          title: inRide ? 'Ride rules' : 'Before you join'),
                      const SizedBox(height: AppSpacing.xxs),
                      Wrap(
                        spacing: AppSpacing.xs - 2,
                        runSpacing: AppSpacing.xs - 2,
                        children: [for (final r in rules) RideRuleChip(label: r)],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The cover's `Hero` tag: the opening card's, or the page's own.
  String get _coverTag => widget.heroTag ?? 'ride-image-${widget.rideId}';

  Widget _hero(Map<String, dynamic> ride, double height, {required Widget chips}) {
    return Stack(
      fit: StackFit.expand,
      children: [
        cardCoverHero(
          tag: _coverTag,
          // The ride's own photo, or the drawn placeholder. It used to borrow
          // a stock photograph by matching the destination's name, which
          // showed riders a picture of somewhere the ride might not go.
          child: RideCover(ride: ride, height: height, width: double.infinity),
        ),
        // A real photo can be any brightness: a soft scrim under the status
        // bar keeps its light icons readable. The drawn cover needs none.
        if (rideCoverUrl(ride).isNotEmpty)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: MediaQuery.paddingOf(context).top + _barRow,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      context.c.scrim,
                      context.c.scrim.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        chips,
      ],
    );
  }

  /// The dates on the left, the seats (or the status) on the right, on the
  /// cover's lower edge just above the card.
  Widget _heroChips(Map<String, dynamic> ride) {
    final dates = rideDateRangeLabel(ride);
    final status = (ride['status'] ?? '').toString().toLowerCase();
    final seats = rideSeatsLeft(ride);
    final Widget right;
    if (status == 'completed') {
      right = const RideHeroChip(label: 'Completed', tone: RideChipTone.quiet);
    } else if (status == 'cancelled' || status == 'canceled') {
      right = const RideHeroChip(label: 'Cancelled', tone: RideChipTone.bad);
    } else if (rideIsOnRoad(ride)) {
      right = RideLiveChip(
          paused: status == 'paused', resting: rideIsResting(ride));
    } else if (rideVisibilityOf(ride) == RideVisibility.solo) {
      // Nobody else can join, so there are no seats to count.
      right = const SizedBox.shrink();
    } else if (seats > 0 && isCarRide(ride) && joinModeOf(ride).takesSeats) {
      right = RideHeroChip(
          key: const ValueKey('ride-open-seats-chip'),
          label: openSeatsLabel(seats),
          tone: RideChipTone.lime);
    } else if (isCarRide(ride) && joinModeOf(ride).takesCars) {
      // No seat to take, but people in their own car can still ask.
      right = const RideHeroChip(
          key: ValueKey('ride-cars-welcome-chip'),
          label: 'Bring your car',
          tone: RideChipTone.lime);
    } else if (seats > 0) {
      right = RideHeroChip(
          label: '$seats ${seats == 1 ? 'seat' : 'seats'} left',
          tone: RideChipTone.lime);
    } else {
      right = const RideHeroChip(label: 'Full', tone: RideChipTone.quiet);
    }
    return Positioned(
      left: AppSpacing.md,
      right: AppSpacing.md,
      bottom: _cardOverlap + AppSpacing.sm,
      child: _fadeOnScroll(
        _beforeChipsGoneAt,
        Row(
          children: [
            if (dates != null)
              Flexible(child: RideHeroChip(label: dates, tone: RideChipTone.dark)),
            const Spacer(),
            right,
          ],
        ),
      ),
    );
  }

  /// Name, host, and the route: the white card over the cover.
  Widget _headlineCard(Map<String, dynamic> ride,
      {required bool isHost, required bool isMember}) {
    final c = context.c;
    final origin = rideText(ride, 'origin') ?? '';
    final destination = rideText(ride, 'destination') ?? '';
    final via = rideText(ride, 'routeVia');
    final hasLine = (ride['routePolyline']?.toString() ?? '').isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.panelR,
        border: Border.all(color: c.rule),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WithTestMark(
            ride: ride,
            child: Text(
              rideTitle(ride),
              style: AppTypography.title.copyWith(color: c.ink, fontSize: 20),
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          _hostRow(isMember: isMember && !isHost),
          const SizedBox(height: AppSpacing.xs),
          RideRouteBox(
            origin: origin,
            destination: destination,
            distance: rideDistanceLabel(ride),
            via: via,
            onSeeRoute: hasLine ? _openRoute : null,
            meetingPoint: rideText(ride, 'meetingPoint'),
            leaveTime: rideLeaveTime(ride),
          ),
          // A women-only or men-only ride this viewer cannot see into: the
          // server sends no meeting point and no route, and the page says why
          // rather than leave a gap.
          if (!isHost && !isMember && rideJoinGateOf(ride) != null) ...[
            const SizedBox(height: AppSpacing.xs),
            const RideMeetingPointHidden(),
          ],
        ],
      ),
    );
  }

  /// "Hosted by Vikram S", the verified tick, and how many rides they led.
  Widget _hostRow({required bool isMember}) {
    final c = context.c;
    final driver = _driver;
    final name = _displayName(driver);
    final verified = driver['isVerified'] == true;
    final ledRaw = driver['ridesLed'];
    final led = ledRaw is num ? ledRaw.toInt() : int.tryParse('${ledRaw ?? ''}') ?? 0;

    return Row(
      children: [
        Expanded(
          child: Pressable(
            onTap: driver['id'] == null
                ? null
                : () => Navigator.push(
                    context,
                    fadeThroughRoute(RiderProfileScreen(
                        userId: '${driver['id']}', knownName: name))),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppTouch.min),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.xxs + 2,
                  runSpacing: AppSpacing.xxs,
                  children: [
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(
                            text: 'Hosted by ',
                            style: AppTypography.footnote.copyWith(color: c.ink2)),
                        TextSpan(
                            text: name,
                            style: AppTypography.footnote.copyWith(
                                color: c.ink, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                    if (verified)
                      Semantics(
                        label: 'Verified host',
                        child: Icon(Icons.verified_rounded, size: 15, color: c.brand),
                      ),
                    if (led > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs, vertical: 2),
                        decoration: BoxDecoration(
                            color: c.brandWash, borderRadius: AppRadius.pillR),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.star_outline_rounded, size: 12, color: c.brand),
                            const SizedBox(width: 2),
                            Text('$led ${led == 1 ? 'ride' : 'rides'} led',
                                style: AppTypography.caption.copyWith(color: c.brand)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // Message the host directly. Only for someone actually on the ride:
        // a stranger who has not been accepted has no business messaging the
        // organiser, and the gateway would reject it.
        if (isMember)
          Semantics(
            button: true,
            label: 'Message the host',
            excludeSemantics: true,
            child: Pressable(
              onTap: _openHostChat,
              scale: 0.9,
              child: SizedBox(
                width: AppTouch.min,
                height: AppTouch.min,
                child: Center(
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration:
                        BoxDecoration(color: c.brandWash, shape: BoxShape.circle),
                    child: Icon(Icons.chat_bubble_outline_rounded,
                        size: 16, color: c.brand),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Transport, who can join, gender, and for people on the ride the price.
  Widget _factChips(Map<String, dynamic> ride, {required bool inRide}) {
    final mode = (ride['transportMode'] ?? '').toString().toLowerCase();
    final only = rideOnlyForOf(ride);
    final visibility = rideVisibilityOf(ride);
    final circle = visibility == RideVisibility.circle;
    return Wrap(
      spacing: AppSpacing.xs - 2,
      runSpacing: 0,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (mode.isNotEmpty)
          RideQuietChip(
            key: const ValueKey('ride-mode-chip'),
            icon: mode == 'bike' ? Icons.two_wheeler_rounded : Icons.directions_car_outlined,
            // A car trip says how many cars once the host has told us.
            label: mode == 'bike'
                ? 'Bike'
                : mode == 'car'
                    ? (carCountOf(ride) == null ? 'Car' : carsLabel(carCountOf(ride)!))
                    : mode.capitalize(),
          ),
        if (peopleCountOf(ride) != null)
          RideQuietChip(
            key: const ValueKey('ride-people-chip'),
            icon: Icons.group_outlined,
            label: goingLabel(peopleCountOf(ride)!),
          ),
        if (visibility == RideVisibility.solo)
          const RideQuietChip(
            key: ValueKey('ride-just-me-chip'),
            icon: Icons.lock_outline_rounded,
            label: 'Just me',
          )
        // On a women-only or men-only ride "Anyone can ask to join" would be
        // untrue, and the strong chip below already says who can.
        else if (circle || only == null)
          RideQuietChip(
            icon: circle ? Icons.lock_outline_rounded : Icons.public_rounded,
            label: circle ? 'Buddies and groups only' : 'Anyone can ask to join',
          ),
        // The strong chip, not the quiet one: who a ride is for decides
        // whether the rest of the page is for the reader at all.
        if (only != null)
          RideHeroChip(
            key: const ValueKey('ride-only-chip'),
            label: rideOnlyChipLabel(only),
            tone: RideChipTone.dark,
          ),
        if (inRide)
          RideQuietChip(
            label: '${_priceText(ride)}${_priceTag(ride).isEmpty ? '' : ' ${_priceTag(ride)}'}',
            onTap: _showPriceInfo,
          ),
      ],
    );
  }

  String _priceText(Map ride) {
    final amount = double.tryParse('${ride['pricePerSeat'] ?? ''}') ?? 0;
    return amount == 0 ? 'Free' : '₹${formatRupees(ride['pricePerSeat'])}';
  }

  /// "est. budget" or "package", beside the amount.
  String _priceTag(Map ride) {
    final amount = double.tryParse('${ride['pricePerSeat'] ?? ''}') ?? 0;
    if (amount == 0) return '';
    return ridePriceType(ride) == RidePriceType.cost ? 'package' : 'est. budget';
  }

  /// Chat, Expenses, Riders: for the host and members only. Chat and Expenses
  /// belong to the ride, and a non-member must not open the ride's money.
  Widget _tiles() {
    // 8 below, plus the next section header's 20 on top: the spec's 28.
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: RideActionButtons(
        unreadChat: _unreadChat,
        onChat: _openRideChat,
        onExpenses: () => _openExpenses(onRide: _isHost || _isMember),
        onRiders: _showRiders,
        ridersLabel: isCarRide(_ride) ? 'People' : 'Riders',
      ),
    );
  }

  void _openExpenses({required bool onRide}) {
    Navigator.push(
      context,
      fadeThroughRoute(ExpensesScreen(
        ride: _ride!,
        rideId: widget.rideId,
        myId: '$_userId',
        canEdit: onRide,
        // Someone who left adds nothing more, and can still settle.
        canSettle: true,
      )),
    );
  }

  /// For a rider who left with expenses still in the ride's sums: the same
  /// Expenses page the riders have, to look and to settle, and why it is
  /// still here.
  Widget _leftRideRow() {
    final c = context.c;
    return Semantics(
      button: true,
      child: Pressable(
        onTap: () => _openExpenses(onRide: false),
        child: Container(
          key: const ValueKey('ride-left-expenses'),
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          decoration: BoxDecoration(
            color: c.surfaceSunken,
            borderRadius: AppRadius.cardR,
          ),
          child: Row(
            children: [
              Icon(Icons.receipt_long_outlined, color: c.ink, size: 22),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Expenses and Settle up',
                        style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                    Text(
                        'You left this ride. Your expenses are still here to settle.',
                        style: AppTypography.footnote.copyWith(color: c.ink2)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.ink3),
            ],
          ),
        ),
      ),
    );
  }

  /// The way into the recap, on a finished ride, for the people who rode it.
  Widget _recapRow() {
    final c = context.c;
    return Pressable(
      onTap: _openRecap,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppTouch.min),
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        decoration: BoxDecoration(
          color: c.surfaceSunken,
          borderRadius: AppRadius.cardR,
        ),
        child: Row(
          children: [
            Icon(Icons.auto_awesome_outlined, color: c.ink, size: 22),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Ride recap',
                      style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                  Text('The route, the photos and the numbers',
                      style: AppTypography.footnote.copyWith(color: c.ink2)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: c.ink3),
          ],
        ),
      ),
    );
  }

  /// Opens the recap. A rider who has not rated the host yet can do it from
  /// there; the host has nobody to rate on that screen.
  Future<void> _openRecap() {
    final hostId = '${_driver['id'] ?? ''}';
    final canRateHost = !_isHost &&
        hostId.isNotEmpty &&
        !(_myRatings?.containsKey(hostId) ?? false);
    return openRideRecap(
      context,
      rideId: widget.rideId,
      // A solo ride's link opens for nobody, so the recap carries none.
      shareToken: _isSolo ? null : _ride?['shareToken']?.toString(),
      onRateHost: canRateHost ? _rateHost : null,
    );
  }

  void _rateHost() {
    final hostId = '${_driver['id'] ?? ''}';
    if (hostId.isEmpty) return;
    showDialog(
      context: context,
      builder: (_) => RatingDialog(
        rideId: widget.rideId,
        rateeId: hostId,
        rateeName: _displayName(_driver),
        rateeRole: 'driver',
        onSubmitted: () {},
        onRated: (stars) => _markRated(hostId, stars),
        onAlreadyRated: () => _markRated(hostId, 0),
      ),
    );
  }

  Widget _rejectedBanner(Map<String, dynamic> ride) {
    final c = context.c;
    final reason = ride['adminRejectionReason']?.toString() ?? '';
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: c.badWash,
        borderRadius: AppRadius.cardR,
        border: Border.all(color: c.bad.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.block_rounded, color: c.bad, size: 20),
          const SizedBox(width: AppSpacing.sm - 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Removed by admin',
                    style: AppTypography.callout
                        .copyWith(color: c.bad, fontWeight: FontWeight.w700)),
                if (reason.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(reason,
                      style: AppTypography.footnote.copyWith(color: c.bad)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── Itinerary ────────────────────────────────────────────────────────────

  String _dayTitle(Map<String, dynamic> ride, List<Map<String, dynamic>> days, int i) =>
      itineraryDayTitle(days[i],
          index: i,
          dayCount: days.length,
          origin: rideText(ride, 'origin'),
          destination: rideText(ride, 'destination'));

  void _openItinerary({int? day}) {
    Navigator.push(
      context,
      fadeThroughRoute(_ItineraryPage(
        ride: _ride!,
        rideId: widget.rideId,
        isDriver: _isHost,
        onGenerate: _generateItinerary,
        onRegenerate: _showRegenerateDialog,
        isGenerating: _isGenerating,
        initialDay: day,
      )),
    );
  }

  List<Widget> _itinerarySection(Map<String, dynamic> ride, {required bool isHost}) {
    final c = context.c;
    final hasItinerary = ride['itinerary'] is Map;
    final days = itineraryDays(ride);
    const shownDays = 3;

    final Widget? control = isHost
        ? Semantics(
            button: true,
            child: Pressable(
              onTap: _isGenerating
                  ? null
                  : hasItinerary
                      ? _showRegenerateDialog
                      : () => _generateItinerary(),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppTouch.min),
                child: Align(
                  widthFactor: 1,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm, vertical: AppSpacing.xxs + 2),
                    decoration: BoxDecoration(
                        color: c.brandWash, borderRadius: AppRadius.pillR),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_awesome_outlined, size: 14, color: c.brand),
                        const SizedBox(width: AppSpacing.xxs),
                        Text(
                          _isGenerating
                              ? 'Generating…'
                              : hasItinerary
                                  ? 'Regenerate'
                                  : 'Generate',
                          style: AppTypography.footnote.copyWith(
                              color: c.brand, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          )
        : null;

    return [
      RideSectionHeader(
        title: 'Itinerary',
        action: !isHost && hasItinerary ? 'View all' : null,
        onAction: _openItinerary,
        trailing: control,
      ),
      if (_isGenerating)
        const Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Center(child: BikeLoader(width: 96)),
        )
      else if (!hasItinerary)
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration:
              BoxDecoration(color: c.surfaceSunken, borderRadius: AppRadius.cardR),
          child: Row(
            children: [
              Icon(Icons.map_outlined, color: c.ink2, size: 22),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('No itinerary yet',
                        style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                    Text(
                        isHost
                            ? 'Tap Generate to plan each day with AI.'
                            : 'The host has not added one yet.',
                        style: AppTypography.footnote.copyWith(color: c.ink2)),
                  ],
                ),
              ),
            ],
          ),
        )
      else ...[
        for (var i = 0; i < days.length && i < shownDays; i++)
          ItineraryDayRow(
            key: ValueKey('day-$i'),
            number: itineraryDayNumber(days[i], i),
            title: _dayTitle(ride, days, i),
            subtitle:
                'Day ${itineraryDayNumber(days[i], i)} · ${activityCountLabel(dayActivities(days[i]).length)}',
            activities: dayActivities(days[i]),
            initiallyOpen: days.length == 1,
            first: i == 0,
          ),
        if (days.length > shownDays)
          Padding(
            padding: const EdgeInsets.only(left: 30 + AppSpacing.sm),
            child: RideLink(
              label: days.length - shownDays == 1
                  ? '1 more day'
                  : '${days.length - shownDays} more days',
              onTap: _openItinerary,
            ),
          )
        else if (isHost)
          Padding(
            padding: const EdgeInsets.only(left: 30 + AppSpacing.sm),
            child: RideLink(label: 'Open itinerary', onTap: _openItinerary),
          ),
      ],
    ];
  }

  // ─── Riders ───────────────────────────────────────────────────────────────

  /// "Priya", "Priya and Rahul", "Priya, Rahul and 2 more".
  String _namesLine(List<Map<String, dynamic>> people) {
    final names = [for (final p in people) _firstName(p)];
    if (names.isEmpty) return '';
    if (names.length == 1) return names.first;
    if (names.length == 2) return '${names[0]} and ${names[1]}';
    return '${names[0]}, ${names[1]} and ${names.length - 2} more';
  }

  /// One call for the whole ride: which riders' medical cards open for me
  /// now. Any failure leaves them closed without a word.
  Future<void> _loadMedicalCards() async {
    _medicalCardsAsked = true;
    try {
      final cards = await _apiService.rideMedicalCards(widget.rideId);
      if (mounted) setState(() => _medicalCards = cards);
    } catch (_) {
      // Medical cards are an extra on this page.
    }
  }

  /// The ride's cards are open and mine is not among them: sharing is off,
  /// or nothing is written on it yet.
  bool get _myMedicalCardIsHidden {
    final me = _userId;
    return me != null &&
        (_isHost || _isMember) &&
        _medicalCards.open &&
        !_medicalCards.riderIds.contains(me);
  }

  Future<void> _openMyMedicalCard() async {
    await Navigator.push(context, fadeThroughRoute(const MedicalCardScreen()));
    // Sharing may have been turned on in there.
    if (mounted) await _loadMedicalCards();
  }

  /// One quiet line under the riders, only while my card would be of use to
  /// them and they cannot open it.
  Widget _medicalCardLine() {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'Show your medical card to this group',
      excludeSemantics: true,
      child: Pressable(
        key: const ValueKey('medical-card-line'),
        onTap: _openMyMedicalCard,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          child: Row(
            children: [
              Icon(Icons.medical_services_outlined, color: c.ink3, size: 18),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text('Show your medical card to this group',
                    style: AppTypography.footnote.copyWith(color: c.ink2)),
              ),
              Icon(Icons.chevron_right_rounded, color: c.ink3, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  /// The packing list's row, for riders on a ride that is still ahead or on
  /// the road. A ride for one has no group to share a list with.
  Widget _packingEntry(Map<String, dynamic> ride) {
    if (_isSolo || rideIsOver(ride)) return const SizedBox.shrink();
    return PackingEntry(
      key: const ValueKey('ride-packing'),
      rideId: widget.rideId,
      rideName: rideTitle(ride, fallback: ''),
    );
  }

  /// The "Saved for offline" card, for riders on a ride that is not over.
  /// Hidden until the ride is on the phone.
  Widget _offlineEntry(Map<String, dynamic> ride) {
    if (rideIsOver(ride)) return const SizedBox.shrink();
    final halts = ride['waypoints'];
    return SavedForOfflineCard(
      key: const ValueKey('ride-offline'),
      rideId: widget.rideId,
      halts: halts is List ? halts.length : null,
    );
  }

  List<Widget> _whoIsComing({required bool isHost}) {
    // A ride just for you: nobody is coming, and nobody to ask.
    if (_isSolo) return const [];
    // Held back from this viewer (see [rideJoinGateOf]): the server sends no
    // riders, and an empty "Who's coming" would say something untrue.
    if (!_isHost && !_isMember && rideJoinGateOf(_ride ?? _preview) != null) {
      return const [];
    }
    final c = context.c;
    final passengers = _passengers;
    final n = passengers.length;
    final going = peopleCountOf(_ride);
    return [
      RideSectionHeader(
        title: "Who's coming",
        // A car trip counts everyone, the host's own group included.
        note: going != null
            ? goingLabel(going)
            : '$n ${n == 1 ? 'rider' : 'riders'}',
      ),
      if (passengers.isEmpty)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration:
              BoxDecoration(color: c.surfaceSunken, borderRadius: AppRadius.cardR),
          child: Row(
            children: [
              Icon(Icons.group_outlined, color: c.ink2, size: 22),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(isHost ? 'Waiting for riders' : 'No one has joined yet',
                        style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                    Text(
                        isHost
                            ? 'Share the ride so others can find it.'
                            : 'Be the first to ask to join.',
                        style: AppTypography.footnote.copyWith(color: c.ink2)),
                  ],
                ),
              ),
            ],
          ),
        )
      else ...[
        _ridersRow(passengers, _namesLine(passengers)),
        if (_myMedicalCardIsHidden) _medicalCardLine(),
      ],
    ];
  }

  Widget _ridersRow(List<Map<String, dynamic>> people, String line) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'Riders: $line',
      excludeSemantics: true,
      child: Pressable(
        onTap: _showRiders,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          child: Row(
            children: [
              RiderAvatarStack(people: people),
              const SizedBox(width: AppSpacing.sm - 2),
              Expanded(
                child: Text(line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.footnote.copyWith(color: c.ink2)),
              ),
              Icon(Icons.chevron_right_rounded, color: c.ink3, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  /// Everyone on the ride, host first: open a profile, or report someone.
  void _showRiders() {
    final c = context.c;
    final people = [
      if (_driver.isNotEmpty) _driver,
      ..._passengers,
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surfaceRaised,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheet).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, 0, AppSpacing.xs, AppSpacing.md),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: Text(isCarRide(_ride) ? 'People' : 'Riders',
                    style: AppTypography.title.copyWith(color: c.ink)),
              ),
              for (final p in people) _riderSheetRow(sheet, p),
            ],
          ),
        ),
      ),
    );
  }

  Widget _riderSheetRow(BuildContext sheet, Map<String, dynamic> p) {
    final c = context.c;
    final id = p['id']?.toString() ?? '';
    final name = _displayName(p);
    final isMe = id.isNotEmpty && id == _userId;
    final isHostRow = id.isNotEmpty && id == '${_driver['id']}';
    final role = [if (isHostRow) 'Host', if (isMe) 'You'].join(' · ');
    // A car trip: who came with them, and where to pick them up. The
    // server sends the pickup point to the host and to that person only.
    final carRide = isCarRide(_ride);
    final party = isHostRow ? null : joinerLine(p, carRide: carRide);
    final pickup = carRide && !isHostRow ? pickupOf(p) : null;
    void report() => showModerationSheet(
          context,
          targetUserId: id,
          targetName: name,
          onActionDone: _fetchRideDetails,
        );
    return Row(
      children: [
        Expanded(
          child: Pressable(
            onTap: id.isEmpty
                ? null
                : () {
                    Navigator.pop(sheet);
                    Navigator.push(context,
                        fadeThroughRoute(RiderProfileScreen(userId: id, knownName: name)));
                  },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppTouch.min + 8),
              child: Row(
                children: [
                  Avatar(size: 36, imageUrl: p['profilePicture']?.toString(), name: name),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                        RiderVehicleLine.fromJson(p['mainVehicle']),
                        if (party != null)
                          Text(party,
                              key: ValueKey('rider-party-$id'),
                              style: AppTypography.footnote.copyWith(color: c.ink2)),
                        if (pickup != null)
                          Text('Pick up at $pickup',
                              key: ValueKey('rider-pickup-$id'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.footnote.copyWith(color: c.ink2)),
                        if (role.isNotEmpty)
                          Text(role,
                              style: AppTypography.footnote.copyWith(color: c.ink3)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Their medical card, while the ride lets me open it.
        if (_medicalCards.has(id))
          IconButton(
            key: ValueKey('medical-card-$id'),
            tooltip: isMe ? 'Your medical card, as riders see it' : "$name's medical card",
            constraints: const BoxConstraints(
                minWidth: AppTouch.min, minHeight: AppTouch.min),
            icon: Icon(Icons.medical_services_outlined, color: c.bad, size: 20),
            onPressed: () {
              Navigator.pop(sheet);
              showRiderMedicalCard(
                context,
                rideId: widget.rideId,
                userId: id,
                name: name,
                profilePicture: p['profilePicture']?.toString(),
              );
            },
          ),
        // The host, on a rider's row, while the ride can still change: the
        // same "…" opens a small menu, with removing the rider under what was
        // there before.
        if (!isMe && id.isNotEmpty && _isHost && !isHostRow && !rideIsOver(_ride))
          PopupMenuButton<String>(
            tooltip: 'Options for $name',
            padding: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
                borderRadius: AppRadius.cardR,
                side: BorderSide(color: c.rule)),
            color: c.surfaceRaised,
            constraints: const BoxConstraints(minWidth: 200),
            onSelected: (value) {
              if (value == 'remove') {
                // The riders list is about to change: close it first.
                Navigator.pop(sheet);
                _removeRider(p);
              } else {
                report();
              }
            },
            itemBuilder: (_) => [
              _menuItem('report', Icons.flag_outlined, 'Report or block'),
              _menuItem('remove', Icons.person_remove_outlined,
                  'Remove from ride', tone: c.bad),
            ],
            child: SizedBox(
              width: AppTouch.min,
              height: AppTouch.min,
              child: Icon(Icons.more_horiz_rounded, color: c.ink3, size: 20),
            ),
          )
        else if (!isMe && id.isNotEmpty)
          IconButton(
            tooltip: 'Report or block $name',
            constraints: const BoxConstraints(
                minWidth: AppTouch.min, minHeight: AppTouch.min),
            icon: Icon(Icons.more_horiz_rounded, color: c.ink3, size: 20),
            onPressed: report,
          ),
      ],
    );
  }

  List<Widget> _joinRequests(List<dynamic> pending) {
    final c = context.c;
    Widget answer(
            {required IconData icon,
            required String label,
            required Color fill,
            required Color tone,
            required VoidCallback onTap}) =>
        Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: Pressable(
            onTap: onTap,
            scale: 0.9,
            child: SizedBox(
              width: AppTouch.min,
              height: AppTouch.min,
              child: Center(
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
                  child: Icon(icon, color: tone, size: 18),
                ),
              ),
            ),
          ),
        );

    return [
      RideSectionHeader(
        title: 'Join requests',
        note: '${pending.length} waiting',
      ),
      for (final req in pending)
        Builder(builder: (_) {
          final reqUser = (req['user'] is Map)
              ? (req['user'] as Map).cast<String, dynamic>()
              : null;
          final reqName = _displayName(reqUser);
          final reqUserId = reqUser?['id']?.toString() ?? '';
          final party = partyLine(req, carRide: isCarRide(_ride));
          final pickup = isCarRide(_ride) ? pickupOf(req) : null;
          return Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.xs),
            padding: const EdgeInsets.only(left: AppSpacing.sm),
            decoration:
                BoxDecoration(color: c.surfaceSunken, borderRadius: AppRadius.cardR),
            child: Row(
              children: [
                Expanded(
                  child: Pressable(
                    onTap: reqUserId.isEmpty
                        ? null
                        : () => Navigator.push(
                            context,
                            fadeThroughRoute(RiderProfileScreen(
                                userId: reqUserId, knownName: reqName))),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: AppTouch.min + 8),
                      child: Row(
                        children: [
                          Avatar(
                              size: 36,
                              imageUrl: reqUser?['profilePicture']?.toString(),
                              name: reqName),
                          const SizedBox(width: AppSpacing.sm - 2),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(reqName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                                  // A car trip: how many, seats or own car,
                                  // and where to pick them up.
                                  if (party != null)
                                    Text(party,
                                        key: ValueKey('request-party-${req['id']}'),
                                        style: AppTypography.footnote.copyWith(color: c.ink2)),
                                  if (pickup != null)
                                    Text('Pick up at $pickup',
                                        key: ValueKey('request-pickup-${req['id']}'),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.footnote.copyWith(color: c.ink2)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                answer(
                  icon: Icons.check_rounded,
                  label: 'Accept $reqName',
                  fill: c.okWash,
                  tone: c.ok,
                  onTap: () => _handleRequest('${req['id']}', 'accepted'),
                ),
                answer(
                  icon: Icons.close_rounded,
                  label: 'Decline $reqName',
                  fill: c.badWash,
                  tone: c.bad,
                  onTap: () => _handleRequest('${req['id']}', 'rejected'),
                ),
              ],
            ),
          );
        }),
    ];
  }

  // ─── On the road ──────────────────────────────────────────────────────────

  /// Still blocks where the sections will land: the live card, the three
  /// action buttons, then a section heading and its lines.
  Widget _sectionsSkeleton({bool liveCard = false, bool tiles = false}) {
    return SkeletonGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (liveCard) const SkeletonBox(height: 300, radius: AppRadius.feature),
          if (tiles) ...[
            const SizedBox(height: AppSpacing.sm),
            const SkeletonBox(height: kActionButtonHeight + kActionBadgeOverhang),
          ],
          const SizedBox(height: AppSpacing.xl),
          const SkeletonLine(widthFactor: 0.35, height: 16),
          const SizedBox(height: AppSpacing.sm),
          const SkeletonLine(),
          const SizedBox(height: AppSpacing.xs),
          const SkeletonLine(widthFactor: 0.8),
          const SizedBox(height: AppSpacing.xs),
          const SkeletonLine(widthFactor: 0.6),
        ],
      ),
    );
  }

  Widget _buildLive(BuildContext context, Map<String, dynamic> ride,
      {required bool isHost, required bool isRejected}) {
    final c = context.c;
    final top = MediaQuery.paddingOf(context).top;
    final heroH = top + _liveHeroHeight;
    final paused = (ride['status'] ?? '').toString().toLowerCase() == 'paused';
    final resting = rideIsResting(ride);
    final origin = rideText(ride, 'origin') ?? '';
    final destination = rideText(ride, 'destination') ?? '';
    final via = rideText(ride, 'routeVia');
    final days = itineraryDays(ride);
    final today = rideTodayOf(ride);

    // Today's entry in the plan: by its own day number, else by position.
    int? todayIndex;
    if (today != null && days.isNotEmpty) {
      for (var i = 0; i < days.length; i++) {
        if (itineraryDayNumber(days[i], i) == today.day) {
          todayIndex = i;
          break;
        }
      }
      todayIndex ??= today.day - 1 < days.length ? today.day - 1 : null;
    }
    final todayActivities =
        todayIndex == null ? const <Map<String, dynamic>>[] : dayActivities(days[todayIndex]);
    final upcoming = <int>[
      for (var i = 0; i < days.length; i++)
        if (today != null && itineraryDayNumber(days[i], i) > today.day) i,
    ];

    final everyone = [if (_driver.isNotEmpty) _driver, ..._passengers];
    final hostName = _firstName(_driver);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: heroH,
          child: _hero(
            ride,
            heroH,
            chips: Positioned(
              left: AppSpacing.md,
              bottom: AppSpacing.sm,
              child: _fadeOnScroll(_liveChipGoneAt, RideLiveChip(paused: paused, resting: resting)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.sm + 2, AppSpacing.md, AppSpacing.xxl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isRejected) ...[
                _rejectedBanner(ride),
                const SizedBox(height: AppSpacing.sm),
              ],
              // No signal, or what waited on the phone just went out.
              const OfflineNotices(
                  padding: EdgeInsets.only(bottom: AppSpacing.sm)),
              WithTestMark(
                ride: ride,
                child: Text(
                  rideTitle(ride),
                  style: AppTypography.title.copyWith(color: c.ink, fontSize: 20),
                ),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                [
                  if (origin.isNotEmpty && destination.isNotEmpty)
                    '$origin to $destination',
                  if (via != null) 'via $via',
                ].join(' · '),
                style: AppTypography.footnote.copyWith(color: c.ink2),
              ),
              const SizedBox(height: AppSpacing.xxs),
              // Host and members can still read what the amount means.
              Align(
                alignment: Alignment.centerLeft,
                child: RideQuietChip(
                  label: '${_priceText(ride)}${_priceTag(ride).isEmpty ? '' : ' ${_priceTag(ride)}'}',
                  onTap: _showPriceInfo,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              _sections(
                _sectionsSkeleton(liveCard: true, tiles: true),
                () => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (RideRest.of(ride) case final rest?)
                      RestingCard(
                        rest: rest,
                        endRest: _endRest,
                        onReload: _reloadRide,
                        onOpenPlan: days.isEmpty ? null : (day) => _openItinerary(day: day),
                        onMessage: _openRideChat,
                      )
                    else
                    RideLiveCard(
                      dayLabel: today == null
                          ? 'On the road'
                          : 'Today · Day ${today.day} of ${today.total}',
                      headline: todayIndex == null ? null : _dayTitle(ride, days, todayIndex),
                      progress: today == null ? null : today.day / today.total,
                      origin: origin,
                      destination: destination,
                      onOpenMap: _openLiveMap,
                      // A paused ride keeps its route on the small map and says
                      // why nobody's position shows.
                      live: LiveRidePanel(
                        rideId: widget.rideId,
                        riders: everyone.length,
                        showMap: !_fullMapOpen,
                        ride: ride,
                        paused: paused,
                        onOpenMap: _openLiveMap,
                        onShowRider: (id) => _openLiveMap(focusUserId: id),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _tiles(),
                    if (isHost || _isMember) _packingEntry(ride),
                    if (isHost || _isMember) _offlineEntry(ride),
                    RideWeatherEntry(
                        key: const ValueKey('ride-weather'),
                        rideId: widget.rideId,
                        ride: ride),
                    if (todayActivities.isNotEmpty) ...[
                      const RideSectionHeader(title: "Today's plan"),
                      const SizedBox(height: AppSpacing.xxs),
                      ActivityTimeline(activities: todayActivities),
                    ],
                    if (days.isNotEmpty) ...[
                      RideSectionHeader(
                        title: 'Coming up',
                        action: 'Full itinerary',
                        onAction: _openItinerary,
                      ),
                      if (upcoming.isEmpty)
                        Text('This is the last day of the plan.',
                            style: AppTypography.footnote.copyWith(color: c.ink2))
                      else
                        for (var k = 0; k < upcoming.length && k < 3; k++)
                          Builder(builder: (_) {
                            final i = upcoming[k];
                            final number = itineraryDayNumber(days[i], i);
                            final date = rideDateOfDay(ride, number);
                            final when = number == today!.day + 1
                                ? 'Tomorrow'
                                : date != null
                                    ? DateFormat('d MMM').format(date)
                                    : 'Day $number';
                            return ItineraryDayRow(
                              key: ValueKey('upcoming-$i'),
                              number: number,
                              title: _dayTitle(ride, days, i),
                              subtitle:
                                  '$when · ${activityCountLabel(dayActivities(days[i]).length)}',
                              activities: dayActivities(days[i]),
                              quiet: true,
                              first: k == 0,
                            );
                          }),
                    ],
                    RideSectionHeader(
                      // A car trip counts people, not accounts.
                      title: isCarRide(ride) ? 'On this trip' : 'Riding together',
                      note: peopleCountOf(ride) != null
                          ? goingLabel(peopleCountOf(ride)!)
                          : '${everyone.length} ${everyone.length == 1 ? 'rider' : 'riders'}',
                    ),
                    _ridersRow(everyone,
                        isHost ? 'You are the host' : '$hostName is the host'),
                    if (everyone.length > 1 && _myMedicalCardIsHidden)
                      _medicalCardLine(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The group's live map. [focusUserId] centres it on one rider, as from
  /// an SOS.
  Future<void> _openLiveMap({String? focusUserId}) async {
    final ride = _ride;
    if (ride == null) return;
    setState(() => _fullMapOpen = true);
    await Navigator.push(
      context,
      slideUpRoute(GroupLiveMapScreen(
        rideId: widget.rideId,
        ride: ride,
        participants: [if (_driver.isNotEmpty) _driver, ..._passengers],
        currentUserId: _userId,
        destinationName: ride['destination'] as String?,
        originName: ride['origin'] as String?,
        focusUserId: focusUserId,
      )),
    );
    if (!mounted) return;
    setState(() => _fullMapOpen = false);
    // The chat may have been opened from the map; read the count again.
    unawaited(_refreshUnread());
  }

  /// The ride's chosen route on a map.
  void _openRoute() {
    Navigator.push(context, fadeThroughRoute(RideRouteScreen(ride: _ride!)));
  }

  /// Shares a link that opens the ride *in the app*.
  ///
  /// This used to copy `${ApiService.baseUrl}/rides/share/<token>` — the REST
  /// endpoint. Opening it showed a page of raw JSON, and it could never deep
  /// link because api.flettra.com is not an associated domain. The link now
  /// points at the web landing page, which is registered as a Universal Link
  /// (iOS) and an App Link (Android): with the app installed the tap goes
  /// straight to this screen, and without it the page offers the store.
  ///
  /// It also opens the system share sheet rather than silently writing to the
  /// clipboard, because "Share" that only copies is not what the icon promises.
  /// "Just me": only the host can see this ride.
  bool get _isSolo =>
      rideVisibilityOf(_ride ?? _preview) == RideVisibility.solo;

  Future<void> _shareRide(Rect? origin) async {
    final token = (_ride ?? _preview)?['shareToken']?.toString();
    if (token == null || token.isEmpty) {
      // A ride saved before share links existed has none. Say so: a share
      // button that does nothing reads as broken.
      showError(context, "This ride has no share link yet.");
      return;
    }

    final url = rideShareUrl(token);
    final shared = _ride ?? _preview!;
    final name = rideTitle(shared, fallback: 'a ride');
    final route = [shared['origin'], shared['destination']]
        .whereType<String>()
        .where((e) => e.isNotEmpty)
        .join(' → ');

    try {
      await Share.share(
        route.isEmpty
            ? 'Join me on Flettra: $name\n$url'
            : 'Join me on Flettra — $name ($route)\n$url',
        subject: 'Join my ride on Flettra',
        sharePositionOrigin: origin,
      );
    } catch (_) {
      // Share sheet unavailable (desktop / web): fall back to the clipboard.
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted) showSuccess(context, 'Share link copied');
    }
  }

  /// Opens the ride's group chat, titled with the ride rather than the feature.
  ///
  /// The chat marks itself read as it opens and again as it closes, so the count starts again from nothing on the way back,
  /// and what arrived while it was open does not come back as unread.
  Future<void> _openRideChat() async {
    final ride = _ride;
    if (ride == null) return;
    setState(() {
      _chatOpen = true;
      _unreadChat = 0;
    });
    await Navigator.push(
      context,
      fadeThroughRoute(RideChatPage(rideId: widget.rideId, ride: ride)),
    );
    if (!mounted) return;
    setState(() {
      _chatOpen = false;
      _unreadChat = 0;
    });
    // The chat marks itself read as it closes, but that may land after a
    // fresh count is read; mark it here first so the count comes back right.
    try {
      await _apiService.markRideChatRead(widget.rideId);
    } catch (_) {}
    await _refreshUnread();
  }

  /// Opens a one-to-one chat with the ride's host.
  ///
  /// Reachable from the host row, and only for someone travelling on the ride —
  /// the group chat is not the place to ask the organiser a private question,
  /// and before this there was no way to start one from the ride at all.
  void _openHostChat() {
    final driver = _driver;
    Navigator.push(
      context,
      fadeThroughRoute(ChatScreen(buddy: {
        'id': driver['id'],
        'name': _displayName(driver),
        'profilePicture': driver['profilePicture'],
      })),
    );
  }

  void _showPriceInfo() {
    final type = ridePriceType(_ride);
    final c = context.c;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surfaceRaised,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(type.label,
                  style: AppTypography.title.copyWith(color: c.ink)),
              const SizedBox(height: AppSpacing.xs),
              Text(type.riderExplanation,
                  style: AppTypography.body.copyWith(color: c.ink2)),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Bottom bar ───────────────────────────────────────────────────────────

  Widget _buildBottomBar(bool isDriver, bool isPassenger) {
    final ride = _ride!;
    final kind = rideBarKind(
      ride,
      isHost: isDriver,
      isMember: isPassenger,
      requestStatus: rideRequestStatus(ride, _userRequest),
      ratedEveryone: _ratedEveryone,
    );

    switch (kind) {
      case RideBarKind.start:
        return _answerBar(
            'Start ride', Icons.play_arrow_rounded, _startRide);
      case RideBarKind.resume:
        return _answerBar('Resume ride', Icons.play_arrow_rounded,
            () => _updateRideStatus('resume'));
      case RideBarKind.rateRiders:
        return _bottomBar('Rate riders', Icons.star_outline_rounded, () {
          showRateRiders(
            context,
            rideId: widget.rideId,
            riders: _passengers,
            rated: _myRatings ?? const {},
            onRated: _markRated,
          );
        });
      case RideBarKind.rateHost:
        return _bottomBar(
            'Rate the host', Icons.star_outline_rounded, _rateHost);
      case RideBarKind.closed:
        final closed = rideJoinClosed(ride)!;
        return _closedBar(closed.title, closed.detail);
      case RideBarKind.declined:
        return _barShell(
          SizedBox(
            width: double.infinity,
            child: Text('The host declined your request.',
                textAlign: TextAlign.center,
                style: AppTypography.callout.copyWith(color: context.c.ink2)),
          ),
        );
      case RideBarKind.removed:
        return _barShell(
          const RideBarInfo(
            key: ValueKey('ride-bar-removed'),
            title: 'The host removed you from this ride',
            detail: "You can't ask to join it again.",
          ),
        );
      case RideBarKind.notForYou:
        return _barShell(
          RideBarInfo(
            key: const ValueKey('ride-bar-not-for-you'),
            title: rideForRidersLine(rideOnlyForOf(ride)),
            detail: "You can't ask to join it.",
          ),
        );
      case RideBarKind.askGender:
        return _askGenderBar(ride);
      case RideBarKind.requestSent:
        return _pendingBar();
      case RideBarKind.request:
      case RideBarKind.full:
        return _joinBar(ride, kind);
      case RideBarKind.none:
        return const SizedBox.shrink();
    }
  }

  /// A request the host has not answered: says so, and offers the way back.
  Widget _pendingBar() {
    final c = context.c;
    return _barShell(
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RideBarInfo(
            key: const ValueKey('ride-bar-pending'),
            icon: Icons.schedule_rounded,
            iconColor: c.warn,
            title: 'Request sent',
            detail: "${_firstName(_driver)} hasn't answered yet",
          ),
          const SizedBox(height: AppSpacing.xs),
          PillButton(
            key: const ValueKey('withdraw-request'),
            label: 'Withdraw request',
            style: PillStyle.outline,
            busy: _withdrawing,
            onTap: _withdrawing ? null : _withdrawRequest,
          ),
        ],
      ),
    );
  }

  /// A women-only or men-only ride, and the viewer was never asked which
  /// fits them: who the ride is for, and the way to answer. The ride is read
  /// again after an answer; the server then opens it, or says it is not for
  /// this rider.
  Widget _askGenderBar(Map<String, dynamic> ride) {
    final c = context.c;
    return _barShell(
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RideBarInfo(
            key: const ValueKey('ride-bar-ask-gender'),
            title: rideForRidersLine(rideOnlyForOf(ride)),
          ),
          const SizedBox(height: AppSpacing.sm),
          Semantics(
            button: true,
            label: GenderQuestionText.ask,
            excludeSemantics: true,
            child: Pressable(
              onTap: _answerGender,
              borderRadius: AppRadius.pillR,
              child: Container(
                height: AppTouch.min + 4,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: c.brand, borderRadius: AppRadius.pillR),
                child: Text(GenderQuestionText.ask,
                    style: AppTypography.bodyStrong
                        .copyWith(color: c.onBrand, fontSize: 16)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool _answering = false;

  Future<void> _answerGender() async {
    if (_answering) return;
    _answering = true;
    try {
      final saved = await showGenderQuestionSheet(context);
      if (saved != null && mounted) await _reloadRide();
    } finally {
      _answering = false;
    }
  }

  /// The bar's ground: raised, a hairline above, clear of the home indicator.
  Widget _barShell(Widget child) {
    final c = context.c;
    return Container(
      padding: EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md,
          MediaQuery.paddingOf(context).bottom + AppSpacing.sm),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border(top: BorderSide(color: c.rule)),
      ),
      child: child,
    );
  }

  /// The price on the left, the request on the right.
  Widget _joinBar(Map<String, dynamic> ride, RideBarKind kind) {
    final c = context.c;
    final seats = rideSeatsLeft(ride);
    final tag = _priceTag(ride);
    final String second;
    if (kind == RideBarKind.full) {
      second = 'No seats left';
    } else if (isCarRide(ride) && (seats <= 0 || !joinModeOf(ride).takesSeats)) {
      // No seat to take, but people in their own car are welcome.
      second = 'Bring your own car · Free to join';
    } else {
      second = '$seats ${seats == 1 ? 'seat' : 'seats'} left · Free to join';
    }

    final Widget button;
    if (kind == RideBarKind.request) {
      // The one place ink carries lime text: the single action that matters
      // to a stranger on this page. Once the request goes through the bar
      // becomes [_pendingBar], under the sheet that says it was sent.
      button = AnswerButton(
        key: const ValueKey('join-request'),
        label: 'Request to join',
        doneLabel: 'Request sent',
        onPressed: _requestToJoin,
        trailingIcon: Icons.arrow_forward_rounded,
        iconSize: 16,
        expand: false,
        height: AppTouch.min,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        borderRadius: AppRadius.pillR,
        // Black with lime words in Daylight; the lime button in Nightshift.
        background: c.solid,
        foreground: Theme.of(context).brightness == Brightness.dark ? c.onSolid : c.highlight,
        disabledBackground: c.surfaceSunken,
        disabledForeground: c.ink2,
        textStyle: AppTypography.bodyStrong
            .copyWith(fontSize: 14, fontWeight: FontWeight.w700),
      );
    } else {
      button = Semantics(
        button: true,
        enabled: false,
        child: Container(
          height: AppTouch.min,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          alignment: Alignment.center,
          decoration:
              BoxDecoration(color: c.surfaceSunken, borderRadius: AppRadius.pillR),
          child: Text(
            'Ride is full',
            style: AppTypography.bodyStrong.copyWith(color: c.ink2, fontSize: 14),
          ),
        ),
      );
    }

    return _barShell(
      Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              hint: 'What this amount means',
              child: Pressable(
                onTap: _showPriceInfo,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(
                            text: _priceText(ride),
                            style: AppTypography.title.copyWith(color: c.ink)),
                        if (tag.isNotEmpty)
                          TextSpan(
                              text: ' $tag',
                              style: AppTypography.footnote.copyWith(color: c.ink2)),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(second,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.footnote.copyWith(
                            color: kind == RideBarKind.full ? c.ink2 : c.brand,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm - 2),
          button,
        ],
      ),
    );
  }

  /// Where the request button was, once a ride no longer takes requests.
  Widget _closedBar(String title, String detail) {
    final c = context.c;
    return _barShell(
      MergeSemantics(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          decoration: BoxDecoration(
              color: c.surfaceSunken, borderRadius: AppRadius.cardR),
          child: Column(
            children: [
              Text(title,
                  textAlign: TextAlign.center,
                  style: AppTypography.bodyStrong.copyWith(color: c.ink)),
              const SizedBox(height: 2),
              Text(detail,
                  textAlign: TextAlign.center,
                  style: AppTypography.callout.copyWith(color: c.ink2)),
            ],
          ),
        ),
      ),
    );
  }

  /// One full-width primary action whose call answers: start, resume. Looks
  /// as [_bottomBar] does at rest.
  Widget _answerBar(String label, IconData icon, Future<bool?> Function() run) {
    final c = context.c;
    return _barShell(
      AnswerButton(
        label: label,
        onPressed: run,
        icon: icon,
        height: AppTouch.min + 4,
        borderRadius: AppRadius.pillR,
        padding: EdgeInsets.zero,
        background: c.brand,
        foreground: c.onBrand,
        textStyle: AppTypography.bodyStrong.copyWith(fontSize: 16),
      ),
    );
  }

  /// One full-width primary action: start, resume, rate.
  Widget _bottomBar(String label, IconData icon, VoidCallback onTap) {
    final c = context.c;
    return _barShell(
      Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          borderRadius: AppRadius.pillR,
          child: Container(
            height: AppTouch.min + 4,
            decoration: BoxDecoration(color: c.brand, borderRadius: AppRadius.pillR),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: c.onBrand),
                const SizedBox(width: AppSpacing.xs),
                Text(label,
                    style: AppTypography.bodyStrong.copyWith(color: c.onBrand, fontSize: 16)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The join button's call: sends the request, and on success opens the
  /// sheet that says so while the button shows its tick.
  ///
  /// A car trip first asks who is coming and how. Null when the person
  /// closed that sheet without sending: the button goes back to rest.
  Future<bool?> _requestToJoin() async {
    final ride = _ride;
    if (ride != null && isCarRide(ride)) {
      final sent = await showCarJoinSheet(
        context,
        ride: ride,
        onSend: (request) => _postJoinRequest(details: request.toJson()),
      );
      if (!sent) return null;
      if (mounted) _showJoinRequestSheet();
      return true;
    }
    final sent = await _sendJoinRequest();
    if (sent && mounted) _showJoinRequestSheet();
    return sent;
  }

  void _showJoinRequestSheet() {
    if (!mounted) return;
    final c = context.c;
    final driverName = _displayName(_driver);
    final dest = _ride!['destination'] ?? 'this ride';
    showModalBottomSheet(
      context: context,
      backgroundColor: c.surfaceRaised,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(color: c.brandWash, shape: BoxShape.circle),
                child: Icon(Icons.check_rounded, size: 36, color: c.brand),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text('Request sent',
                  style: AppTypography.display.copyWith(color: c.ink)),
              const SizedBox(height: AppSpacing.sm),
              Text.rich(
                TextSpan(
                  style: AppTypography.body.copyWith(color: c.ink2),
                  children: [
                    TextSpan(text: 'Your request to join the $dest trip has gone to '),
                    TextSpan(
                        text: driverName,
                        style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                    const TextSpan(text: '. We will tell you when they answer.'),
                  ],
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xl),
              SizedBox(
                width: double.infinity,
                height: AppTouch.min + 4,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

}

// ─── String extension ─────────────────────────────────────────────────────────

extension StringCapitalize on String {
  String capitalize() => isEmpty ? this : '${this[0].toUpperCase()}${substring(1)}';
}

// ─── Separate Full Pages ──────────────────────────────────────────────────────

class _ItineraryPage extends StatefulWidget {
  final Map<String, dynamic> ride;
  final String rideId;
  final bool isDriver;
  final Function([String?]) onGenerate;
  final VoidCallback onRegenerate;
  final bool isGenerating;

  /// The day to scroll to on open ("Tomorrow's plan"), by its day number.
  final int? initialDay;

  const _ItineraryPage({required this.ride, required this.rideId, required this.isDriver, required this.onGenerate, required this.onRegenerate, required this.isGenerating, this.initialDay});

  @override
  State<_ItineraryPage> createState() => _ItineraryPageState();
}

class _ItineraryPageState extends State<_ItineraryPage> {
  bool _isEditing = false;
  late TextEditingController _summaryController;
  Map<String, dynamic>? _editableItinerary;
  String? _statusMessage;
  bool _isSuccess = true;
  final GlobalKey _initialDayKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _initItinerary();
    if (widget.initialDay != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _initialDayKey.currentContext;
        if (ctx != null && ctx.mounted) {
          Scrollable.ensureVisible(ctx, duration: AppDuration.fast);
        }
      });
    }
  }

  void _initItinerary() {
    dynamic itin = widget.ride['itinerary'];
    if (itin is String) itin = null;
    if (itin != null) {
      _editableItinerary = _deepCopy(itin);
    }
    _summaryController = TextEditingController(text: _editableItinerary?['summary'] ?? '');
  }

  Map<String, dynamic> _deepCopy(dynamic src) {
    if (src is Map) {
      return src.map((k, v) => MapEntry(k.toString(), v is Map ? _deepCopy(v) : v is List ? v.map((e) => e is Map ? _deepCopy(e) : e).toList() : v));
    }
    return {};
  }

  void _showStatus(String message, {bool success = true}) {
    setState(() { _statusMessage = message; _isSuccess = success; });
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => _statusMessage = null);
    });
  }

  Future<void> _saveManualEdits() async {
    if (_editableItinerary == null) return;
    _editableItinerary!['summary'] = _summaryController.text;
    try {
      await ApiService().client.patch('/itinerary/ride/${widget.rideId}', data: _editableItinerary);
      setState(() => _isEditing = false);
      _showStatus('Itinerary saved successfully');
    } catch (e) {
      _showStatus('Failed to save changes', success: false);
    }
  }

  /// Absolute URL for a day's image, or null when there is nothing loadable.
  ///
  /// The backend now fills `imageUrl` with a destination photo for every day
  /// (see backend/src/itinerary/day-images.ts), so this mostly passes through.
  /// It still filters two historical cases: a missing value, and a
  /// pre-Cloudinary `/uploads/...` path whose file no longer exists.
  String? _dayImageUrl(String? raw) {
    final path = (raw ?? '').trim();
    if (path.isEmpty) return null;
    if (path.contains('/uploads/')) return null;
    if (path.startsWith('http')) return path;
    return ApiService.getFullImageUrl(path);
  }

  Future<void> _pickDayImage(int dayIndex) async {
    final picker = ImagePicker();
    final image = await picker.pickImage(source: ImageSource.gallery);
    if (image == null) return;
    try {
      final url = await ApiService().uploadImage(image);
      setState(() {
        final days = _editableItinerary!['dailyPlan'] as List;
        if (days[dayIndex] is Map) {
          (days[dayIndex] as Map)['imageUrl'] = url;
        }
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Upload failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    dynamic itinerary = _editableItinerary;

    return Scaffold(
      backgroundColor: context.c.surface,
      appBar: AppBar(
        title: Text('Itinerary', style: AppTypography.dmSans(fontWeight: FontWeight.w800)),
        backgroundColor: context.c.surface,
        elevation: 0,
        actions: [
          if (widget.isDriver && itinerary != null)
            TextButton(
              onPressed: _isEditing ? _saveManualEdits : () => setState(() => _isEditing = true),
              child: Text(_isEditing ? 'Save' : 'Edit', style: AppTypography.dmSans(fontWeight: FontWeight.w800, color: context.c.brand)),
            ),
        ],
      ),
      body: widget.isGenerating
          ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const BikeLoader(width: 96),
              const SizedBox(height: 16),
              Text('Generating itinerary...', style: TextStyle(color: context.c.ink3, fontWeight: FontWeight.w600)),
            ]))
          : itinerary == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(40),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.map_outlined, size: 64, color: context.c.ink3),
                        const SizedBox(height: 16),
                        Text('No itinerary yet', style: AppTypography.title.copyWith(color: context.c.ink)),
                        const SizedBox(height: 8),
                        Text(
                          widget.isDriver ? 'Generate a travel plan using AI' : 'The organizer hasn\'t created an itinerary yet.',
                          textAlign: TextAlign.center,
                          style: AppTypography.dmSans(color: context.c.ink2, fontSize: 14),
                        ),
                        if (widget.isDriver) ...[
                          const SizedBox(height: 24),
                          ElevatedButton.icon(
                            onPressed: () => widget.onGenerate(),
                            icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                            label: Text('Generate itinerary', style: AppTypography.dmSans(fontWeight: FontWeight.w800)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: context.c.brand, foregroundColor: context.c.onBrand,
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), elevation: 0,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              : _buildContent(itinerary),
    );
  }

  Widget _buildContent(dynamic itinerary) {
    final dailyPlan = itinerary['dailyPlan'] as List? ?? [];
    return Column(
      children: [
        // Status banner
        if (_statusMessage != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: _isSuccess ? context.c.okWash : context.c.badWash,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: (_isSuccess ? context.c.ok : context.c.bad).withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                Icon(_isSuccess ? Icons.check_circle_rounded : Icons.error_rounded, size: 18, color: _isSuccess ? context.c.ok : context.c.bad),
                const SizedBox(width: 10),
                Expanded(child: Text(_statusMessage!, style: AppTypography.dmSans(fontSize: 13, fontWeight: FontWeight.w700, color: _isSuccess ? context.c.ok : context.c.bad))),
              ],
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Full itinerary', style: AppTypography.title.copyWith(color: context.c.ink)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: context.c.surfaceSunken, borderRadius: BorderRadius.circular(8), border: Border.all(color: context.c.ink3)),
                    child: Text('AI generated', style: AppTypography.dmSans(fontSize: 10, fontWeight: FontWeight.w800, color: context.c.ink2, letterSpacing: 0.5)),
                  ),
                ],
              ),
              // Summary — only show in edit mode
              if (_isEditing) ...[
                const SizedBox(height: 16),
                Text('Summary', style: AppTypography.dmSans(fontSize: 13, fontWeight: FontWeight.w700, color: context.c.ink2)),
                const SizedBox(height: 8),
                TextField(
                  controller: _summaryController,
                  maxLines: null,
                  minLines: 2,
                  style: AppTypography.dmSans(fontSize: 14, height: 1.5),
                  decoration: InputDecoration(
                    hintText: 'Edit summary...',
                    filled: true,
                    fillColor: context.c.surfaceSunken,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.all(16),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              // Daily plan — editable activities
              ...dailyPlan.asMap().entries.map((entry) {
                final dayIndex = entry.key;
                final day = entry.value;
                final dayImage = day['imageUrl'] as String?;
                final activities = (day['activities'] as List?) ?? [];
                final dayTitle = day is Map
                    ? itineraryDayTitle(day,
                        index: dayIndex,
                        dayCount: dailyPlan.length,
                        origin: rideText(widget.ride, 'origin'),
                        destination: rideText(widget.ride, 'destination'))
                    : 'Day ${dayIndex + 1}';
                final dayNumber = day is Map ? itineraryDayNumber(day, dayIndex) : dayIndex + 1;
                return Column(
                  key: dayNumber == widget.initialDay ? _initialDayKey : null,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(width: 10, height: 10, decoration: BoxDecoration(color: context.c.brand, shape: BoxShape.circle)),
                        const SizedBox(width: 12),
                        Text('DAY ${day is Map ? itineraryDayNumber(day, dayIndex) : dayIndex + 1}', style: AppTypography.dmSans(fontWeight: FontWeight.w800, color: context.c.brand, fontSize: 13, letterSpacing: 0.5)),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(dayTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyStrong.copyWith(color: context.c.ink)),
                        ),
                        if (widget.isDriver && _isEditing)
                          GestureDetector(
                            onTap: () => _pickDayImage(dayIndex),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(color: context.c.brandWash, borderRadius: BorderRadius.circular(8)),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.add_photo_alternate_rounded, size: 14, color: context.c.brand),
                                  const SizedBox(width: 4),
                                  Text(dayImage != null ? 'Change' : 'Add Photo', style: AppTypography.dmSans(fontSize: 11, fontWeight: FontWeight.w700, color: context.c.brand)),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    // A day image is only rendered when there is a real URL to
                    // render. `getFullImageUrl` used to return an Unsplash
                    // placeholder for a null path and prefix the API host onto a
                    // `/uploads/...` path — and those files live on a container
                    // disk that is wiped on every deploy, so the request 404'd
                    // and the slot became the broken-image box testers reported.
                    // `_dayImageUrl` returns null for both cases and the block
                    // is skipped entirely.
                    if (_dayImageUrl(dayImage) case final url?) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: AppRadius.cardR,
                        child: SafeNetworkImage(
                          url: url,
                          height: 160,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          // Nothing rather than a broken-image glyph: an
                          // itinerary reads fine without a photo.
                          errorWidget: const SizedBox.shrink(),
                        ),
                      ),
                    ],
                    Padding(
                      padding: const EdgeInsets.only(left: 5),
                      child: Container(
                        margin: const EdgeInsets.only(top: 8, bottom: 16),
                        padding: const EdgeInsets.only(left: 16),
                        decoration: BoxDecoration(border: Border(left: BorderSide(color: context.c.brandWash, width: 2))),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ...activities.asMap().entries.map((actEntry) {
                              final actIndex = actEntry.key;
                              final act = actEntry.value;
                              if (_isEditing) {
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(color: context.c.surfaceSunken, borderRadius: BorderRadius.circular(12)),
                                  child: Column(
                                    children: [
                                      Row(
                                        children: [
                                          SizedBox(
                                            width: 70,
                                            child: TextFormField(
                                              initialValue: act['time'] ?? '',
                                              style: AppTypography.dmSans(fontSize: 12, fontWeight: FontWeight.w700, color: context.c.brand),
                                              decoration: const InputDecoration(hintText: 'Time', isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.zero),
                                              onChanged: (v) => (activities[actIndex] as Map)['time'] = v,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: TextFormField(
                                              initialValue: act['description'] ?? '',
                                              style: AppTypography.dmSans(fontSize: 14, height: 1.4),
                                              maxLines: null,
                                              decoration: const InputDecoration(hintText: 'Activity description', isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.zero),
                                              onChanged: (v) => (activities[actIndex] as Map)['description'] = v,
                                            ),
                                          ),
                                          GestureDetector(
                                            onTap: () => setState(() => activities.removeAt(actIndex)),
                                            child: Icon(Icons.close_rounded, size: 16, color: context.c.ink3),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              }
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(act['time'] ?? '', style: AppTypography.dmSans(fontSize: 12, fontWeight: FontWeight.w700, color: context.c.brand)),
                                    const SizedBox(width: 12),
                                    Expanded(child: Text(act['description'] ?? '', style: AppTypography.dmSans(fontSize: 14, height: 1.4, color: context.c.ink2))),
                                  ],
                                ),
                              );
                            }),
                            // Add activity button in edit mode
                            if (_isEditing)
                              GestureDetector(
                                onTap: () => setState(() => activities.add({'time': '', 'description': ''})),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  child: Row(
                                    children: [
                                      Icon(Icons.add_circle_outline_rounded, size: 16, color: context.c.brand),
                                      const SizedBox(width: 8),
                                      Text('Add activity', style: AppTypography.dmSans(fontSize: 13, fontWeight: FontWeight.w700, color: context.c.brand)),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              }),
              if (widget.isDriver && !_isEditing) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: widget.onRegenerate,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text('Regenerate with AI', style: AppTypography.dmSans(fontWeight: FontWeight.w700)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.c.brand,
                    side: BorderSide(color: context.c.brand),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ],
              const SizedBox(height: 40),
            ],
          ),
        ),
      ],
    );
  }
}
