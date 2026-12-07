import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as IO;

import 'api_service.dart';

/// How long to wait before the next try, by how many have failed in a row.
Duration liveSocketBackoff(int failedAttempts) {
  const steps = [1, 2, 4, 8, 15];
  final i = failedAttempts.clamp(0, steps.length - 1);
  return Duration(seconds: steps[i]);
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
class LiveSocket {
  LiveSocket._(this.socket);

  final IO.Socket socket;

  Timer? _retry;
  Timer? _settled;
  int _failed = 0;
  bool _closed = false;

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

  void start() {
    socket.onConnect((_) {
      // A refused token connects and is dropped a moment later, so a connect
      // only counts once it has lasted.
      _settled?.cancel();
      _settled = Timer(const Duration(seconds: 5), () => _failed = 0);
    });
    socket.onDisconnect((_) => _lost());
    socket.onConnectError((_) => _lost());
    socket.connect();
  }

  void _lost() {
    _settled?.cancel();
    if (_closed || _retry != null) return;
    _retry = Timer(liveSocketBackoff(_failed++), reconnectNow);
  }

  /// Tries again straight away: the app came back to the front, or someone
  /// pressed send.
  Future<void> reconnectNow() async {
    _retry?.cancel();
    _retry = null;
    if (_closed || socket.connected) return;

    final token = await ApiService.freshAccessToken();
    if (_closed || socket.connected) return;
    if (token == null) return; // signed out; the app is on its way to sign-in

    socket.auth = {'token': token};
    socket.connect();
  }

  void close() {
    _closed = true;
    _retry?.cancel();
    _settled?.cancel();
    socket.disconnect();
    socket.dispose();
  }
}
