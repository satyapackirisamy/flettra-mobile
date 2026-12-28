import 'dart:async';

import 'package:flutter/widgets.dart';

import '../utils/ride_tracker_state.dart';
import 'live_ride_session.dart';
import 'live_socket.dart';
import 'ride_tracker_channel.dart';

/// The tracker's content for [session]'s ride now, or null when there is no
/// ride or my position is not known yet.
RideTrackerState? rideTrackerStateOf(LiveRideSession session, DateTime now) {
  final ride = session.ride;
  if (ride == null) return null;
  final sos = session.sos;
  return buildRideTrackerState(
    ride: ride,
    me: session.myPosition,
    route: session.route,
    upNext: session.upNext,
    riderCount: session.riderCount,
    lagging: session.lagging(),
    myId: session.myId,
    nameOf: session.nameOf,
    sos: sos.isEmpty ? null : (userId: sos.first.userId, name: sos.first.name),
    myTrail: session.myTrail,
    now: now,
  );
}

/// The lock-screen ride tracker, kept in step with [LiveRideSession].
///
/// It shows while a ride is in progress and the rider shares their
/// position. It can only be started with the app in front (iOS rules), so a
/// start missed in the background waits for the next return. Content goes
/// out when it changes, at most every [updateEvery], and at least every
/// [refreshEvery] so the lock screen never looks stale. It goes away when
/// the ride ends or stops moving, the rider stops sharing, location stops
/// working, or the rider signs out. Every failure is silent.
class RideTracker with WidgetsBindingObserver {
  RideTracker({
    LiveRideSession? session,
    RideTrackerPlatform? platform,
    DateTime Function()? clock,
    this.observeLifecycle = true,
  })  : _sessionArg = session,
        _platformArg = platform,
        _clock = clock ?? DateTime.now;

  static RideTracker? _instance;
  static RideTracker get instance => _instance ??= RideTracker();

  /// Puts a tracker with fakes in place for a test; null goes back to a real
  /// one.
  @visibleForTesting
  static set debugInstance(RideTracker? tracker) => _instance = tracker;

  final LiveRideSession? _sessionArg;
  final RideTrackerPlatform? _platformArg;
  final DateTime Function() _clock;

  /// Follows the app's lifecycle. Off in tests that drive it by hand.
  final bool observeLifecycle;

  /// Changes go out at most this often.
  static const Duration updateEvery = Duration(seconds: 5);

  /// Unchanged content goes out again this often.
  static const Duration refreshEvery = Duration(seconds: 60);

  /// iOS ends a tracker after eight hours: on return to the app one older
  /// than this is replaced with a fresh one.
  static const Duration restartAfter = Duration(hours: 7);

  /// A tap on the lock screen that arrived before its ride was up counts
  /// for this long.
  static const Duration openHeldFor = Duration(minutes: 2);

  LiveRideSession? _session;
  RideTrackerPlatform? _platform;
  StreamSubscription<String>? _openedSub;

  bool _started = false;
  bool _foreground = true;
  bool? _supported;

  /// Bumped by every [start] and [stop].
  int _run = 0;

  /// Bumped by every end, so a late start answer for an old tracker is
  /// dropped.
  int _gen = 0;

  /// The ride the tracker shows, once the phone said it started.
  String? _rideId;
  String? _startingFor;
  DateTime? _startedAt;

  /// A ride the phone refused a tracker for: not asked again until the
  /// app next comes to the front.
  String? _refused;

  RideTrackerState? _lastSent;
  DateTime? _lastSentAt;
  RideTrackerState? _pending;
  Timer? _throttle;
  Timer? _refresh;

  String? _heldOpen;
  DateTime? _heldOpenAt;

  /// Platform calls run one after another, in the order they were made.
  Future<void>? _ops;

  final StreamController<String> _openRide = StreamController<String>.broadcast();

  /// Ride ids whose tracker the rider tapped: open that ride's live map.
  Stream<String> get openRide => _openRide.stream;

  /// The ride the tracker shows, or null. For tests and screens.
  String? get rideId => _rideId;

