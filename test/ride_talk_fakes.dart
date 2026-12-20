import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/services/ride_talk.dart';
import 'package:flettra_mobile/src/utils/ride_talk_models.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'live_fakes.dart';

/// The ride talk connection, without a server. Every request and every emit
/// is kept in [sent]; [answers] decides what the server says back.
class FakeTalkChannel implements TalkChannel {
  FakeTalkChannel({this.autoConnect = true, this.me = 'me-1'}) {
    answers['joinRideTalk'] = (data) => {
          'ok': true,
          'rideId': (data as Map)['rideId'],
          'you': me,
          'roster': roster,
          'talking': null,
          'replay': 0,
        };
    answers['requestRideTalkFloor'] = (data) => {'ok': true, 'floorMs': 38000};
    answers['sendRideTalkClip'] = (data) =>
        {'ok': true, 'id': (data as Map)['clipId'], 'deliveredTo': 1};
  }

  /// Connects as soon as it is started, as a healthy socket would.
  final bool autoConnect;
  final String me;

  /// Who the server says has ride talk on.
  List<Map<String, dynamic>> roster = [
    {'userId': 'me-1', 'name': 'Me'},
    {'userId': 'arun-1', 'name': 'Arun'},
    {'userId': 'divya-1', 'name': 'Divya'},
  ];

  /// What the server answers, by event. A function may return a map, null
  /// (no answer), or a future of either.
  final Map<String, Object? Function(Object? data)> answers = {};

  final Map<String, void Function(dynamic)> handlers = {};
  final List<void Function()> _onConnect = [];
  final List<void Function()> _onDisconnect = [];
  final List<(String, Object?)> sent = [];
  bool started = false;
  bool closed = false;
  int reconnects = 0;
  bool _connected = false;

  @override
  bool get connected => _connected;

  @override
  void onConnected(void Function() handler) => _onConnect.add(handler);

  @override
  void onDisconnected(void Function() handler) => _onDisconnect.add(handler);

  @override
  void listen(String event, void Function(dynamic data) handler) =>
      handlers[event] = handler;

  @override
  Future<Map<String, dynamic>?> request(String event, Object? data,
      {Duration timeout = const Duration(seconds: 8)}) async {
    sent.add((event, data));
    if (!_connected) return null;
    final said = answers[event]?.call(data);
    final answer = said is Future ? await said : said;
    return answer is Map ? Map<String, dynamic>.from(answer) : null;
  }

  @override
  void emit(String event, Object? data) {
    if (_connected) sent.add((event, data));
  }

  @override
  void start() {
    started = true;
    if (autoConnect) connect();
  }

  @override
  void reconnect() {
    reconnects++;
    if (autoConnect) connect();
  }

  @override
  void close() {
    closed = true;
    _connected = false;
  }

  /// The socket connected (or connected again).
  void connect() {
    if (closed) return;
    _connected = true;
    for (final h in [..._onConnect]) {
      h();
    }
  }

  /// The connection dropped.
  void drop() {
    _connected = false;
    for (final h in [..._onDisconnect]) {
      h();
    }
  }

  /// The server sent [event].
  void receive(String event, dynamic data) => handlers[event]?.call(data);

  List<Object?> sentOf(String event) =>
      [for (final s in sent) if (s.$1 == event) s.$2];

  int count(String event) => sentOf(event).length;
}

/// The microphone, the speaker and the audio session, without a phone.
class FakeTalkAudio implements TalkAudio {
  /// What the phone says without asking.
  bool allowed = true;

  /// What the system prompt ends in.
  bool allowedAfterAsk = true;

  /// Times the permission was read without a prompt, and with one.
  int checks = 0;
  int asks = 0;
  int settingsOpened = 0;

  bool refuseActivate = false;
  bool failStart = false;

  /// Set to hold the recorder's start until it is completed.
  Completer<void>? startGate;

  bool active = false;
  int activations = 0;
  int deactivations = 0;

  /// True while the microphone is live.
  bool recording = false;
  String? recordingTo;
  int starts = 0;
  int stops = 0;
  int cancels = 0;

