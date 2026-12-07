import 'package:flutter/widgets.dart';

import 'live_socket.dart';

/// Keeps one connection to the server open while the app is on screen.
///
/// The server counts a rider as online while they have a connection, and
/// tells their buddies when that changes. The chat screens open connections
/// of their own, but only while they are showing; without this a rider
/// browsing rides would look offline. It closes when the app goes to the
/// background, so "online" means "has Flettra open", and opens again on
/// return.
class PresenceLink with WidgetsBindingObserver {
  LiveSocket? _live;
  bool _running = false;
  bool _opening = false;

  void start() {
    if (_running) return;
    _running = true;
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  void stop() {
    if (!_running) return;
    _running = false;
    WidgetsBinding.instance.removeObserver(this);
    _close();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_running) return;
    if (state == AppLifecycleState.resumed) {
      _open();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      // Not on `inactive`: that is also a phone call banner or the app
      // switcher passing over, and the rider is still here.
      _close();
    }
  }

  Future<void> _open() async {
    if (_live != null) {
      _live!.reconnectNow();
      return;
    }
    if (_opening) return;
    _opening = true;
    try {
      final live = await LiveSocket.open();
      if (live == null) return;
      // Stopped, or sent to the background, while the sign-in was renewed.
      if (!_running || _live != null) {
        live.close();
        return;
      }
      _live = live;
      live.start();
    } finally {
      _opening = false;
    }
  }

  void _close() {
    _live?.close();
    _live = null;
  }
}