  /// A rider is signed in and the main screen is up.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    final run = ++_run;
    final session = _session = _sessionArg ?? LiveRideSession.instance;
    final platform = _platform ??= _platformArg ?? MethodChannelRideTracker();
    if (observeLifecycle) {
      WidgetsBinding.instance.addObserver(this);
      final now = WidgetsBinding.instance.lifecycleState;
      if (now != null) _foreground = liveSocketWantedIn(now) != false;
    }
    _openedSub = platform.opened.listen(_onOpened);
    var ok = false;
    try {
      ok = await platform.isSupported();
    } catch (e) {
      debugPrint('[RideTracker] isSupported failed: $e');
    }
    if (run != _run) return;
    _supported = ok;
    if (!ok) return;
    // A tracker left over from an earlier run of the app.
    if (!session.active) await _endOn(platform);
    if (run != _run) return;
    session.addListener(_onSession);
    _onSession();
  }

  /// Sign-out, or the main screen going away: the tracker goes too.
  void stop() {
    if (!_started) return;
    _started = false;
    _run++;
    _session?.removeListener(_onSession);
    if (observeLifecycle) WidgetsBinding.instance.removeObserver(this);
    _openedSub?.cancel();
    _openedSub = null;
    _heldOpen = null;
    _end();
    _supported = null;
  }

  Future<T> _call<T>(Future<T> Function() f, T fallback) {
    final done = Completer<T>();
    _ops = (_ops ?? Future<void>.value()).then((_) async {
      try {
        done.complete(await f());
      } catch (e) {
        debugPrint('[RideTracker] call failed: $e');
        done.complete(fallback);
      }
    });
    return done.future;
  }

  RideTrackerState? _build() {
    final session = _session;
    if (session == null) return null;
    try {
      return rideTrackerStateOf(session, _clock());
    } catch (e) {
      debugPrint('[RideTracker] could not build: $e');
      return null;
    }
  }

  void _onSession() {
    if (!_started || _supported != true) return;
    final session = _session!;
    final id = session.rideId;
    final sharing = session.sharing;
    if (id == null ||
        sharing == LiveSharing.off ||
        // A car trip tracks nobody: no lock-screen tracker for it.
        sharing == LiveSharing.notUsed ||
        sharing == LiveSharing.noPermission ||
        sharing == LiveSharing.servicesOff) {
      _end();
      return;
    }
    _releaseHeldOpen(id);
    if ((_rideId != null && _rideId != id) ||
        (_startingFor != null && _startingFor != id)) {
      _end();
    }
    if (_startingFor != null) return;
    final state = _build();
    if (_rideId == null) {
      if (!_foreground || state == null || _refused == id) return;
      if (sharing != LiveSharing.on && sharing != LiveSharing.asleep) return;
      _start(id, state);
      return;
    }
    if (state != null) _queue(state);
  }

  void _start(String id, RideTrackerState state) {
    _startingFor = id;
    final gen = _gen;
    final platform = _platform!;
    unawaited(_call(() => platform.start(id, state), false).then((ok) {
      // Ended meanwhile: the end was queued after this start, and runs.
      if (gen != _gen || !_started) return;
      _startingFor = null;
      if (!ok) {
        _refused = id;
        return;
      }
      _rideId = id;
      _startedAt = _clock();
      _sent(state);
      // Catch up with anything that changed while it started.
      _onSession();
    }));
  }

  void _end() {
    final had = _rideId != null || _startingFor != null;
    _gen++;
    _rideId = null;
    _startingFor = null;
    _startedAt = null;
    _refused = null;
    _lastSent = null;
    _lastSentAt = null;
    _pending = null;
    _throttle?.cancel();
    _throttle = null;
    _refresh?.cancel();
    _refresh = null;
    final platform = _platform;
    if (had && platform != null) {
      unawaited(_endOn(platform));
    }
  }

  Future<bool> _endOn(RideTrackerPlatform platform) => _call(() async {
        await platform.end(immediate: true);
        return true;
      }, false);

  void _queue(RideTrackerState state) {
    if (state == _lastSent) {
      _pending = null;
      return;
    }
    _pending = state;
    if (_throttle != null) return;
    final last = _lastSentAt;
    final since = last == null ? updateEvery : _clock().difference(last);
    if (since >= updateEvery) {
      _flush();
    } else {
      _throttle = Timer(updateEvery - since, _flush);
    }
  }

  void _flush() {
    _throttle = null;
    final state = _pending;
    if (state == null || _rideId == null) return;
    _pending = null;
    _send(state);
  }

  void _send(RideTrackerState state) {
    _sent(state);
    final platform = _platform!;
    unawaited(_call<bool>(() => platform.update(state), false));
  }

  /// [state] is what the lock screen shows now: the next refresh is due
  /// [refreshEvery] from here.
  void _sent(RideTrackerState state) {
    _lastSent = state;
    _lastSentAt = _clock();
    _refresh?.cancel();
    _refresh = Timer(refreshEvery, _onRefresh);
  }

  void _onRefresh() {
    _refresh = null;
    if (_rideId == null) return;
    _throttle?.cancel();
    _throttle = null;
    final state = _pending ?? _build() ?? _lastSent;
    _pending = null;
    if (state != null) _send(state);
  }

  void _onOpened(String id) {
    if (!_started) return;
    if (id == _rideId || id == _session?.rideId) {
      _openRide.add(id);
      return;
    }
    // Launched by the tap: the ride is not up yet.
    _heldOpen = id;
    _heldOpenAt = _clock();
  }

  void _releaseHeldOpen(String rideId) {
    final held = _heldOpen;
    final at = _heldOpenAt;
    if (held == null || at == null) return;
    if (_clock().difference(at) > openHeldFor) {
      _heldOpen = null;
      return;
    }
    if (held != rideId) return;
    _heldOpen = null;
    _openRide.add(held);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wanted = liveSocketWantedIn(state);
    if (wanted == false) {
      _foreground = false;
    } else if (wanted == true && !_foreground) {
      _foreground = true;
      _refused = null;
      final at = _startedAt;
      // Close to iOS's eight hours: a fresh tracker in its place.
      if (_rideId != null && at != null && _clock().difference(at) > restartAfter) {
        _end();
      }
      _onSession();
    }
  }
}
