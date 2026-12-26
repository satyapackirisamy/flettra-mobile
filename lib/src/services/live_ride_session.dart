import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Its socket's onConnect is an extension that comes with this import.
import 'package:socket_io_client/socket_io_client.dart';

import '../utils/car_ride.dart';
import '../utils/lagging_riders.dart';
import '../utils/live_route.dart';
import '../utils/road_hazard.dart';
import '../utils/user_display.dart';
import 'api_hazards.dart';
import 'api_live.dart';
import 'api_service.dart';
import 'auth_service.dart';
import 'live_socket.dart';
import 'ride_hazards.dart';
import 'rides_changed.dart';

/// A point in degrees.
typedef LivePoint = ({double lat, double lng});

/// What the phone lets the app do with location, as read without asking.
enum LiveLocationAccess { granted, denied, blocked, servicesOff }

/// Where the rider's own position comes from.
///
/// [access] only reads. Nothing in [LiveRideSession] calls [request] or
/// [openSettings] on its own: only a control the rider taps does, and the
/// full live map asks once as it always has.
abstract class LiveLocationSource {
  Future<LiveLocationAccess> access();

  /// Shows the system prompt when permission is undecided. Never opens
  /// settings.
  Future<LiveLocationAccess> request();

  /// Opens the phone's location or app settings, for location that is off or
  /// was refused for good.
  Future<void> openSettings(LiveLocationAccess why);

  /// Positions for as long as the stream is listened to. [LiveRideSession]
  /// stops listening when the app goes away, except during a ride on iOS
  /// while the rider shares (see [LiveRideSession.keepsSharingInBackground]).
  Stream<LivePoint> watch();
}

class GeolocatorLocationSource implements LiveLocationSource {
  const GeolocatorLocationSource();

  static LiveLocationAccess _of(LocationPermission p) => switch (p) {
        LocationPermission.always ||
        LocationPermission.whileInUse =>
          LiveLocationAccess.granted,
        LocationPermission.deniedForever => LiveLocationAccess.blocked,
        _ => LiveLocationAccess.denied,
      };

  @override
  Future<LiveLocationAccess> access() async {
    try {
      final p = await Geolocator.checkPermission();
      final a = _of(p);
      if (a != LiveLocationAccess.granted) return a;
      if (!await Geolocator.isLocationServiceEnabled()) {
        return LiveLocationAccess.servicesOff;
      }
      return a;
    } catch (_) {
      return LiveLocationAccess.denied;
    }
  }

  @override
  Future<LiveLocationAccess> request() async {
    try {
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      final a = _of(p);
      if (a != LiveLocationAccess.granted) return a;
      if (!await Geolocator.isLocationServiceEnabled()) {
        return LiveLocationAccess.servicesOff;
      }
      return a;
    } catch (_) {
      return LiveLocationAccess.denied;
    }
  }

  @override
  Future<void> openSettings(LiveLocationAccess why) async {
    try {
      if (why == LiveLocationAccess.servicesOff) {
        await Geolocator.openLocationSettings();
      } else {
        await Geolocator.openAppSettings();
      }
    } catch (_) {}
  }

  /// On iOS the stream may go on in the background, with the system's blue
  /// location pill showing; that needs the `location` background mode in
  /// Info.plist, without which iOS keeps it to the foreground. Elsewhere the
  /// settings are as they always were.
  static LocationSettings get _settings =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
          ? AppleSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 10,
              allowBackgroundLocationUpdates: true,
              showBackgroundLocationIndicator: true,
              pauseLocationUpdatesAutomatically: false,
              activityType: ActivityType.automotiveNavigation,
            )
          : const LocationSettings(
              accuracy: LocationAccuracy.high, distanceFilter: 10);

  @override
  Stream<LivePoint> watch() =>
      Geolocator.getPositionStream(locationSettings: _settings)
          .map((p) => (lat: p.latitude, lng: p.longitude));
}

/// The ride's room on the server.
abstract class LiveChannel {
  /// Runs on every connect, reconnects included.
  void onConnected(void Function() handler);
  void listen(String event, void Function(dynamic data) handler);
  void emit(String event, Object? data);

  /// [when] is asked as the app goes away: true keeps the room joined in the
  /// background. Call before [start].
  void stayWhileAway(bool Function() when);

  /// The reason to stay in the background may have ended: leaves now if the
  /// app is away and [stayWhileAway]'s answer is no longer true.
  void recheckAway();

  /// Connects. Call after the handlers are in.
  void start();

  /// Drops the connection and comes straight back, so the server forgets this
  /// rider's position.
  void rejoin();
  void close();
}

/// [LiveChannel] over [LiveSocket]: it leaves while the app is in the
/// background and comes back on return, as every socket in the app does,
/// unless [stayWhileAway] says to stay at the moment the app goes away.
class SocketLiveChannel implements LiveChannel {
  SocketLiveChannel(this._live);

  final LiveSocket _live;
  bool Function()? _stay;

  static Future<LiveChannel?> open() async {
    final live = await LiveSocket.open();
    return live == null ? null : SocketLiveChannel(live);
  }

  @override
  void onConnected(void Function() handler) =>
      _live.socket.onConnect((_) => handler());

  @override
  void listen(String event, void Function(dynamic data) handler) =>
      _live.socket.on(event, handler);

  @override
  void emit(String event, Object? data) {
    if (_live.connected) _live.socket.emit(event, data);
  }

  @override
  void stayWhileAway(bool Function() when) => _stay = when;

  @override
  void recheckAway() => _live.recheckAway();

  @override
  void start() {
    _live.leaveWhileAway(stayWhileAway: _stay);
    _live.start();
  }

  @override
  void rejoin() => _live.rejoin();

  @override
  void close() => _live.close();
}

/// Where the rides the rider switched sharing off for are kept, so the
/// choice outlives a restart of the app.
abstract class LiveSharingStore {
  Future<Set<String>> load();
  Future<void> save(Set<String> rideIds);
}

/// [LiveSharingStore] in shared preferences.
class PrefsSharingStore implements LiveSharingStore {
  const PrefsSharingStore();

  static const String key = 'live_sharing_off_rides';

  @override
  Future<Set<String>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(key) ?? const <String>[]).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  @override
  Future<void> save(Set<String> rideIds) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (rideIds.isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setStringList(key, rideIds.toList()..sort());
      }
    } catch (_) {}
  }
}

/// My own last position and when it was read, on the phone's clock.
typedef LiveFix = ({double lat, double lng, DateTime at});

/// Where a rider was last seen, on the phone's own clock.
class LiveMember {
  const LiveMember({
    required this.userId,
    required this.name,
    required this.lat,
    required this.lng,
    required this.at,
  });

  final String userId;
  final String name;
  final double lat;
  final double lng;
  final DateTime at;

  LivePoint get point => (lat: lat, lng: lng);
}

