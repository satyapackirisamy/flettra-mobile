import 'dart:async';

import 'package:flettra_mobile/src/services/live_ride_session.dart';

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
}) =>
    LiveRideSession(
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
