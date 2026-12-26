import 'dart:async';

import 'package:flettra_mobile/src/services/api_hazards.dart';
import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/utils/road_hazard.dart';

/// Location for tests: what the phone allows, and fixes on demand.
class FakeLocation implements LiveLocationSource {
  FakeLocation({
    this.now = LiveLocationAccess.granted,
    this.afterRequest = LiveLocationAccess.granted,
  });

  LiveLocationAccess now;

  /// What the system prompt ends in.
  LiveLocationAccess afterRequest;

  int requests = 0;
  int settingsOpened = 0;
  int watches = 0;
  final StreamController<LivePoint> fixes = StreamController<LivePoint>.broadcast();

  /// True while something reads the GPS.
  bool get listening => fixes.hasListener;

  @override
  Future<LiveLocationAccess> access() async => now;

  @override
  Future<LiveLocationAccess> request() async {
    requests++;
    if (now == LiveLocationAccess.denied) now = afterRequest;
    return now;
  }

  @override
  Future<void> openSettings(LiveLocationAccess why) async => settingsOpened++;

  @override
  Stream<LivePoint> watch() {
    watches++;
    return fixes.stream;
  }
}

/// The ride's room, without a server.
class FakeChannel implements LiveChannel {
  final Map<String, void Function(dynamic)> handlers = {};
  void Function()? _connected;
  final List<(String, Object?)> sent = [];
  int rejoins = 0;
  bool started = false;
  bool closed = false;

  /// What the session asks as the app goes away.
  bool Function()? stay;
  int awayChecks = 0;

  /// Whether a real socket would stay up with the app in the background now.
  bool get staysWhileAway => stay?.call() ?? false;

  @override
  void stayWhileAway(bool Function() when) => stay = when;

  @override
  void recheckAway() => awayChecks++;

  @override
  void onConnected(void Function() handler) => _connected = handler;

  @override
  void listen(String event, void Function(dynamic data) handler) =>
      handlers[event] = handler;

  @override
  void emit(String event, Object? data) => sent.add((event, data));

  @override
  void start() {
    started = true;
    _connected?.call();
  }

  @override
  void rejoin() {
    rejoins++;
    _connected?.call();
  }

  @override
  void close() => closed = true;

  void receive(String event, dynamic data) => handlers[event]?.call(data);

  List<Object?> sentOf(String event) =>
      [for (final s in sent) if (s.$1 == event) s.$2];
}

Map<String, dynamic> fakeRide({
  String id = 'ride-1',
  String status = 'ongoing',
  String hostId = 'host-1',
  List<Map<String, dynamic>> passengers = const [
    {'id': 'me-1', 'name': 'Me Rider'},
  ],
  String? startedAt,
  Map<String, dynamic> extra = const {},
}) =>
    {
      'id': id,
      'name': 'Wayanad ride',
      'origin': 'Chennai',
      'destination': 'Wayanad',
      'status': status,
      'actualStartTime': startedAt ?? '2026-12-11T04:00:00Z',
      'driver': {'id': hostId, 'name': 'Vikram S'},
      'passengers': passengers,
      ...extra,
    };

/// "Sharing off" kept in memory, as the phone would keep it on disk.
class MemorySharingStore implements LiveSharingStore {
  Set<String> saved = {};

  @override
  Future<Set<String>> load() async => {...saved};

  @override
  Future<void> save(Set<String> rideIds) async => saved = {...rideIds};
}

/// The road hazard calls, without a server: [list] is what the ride has, and
/// every call is counted. Reports, votes and removals answer as the server
/// would for a rider called "Me".
class FakeHazards {
  FakeHazards([List<RoadHazard>? list]) : list = [...?list];

  List<RoadHazard> list;
  int reads = 0;
  final List<({HazardKind kind, double lat, double lng, String? note, String? rideId})>
      reports = [];
  final List<String> confirms = [];
  final List<String> clears = [];
  final List<String> removals = [];

  /// Thrown by the next call of any kind, once.
  Object? failNext;

  /// A report made now comes back as a confirmation of one already there.
  bool mergeNext = false;

  /// "Cleared" takes the report down at once.
  bool clearTips = false;

  void _maybeFail() {
    final e = failNext;
    if (e != null) {
      failNext = null;
      throw e;
    }
  }

  RoadHazard _find(String id) => list.firstWhere((h) => h.id == id);