/// An SOS sent by someone on the active ride.
class LiveSos {
  const LiveSos({
    required this.rideId,
    required this.userId,
    required this.name,
    required this.at,
    this.lat,
    this.lng,
  });

  final String rideId;
  final String userId;
  final String name;
  final double? lat;
  final double? lng;
  final DateTime at;

  bool get hasPosition => lat != null && lng != null;
}

/// The rider's own sharing, in words the screens can say as they are.
enum LiveSharing {
  /// Working out whether location may be read.
  checking,

  /// Sending this rider's position to the group.
  on,

  /// The rider switched sharing off for this ride.
  off,

  /// The app may not read location.
  noPermission,

  /// Location is off on the phone.
  servicesOff,

  /// Location is on but the app cannot reach the server, so nothing is sent.
  offline,

  /// The rider has stayed within [LiveRideSession.wakeMeters] for
  /// [LiveRideSession.stillAfter]: nothing is sent until they move or tap
  /// "Share now". The position stream stays open to notice the move.
  asleep,

  /// The ride does not use anyone's position: a car trip. The phone's
  /// location is never read for it and nothing is sent.
  notUsed,
}

/// What `POST /rides/:id/rest/end` came to.
enum RestEndResult {
  /// The ride is moving again.
  started,

  /// The server kept it resting (a "moved" check too early or too close).
  unchanged,

  /// The ride was not resting any more: someone else started it (409).
  notResting,
}

/// Statuses of a ride that is moving: the session runs for these. A paused
/// ride is on the road but not moving, and stops the session.
const Set<String> _moving = {'ongoing', 'in_progress', 'started'};

/// Statuses after which a ride never moves again.
const Set<String> _ended = {'completed', 'cancelled', 'canceled', 'deleted'};

/// One live ride for the whole app.
///
/// It runs whenever the app is open, a rider is signed in, and they are the
/// host or an accepted rider of a ride that is on the move; with several, the
/// one that started last. The full live map, the card on the ride page and
/// the floating window all read it, so riders count as sharing while the app
/// is open, not only while one screen is.
///
/// Location is read only when permission is already granted and location is
/// on. Asking is left to [turnOnLocation] and [askFromMap], which only a
/// rider's tap and the full map call; never in the background.
///
/// When the app goes to the background, the position stream stops and the
/// socket leaves as every socket in the app does, with one exception: where
/// [keepsSharingInBackground] (iOS), a rider whose sharing is on during a
/// ride in progress keeps sharing, GPS, heartbeat and the ride's live room
/// included. That is decided as the app goes away; once the ride ends or
/// stops moving, the rider switches sharing off, or location stops working,
/// everything stops as it would have, so the phone may suspend the app.
/// Android stays foreground only.
class LiveRideSession extends ChangeNotifier with WidgetsBindingObserver {
  LiveRideSession({
    LiveLocationSource? location,
    Future<LiveChannel?> Function()? openChannel,
    Future<List<Map<String, dynamic>>> Function()? loadMyRides,
    Future<String?> Function()? loadMyId,
    Future<Map<String, dynamic>?> Function(String rideId)? loadRide,
    DateTime Function()? clock,
    LiveSharingStore? sharingStore,
    double Function(LivePoint a, LivePoint b)? metersBetween,
    Future<LivePoint?> Function()? readPosition,
    Future<RestEndResult> Function(String rideId, String reason, LivePoint? at)?
        endRest,
    this.observeLifecycle = true,
    bool? keepsSharingInBackground,
    HazardApi? hazardApi,
  })  : keepsSharingInBackground = keepsSharingInBackground ??
            (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS),
        hazardApi = hazardApi ?? HazardApi.real,
        _meters = metersBetween ?? _defaultMeters,
        _readPosition = readPosition ?? _defaultReadPosition,
        _endRest = endRest ?? _defaultEndRest,
        _store = sharingStore ?? const PrefsSharingStore(),
        _location = location ?? const GeolocatorLocationSource(),
        _openChannel = openChannel ?? SocketLiveChannel.open,
        _loadMyRides = loadMyRides ?? _defaultMyRides,
        _loadMyId = loadMyId ?? _defaultMyId,
        _loadRide = loadRide ?? _defaultRide,
        _clock = clock ?? DateTime.now;

  static LiveRideSession? _instance;
  static LiveRideSession get instance => _instance ??= LiveRideSession();

  /// Puts a session with fakes in place for a test; null goes back to a real
  /// one.
  @visibleForTesting
  static set debugInstance(LiveRideSession? session) => _instance = session;

  final LiveSharingStore _store;
  final LiveLocationSource _location;
  final Future<LiveChannel?> Function() _openChannel;
  final Future<List<Map<String, dynamic>>> Function() _loadMyRides;
  final Future<String?> Function() _loadMyId;
  final Future<Map<String, dynamic>?> Function(String rideId) _loadRide;
  final DateTime Function() _clock;
  final double Function(LivePoint a, LivePoint b) _meters;
  final Future<LivePoint?> Function() _readPosition;
  final Future<RestEndResult> Function(String rideId, String reason, LivePoint? at)
      _endRest;

  /// The road hazard calls: the real ones, or a test's.
  final HazardApi hazardApi;

  /// Follows the app's lifecycle. Off in tests that drive it by hand.
  final bool observeLifecycle;

  /// Whether this phone may go on sharing in the background during a ride
  /// in progress: iOS only. Elsewhere sharing stops with the screen.
  final bool keepsSharingInBackground;

  /// How much of my own recent track [myTrail] keeps.
  static const Duration trailKept = Duration(minutes: 10);

  /// How often an unchanged position is sent again, so a rider who stopped
  /// still counts as there and "not moving" can be measured.
  static const Duration heartbeat = Duration(seconds: 60);

  /// How long a fallen-behind alert stays away once dismissed.
  static const Duration laggingQuiet = Duration(minutes: 15);

  /// A position goes out at most this often while moving slowly...
  static const Duration sendEvery = Duration(seconds: 5);

  /// ...or as soon as the rider has moved this far since the last one.
  static const double sendAfterMeters = 50;

  /// Screens hear about position traffic at most this often.
  static const Duration notifyEvery = Duration(seconds: 1);

  /// A rider who stays within [wakeMeters] of one spot this long stops
  /// sending. It is distance from a spot, not speed, so a crawl in traffic
  /// never counts as stopped.
  static const Duration stillAfter = Duration(minutes: 20);
  static const double wakeMeters = 200;

  /// The morning "moved" check for a resting ride reads a position at most
  /// this often.
  static const Duration restCheckEvery = Duration(minutes: 10);

  static double _defaultMeters(LivePoint a, LivePoint b) =>
      kmBetweenPoints(a.lat, a.lng, b.lat, b.lng) * 1000;

