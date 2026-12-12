import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../screens/buddies_screen.dart';
import '../screens/chat_screen.dart';
import '../screens/group_details_screen.dart';
import '../screens/notifications_screen.dart';
import '../screens/post_detail_screen.dart';
import '../screens/ride_details_screen.dart';
import '../screens/settle_up_screen.dart';
import '../utils/push_routing.dart';
import '../widgets/motion.dart';
import '../screens/group_live_map_screen.dart';
import 'api_service.dart';
import 'live_ride_session.dart';
import 'notification_service.dart';

/// Push notifications: this phone's registration with the server, the banner
/// shown while the app is open, and where a tapped notification leads.
///
/// The lifecycle follows the session rather than the app:
///  * [init] runs once at launch and only brings Firebase up.
///  * [start] runs when a signed-in rider reaches the main screen. It asks for
///    permission and tells the server which device to push to.
///  * [stop] runs at sign-out so the phone stops receiving that account's
///    notifications.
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
  bool _launchTapChecked = false;
  String? _token;

  /// Brings Firebase up. Call once, before `runApp`.
  Future<void> init() async {
    if (_ready || kIsWeb) return;
    try {
      await Firebase.initializeApp().timeout(const Duration(seconds: 8));
      _ready = true;
    } catch (e) {
      debugPrint('[Push] Firebase unavailable, push is off: $e');
    }
  }

  /// Supplies the navigator used to open a screen from a notification.
  void attach(GlobalKey<NavigatorState> key) => _navigatorKey = key;

  /// Registers this device for the signed-in rider. Safe to call repeatedly.
  Future<void> start() async {
    if (!_ready || _started) return;
    _started = true;

    final messaging = FirebaseMessaging.instance;

    _foregroundSub ??= FirebaseMessaging.onMessage.listen(_showBanner);
    _tapSub ??= FirebaseMessaging.onMessageOpenedApp.listen(_open);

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

    await _openLaunchTap(messaging);
  }

  /// Stops pushes for the account being signed out.
  ///
  /// [tellServer] must be false when the session is already gone: the request
  /// would be rejected. Deleting the token on the device is enough in that
  /// case — the server drops a token the first time a push to it bounces.
  Future<void> stop({bool tellServer = true}) async {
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
    if (type.startsWith('ride_') && type != 'ride_sos') {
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
  Future<void> _openLaunchTap(FirebaseMessaging messaging) async {
    if (_launchTapChecked) return;
    _launchTapChecked = true;
    try {
      final message = await messaging.getInitialMessage();
      if (message != null) _open(message);
    } catch (e) {
      debugPrint('[Push] could not read the launch notification: $e');
    }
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
      PushDestination.notifications => const NotificationsScreen(),
      // Handled above.
      PushDestination.liveMap || PushDestination.none => const SizedBox.shrink(),
    };
    navigator.push(fadeThroughRoute(screen));
  }
}
