import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../screens/buddies_screen.dart';
import '../screens/chat_screen.dart';
import '../screens/garage_screen.dart';
import '../screens/passport_screen.dart';
import '../screens/group_details_screen.dart';
import '../screens/notifications_screen.dart';
import '../screens/post_detail_screen.dart';
import '../screens/ride_details_screen.dart';
import '../screens/settle_up_screen.dart';
import '../utils/push_routing.dart';
import '../utils/push_tap_queue.dart';
import '../utils/signal_models.dart';
import '../widgets/group_chat_page.dart';
import '../widgets/motion.dart';
import '../screens/group_live_map_screen.dart';
import 'api_service.dart';
import 'live_ride_session.dart';
import 'notification_service.dart';
import 'signal_speech.dart';

/// Push notifications: this phone's registration with the server, the banner
/// shown while the app is open, and where a tapped notification leads.
///
/// The lifecycle follows the session rather than the app:
///  * [init] runs once at launch: it brings Firebase up and starts hearing
///    tapped notifications, the one that launched the app included. It asks
///    for nothing.
///  * [start] runs when a signed-in rider reaches the main screen
///    (`MainScreen.initState`). It first opens a tap held until then, then
///    asks for permission and tells the server which device to push to.
///  * [stop] runs at sign-out so the phone stops receiving that account's
///    notifications, and drops a held tap.
///
/// Nothing here is allowed to break the app. Firebase being unavailable — a
/// missing config file, no Play services, a simulator without APNs — leaves the
/// app working exactly as it did before push existed.
class PushService {
  PushService._();
  static final PushService instance = PushService._();

  final ApiService _api = ApiService();

  GlobalKey<NavigatorState>? _navigatorKey;
  StreamSubscription<String>? _tokenSub;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _tapSub;

  bool _ready = false;
  bool _started = false;
  String? _token;

  /// A tap that came before it could be opened; see [PushTapQueue].
  final PushTapQueue<RemoteMessage> _taps = PushTapQueue<RemoteMessage>();

  /// Brings Firebase up. Call once, before `runApp`.
  Future<void> init() async {
    if (_ready || kIsWeb) return;
    try {
      await Firebase.initializeApp().timeout(const Duration(seconds: 8));
      _ready = true;
    } catch (e) {
      debugPrint('[Push] Firebase unavailable, push is off: $e');
      return;
    }
    _listenForTaps();
  }

  /// Hears taps from the start, so none is lost while the app is still
  /// coming up or before the rider has signed in. Neither call asks the
  /// rider for anything.
  void _listenForTaps() {
    try {
      _tapSub ??= FirebaseMessaging.onMessageOpenedApp.listen(_onTap);
      // Not awaited: runApp must not wait on it.
      unawaited(_readLaunchTap());
    } catch (e) {
      debugPrint('[Push] could not listen for taps: $e');
    }
  }

  /// Supplies the navigator used to open a screen from a notification.
  void attach(GlobalKey<NavigatorState> key) => _navigatorKey = key;

  /// Registers this device for the signed-in rider. Safe to call repeatedly.
  Future<void> start() async {
    if (!_ready || _started) return;
    _started = true;

    // Before permission and the token: a tapped notification must not wait
    // on the network.
    _openHeldTap();

    final messaging = FirebaseMessaging.instance;

    _foregroundSub ??= FirebaseMessaging.onMessage.listen(_showBanner);
    _tapSub ??= FirebaseMessaging.onMessageOpenedApp.listen(_onTap);

    try {
      final settings = await messaging.requestPermission();
      final allowed =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
              settings.authorizationStatus == AuthorizationStatus.provisional;
      if (!allowed) {
        debugPrint('[Push] permission not granted');
      } else {
        // The classic registration token is what the server sends to. The
        // package's newer register()/onRegistered pair hands back a Firebase
        // installation id instead, which the server does not address yet.
        // ignore: deprecated_member_use
        _tokenSub ??= messaging.onTokenRefresh.listen(_register);
        final token = await _fetchToken(messaging);
        if (token != null) await _register(token);
      }
    } catch (e) {
      debugPrint('[Push] could not register this device: $e');
    }
  }

  /// Stops pushes for the account being signed out.
  ///
  /// [tellServer] must be false when the session is already gone: the request
  /// would be rejected. Deleting the token on the device is enough in that
  /// case — the server drops a token the first time a push to it bounces.
  Future<void> stop({bool tellServer = true}) async {
    // Whatever was tapped belongs to the account going away.
    _taps.clear();
    if (!_ready || !_started) return;
    _started = false;

    await _tokenSub?.cancel();
    _tokenSub = null;

    final token = _token;
    _token = null;

    if (tellServer && token != null) {
      try {
        await _api.removeFcmToken(token).timeout(const Duration(seconds: 5));
      } catch (e) {
        debugPrint('[Push] could not unregister on the server: $e');
      }
    }
    try {
      final messaging = FirebaseMessaging.instance;
      // ignore: deprecated_member_use
      await messaging.deleteToken().timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('[Push] could not delete the device token: $e');
    }
  }