  final List<String> played = [];
  Completer<void>? _playback;
  int playbackStops = 0;
  bool disposed = false;

  /// Every call, in order.
  final List<String> log = [];

  TalkOutput output = TalkOutput.phone;

  final StreamController<double> levels = StreamController<double>.broadcast();
  final StreamController<TalkInterruption> interrupts =
      StreamController<TalkInterruption>.broadcast();
  final StreamController<TalkOutput> outs =
      StreamController<TalkOutput>.broadcast();

  bool get playing => _playback != null;

  @override
  Future<bool> micAllowed({required bool ask}) async {
    if (ask) {
      asks++;
      log.add('ask');
      if (!allowed) allowed = allowedAfterAsk;
    } else {
      checks++;
    }
    return allowed;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Future<bool> activate() async {
    log.add('activate');
    if (refuseActivate) return false;
    activations++;
    active = true;
    return true;
  }

  @override
  Future<void> deactivate() async {
    log.add('deactivate');
    deactivations++;
    active = false;
  }

  @override
  Future<void> startRecording(String path) async {
    log.add('start');
    final gate = startGate;
    if (gate != null) await gate.future;
    if (failStart) throw StateError('no microphone');
    starts++;
    recording = true;
    recordingTo = path;
  }

  @override
  Future<void> stopRecording() async {
    log.add('stop');
    stops++;
    recording = false;
  }

  @override
  Future<void> cancelRecording() async {
    log.add('cancel');
    cancels++;
    recording = false;
  }

  @override
  Stream<double> get micLevels => levels.stream;

  @override
  Future<void> play(String path) {
    log.add('play');
    played.add(path);
    final done = _playback = Completer<void>();
    return done.future;
  }

  /// The clip being played reached its end.
  void finishPlayback() {
    final done = _playback;
    _playback = null;
    done?.complete();
  }

  @override
  Future<void> stopPlayback() async {
    log.add('stopPlayback');
    playbackStops++;
    finishPlayback();
  }

  @override
  Stream<TalkInterruption> get interruptions => interrupts.stream;

  @override
  Stream<TalkOutput> get outputs => outs.stream;

  @override
  Future<TalkOutput> currentOutput() async => output;

  @override
  Future<void> dispose() async => disposed = true;
}

/// Temporary files kept in memory.
class FakeTalkFiles implements TalkFiles {
  /// What the recorder "wrote": read back when a recording is sent.
  Uint8List recorded = fakeM4a(4000);

  final Map<String, Uint8List> written = {};
  final List<String> deleted = [];
  final List<String> recordings = [];
  int clears = 0;
  int _n = 0;

  @override
  Future<String> recordingPath() async {
    final path = 'out-${_n++}.m4a';
    recordings.add(path);
    return path;
  }

  @override
  Future<Uint8List?> read(String path) async =>
      recordings.contains(path) && !deleted.contains(path) ? recorded : null;

  @override
  Future<String> write(String name, Uint8List bytes) async {
    final path = 'in-$name.m4a';
    written[path] = bytes;
    return path;
  }

  @override
  Future<void> delete(String path) async => deleted.add(path);

  @override
  Future<void> clear() async => clears++;

  /// Every file made has been deleted again.
  bool get nothingLeft =>
      recordings.every(deleted.contains) && written.keys.every(deleted.contains);
}

class MemoryTalkStore implements TalkStore {
  MemoryTalkStore([Set<String>? saved]) : saved = {...?saved};

  Set<String> saved;
  int saves = 0;

  @override
  Future<Set<String>> load() async => {...saved};

  @override
  Future<void> save(Set<String> rideIds) async {
    saves++;
    saved = {...rideIds};
  }
}

/// A live ride session that says what the test tells it to, and does nothing
/// else: no location, no socket, no network.
class StubSession extends LiveRideSession {
  StubSession()
      : super(
          observeLifecycle: false,
          keepsSharingInBackground: false,
          location: FakeLocation(),
          sharingStore: MemorySharingStore(),
          hazardApi: FakeHazards().api,
          openChannel: () async => null,
          loadMyRides: () async => const [],
          loadMyId: () async => null,
          loadRide: (_) async => null,
        );

