import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;

import 'api_service.dart';

/// How long to wait before the next try, by how many have failed in a row.
Duration liveSocketBackoff(int failedAttempts) {
  const steps = [1, 2, 4, 8, 15];
  final i = failedAttempts.clamp(0, steps.length - 1);
  return Duration(seconds: steps[i]);
}

/// Whether a socket that leaves while the app is away should be up in
/// [state]: false to leave, true to come back, null to stay as it is.
///
/// Not `inactive`: that is also the notification shade, a system dialog or
/// the app switcher passing over, and the rider is still here.
bool? liveSocketWantedIn(AppLifecycleState state) {
  switch (state) {
    case AppLifecycleState.resumed:
      return true;
    case AppLifecycleState.paused:
    case AppLifecycleState.detached:
      return false;
    case AppLifecycleState.inactive:
    case AppLifecycleState.hidden:
      return null;
  }
}

/// A socket to the API that stays signed in.
///
/// The server checks the access token when a socket connects, and that token
/// lasts fifteen minutes. A socket opened with `auth: {token}` keeps offering
/// the same token every time it reconnects, so once the phone slept, the
/// network blinked or the server restarted, the server hung up on it and the
/// socket never came back: chat said "Not connected" and the live map stopped
/// sharing. This renews the token first and puts the new one on the socket
/// before each reconnect.
class LiveSocket with WidgetsBindingObserver {
  LiveSocket._(this.socket);

  /// A socket around [socket] for tests, which have no session to sign in with.
  @visibleForTesting
  LiveSocket.forTest(this.socket);

  final IO.Socket socket;

  Timer? _retry;
  Timer? _settled;
  int _failed = 0;
  bool _closed = false;

  /// Disconnected on purpose because the app is in the background.
  bool _away = false;
  bool _watching = false;

  /// Set while away; the first connect after that calls [_onBack].
  bool _missedSome = false;
  VoidCallback? _onBack;

  /// Asked as the app goes away: true keeps the socket up in the background.
  bool Function()? _stayWhileAway;

  /// The app is in the background, whether or not the socket left.
  bool _appAway = false;

  /// True while the socket is down because the app is in the background.
  bool get away => _away;

  /// Null when nobody is signed in. The socket is not connected yet: add the
  /// listeners, then call [start].
  static Future<LiveSocket?> open() async {
    final token = await ApiService.freshAccessToken();
    if (token == null) return null;

    final socket = IO.io(ApiService.baseUrl, <String, dynamic>{
      // Websocket first, with polling to fall back on: websocket alone left
      // the screen silent wherever the upgrade was blocked.
      'transports': ['websocket', 'polling'],
      'autoConnect': false,
      // A connection of its own for each screen that opens one.
      'forceNew': true,
      'auth': {'token': token},
    });
    return LiveSocket._(socket);
  }

  bool get connected => socket.connected;

  /// Leaves the server while the app is in the background, and comes back
  /// when it returns. Call before [start].
  ///
  /// The server sends a chat push only to riders who are not in the chat's
  /// room, and a socket left open in a pocketed phone stays in the room until
  /// the system drops it, minutes later on Android. Meanwhile the rider got
  /// nothing. Leaving on `paused` makes "in the room" mean "looking at it".
  ///
  /// Listeners stay on the socket, so coming back adds none; join the room in
  /// an `onConnect` listener, which runs again on return. [onBack] runs after
  /// that, on the first connect after a stay in the background, to fetch what
  /// arrived meanwhile.
  ///
  /// [stayWhileAway] is asked at the moment the app goes away: true keeps
  /// the socket up in the background. The ride's live room uses it while a
  /// rider shares their position during a ride on iOS. When that reason ends
  /// with the app still away, call [recheckAway] and it leaves as any other.
  void leaveWhileAway({VoidCallback? onBack, bool Function()? stayWhileAway}) {
    _onBack = onBack;
    _stayWhileAway = stayWhileAway;
    if (_watching || _closed) return;
    _watching = true;
    WidgetsBinding.instance.addObserver(this);
    // Opened while the app was already going away.
    final now = WidgetsBinding.instance.lifecycleState;
    if (now != null && liveSocketWantedIn(now) == false) {
      _appAway = true;
      if (!_stays()) {
        _away = true;
        _missedSome = true;
      }
    }
  }

  bool _stays() {
    try {
      return _stayWhileAway?.call() ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wanted = liveSocketWantedIn(state);
    if (wanted == false) {
      _appAway = true;
      if (!_stays()) pause();
    } else if (wanted == true) {
      _appAway = false;
      resume();
    }
  }

  /// The reason to stay up in the background may have ended: leaves now if
  /// the app is away and [leaveWhileAway]'s `stayWhileAway` no longer holds.
  void recheckAway() {
    if (_watching && _appAway && !_stays()) pause();
  }

  /// Disconnects and stays down, with no retries, until [resume].
  void pause() {
    if (_closed || _away) return;
    _away = true;
    _missedSome = true;
    _retry?.cancel();
    _retry = null;
    _settled?.cancel();
    socket.disconnect();
  }

  /// Ends [pause] and connects again straight away.
  ///
  /// Never throws: the lifecycle callback that calls it cannot wait for it.
  Future<void> resume() async {
    if (_closed || !_away) return;
    _away = false;
    _failed = 0;
    try {
      await reconnectNow();
    } catch (_) {
      // Reading the session failed; the next send or return tries again.
    }
  }

  void start() {
    // Screens add their own connect listener, which joins the room, before
    // calling this, so the room is joined again before [_onBack] fetches
    // what was missed.
    socket.onConnect((_) {
      // A refused token connects and is dropped a moment later, so a connect
      // only counts once it has lasted.
      _settled?.cancel();
      _settled = Timer(const Duration(seconds: 5), () => _failed = 0);
      if (_missedSome) {
        _missedSome = false;
        _onBack?.call();
      }
    });
    socket.onDisconnect((_) => _lost());
    socket.onConnectError((_) => _lost());
    if (!_away) socket.connect();
  }

  void _lost() {
    _settled?.cancel();
    if (_closed || _away || _retry != null) return;
    _retry = Timer(liveSocketBackoff(_failed++), reconnectNow);
  }

  /// Tries again straight away: the app came back to the front, or someone
  /// pressed send.
  Future<void> reconnectNow() async {
    _retry?.cancel();
    _retry = null;
    if (_closed || _away || socket.connected) return;

    final String? token;
    try {
      token = await ApiService.freshAccessToken();
    } catch (_) {
      // Callers do not wait for this, so nothing may escape it. A later
      // reconnect or send tries again.
      return;
    }
    if (_closed || _away || socket.connected) return;
    if (token == null) return; // signed out; the app is on its way to sign-in

    socket.auth = {'token': token};
    socket.connect();
  }

  /// Drops the connection and connects again straight away. The server
  /// forgets a rider's live position when their connection closes, so this is
  /// how sharing that was switched off stops showing a stale dot to the group.
  void rejoin() {
    if (_closed || _away) return;
    socket.disconnect();
    unawaited(reconnectNow());
  }

  void close() {
    if (_watching) {
      _watching = false;
      WidgetsBinding.instance.removeObserver(this);
    }
    _closed = true;
    _retry?.cancel();
    _settled?.cancel();
    socket.disconnect();
    socket.dispose();
  }
}