  /// On iOS the FCM token only exists once Apple has issued its own token,
  /// which can land a moment after permission is granted.
  Future<String?> _fetchToken(FirebaseMessaging messaging) async {
    if (Platform.isIOS) {
      for (var attempt = 0; attempt < 5; attempt++) {
        if (await messaging.getAPNSToken() != null) break;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (await messaging.getAPNSToken() == null) {
        // Simulators and builds without the push entitlement end up here.
        // onTokenRefresh still fires if Apple's token turns up later.
        debugPrint('[Push] no APNs token yet');
        return null;
      }
    }
    // ignore: deprecated_member_use
    return messaging.getToken();
  }

  Future<void> _register(String token) async {
    if (!_started || token == _token) return;
    _token = token;
    await NotificationService().registerToken(token);
  }

  /// A notification that arrives while the app is open is not shown by the
  /// system, so it gets the in-app banner instead.
  void _showBanner(RemoteMessage message) {
    if (!_started) return;
    // A ride started, paused, finished or was called off: the live ride may
    // need to start or stop. This is how it hears without polling.
    final type = message.data['type']?.toString() ?? '';
    if (type == rideSignalType) {
      // A quick signal changes nothing about the ride. The ride's map, when
      // it is the page in front, shows its own banner; anywhere else in the
      // app it is this banner, and it is said aloud once (the map and this
      // never both say it).
      final rideId = message.data['relatedId']?.toString() ?? '';
      if (GroupLiveMapScreen.isOnTop(rideId)) return;
      final line = signalSpokenFor(message.data);
      if (line != null) {
        unawaited(SignalSpeech.instance.sayOnce(
          message.data['signalId']?.toString() ?? '',
          line,
          screenReader: WidgetsBinding.instance.platformDispatcher
              .accessibilityFeatures.accessibleNavigation,
        ));
      }
    } else if (type.startsWith('ride_') && type != 'ride_sos') {
      unawaited(LiveRideSession.instance.refresh());
    }
    final overlay = _navigatorKey?.currentState?.overlay;
    final title = message.notification?.title ?? '';
    final body = message.notification?.body ?? '';
    if (overlay == null || (title.isEmpty && body.isEmpty)) return;
    NotificationService.showBanner(
      overlay,
      title,
      body,
      onTap: () => _open(message),
    );
  }

  /// The notification that launched the app from cold, if there was one.
  Future<void> _readLaunchTap() async {
    try {
      final message = await FirebaseMessaging.instance.getInitialMessage();
      if (message != null) _onTap(message);
    } catch (e) {
      debugPrint('[Push] could not read the launch notification: $e');
    }
  }

  /// A notification in the system tray was tapped (or launched the app).
  void _onTap(RemoteMessage message) {
    // The same tap may be heard twice: as the launch tap and as "opened".
    if (!_taps.accept(message.messageId)) return;
    // Signed out: there is nothing behind sign-in to open. Hold it, so it
    // opens once the rider is signed in again, within a few minutes.
    if (!_started || _navigatorKey?.currentState == null) {
      _taps.hold(message);
      if (_started) _openHeldTap();
      return;
    }
    _open(message);
  }

  /// Opens a held tap once the main screen is built: [start] runs from its
  /// `initState`, while the navigator is still mid-build.
  void _openHeldTap() {
    if (!_taps.hasPending) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_started || _navigatorKey?.currentState == null) return;
      final message = _taps.take();
      if (message != null) _open(message);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _open(RemoteMessage message) {
    // Signed out: there is nothing behind sign-in to open.
    if (!_started) return;
    final navigator = _navigatorKey?.currentState;
    if (navigator == null) return;

    final target = pushTargetFor(message.data);
    final id = target.id ?? '';
    if (target.destination == PushDestination.none) return;
    if (target.destination == PushDestination.liveMap) {
      navigator.push(slideUpRoute(GroupLiveMapScreen(rideId: id)));
      return;
    }
    if (target.destination == PushDestination.groupChat) {
      _openGroupChat(navigator, id,
          chatGroup: '${message.data['groupKind'] ?? ''}' == 'group');
      return;
    }
    final Widget screen = switch (target.destination) {
      PushDestination.buddyChat => ChatScreen(buddy: {
          'id': id,
          'name': message.notification?.title ?? 'Chat',
        }),
      PushDestination.ride => RideDetailsScreen(rideId: id),
      PushDestination.settleUp => SettleUpScreen(rideId: id),
      PushDestination.rideChat => RideDetailsScreen(rideId: id, openChat: true),
      PushDestination.group => GroupDetailsScreen(groupId: id),
      PushDestination.post => PostDetailScreen(postId: id),
      PushDestination.buddies => const BuddiesScreen(),
      PushDestination.garage => const GarageScreen(),
      PushDestination.passport => const PassportScreen(),
      PushDestination.notifications => const NotificationsScreen(),
      // Handled above.
      PushDestination.liveMap ||
      PushDestination.groupChat ||
      PushDestination.none =>
        const SizedBox.shrink(),
    };
    navigator.push(fadeThroughRoute(screen));
  }

  /// The circle's page with its chat on top, so Back leads to the circle.
  /// The chat does not wait for the circle's page to load.
  ///
  /// A chat group ([chatGroup], said by the push itself) has no page of its
  /// own to put underneath: its chat opens alone.
  void _openGroupChat(NavigatorState navigator, String groupId,
      {bool chatGroup = false}) {
    // Already reading this circle's chat: a second copy would only stack.
    if (_topRouteName(navigator) == GroupChatPage.routeNameFor(groupId)) return;
    if (chatGroup) {
      navigator.push(
          GroupChatPage.route(groupId, circleBelow: false, chatGroup: true));
      return;
    }
    navigator.push(fadeThroughRoute(GroupDetailsScreen(groupId: groupId)));
    navigator.push(GroupChatPage.route(groupId));
  }

  /// The name of the page in front. The predicate stops at once, so nothing
  /// is popped.
  static String? _topRouteName(NavigatorState navigator) {
    String? name;
    navigator.popUntil((route) {
      name = route.settings.name;
      return true;
    });
    return name;
  }
}