  /// One position, only when permission is already granted. Never asks:
  /// Geolocator throws instead of prompting when it is not.
  static Future<LivePoint?> _defaultReadPosition() async {
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 15)),
      );
      return (lat: p.latitude, lng: p.longitude);
    } catch (_) {
      return null;
    }
  }

  static Future<RestEndResult> _defaultEndRest(
          String rideId, String reason, LivePoint? at) =>
      ApiService().endRest(rideId, reason: reason, lat: at?.lat, lng: at?.lng);

  static Future<List<Map<String, dynamic>>> _defaultMyRides() async {
    final res = await ApiService().getMyRides();
    final raw = res.data;
    final list = raw is List
        ? raw
        : (raw is Map && raw['data'] is List ? raw['data'] as List : const []);
    return [for (final r in list) if (r is Map) Map<String, dynamic>.from(r)];
  }

  static Future<Map<String, dynamic>?> _defaultRide(String rideId) async {
    final res = await ApiService().getRideDetails(rideId);
    final data = res.data;
    return data is Map ? Map<String, dynamic>.from(data) : null;
  }

  static Future<String?> _defaultMyId() async {
    final user = await AuthService().getUser();
    final id = user['id']?.toString();
    return (id == null || id.isEmpty) ? null : id;
  }

  // ── State ────────────────────────────────────────────────────────────────

  bool _started = false;
  bool _foreground = true;
  String? _myId;

  /// Bumped by every [start] and [stop], so work begun for one signed-in
  /// account never lands in the next.
  int _account = 0;

  /// The newest status heard for each ride: from the server's `rideStatus`,
  /// my rides list, and the ride page's own loads. It beats the status of a
  /// ride object handed in, which may be old.
  final Map<String, String> _statuses = {};

  /// The newest status heard for [rideId], or null.
  String? statusOf(String rideId) => _statuses[rideId];

  /// Why each paused ride is paused, as last heard: `host` or `day_end`.
  final Map<String, String?> _pauseReasons = {};

  /// The newest pause reason heard for [rideId], or null.
  String? pauseReasonOf(String rideId) => _pauseReasons[rideId];

  /// Rides I am on that are resting for the night: paused by the server
  /// with `day_end`.
  final Set<String> _resting = {};

  /// Rides known to be mine: from my rides list and the ride page.
  final Set<String> _mine = {};

  /// When the "moved" check last read a position, by ride.
  final Map<String, DateTime> _restChecked = {};
  final Set<String> _restChecking = {};

  void _notePause(String id, String status, Object? reason) {
    final r = reason == null ? null : '$reason'.toLowerCase();
    _pauseReasons[id] = status == 'paused' ? r : null;
  }

  void _noteResting(String id, {required bool mine}) {
    if (mine && _statuses[id] == 'paused' && _pauseReasons[id] == 'day_end') {
      _resting.add(id);
      _mine.add(id);
    } else {
      _resting.remove(id);
    }
  }

  /// Moving rides I am on, by id.
  final Map<String, Map<String, dynamic>> _candidates = {};

  /// Rides the open full maps hold, the top one last. Only moving rides I
  /// am on are ever held.
  final List<Map<String, dynamic>> _heldStack = [];
  Map<String, dynamic>? get _held => _heldStack.isEmpty ? null : _heldStack.last;

  Map<String, dynamic>? _ride;
  String? _rideId;
  RouteLine? _line;
  List<NamedPoint> _stops = const [];
  NamedPoint? _destination;

  /// Bumped on every teardown, so late async work for an old ride is dropped.
  int _gen = 0;
  LiveChannel? _channel;
  bool _connecting = false;
  StreamSubscription<LivePoint>? _posSub;

  /// When the position stream now open was opened.
  DateTime? _watchingSince;
  Timer? _beat;
  LiveFix? _myFix;
  LiveFix? _lastSentFix;
  LiveSharing _sharing = LiveSharing.checking;

  /// My own fixes over the last [trailKept], oldest first.
  final List<LiveFix> _trail = [];

  /// Sharing went on when the app went away (see [keepsSharingInBackground]).
  bool _keptAway = false;

  /// Rides the rider switched sharing off for, until switched back on. Kept
  /// in [_store]; [_offLoad] reads it once.
  final Set<String> _sharingOff = {};
  Future<void>? _offLoad;

  Timer? _notifyTimer;
  bool _notifyPending = false;

  final Map<String, LiveMember> _members = {};
  final Map<String, List<RiderFix>> _history = {};

  /// Phone clock minus server clock, as best seen so far.
  Duration? _skew;

  final List<LiveSos> _sos = [];
  final Map<String, DateTime> _laggingQuietUntil = {};

  /// The road hazards along the active ride. Read when the ride comes up and
  /// when the app returns; the live room keeps them current in between.
  RideHazards? _hazards;

  final Set<Object> _floatBlockers = {};
  String? _floatDismissedFor;

  /// Open ride chats, by the ride they belong to.
  final Map<Object, String> _chatReaders = {};

  // ── Reading ──────────────────────────────────────────────────────────────

  String? get myId => _myId;
  bool get foreground => _foreground;

  /// The active ride, or null when the session is idle.
  Map<String, dynamic>? get ride => _ride;
  String? get rideId => _rideId;
  bool get active => _rideId != null;

  RouteLine? get route => _line;

  String? _polyline;
  final Map<int, List<LivePoint>> _previews = {};

  /// Each rider's progress along the route last time it was measured.
  final Map<String, double> _progress = {};

  /// The route cut down to at most [max] points for a small map, worked out
  /// once per route.
  List<LivePoint> routePreview({int max = 240}) {
    final line = _line;
    if (line == null) return const [];
    return _previews[max] ??=
        thinRoute([for (final p in line.points) (lat: p.lat, lng: p.lng)], max: max);
  }
  List<NamedPoint> get stops => _stops;
  NamedPoint? get destination => _destination;

  /// The host and the accepted riders.
  List<Map<String, dynamic>> get participants => participantsOf(_ride);

  static List<Map<String, dynamic>> participantsOf(Map? ride) {
    if (ride == null) return const [];
    final out = <Map<String, dynamic>>[];
    final d = ride['driver'];
    if (d is Map && d['id'] != null) out.add(Map<String, dynamic>.from(d));
    final p = ride['passengers'];
    if (p is List) {
      for (final x in p) {
        if (x is Map && x['id'] != null && !out.any((o) => '${o['id']}' == '${x['id']}')) {
          out.add(Map<String, dynamic>.from(x));
        }
      }
    }
    return out;
  }

  Map<String, LiveMember> get members => Map.unmodifiable(_members);
  int get sharingCount => _members.length;
  int get riderCount {
    final n = participants.length;
    return n < _members.length ? _members.length : n;
  }

  /// What the rider's own sharing amounts to. "On" only while a position can
  /// actually reach the server.
  /// Whether the active ride shows where its riders are. A car trip does
  /// not: its map is the route, hazards and weather only.
  bool get sharesPositions => ridesWithLivePositions(_ride);

  LiveSharing get sharing {
    if (_rideId != null && !sharesPositions) return LiveSharing.notUsed;
    return _sharing == LiveSharing.on && _channel == null
        ? (_connecting ? LiveSharing.checking : LiveSharing.offline)
        : _sharing;
  }

  /// My own last fix with its time, for an SOS that must not pass an old
  /// position off as current.
  LiveFix? get myFix => _myFix;

  /// Where I am now, for a hazard reported from here: my last fix when it
  /// is no older than [maxAge], or when it came from the position stream
  /// that is still open. That stream reports every move of ten metres, so
  /// its silence means I have not moved. Null otherwise. Only reads what
  /// the session already has; never asks.
  LivePoint? currentPosition({Duration maxAge = const Duration(minutes: 2)}) {
    final f = _myFix;
    if (f == null) return null;
    final since = _watchingSince;
    final watched = _posSub != null && since != null && !f.at.isBefore(since);
    if (!watched && _clock().difference(f.at) > maxAge) return null;
    return (lat: f.lat, lng: f.lng);
  }

  /// My own fixes over the last [trailKept], oldest first, for my speed.
  List<LiveFix> get myTrail => List.unmodifiable(_trail);

  /// True while the app is in the background and this phone still shares
  /// (see [keepsSharingInBackground]).
  bool get sharingInBackground => !_foreground && _keptAway;

  /// Where I am: my own last fix, else what the server has for me.
  LivePoint? get myPosition {
    final f = _myFix;
    if (f != null) return (lat: f.lat, lng: f.lng);
    final m = _myId == null ? null : _members[_myId];
    return m?.point;
  }

  /// The next stop or the destination, when it can be worked out.
  UpNext? get upNext => _ride == null
      ? null
      : upNextFor(
          me: myPosition, stops: _stops, line: _line, destination: _destination);

  List<RiderFix> historyOf(String userId) =>
      List.unmodifiable(_history[userId] ?? const <RiderFix>[]);

  /// How long [userId] has stayed put, from their recent positions.
  Duration stoppedFor(String userId) {
    final h = _history[userId];
    return h == null ? Duration.zero : stillFor(h);
  }

  /// Riders who have fallen behind now, leaving out the ones dismissed in
  /// the last [laggingQuiet].
  List<LaggingRider> lagging() {
    final now = _clock();
    final dest = _destination;
    return laggingRiders(
      fixes: [
        for (final m in _members.values)
          (userId: m.userId, lat: m.lat, lng: m.lng, at: m.at),
      ],
      now: now,
      route: _line,
      destination: dest == null ? null : (lat: dest.lat, lng: dest.lng),
      progress: _progress,
    ).where((l) {
      final until = _laggingQuietUntil[l.userId];
      return until == null || now.isAfter(until);
    }).toList();
  }

  void dismissLagging(String userId) {
    _laggingQuietUntil[userId] = _clock().add(laggingQuiet);
    notifyListeners();
  }

  /// The road hazards along the active ride, or null while idle.
  RideHazards? get hazards => _hazards;

  /// The nearest hazard within 5 km ahead of me on the route, for a
  /// heads-up. Null when there is none or it cannot be known.
  HazardAhead? get hazardAhead =>
      _hazards?.ahead(me: myPosition, line: _line);

  /// SOS messages for the active ride, newest first.
  List<LiveSos> get sos => List.unmodifiable(_sos.reversed);

  void dismissSos(LiveSos s) {
    if (_sos.remove(s)) notifyListeners();
  }

  /// A first name for [userId], from the ride's riders or the server.
  String nameOf(String userId) {
    for (final p in participants) {
      if ('${p['id']}' == userId) {
        final n = userName(p, fallback: '');
        if (n.isNotEmpty) return n;
      }
    }
    return _members[userId]?.name ?? 'A rider';
  }

  /// [userId]'s profile picture as the ride gave it (`GET /rides/:id`), or
  /// null when they have none. The socket sends no photos; this is the
  /// lookup the live maps draw rider pins from.
  String? photoOf(String userId) => photosOf(_ride)[userId];

  /// Each rider's raw profile picture value, by id, from [ride]'s host and
  /// riders. Riders without one are left out.
  static Map<String, String> photosOf(Map? ride) => {
        for (final p in participantsOf(ride))
          if ('${p['profilePicture'] ?? ''}'.trim().isNotEmpty)
            '${p['id']}': '${p['profilePicture']}'.trim(),
      };

  // ── The floating window ──────────────────────────────────────────────────

  /// True while a screen that shows the live map itself is in front.
  bool get floatBlocked => _floatBlockers.isNotEmpty;
  bool get floatDismissed => _floatDismissedFor != null && _floatDismissedFor == _rideId;

  void blockFloat(Object token) {
    if (_floatBlockers.add(token)) _notifySoon();
  }

  void unblockFloat(Object token) {
    if (_floatBlockers.remove(token)) _notifySoon();
  }

  /// The close button: hidden until the rider next opens the ride's page or
  /// closes its full map.
  void dismissFloat() {
    _floatDismissedFor = _rideId;
    notifyListeners();
  }

  /// The ride's page was opened or its full map closed: the window may come
  /// back.
  void restoreFloat(String rideId) {
    if (_floatDismissedFor == rideId) {
      _floatDismissedFor = null;
      _notifySoon();
    }
  }

  /// A ride's chat is open ([rideId]) or closed (null). The ride page counts
  /// no unread messages for a chat the rider is reading.
  void readingChat(Object token, String? rideId) {
    if (rideId == null) {
      _chatReaders.remove(token);
    } else {
      _chatReaders[token] = rideId;
    }
  }

  bool isReadingChat(String rideId) => _chatReaders.containsValue(rideId);

  // Blockers come and go from build phases; tell listeners after the frame.
  bool _notifyQueued = false;
  void _notifySoon() {
    if (_notifyQueued) return;
    _notifyQueued = true;
    scheduleMicrotask(() {
      _notifyQueued = false;
      notifyListeners();
    });
  }

  // ── Starting and stopping ────────────────────────────────────────────────

  /// A rider is signed in and the main screen is up.
  Future<void> start({String? myId}) async {
    if (_started) return;
    _started = true;
    final account = ++_account;
    if (observeLifecycle) {
      WidgetsBinding.instance.addObserver(this);
      final now = WidgetsBinding.instance.lifecycleState;
      if (now != null) _foreground = liveSocketWantedIn(now) != false;
    }
    _myId ??= myId;
    await _loadOff();
    if (account != _account) return;
    if (_myId == null) {
      String? id;
      try {
        id = await _loadMyId();
      } catch (_) {}
      if (account != _account) return;
      _myId = id;
    }
    await refresh();
  }

  Future<void> _loadOff() {
    return _offLoad ??= () async {
      final account = _account;
      final saved = await _store.load();
      if (account == _account) _sharingOff.addAll(saved);
    }();
  }

  void _saveOff() => unawaited(_store.save({..._sharingOff}));

  /// Sign-out: everything goes, GPS and socket included.
  void stop() {
    _account++;
    final wasStarted = _started;
    _started = false;
    // The next account starts with nothing of this one's, kept or not.
    _offLoad = null;
    final hadOff = _sharingOff.isNotEmpty;
    _sharingOff.clear();
    unawaited(_store.save(const {}));
    if (!wasStarted && _rideId == null && _held == null && !hadOff) return;
    if (observeLifecycle) WidgetsBinding.instance.removeObserver(this);
    _candidates.clear();
    _heldStack.clear();
    _statuses.clear();
    _pauseReasons.clear();
    _resting.clear();
    _mine.clear();
    _restChecked.clear();
    _laggingQuietUntil.clear();
    _floatDismissedFor = null;
    _myId = null;
    _tearDown();
    notifyListeners();
  }

  /// Reads which of my rides are moving. Runs on start, on return to the
  /// app, and when a ride's status push arrives: there is no polling.
  Future<void> refresh() async {
    if (!_started) return;
    final account = _account;
    // Offline at the start: try the socket again.
    if (_rideId != null && _channel == null) unawaited(_connect(_gen));
    List<Map<String, dynamic>> rides;
    try {
      rides = await _loadMyRides();
    } catch (_) {
      return; // Offline: keep what is known.
    }
    // A ride I left stays in my rides while I have expenses in it. I am not
    // on it: it must never run the session or send my position again.
    rides = [
      for (final r in rides)
        if (r['youLeft'] != true) r,
    ];
    if (!_started || account != _account) return;
    _resting.clear();
    for (final r in rides) {
      final status = '${r['status'] ?? ''}'.toLowerCase();
      if (r['id'] != null && status.isNotEmpty) {
        final id = '${r['id']}';
        _statuses[id] = status;
        _notePause(id, status, r['pauseReason']);
        _mine.add(id);
        _noteResting(id, mine: true);
      }
    }
    _candidates
      ..clear()
      ..addEntries([
        for (final r in rides)
          if (_isMoving(r) && r['id'] != null) MapEntry('${r['id']}', r),
      ]);
    // A held ride that stopped moving is let go; its map turns read-only.
    _heldStack.removeWhere((h) {
      final fresh = rides.where((r) => '${r['id']}' == '${h['id']}');
      return fresh.isNotEmpty && !_isMoving(fresh.first);
    });
    // "Sharing off" is kept only for rides that may still move.
    final live = {
      for (final r in rides)
        if (!_ended.contains('${r['status'] ?? ''}'.toLowerCase())) '${r['id']}',
    };
    final before = _sharingOff.length;
    _sharingOff.removeWhere((id) => !live.contains(id));
    if (_sharingOff.length != before) _saveOff();
    _sync();
    if (_foreground && _resting.isNotEmpty) unawaited(wakeIfMoved());
  }

  /// The server says [rideId] is now [status]. Sharing stops at once when
  /// the ride stops moving, without waiting for a push.
  void _onStatus(dynamic data) {
    if (data is! Map) return;
    noteStatus('${data['rideId'] ?? ''}', '${data['status'] ?? ''}',
        pauseReason: data['pauseReason']);
  }

  /// [rideId] is now [status], as the server said: on the session's own
  /// socket, or on a screen's.
  /// [pauseReason] is `host` or `day_end` for a paused ride.
  void noteStatus(String id, String status, {Object? pauseReason}) {
    status = status.toLowerCase();
    if (id.isEmpty || status.isEmpty) return;
    final wasReason = _pauseReasons[id];
    _notePause(id, status, pauseReason);
    final changed = _statuses[id] != status || wasReason != _pauseReasons[id];
    _statuses[id] = status;
    _noteResting(id, mine: _mine.contains(id));
    if (!_moving.contains(status)) {
      _candidates.remove(id);
      _heldStack.removeWhere((h) => '${h['id']}' == id);
      if (_ended.contains(status) && _sharingOff.remove(id)) _saveOff();
    } else {
      final c = _candidates[id];
      if (c != null) _candidates[id] = {...c, 'status': status};
    }
    _sync();
    if (changed) notifyListeners();
    // A ride that ended or was deleted elsewhere drops out of the lists.
    if (changed && _ended.contains(status)) notifyRidesChanged();
    unawaited(refresh());
  }

  /// A ride page loaded [ride]. [member] is whether I am its host or an
  /// accepted rider.
  void considerRide(Map<String, dynamic> ride, {required bool member}) {
    final id = ride['id']?.toString();
    if (id == null || id.isEmpty) return;
    final status = '${ride['status'] ?? ''}'.toLowerCase();
    if (status.isNotEmpty) {
      _statuses[id] = status;
      _notePause(id, status, ride['pauseReason']);
    }
    if (member) {
      _mine.add(id);
    } else {
      // I left it, or the host removed me: it is no longer one of mine.
      _mine.remove(id);
    }
    _noteResting(id, mine: member);
    final moving = member && _isMoving(ride);
    if (moving) {
      _candidates[id] = ride;
    } else {
      _candidates.remove(id);
    }
    for (var i = 0; i < _heldStack.length; i++) {
      if ('${_heldStack[i]['id']}' == id) _heldStack[i] = ride;
    }
    if (!moving) _heldStack.removeWhere((h) => '${h['id']}' == id);
    if (_ended.contains('${ride['status'] ?? ''}'.toLowerCase()) &&
        _sharingOff.remove(id)) {
      _saveOff();
    }
    if (_started || _held != null) _sync();
  }

  /// Whether the full map may run the session for [ride]: I am its host or
  /// an accepted rider, and it is moving.
  bool canHold(Map<String, dynamic> ride, {String? myId}) {
    final me = myId ?? _myId;
    if (me == null || !_moving.contains(_freshStatus(ride))) return false;
    return participantsOf(ride).any((p) => '${p['id']}' == me);
  }

  /// [ride]'s status as last heard, else as the object says.
  String _freshStatus(Map ride) =>
      _statuses['${ride['id']}'] ?? '${ride['status'] ?? ''}'.toLowerCase();

  /// The full live map is open on [ride]: run for it until [release]. Only
  /// for a moving ride I am on; anything else returns false and changes
  /// nothing, so the map opens read-only.
  bool hold(Map<String, dynamic> ride, {String? myId}) {
    final id = ride['id']?.toString();
    if (id == null || id.isEmpty || !canHold(ride, myId: myId)) return false;
    _myId ??= myId;
    _heldStack.add({...ride, 'status': _freshStatus(ride)});
    _sync();
    return true;
  }

  /// A full map that [hold] [rideId] closed. Lets go of that one hold only.
  void release(String rideId) {
    final i = _heldStack.lastIndexWhere((h) => '${h['id']}' == rideId);
    if (i < 0) return;
    _heldStack.removeAt(i);
    // The map is being taken down: listeners hear of it after the frame.
    _sync(notify: _notifySoon);
  }

  static bool _isMoving(Map ride) =>
      _moving.contains('${ride['status'] ?? ''}'.toLowerCase());

  static DateTime _startedAt(Map r) =>
      DateTime.tryParse('${r['actualStartTime'] ?? ''}') ??
      DateTime.tryParse('${r['departureDate'] ?? ''}') ??
      DateTime.fromMillisecondsSinceEpoch(0);

  Map<String, dynamic>? _pick() {
    if (_candidates.isEmpty) return null;
    final list = _candidates.values.toList()
      ..sort((a, b) => _startedAt(b).compareTo(_startedAt(a)));
    return list.first;
  }

  void _sync({void Function()? notify}) {
    final want = _held ?? (_started ? _pick() : null);
    final wantId = want?['id']?.toString();
    if (wantId != _rideId) {
      _tearDown();
      if (want != null) _bringUp(want);
      (notify ?? notifyListeners)();
    } else if (want != null && !identical(want, _ride)) {
      _setRide(_keepRoute(want));
      (notify ?? notifyListeners)();
    }
  }

  static bool _noRoute(Object? polyline) =>
      polyline == null || '$polyline'.isEmpty || '$polyline' == 'null';

  /// [ride], the session's ride again, with the route already known when it
  /// comes without one: my rides list leaves the route out, which is not the
  /// route going away. Put back where it came from, so the next sync finds
  /// it the same and tells no one.
  Map<String, dynamic> _keepRoute(Map<String, dynamic> ride) {
    final known = _polyline;
    if (_noRoute(known) || !_noRoute(ride['routePolyline'])) return ride;
    final kept = {...ride, 'routePolyline': known};
    final id = '${ride['id']}';
    if (identical(_candidates[id], ride)) _candidates[id] = kept;
    for (var i = 0; i < _heldStack.length; i++) {
      if (identical(_heldStack[i], ride)) _heldStack[i] = kept;
    }
    return kept;
  }

  void _setRide(Map<String, dynamic> ride) {
    _ride = ride;
    final polyline = ride['routePolyline']?.toString();
    if (polyline != _polyline || _line == null) {
      _polyline = polyline;
      _line = RouteLine.decode(polyline);
      _previews.clear();
      _progress.clear();
    }
    _stops = rideStopsOf(ride);
    _destination = rideDestinationOf(ride, line: _line);
  }

  void _bringUp(Map<String, dynamic> ride) {
    final gen = ++_gen;
    _setRide(ride);
    _rideId = '${ride['id']}';
    _sharing = LiveSharing.checking;
    _hazards = RideHazards(rideId: _rideId!, api: hazardApi, clock: _clock)
      ..addListener(_onHazards);
    unawaited(_hazards!.refresh());
    unawaited(_connect(gen));
    if (_foreground) unawaited(_startLocation(gen));
    // My rides list leaves the route out: without it the small maps would
    // start on the middle of the country. Read the whole ride once.
    final polyline = '${ride['routePolyline'] ?? ''}';
    if (polyline.isEmpty || polyline == 'null') unawaited(_loadFull(gen, _rideId!));
  }

  Future<void> _loadFull(int gen, String id) async {
    Map<String, dynamic>? full;
    try {
      full = await _loadRide(id);
    } catch (_) {
      return;
    }
    if (full == null || gen != _gen || _rideId != id) return;
    final merged = {..._ride ?? const <String, dynamic>{}, ...full, 'id': id};
    if (_candidates.containsKey(id)) _candidates[id] = merged;
    for (var i = 0; i < _heldStack.length; i++) {
      if ('${_heldStack[i]['id']}' == id) _heldStack[i] = merged;
    }
    final status = '${full['status'] ?? ''}'.toLowerCase();
    if (status.isNotEmpty && status != _statuses[id]) {
      noteStatus(id, status, pauseReason: full['pauseReason']);
    } else {
      _sync();
    }
  }

  void _tearDown() {
    _gen++;
    final id = _rideId;
    if (id != null) _channel?.emit('leaveRideLive', id);
    _channel?.close();
    _channel = null;
    _connecting = false;
    _stopLocation();
    _keptAway = false;
    _notifyTimer?.cancel();
    _notifyTimer = null;
    _notifyPending = false;
    _myFix = null;
    _lastSentFix = null;
    _trail.clear();
    _anchor = null;
    _anchorAt = null;
    _members.clear();
    _history.clear();
    _sos.clear();
    _hazards?.removeListener(_onHazards);
    _hazards?.dispose();
    _hazards = null;
    _skew = null;
    _ride = null;
    _rideId = null;
    _line = null;
    _polyline = null;
    _previews.clear();
    _progress.clear();
    _stops = const [];
    _destination = null;
    _sharing = LiveSharing.checking;
  }

  Future<void> _connect(int gen) async {
    if (_connecting || _channel != null || gen != _gen) return;
    _connecting = true;
    LiveChannel? ch;
    try {
      ch = await _openChannel();
    } catch (_) {
      ch = null;
    }
    if (gen != _gen) {
      ch?.close();
      return;
    }
    _connecting = false;
    // Offline: [refresh] and the return to the app try again.
    if (ch == null) return;
    final id = _rideId!;
    _channel = ch;
    var connectedBefore = false;
    ch.onConnected(() {
      // Back after a gap: hazards reported meanwhile were missed.
      if (connectedBefore) unawaited(_hazards?.refresh());
      connectedBefore = true;
      // The live room only: joining the chat room would count this phone
      // as reading the chat, and the server would send no chat pushes.
      ch!.emit('joinRideLive', id);
      ch.emit('getMemberLocations', id);
      // The server forgets a position when a connection closes.
      final f = _myFix;
      if (f != null && _sharing == LiveSharing.on) _send(f);
    });
    ch.listen('memberLocations', (data) {
      if (gen == _gen) _onLocations(data);
    });
    ch.listen('rideSos', (data) {
      if (gen == _gen) _onSos(data);
    });
    ch.listen('rideStatus', (data) {
      if (gen == _gen) _onStatus(data);
    });
    ch.listen('roadHazard', (data) {
      if (gen == _gen) _hazards?.receive(data);
    });
    // In the background the room stays only while my position still goes.
    ch.stayWhileAway(() => gen == _gen && _mayShareAway);
    ch.start();
    notifyListeners();
  }

  // ── Location ─────────────────────────────────────────────────────────────

  Future<void> _startLocation(int gen, {bool askFirst = false}) async {
    final id = _rideId;
    if (id == null) return;
    // A car trip: the phone's location is never asked for or read.
    if (!sharesPositions) {
      _stopLocation();
      _setSharing(LiveSharing.notUsed);
      return;
    }
    await _loadOff();
    if (gen != _gen) return;
    if (_sharingOff.contains(id)) {
      _setSharing(LiveSharing.off);
      return;
    }
    LiveLocationAccess access;
    try {
      access = askFirst ? await _location.request() : await _location.access();
    } catch (_) {
      access = LiveLocationAccess.denied;
    }
    if (gen != _gen || !_foreground || _sharingOff.contains(id)) return;
    if (access != LiveLocationAccess.granted) {
      _stopLocation();
      _setSharing(access == LiveLocationAccess.servicesOff
          ? LiveSharing.servicesOff
          : LiveSharing.noPermission);
      return;
    }
    if (_posSub == null) {
      _watchingSince = _clock();
      _posSub = _location.watch().listen(
        (p) {
          if (gen == _gen) _onFix(p);
        },
        onError: (_) {
          if (gen != _gen) return;
          _stopLocation();
          _setSharing(LiveSharing.noPermission);
          _checkAway();
        },
      );
      _beat = Timer.periodic(heartbeat, (_) => _onBeat());
    }
    // Back on screen or the map opened: a rider who is still stays asleep.
    _setSharing(_still(_clock()) ? LiveSharing.asleep : LiveSharing.on);
  }

  void _stopLocation() {
    _posSub?.cancel();
    _posSub = null;
    _watchingSince = null;
    _beat?.cancel();
    _beat = null;
  }

  /// True while the GPS stream is open. For tests.
  @visibleForTesting
  bool get watchingPosition => _posSub != null;

  void _setSharing(LiveSharing s) {
    if (_sharing == s) return;
    _sharing = s;
    _checkAway();
    notifyListeners();
  }

  /// Whether sharing may go on with the app in the background: the phone
  /// allows it, a ride is in progress, my GPS is running, and my sharing is
  /// on (or asleep, which still watches for a move).
  bool get _mayShareAway {
    if (!keepsSharingInBackground || _posSub == null) return false;
    final ride = _ride;
    if (_rideId == null || ride == null || !_moving.contains(_freshStatus(ride))) {
      return false;
    }
    final s = sharing;
    return s == LiveSharing.on || s == LiveSharing.asleep;
  }

  /// In the background, once sharing may not go on any more: the GPS stops
  /// and the room leaves, as they would have when the app went away.
  void _checkAway() {
    if (_foreground || !_keptAway || _mayShareAway) return;
    _keptAway = false;
    _stopLocation();
    _channel?.recheckAway();
  }

  /// Where the rider has stayed within [wakeMeters] of, and since when.
  LivePoint? _anchor;
  DateTime? _anchorAt;

  bool _still(DateTime now) {
    final at = _anchorAt;
    return at != null && now.difference(at) >= stillAfter;
  }

  void _onFix(LivePoint p) {
    final fix = (lat: p.lat, lng: p.lng, at: _clock());
    _myFix = fix;
    _trail
      ..add(fix)
      ..removeWhere((f) => fix.at.difference(f.at) > trailKept);
    final anchor = _anchor;
    if (anchor == null || _meters(anchor, p) > wakeMeters) {
      _anchor = p;
      _anchorAt = fix.at;
      if (_sharing == LiveSharing.asleep) {
        // Moved: awake again, and the group hears at once.
        _sharing = LiveSharing.on;
        _send(fix);
        _notifyPositions();
        notifyListeners();
        return;
      }
    }
    if (_sharing == LiveSharing.asleep) {
      _notifyPositions();
      return;
    }
    if (_sharing == LiveSharing.on && _still(fix.at)) {
      _setSharing(LiveSharing.asleep);
      return;
    }
    // The first fix goes at once; then every [sendEvery] or [sendAfterMeters],
    // whichever comes first.
    final last = _lastSentFix;
    if (last == null ||
        fix.at.difference(last.at) >= sendEvery ||
        kmBetweenPoints(last.lat, last.lng, fix.lat, fix.lng) * 1000 >= sendAfterMeters) {
      _send(fix);
    }
    _notifyPositions();
  }

  void _onBeat() {
    final f = _myFix;
    final last = _lastSentFix;
    if (_sharing != LiveSharing.on) return;
    final now = _clock();
    // A still phone sends no fixes: the heartbeat is what notices.
    if (_still(now)) {
      _setSharing(LiveSharing.asleep);
      return;
    }
    if (f == null) return;
    if (last != null &&
        now.difference(last.at) < heartbeat - const Duration(seconds: 10)) {
      return;
    }
    // A newer fix held back by the throttle goes now; else the same place again.
    _send((lat: f.lat, lng: f.lng, at: now));
  }

  void _send(LiveFix f) {
    final id = _rideId;
    final ch = _channel;
    if (id == null || ch == null || !sharesPositions) return;
    ch.emit('updateMemberLocation', {'rideId': id, 'lat': f.lat, 'lng': f.lng});
    _lastSentFix = (lat: f.lat, lng: f.lng, at: _clock());
  }

  /// Position traffic tells screens at most once per [notifyEvery]: the first
  /// change at once, the rest together at the end of the second.
  void _notifyPositions() {
    if (_notifyTimer != null) {
      _notifyPending = true;
      return;
    }
    notifyListeners();
    _notifyTimer = Timer(notifyEvery, () {
      _notifyTimer = null;
      if (_notifyPending) {
        _notifyPending = false;
        notifyListeners();
      }
    });
  }

  /// "Turn on location" or the sharing switch: asks, or opens settings when
  /// asking cannot help. Only ever called from a rider's tap. True once
  /// sharing.
  Future<bool> turnOnLocation() async {
    if (!sharesPositions) return false;
    final id = _rideId;
    if (id != null && _sharingOff.remove(id)) _saveOff();
    var access = await _safe(_location.access);
    if (access == LiveLocationAccess.denied) {
      access = await _safe(_location.request);
    }
    if (access == LiveLocationAccess.blocked ||
        access == LiveLocationAccess.servicesOff) {
      await _location.openSettings(access);
      // Back from settings: the resume check picks it up.
    }
    if (id != null && _rideId == id) await _startLocation(_gen);
    notifyListeners();
    return _sharing == LiveSharing.on || _sharing == LiveSharing.asleep;
  }

  /// "Share now" while asleep: sending starts again from here, and the
  /// still clock starts over.
  void shareNow() {
    if (_sharing != LiveSharing.asleep) return;
    final now = _clock();
    final f = _myFix;
    _anchor = f == null ? null : (lat: f.lat, lng: f.lng);
    _anchorAt = f == null ? null : now;
    _sharing = LiveSharing.on;
    if (f != null) _send((lat: f.lat, lng: f.lng, at: now));
    notifyListeners();
  }

  // ── Resting rides ────────────────────────────────────────────────────────

  /// India time, worked out from UTC rather than the phone's own zone.
  static DateTime indiaTime(DateTime t) =>
      t.toUtc().add(const Duration(hours: 5, minutes: 30));

  /// The morning "moved" check: for each resting ride I am on (or only
  /// [rideId]), from 03:00 India time, with location already allowed, read
  /// one position and ask the server to start the day. Never asks for
  /// permission; reads at most once per [restCheckEvery] per ride. True when
  /// the server started a ride.
  Future<bool> wakeIfMoved({String? rideId}) async {
    final ids = rideId == null
        ? _resting.toList()
        : [if (_resting.contains(rideId)) rideId];
    var started = false;
    for (final id in ids) {
      if (await _wakeOne(id)) started = true;
    }
    return started;
  }

  Future<bool> _wakeOne(String id) async {
    final account = _account;
    final now = _clock();
    if (indiaTime(now).hour < 3) return false;
    final last = _restChecked[id];
    if (last != null && now.difference(last) < restCheckEvery) return false;
    if (!_restChecking.add(id)) return false;
    try {
      if (await _safe(_location.access) != LiveLocationAccess.granted) {
        return false;
      }
      if (account != _account || !_resting.contains(id)) return false;
      _restChecked[id] = now;
      LivePoint? at;
      try {
        at = await _readPosition();
      } catch (_) {
        at = null;
      }
      if (at == null || account != _account) return false;
      RestEndResult result;
      try {
        result = await _endRest(id, 'moved', at);
      } catch (_) {
        return false;
      }
      if (account != _account) return false;
      if (result == RestEndResult.started) {
        noteStatus(id, 'ongoing');
        return true;
      }
      if (result == RestEndResult.notResting) unawaited(refresh());
      return false;
    } finally {
      _restChecking.remove(id);
    }
  }

  /// The full live map asks for location once when it opens, as it always
  /// has: the system prompt when undecided, nothing more.
  Future<void> askFromMap() async {
    final id = _rideId;
    if (id == null || _sharingOff.contains(id)) return;
    // A car trip: nothing to ask. The phone's location is not used.
    if (!sharesPositions) {
      await _startLocation(_gen);
      return;
    }
    if (await _safe(_location.access) == LiveLocationAccess.denied) {
      await _startLocation(_gen, askFirst: true);
    } else {
      await _startLocation(_gen);
    }
  }

  static Future<LiveLocationAccess> _safe(
      Future<LiveLocationAccess> Function() f) async {
    try {
      return await f();
    } catch (_) {
      return LiveLocationAccess.denied;
    }
  }

  /// The "Share my location" switch for the active ride.
  Future<void> setSharing(bool on) async {
    final id = _rideId;
    if (id == null || !sharesPositions) return;
    if (on) {
      await turnOnLocation();
      return;
    }
    _sharingOff.add(id);
    _saveOff();
    _stopLocation();
    _myFix = null;
    _lastSentFix = null;
    _trail.clear();
    _anchor = null;
    _anchorAt = null;
    if (_myId != null) _members.remove(_myId);
    // Leaving and coming back makes the server drop my last position.
    _channel?.rejoin();
    _sharing = LiveSharing.off;
    // Switched off with the app away: the room leaves too.
    _checkAway();
    notifyListeners();
  }

  // ── From the server ──────────────────────────────────────────────────────

  void _onLocations(dynamic data) {
    // A car trip shows nobody's position, even one an older app still sends.
    if (data is! List || !sharesPositions) return;
    final now = _clock();
    final entries = <Map>[for (final e in data) if (e is Map && e['userId'] != null) e];

    DateTime? newest;
    for (final e in entries) {
      final at = DateTime.tryParse('${e['updatedAt'] ?? ''}');
      if (at != null && (newest == null || at.isAfter(newest))) newest = at;
    }
    if (newest != null) {
      final seen = now.difference(newest);
      if (_skew == null || seen < _skew!) _skew = seen;
    }

    final keep = <String>{};
    _members.clear();
    for (final e in entries) {
      final lat = (e['lat'] as num?)?.toDouble();
      final lng = (e['lng'] as num?)?.toDouble();
      if (lat == null || lng == null) continue;
      final id = '${e['userId']}';
      final server = DateTime.tryParse('${e['updatedAt'] ?? ''}');
      final at = server == null ? now : server.add(_skew ?? Duration.zero);
      _members[id] = LiveMember(
          userId: id, name: '${e['name'] ?? ''}'.trim(), lat: lat, lng: lng, at: at);
      keep.add(id);
      final h = _history.putIfAbsent(id, () => []);
      if (h.isEmpty || h.last.at != at || h.last.lat != lat || h.last.lng != lng) {
        h.add((userId: id, lat: lat, lng: lng, at: at));
      }
      h.removeWhere((f) => now.difference(f.at) > const Duration(minutes: 20));
    }
    _history.removeWhere((id, _) => !keep.contains(id));
    _notifyPositions();
  }

  void _onSos(dynamic data) {
    if (data is! Map) return;
    final rideId = '${data['rideId'] ?? ''}';
    if (rideId != _rideId) return;
    final userId = '${data['userId'] ?? ''}';
    if (userId.isEmpty) return;
    final at = DateTime.tryParse('${data['at'] ?? ''}')?.toLocal() ?? _clock();
    final name = '${data['name'] ?? ''}'.trim();
    _sos.removeWhere((s) => s.userId == userId);
    _sos.add(LiveSos(
      rideId: rideId,
      userId: userId,
      name: name.isEmpty ? nameOf(userId) : name,
      lat: (data['lat'] as num?)?.toDouble(),
      lng: (data['lng'] as num?)?.toDouble(),
      at: at,
    ));
    notifyListeners();
  }

  void _onHazards() => notifyListeners();

  /// Puts an event in place as if the server sent it. For tests.
  @visibleForTesting
  void debugReceive(String event, dynamic data) {
    switch (event) {
      case 'memberLocations':
        _onLocations(data);
      case 'rideSos':
        _onSos(data);
      case 'rideStatus':
        _onStatus(data);
      case 'roadHazard':
        _hazards?.receive(data);
    }
  }

  // ── Lifecycle ────────────────────────────────────────────────────────────

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wanted = liveSocketWantedIn(state);
    if (wanted == false && _foreground) {
      // The GPS stops with the screen, except while sharing during a ride
      // on a phone that may share in the background (iOS).
      _keptAway = _mayShareAway;
      _foreground = false;
      if (!_keptAway) _stopLocation();
      notifyListeners();
    } else if (wanted == true && !_foreground) {
      _foreground = true;
      _keptAway = false;
      if (_rideId != null) {
        unawaited(_startLocation(_gen));
        if (_channel == null) unawaited(_connect(_gen));
        // Reports made while the app was away never reached this phone.
        unawaited(_hazards?.refreshIfStale());
      }
      unawaited(refresh());
      notifyListeners();
    }
  }
}