  late final HazardApi api = HazardApi(
    along: (rideId) async {
      reads++;
      _maybeFail();
      return [...list];
    },
    report: ({required kind, required lat, required lng, note, rideId}) async {
      _maybeFail();
      reports.add((kind: kind, lat: lat, lng: lng, note: note, rideId: rideId));
      final merged = mergeNext;
      mergeNext = false;
      final hazard = fakeHazard(
        id: 'new-${reports.length}',
        kind: kind,
        lat: lat,
        lng: lng,
        note: note,
        mine: !merged,
        reporterName: merged ? 'Vikram' : 'Me',
        myVote: merged ? HazardVote.confirm : null,
        confirmations: merged ? 1 : 0,
      );
      list.add(hazard);
      return (hazard: hazard, merged: merged);
    },
    confirm: (id) async {
      _maybeFail();
      confirms.add(id);
      final after = _find(id).withVote(HazardVote.confirm);
      list = [for (final h in list) h.id == id ? after : h];
      return after;
    },
    clear: (id) async {
      _maybeFail();
      clears.add(id);
      if (clearTips) {
        list.removeWhere((h) => h.id == id);
        return null;
      }
      final after = _find(id).withVote(HazardVote.clear);
      list = [for (final h in list) h.id == id ? after : h];
      return after;
    },
    remove: (id) async {
      _maybeFail();
      removals.add(id);
      list.removeWhere((h) => h.id == id);
    },
  );
}

/// A report for tests: a landslide by Vikram, made 20 minutes before
/// [now] and good for a day.
RoadHazard fakeHazard({
  String id = 'hz-1',
  HazardKind kind = HazardKind.landslide,
  double lat = 12.30,
  double lng = 76.60,
  String? note,
  String reporterName = 'Vikram',
  bool mine = false,
  int confirmations = 0,
  HazardVote? myVote,
  DateTime? now,
  Duration age = const Duration(minutes: 20),
  Duration left = const Duration(hours: 24),
}) {
  final at = now ?? DateTime.now();
  return RoadHazard(
    id: id,
    kind: kind,
    lat: lat,
    lng: lng,
    note: note,
    reporterName: reporterName,
    mine: mine,
    confirmations: confirmations,
    myVote: myVote,
    createdAt: at.subtract(age),
    expiresAt: at.add(left),
  );
}

/// [points] as Google's encoded polyline, the way a ride carries its route.
String fakePolyline(List<({double lat, double lng})> points) {
  final out = StringBuffer();
  void chunk(int v) {
    var n = v < 0 ? ~(v << 1) : v << 1;
    while (n >= 0x20) {
      out.writeCharCode((0x20 | (n & 0x1f)) + 63);
      n >>= 5;
    }
    out.writeCharCode(n + 63);
  }

  var pLat = 0, pLng = 0;
  for (final p in points) {
    final lat = (p.lat * 1e5).round(), lng = (p.lng * 1e5).round();
    chunk(lat - pLat);
    chunk(lng - pLng);
    pLat = lat;
    pLng = lng;
  }
  return out.toString();
}

/// A report as the server sends it, for socket events and API answers.
Map<String, dynamic> hazardJson(RoadHazard h) => {
      'id': h.id,
      'kind': h.kind.wire,
      'note': h.note,
      'lat': h.lat,
      'lng': h.lng,
      'reporterName': h.reporterName,
      'mine': h.mine,
      'createdAt': h.createdAt.toUtc().toIso8601String(),
      'expiresAt': h.expiresAt.toUtc().toIso8601String(),
      'confirmations': h.confirmations,
      'myVote': h.myVote?.wire,
    };

/// A session wired to fakes. [channels] collects every room it opens.
LiveRideSession fakeSession({
  required FakeLocation location,
  required List<FakeChannel> channels,
  List<Map<String, dynamic>> Function()? rides,
  String myId = 'me-1',
  DateTime Function()? clock,
  LiveSharingStore? store,
  Future<String?> Function()? loadMyId,
  Future<List<Map<String, dynamic>>> Function()? loadMyRides,
  bool Function()? online,
  Future<Map<String, dynamic>?> Function(String rideId)? loadRide,
  double Function(LivePoint a, LivePoint b)? metersBetween,
  Future<LivePoint?> Function()? readPosition,
  Future<RestEndResult> Function(String rideId, String reason, LivePoint? at)?
      endRest,
  bool keepsSharingInBackground = false,
  FakeHazards? hazards,
}) =>
    LiveRideSession(
      keepsSharingInBackground: keepsSharingInBackground,
      // Never the real calls: no test reaches for the network by accident.
      hazardApi: (hazards ?? FakeHazards()).api,
      location: location,
      sharingStore: store ?? MemorySharingStore(),
      openChannel: () async {
        if (online != null && !online()) return null;
        final ch = FakeChannel();
        channels.add(ch);
        return ch;
      },
      loadMyRides: loadMyRides ?? () async => rides?.call() ?? const [],
      loadMyId: loadMyId ?? () async => myId,
      loadRide: loadRide ?? (_) async => null,
      clock: clock,
      metersBetween: metersBetween,
      readPosition: readPosition ?? () async => null,
      endRest: endRest ?? (_, __, ___) async => RestEndResult.unchanged,
      observeLifecycle: false,
    );