  final Map<String, String> statuses = {};
  String? activeRideId;
  Map<String, dynamic>? activeRide;
  String? me;

  @override
  String? statusOf(String rideId) => statuses[rideId];

  @override
  String? get rideId => activeRideId;

  @override
  Map<String, dynamic>? get ride => activeRide;

  @override
  String? get myId => me;

  /// The session heard something new.
  void tell() => notifyListeners();
}

/// Bytes shaped like a small MPEG-4 audio file.
Uint8List fakeM4a(int size) {
  final bytes = Uint8List(size);
  bytes.setAll(4, ascii.encode('ftypM4A '));
  for (var i = 12; i < size; i++) {
    bytes[i] = i % 251;
  }
  return bytes;
}

int _clipN = 0;

/// A `rideTalkClip` event as the server sends it.
Map<String, dynamic> clipEvent({
  String? id,
  String rideId = 'ride-1',
  String userId = 'arun-1',
  String name = 'Arun',
  int durationMs = 3000,
  int ageMs = 0,
  bool replay = false,
  List<int>? levels,
  Uint8List? audio,
  String codec = TalkLimits.codec,
}) =>
    {
      'rideId': rideId,
      'id': id ?? 'clip-${_clipN++}',
      'userId': userId,
      'name': name,
      'codec': codec,
      'durationMs': durationMs,
      'audio': base64Encode(audio ?? fakeM4a(600)),
      'levels': levels ?? const [3, 9, 15, 6],
      'ageMs': ageMs,
      'replay': replay,
    };

/// A ride with photos, for the screen.
Map<String, dynamic> talkRide({String status = 'ongoing'}) => fakeRide(
      status: status,
      passengers: const [
        {'id': 'me-1', 'name': 'Me Rider'},
        {'id': 'arun-1', 'name': 'Arun K'},
        {'id': 'divya-1', 'name': 'Divya M'},
      ],
    );

/// A ride talk service wired to fakes, with a clock the test moves.
class TalkKit {
  DateTime now = DateTime(2026, 12, 20, 10);
  final audio = FakeTalkAudio();
  final files = FakeTalkFiles();
  final store = MemoryTalkStore();
  final session = StubSession()
    ..me = 'me-1'
    ..statuses['ride-1'] = 'ongoing';
  final channels = <FakeTalkChannel>[];
  bool online = true;
  bool autoConnect = true;

  /// Runs on every channel as it is opened, before it connects.
  void Function(FakeTalkChannel ch)? setUp;

  late final RideTalk talk = RideTalk(
    audio: audio,
    files: files,
    store: store,
    session: session,
    loadMyId: () async => 'me-1',
    clock: () => now,
    observeLifecycle: false,
    openChannel: () async {
      if (!online) return null;
      final ch = FakeTalkChannel(autoConnect: autoConnect);
      setUp?.call(ch);
      channels.add(ch);
      return ch;
    },
  );

  FakeTalkChannel get ch => channels.last;

  /// Time passes, on the clock and for the timers.
  Future<void> pass(WidgetTester tester, Duration d) async {
    now = now.add(d);
    await tester.pump(d);
  }

  Future<void> join(WidgetTester tester) async {
    await talk.start();
    await talk.join('ride-1', ride: talkRide());
    await tester.pump();
  }

  /// Presses the talk button and keeps it down for [d].
  Future<void> hold(WidgetTester tester, Duration d) async {
    talk.press();
    await tester.pump();
    await pass(tester, d);
  }

  Future<void> release(WidgetTester tester) async {
    talk.release();
    await tester.pump();
  }

  void app(AppLifecycleState state) => talk.didChangeAppLifecycleState(state);

  List<Map> get clipsSent => [
        for (final c in channels) ...c.sentOf('sendRideTalkClip').cast<Map>(),
      ];
}

/// A test with a kit; the service is stopped at the end so no timer is left.
void talkTest(String description,
    Future<void> Function(WidgetTester tester, TalkKit kit) body) {
  testWidgets(description, (tester) async {
    final kit = TalkKit();
    await body(tester, kit);
    kit.talk.stop();
    await tester.pump(const Duration(seconds: 5));
  });
}
