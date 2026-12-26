import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../utils/ride_talk_models.dart';
import 'auth_service.dart';
import 'live_ride_session.dart';
import 'live_socket.dart' show liveSocketWantedIn;
import 'ride_talk_device.dart';

/// The ride talk connection to the server. Every request is answered through
/// its acknowledgement.
abstract class TalkChannel {
  bool get connected;

  /// Runs on every connect, reconnects included.
  void onConnected(void Function() handler);
  void onDisconnected(void Function() handler);
  void listen(String event, void Function(dynamic data) handler);

  /// Sends [event] and waits for the server's answer. Null when there is no
  /// connection or no answer within [timeout].
  Future<Map<String, dynamic>?> request(String event, Object? data,
      {Duration timeout});

  /// Sends [event] without waiting. Dropped when there is no connection.
  void emit(String event, Object? data);

  /// Connects. Call after the handlers are in.
  void start();

  /// Tries to connect again straight away.
  void reconnect();
  void close();
}

/// What the rider hears through.
enum TalkOutput { phone, bluetooth, wired }

/// Another app or a phone call took the sound, or gave it back.
enum TalkInterruption {
  began,
  ended,

  /// The recorder was stopped from outside. Only the clip being recorded is
  /// lost: nothing says the speaker was taken too.
  micLost,
}

/// The microphone, the speaker and the phone's audio session.
abstract class TalkAudio {
  /// Whether the app may use the microphone. With [ask], the system prompt
  /// is shown when the rider has not decided yet. [RideTalk] passes `true`
  /// only from a press of the talk button.
  Future<bool> micAllowed({required bool ask});

  /// Opens the phone's settings for this app.
  Future<void> openSettings();

  /// Takes the phone's sound for voice. False when the system refuses, as
  /// during a phone call.
  Future<bool> activate();

  /// Gives the sound back, so music carries on.
  Future<void> deactivate();

  Future<void> startRecording(String path);

  /// Stops and keeps the file.
  Future<void> stopRecording();

  /// Stops and deletes the file.
  Future<void> cancelRecording();

  /// How loud the microphone hears, 0 to 1, while recording.
  Stream<double> get micLevels;

  /// Plays the file at [path]. Completes when it ends or [stopPlayback] is
  /// called.
  Future<void> play(String path);
  Future<void> stopPlayback();

  Stream<TalkInterruption> get interruptions;
  Stream<TalkOutput> get outputs;
  Future<TalkOutput> currentOutput();
  Future<void> dispose();
}

/// Clips on their way in or out, as temporary files.
abstract class TalkFiles {
  /// A new path for the recorder to write to.
  Future<String> recordingPath();
  Future<Uint8List?> read(String path);

  /// Writes a clip that arrived, for the player. Returns its path.
  Future<String> write(String name, Uint8List bytes);
  Future<void> delete(String path);

  /// Deletes every file ride talk made.
  Future<void> clear();
}

/// Where the rides the rider turned ride talk on for are kept.
abstract class TalkStore {
  Future<Set<String>> load();
  Future<void> save(Set<String> rideIds);
}

/// The connection, in words the screen can say.
enum TalkLink {
  /// Ride talk is off for this ride.
  off,

  /// Turning on: reaching the server.
  connecting,

  /// On: clips arrive and the rider can talk.
  on,

  /// On, but the server cannot be reached just now.
  offline,
}

/// Whether the ride can have ride talk at all.
enum TalkRideState { inProgress, notStarted, ended, notMember }

enum TalkMic { unknown, granted, denied }

/// What the rider's own talk button is doing.
enum TalkMine {
  idle,

  /// The system is asking about the microphone.
  askingMic,

  /// Holding the button while someone else talks.
  waiting,

  /// The microphone is live.
  recording,
  sending,

  /// A clip was recorded and has not gone. See [RideTalk.problem].
  failed,
}

/// Why a recorded clip has not gone yet.
enum TalkProblem { offline, busy, rateLimited }

const Set<String> _progressStatuses = {
  'ongoing',
  'in_progress',
  'started',
  'paused',
};
const Set<String> _endedStatuses = {
  'completed',
  'cancelled',
  'canceled',
  'deleted',
};

/// One press of the talk button, from the press to the clip being sent or
/// thrown away.
class _Talk {
  /// Cancelled, sent or failed: nothing more happens to it.
  bool over = false;

  /// The clip is on its way: the floor is rightly held until it lands.
  bool sending = false;

  /// The recorder was told to start (it may still be starting).
  bool micAsked = false;

  /// The recorder is running.
  bool micLive = false;
  String? path;
  DateTime? micSince;
}

/// Ride talk: push-to-talk between the riders of a ride in progress.
///
/// A rider turns it on for a ride ([join]); from then on, while the app is
/// open, clips from the others play by themselves, one after the other, and
/// holding the talk button records one to send. One rider talks at a time:
/// the server grants the floor and everyone is told who holds it.
///
/// The microphone is live only between a press of the talk button and its
/// release (or the tap that ends a latched talk). It is stopped at once, and
/// the recording thrown away, when the app leaves the front, the screen
/// closes, a call or another app takes the sound, the ride ends, ride talk is
/// left, or the rider signs out; and it stops and sends by itself at
/// [TalkLimits.maxClip]. The microphone permission is asked for only by
/// [press], never anywhere else.
///
/// With the app in the background nothing is recorded and nothing plays.
/// What was said in the last two minutes is offered on return ([missed]).
class RideTalk extends ChangeNotifier with WidgetsBindingObserver {
  RideTalk({
    TalkAudio? audio,
    TalkFiles? files,
    TalkStore? store,
    Future<TalkChannel?> Function()? openChannel,
    LiveRideSession? session,
    Future<String?> Function()? loadMyId,
    DateTime Function()? clock,
    this.observeLifecycle = true,
  })  : _audioArg = audio,
        _files = files ?? DiskTalkFiles(),
        _store = store ?? const PrefsTalkStore(),
        _openChannel = openChannel ?? SocketTalkChannel.open,
        _sessionArg = session,
        _loadMyId = loadMyId ?? _defaultMyId,
        _clock = clock ?? DateTime.now;

  static RideTalk? _instance;
  static RideTalk get instance => _instance ??= RideTalk();

  /// Puts a service with fakes in place for a test; null goes back to a real
  /// one.
  @visibleForTesting
  static set debugInstance(RideTalk? talk) => _instance = talk;

  final TalkAudio? _audioArg;
  TalkAudio? _audioMade;

  /// Made on first use, so the audio packages are never touched by a rider
  /// who does not open ride talk.
  TalkAudio get _audio => _audioArg ?? (_audioMade ??= DeviceTalkAudio());

  final TalkFiles _files;
  final TalkStore _store;
  final Future<TalkChannel?> Function() _openChannel;
  final LiveRideSession? _sessionArg;
  LiveRideSession get _session => _sessionArg ?? LiveRideSession.instance;
  final Future<String?> Function() _loadMyId;
  final DateTime Function() _clock;

  /// Follows the app's lifecycle. Off in tests that drive it by hand.
  final bool observeLifecycle;

  static Future<String?> _defaultMyId() async {
    final user = await AuthService().getUser();
    final id = user['id']?.toString();
    return (id == null || id.isEmpty) ? null : id;
  }

  /// How long the server is given to answer a request, and a clip.
  static const Duration askTimeout = Duration(seconds: 8);
  static const Duration sendTimeout = Duration(seconds: 20);

  /// How long after the last clip the phone's sound is given back.
  static const Duration settleAfter = Duration(milliseconds: 1500);

  /// How soon a failed connect is tried again.
  static const Duration retryEvery = Duration(seconds: 5);

  /// How long a line under the button stays.
  static const Duration noticeFor = Duration(seconds: 4);

  // ── State ────────────────────────────────────────────────────────────────

  bool _started = false;
  bool _watching = false;
  bool _foreground = true;
  String? _myId;

  /// Bumped by [stop], so work begun for one account never lands in the next.
  int _account = 0;

  final Set<String> _saved = {};
  Future<void>? _savedLoad;

  String? _rideId;
  Map<String, dynamic>? _ride;
  bool _joined = false;
  TalkLink _link = TalkLink.off;
  TalkRideState _rideState = TalkRideState.inProgress;

  /// Bumped whenever the ride or its connection changes.
  int _gen = 0;
  TalkChannel? _channel;
  bool _connecting = false;
  Timer? _retry;

  List<TalkRider> _roster = const [];
  TalkFloor? _floor;

  TalkMic _mic = TalkMic.unknown;
  TalkMine _mine = TalkMine.idle;
  bool _held = false;
  bool _latched = false;
  bool _sendOnRelease = false;
  DateTime? _pressedAt;
  DateTime? _lastTapAt;
  _Talk? _talk;
  DateTime? _recordingSince;
  Timer? _cap;
  StreamSubscription<double>? _levelSub;
  final List<int> _levels = [];

  OutgoingClip? _pending;
  TalkProblem? _problem;
  DateTime? _retryAt;
  int _sent = 0;

  final List<TalkClip> _queue = [];
  TalkClip? _playing;
  DateTime? _playingSince;
  int _playSeq = 0;
  Timer? _gap;
  Timer? _playCap;
  final List<TalkClip> _missed = [];
  bool _missedAway = false;
  bool _rejoiningAfterAway = false;
  final LinkedHashSet<String> _seen = LinkedHashSet<String>();

  bool _interrupted = false;
  Timer? _settle;
  StreamSubscription<TalkInterruption>? _interruptionSub;
  StreamSubscription<TalkOutput>? _outputSub;
  TalkOutput _output = TalkOutput.phone;

  String? _notice;
  Timer? _noticeTimer;

  /// Platform sound calls run one after another, in the order they were
  /// made: a stop asked for while the recorder is still starting runs right
  /// after the start, never before it or beside it.
  Future<void>? _ops;

  // ── Reading ──────────────────────────────────────────────────────────────

  /// The time by the clock every duration here is measured with.
  DateTime get now => _clock();

  /// The ride this is about, or null.
  String? get rideId => _rideId;
  Map<String, dynamic>? get ride => _ride;
  String? get myId => _myId;

  /// The rider turned ride talk on for [rideId].
  bool get joined => _joined;
  bool joinedTo(String rideId) => _joined && _rideId == rideId;

  TalkLink get link => _link;
  TalkRideState get rideState => _rideState;

  /// [rideId] is over, as far as the app knows: there is no ride talk to
  /// offer for it.
  bool overFor(String rideId, {Map<String, dynamic>? ride}) {
    if (_rideId == rideId && _rideState == TalkRideState.ended) return true;
    final status = _session.statusOf(rideId) ?? ride?['status']?.toString();
    return _endedStatuses.contains((status ?? '').toLowerCase());
  }
  bool get foreground => _foreground;

  /// The other riders with ride talk on.
  List<TalkRider> get others =>
      [for (final r in _roster) if (r.userId != _myId) r];

  /// Who holds the floor, when it is not this rider.
  TalkFloor? get floor {
    final f = _floor;
    return f == null || (f.userId != null && f.userId == _myId) ? null : f;
  }

  TalkMic get mic => _mic;
  TalkMine get mine => _mine;

  /// True from the moment the microphone is asked to start until it has
  /// stopped. The screen shows its recording state for exactly this long.
  bool get micLive => _mine == TalkMine.recording;

  /// Talking without holding: a double tap started it and a tap sends it.
  bool get latched => _latched;
  bool get holding => _held;
  DateTime? get recordingSince => _recordingSince;

  /// How loud the microphone hears right now, 0 to 1.
  final ValueNotifier<double> micLevel = ValueNotifier<double>(0);

  /// A clip that was recorded and has not gone, and why.
  OutgoingClip? get pending => _pending;
  TalkProblem? get problem => _problem;

  /// When a rate-limited clip may be tried again.
  DateTime? get retryAt => _retryAt;

  /// How many clips this rider has sent, for a tick when one lands.
  int get sentCount => _sent;

  /// The clip being played, and when it began.
  TalkClip? get playing => _playing;
  DateTime? get playingSince => _playingSince;

  /// Clips waiting their turn.
  int get queued => _queue.length;

  /// Whose photo wears the talking ring right now: the rider whose clip is
  /// playing here, and this rider while the microphone is live. The rule is
  /// [talkOnAir]'s; the ring is drawn from nothing else.
  TalkOnAir get onAir =>
      talkOnAir(playing: _playing, micLive: micLive, myId: _myId);

  /// [onAir] for a surface showing [rideId]: nobody, when ride talk is on
  /// for another ride.
  TalkOnAir onAirFor(String rideId) =>
      _rideId == rideId ? onAir : TalkOnAir.nobody;

  /// How loud the clip being played is right now, 0 to 1.
  double playingLevel() {
    final clip = _playing;
    final since = _playingSince;
    if (clip == null || since == null) return 0;
    return clip.levelAt(_clock().difference(since));
  }

  /// Clips that came while the app was away, or just before the rider
  /// joined: offered, not played, until [playMissed].
  List<TalkClip> get missed => List.unmodifiable(_missed);

  /// The missed clips came while the app was in the background.
  bool get missedWhileAway => _missedAway;

  TalkOutput get output => _output;

  /// A line for under the talk button, for a few seconds.
  String? get notice => _notice;

  /// The talk button does something: ride talk is on, connected, and the
  /// ride is on the road.
  bool get canTalk =>
      _joined &&
      _link == TalkLink.on &&
      _rideState == TalkRideState.inProgress &&
      _foreground;

  /// A first name for [userId] as the server gave it, or null.
  String? nameOf(String userId) {
    for (final r in _roster) {
      if (r.userId == userId) return r.name;
    }
    return null;
  }

  /// [userId]'s profile picture from the ride, or null.
  String? photoOf(String userId) => LiveRideSession.photosOf(_ride)[userId];

  // ── Starting and stopping ────────────────────────────────────────────────

  void _watch() {
    if (_watching || !observeLifecycle) return;
    _watching = true;
    WidgetsBinding.instance.addObserver(this);
    final now = WidgetsBinding.instance.lifecycleState;
    if (now != null) _foreground = now == AppLifecycleState.resumed || now == AppLifecycleState.inactive;
  }

  Future<void> _loadSaved() {
    return _savedLoad ??= () async {
      final account = _account;
      final saved = await _store.load();
      if (account == _account) _saved.addAll(saved);
    }();
  }

  void _save() => unawaited(_store.save({..._saved}));

  /// A rider is signed in and the main screen is up: ride talk comes back on
  /// for the ride they had it on for, once that ride is on the road.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    final account = _account;
    _watch();
    await _loadSaved();
    if (account != _account || !_started) return;
    // Nothing of an earlier run is left lying around.
    if (!_joined) unawaited(_files.clear());
    _session.addListener(_onSession);
    _onSession();
  }

  /// Sign-out, or the main screen going away: the microphone stops, nothing
  /// more plays, and nothing of this rider is kept.
  void stop() {
    _account++;
    if (_started) _session.removeListener(_onSession);
    _started = false;
    _shut();
    _rideId = null;
    _ride = null;
    _rideState = TalkRideState.inProgress;
    _savedLoad = null;
    _saved.clear();
    unawaited(_store.save(const {}));
    _myId = null;
    _mic = TalkMic.unknown;
    if (_watching) {
      _watching = false;
      WidgetsBinding.instance.removeObserver(this);
    }
    final audio = _audioMade;
    _audioMade = null;
    if (audio != null) unawaited(_serial(audio.dispose));
    notifyListeners();
  }

  void _onSession() {
    if (!_started) return;
    final session = _session;
    final id = _rideId;
    if (id != null) {
      final status = session.statusOf(id);
      if (status != null) _noteStatus(id, status);
      if (_ride == null && session.rideId == id) _ride = session.ride;
    }
    // A ride that is over needs no remembering.
    final before = _saved.length;
    _saved.removeWhere((r) => _endedStatuses.contains(session.statusOf(r)));
    if (_saved.length != before) _save();

    if (_joined) return;
    final active = session.rideId;
    String? pick;
    if (active != null && _saved.contains(active)) {
      pick = active;
    } else {
      for (final r in _saved) {
        if (_progressStatuses.contains(session.statusOf(r))) pick = r;
      }
    }
    if (pick == null) return;
    // A screen is looking at another ride: it keeps what it shows.
    if (_rideId != null && _rideId != pick) return;
    _comeBackOn(pick, pick == active ? session.ride : null);
  }

  /// Turns ride talk back on for a ride the rider had it on for, by itself.
  /// At most once in [retryAuto]: the session reports often, and a ride the
  /// server will not have must not be asked about every time it does.
  void _comeBackOn(String rideId, Map<String, dynamic>? ride) {
    final now = _clock();
    final last = _autoAt;
    if (last != null && now.difference(last) < retryAuto) return;
    _autoAt = now;
    _attach(rideId, ride: ride ?? (_rideId == rideId ? _ride : null), joined: true);
  }

  DateTime? _autoAt;

  /// How soon ride talk may try by itself to come back on again.
  static const Duration retryAuto = Duration(seconds: 30);

  static TalkRideState _stateOf(String? status) {
    final s = (status ?? '').toLowerCase();
    if (s.isEmpty || _progressStatuses.contains(s)) return TalkRideState.inProgress;
    if (_endedStatuses.contains(s)) return TalkRideState.ended;
    return TalkRideState.notStarted;
  }

  void _noteStatus(String id, String status) {
    if (id != _rideId) return;
    final next = _stateOf(status);
    if (next == _rideState || _rideState == TalkRideState.notMember) return;
    if (next == TalkRideState.inProgress) {
      _rideState = next;
      notifyListeners();
      // The ride is on the road again: back on, if the rider had it on.
      if (!_joined && _saved.contains(id)) _comeBackOn(id, _ride);
    } else {
      _closeForRide(next);
    }
  }

  /// A screen shows [rideId]: ride talk's state is about that ride from now
  /// on, unless the rider is listening to another ride. Comes back on by
  /// itself when the rider had it on for this ride.
  Future<void> view(String rideId, {Map<String, dynamic>? ride}) async {
    _watch();
    await _loadSaved();
    if (_rideId == rideId) {
      if (ride != null) {
        _ride = ride;
        final status = _session.statusOf(rideId) ?? ride['status']?.toString();
        if (status != null) _noteStatus(rideId, status);
      }
      if (!_joined &&
          _saved.contains(rideId) &&
          _rideState == TalkRideState.inProgress) {
        _attach(rideId, ride: _ride, joined: true);
      }
      return;
    }
    if (_joined) return;
    _attach(rideId, ride: ride, joined: _saved.contains(rideId));
  }

  /// "Join ride talk": on for [rideId] from now, and remembered.
  Future<void> join(String rideId, {Map<String, dynamic>? ride}) async {
    _watch();
    await _loadSaved();
    if (_joined && _rideId == rideId) return;
    if (_joined) leave();
    _saved.add(rideId);
    _save();
    _attach(rideId, ride: ride ?? (_rideId == rideId ? _ride : null), joined: true);
  }

  /// "Leave ride talk": the microphone stops, nothing more plays, and the
  /// choice is forgotten.
  void leave() {
    final id = _rideId;
    if (id == null) return;
    if (_saved.remove(id)) _save();
    final ch = _channel;
    if (ch != null && ch.connected) ch.emit('leaveRideTalk', {'rideId': id});
    _shut();
    notifyListeners();
  }

  /// Everything of the current ride stops; which ride it was stays, so its
  /// screen can say what happened.
  void _shut() {
    _gen++;
    _cancelTalk();
    _stopPlayback();
    _queue.clear();
    _missed.clear();
    _missedAway = false;
    _rejoiningAfterAway = false;
    _seen.clear();
    _dropPending();
    _gap?.cancel();
    _gap = null;
    _retry?.cancel();
    _retry = null;
    _settle?.cancel();
    _settle = null;
    _channel?.close();
    _channel = null;
    _connecting = false;
    _joined = false;
    _link = TalkLink.off;
    _roster = const [];
    _floor = null;
    _interrupted = false;
    _interruptionSub?.cancel();
    _interruptionSub = null;
    _outputSub?.cancel();
    _outputSub = null;
    _output = TalkOutput.phone;
    _say(null);
    if (_audioArg != null || _audioMade != null) {
      unawaited(_serial(() => _audio.deactivate()));
    }
    if (_usedFiles) {
      _usedFiles = false;
      unawaited(_serial(_files.clear));
    }
  }

  /// A clip may have been written to a temporary file since the last clear.
  bool _usedFiles = false;

  void _closeForRide(TalkRideState state) {
    final id = _rideId;
    if (id != null &&
        state != TalkRideState.notStarted &&
        _saved.remove(id)) {
      _save();
    }
    _shut();
    _rideState = state;
    notifyListeners();
  }

  void _attach(String rideId,
      {Map<String, dynamic>? ride, required bool joined}) {
    if (_joined || _channel != null) _shut();
    final gen = ++_gen;
    _rideId = rideId;
    _ride = ride;
    _rideState = _stateOf(
        _session.statusOf(rideId) ?? ride?['status']?.toString());
    _joined = joined && _rideState == TalkRideState.inProgress;
    _link = _joined ? TalkLink.connecting : TalkLink.off;
    if (_joined) {
      _usedFiles = true;
      _listenToPhone(gen);
      unawaited(_connect(gen));
    }
    if (_myId == null) unawaited(_readMyId());
    notifyListeners();
  }

  Future<void> _readMyId() async {
    final account = _account;
    String? id = _session.myId;
    if (id == null) {
      try {
        id = await _loadMyId();
      } catch (_) {}
    }
    if (account != _account || id == null) return;
    _myId = id;
    notifyListeners();
  }

  void _listenToPhone(int gen) {
    final audio = _audio;
    _interruptionSub = audio.interruptions.listen((i) {
      if (gen == _gen) _onInterruption(i);
    });
    _outputSub = audio.outputs.listen((o) {
      if (gen != _gen || o == _output) return;
      _output = o;
      notifyListeners();
    });
    unawaited(() async {
      TalkOutput now;
      try {
        now = await audio.currentOutput();
      } catch (_) {
        return;
      }
      if (gen != _gen || now == _output) return;
      _output = now;
      notifyListeners();
    }());
  }

  // ── The connection ───────────────────────────────────────────────────────

  Future<void> _connect(int gen) async {
    if (_connecting || _channel != null || gen != _gen) return;
    _connecting = true;
    _retry?.cancel();
    _retry = null;
    TalkChannel? ch;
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
    if (ch == null) {
      // No session to connect with yet, or it could not be read.
      _link = TalkLink.offline;
      _retry = Timer(retryEvery, () {
        _retry = null;
        if (gen == _gen && _foreground) unawaited(_connect(gen));
      });
      notifyListeners();
      return;
    }
    _channel = ch;
    final channel = ch;
    channel.onConnected(() {
      if (gen == _gen) unawaited(_joinRoom(gen, channel));
    });
    channel.onDisconnected(() {
      if (gen == _gen) _onDisconnected();
    });
    channel.listen('rideTalkRoster', (data) {
      if (gen == _gen) _onRoster(data);
    });
    channel.listen('rideTalkTalking', (data) {
      if (gen == _gen) _onTalking(data);
    });
    channel.listen('rideTalkClip', (data) {
      if (gen == _gen) _onClip(data);
    });
    channel.listen('rideTalkClosed', (data) {
      if (gen == _gen) _onClosed(data);
    });
    channel.start();
    notifyListeners();
  }

  Future<void> _joinRoom(int gen, TalkChannel ch) async {
    final id = _rideId;
    if (id == null) return;
    final reply =
        await ch.request('joinRideTalk', {'rideId': id}, timeout: askTimeout);
    if (gen != _gen || !identical(ch, _channel)) return;
    _rejoiningAfterAway = false;
    if (reply == null || reply['ok'] != true) {
      switch (reply?['code']) {
        case 'not_member':
          _closeForRide(TalkRideState.notMember);
        case 'ride_not_in_progress':
          _closeForRide(_stateOf('${reply?['status'] ?? 'completed'}'));
        default:
          // No answer, or the server was not ready: try once more shortly.
          _link = TalkLink.offline;
          _retry?.cancel();
          _retry = Timer(retryEvery, () {
            _retry = null;
            if (gen != _gen || !identical(ch, _channel)) return;
            if (ch.connected) {
              unawaited(_joinRoom(gen, ch));
            } else {
              ch.reconnect();
            }
          });
          notifyListeners();
      }
      return;
    }
    _link = TalkLink.on;
    _rideState = TalkRideState.inProgress;
    _roster = TalkRider.listOf(reply['roster']);
    _floor = TalkFloor.of(reply['talking']);
    final you = reply['you'];
    if (you is String && you.isNotEmpty) _myId = you;
    notifyListeners();
    // A clip that could not go while the connection was down goes now.
    if (_pending != null && _mine == TalkMine.failed && _problem == TalkProblem.offline) {
      unawaited(_sendPending());
    }
  }

  void _onDisconnected() {
    if (!_joined) return;
    _link = TalkLink.offline;
    _floor = null;
    // Waiting for a floor nobody can grant now.
    if (_mine == TalkMine.waiting) _cancelTalk();
    notifyListeners();
  }

  /// "Try again" on the offline line.
  void reconnect() {
    final ch = _channel;
    if (!_joined) return;
    if (ch == null) {
      unawaited(_connect(_gen));
    } else if (ch.connected) {
      unawaited(_joinRoom(_gen, ch));
    } else {
      ch.reconnect();
    }
  }

  void _onRoster(dynamic data) {
    if (data is! Map || '${data['rideId']}' != _rideId) return;
    _roster = TalkRider.listOf(data['riders']);
    notifyListeners();
  }

  void _onTalking(dynamic data) {
    if (data is! Map || '${data['rideId']}' != _rideId) return;
    _floor = TalkFloor.of(data['talking']);
    if (floor == null) {
      // The floor is free: the rider who was waiting starts, and a clip that
      // was held back goes.
      final talk = _talk;
      if (_mine == TalkMine.waiting && talk != null && !talk.over && (_held || _latched)) {
        _record(talk);
      } else if (_pending != null && _mine == TalkMine.failed && _problem == TalkProblem.busy) {
        unawaited(_sendPending());
      }
    }
    notifyListeners();
  }

  void _onClosed(dynamic data) {
    if (data is! Map || '${data['rideId']}' != _rideId) return;
    final state = _stateOf('${data['status'] ?? 'completed'}');
    _closeForRide(state == TalkRideState.inProgress ? TalkRideState.ended : state);
  }

  // ── The talk button ──────────────────────────────────────────────────────

  /// The rider's finger came down on the talk button.
  ///
  /// This is the only place the microphone permission is asked for.
  void press() {
    if (!canTalk || _closing) return;
    if (_latched) {
      // Talking hands-free: this tap sends.
      _sendOnRelease = true;
      return;
    }
    if (_held) return;
    final now = _clock();
    final last = _lastTapAt;
    _lastTapAt = null;
    _held = true;
    _pressedAt = now;
    // A second tap right after a first: keep talking without holding.
    _latched = last != null && now.difference(last) <= TalkLimits.doubleTap;
    _interrupted = false;
    _say(null);
    unawaited(_begin());
    notifyListeners();
  }

  /// The rider's finger lifted.
  void release() {
    if (_sendOnRelease) {
      _sendOnRelease = false;
      _latched = false;
      _held = false;
      _finish();
      return;
    }
    if (!_held) return;
    _held = false;
    if (_latched) {
      notifyListeners();
      return;
    }
    final now = _clock();
    final at = _pressedAt;
    if (at != null && now.difference(at) < TalkLimits.tap) {
      // A tap, not a hold. It may be the first of a double tap; either way
      // the microphone stops now.
      _lastTapAt = now;
      final wasTalking = _mine == TalkMine.recording || _mine == TalkMine.waiting;
      _cancelTalk();
      if (wasTalking) _say('Hold the button while you talk');
      return;
    }
    _finish();
  }

  /// The press was taken away by the system (a gesture, a dialog): nothing
  /// is sent.
  void cancelPress() {
    _cancelTalk();
  }

  /// The ride talk screen closed. The microphone never outlives it.
  void screenClosed() {
    _cancelTalk();
  }

  /// Screen readers cannot hold a button: one activation starts a latched
  /// talk, the next sends it.
  void toggleForAccessibility() {
    if (_latched || _mine == TalkMine.recording || _mine == TalkMine.waiting) {
      _latched = false;
      _held = false;
      _sendOnRelease = false;
      _finish();
      return;
    }
    if (!canTalk || _closing) return;
    _held = false;
    _latched = true;
    _pressedAt = _clock();
    _interrupted = false;
    _say(null);
    unawaited(_begin());
    notifyListeners();
  }

  bool _current(_Talk talk) => identical(_talk, talk) && !talk.over;

  /// A clip is being closed or sent: the button waits for it, since the
  /// floor is this rider's until it lands.
  bool get _closing =>
      _mine == TalkMine.sending || (_talk != null && !_talk!.over && _talk!.sending);

  Future<void> _begin() async {
    // A new press replaces a clip that did not go: say it again.
    if (_pending != null) _dropPending();
    final talk = _talk = _Talk();
    final account = _account;

    if (_mic != TalkMic.granted) {
      _setMine(TalkMine.askingMic);
      var allowed = await _micAllowed(ask: false);
      if (account != _account) return;
      if (!allowed) {
        // Not decided yet, or refused: the system prompt, when it will show.
        allowed = await _micAllowed(ask: true);
        if (account != _account) return;
        _mic = allowed ? TalkMic.granted : TalkMic.denied;
        // The prompt took the press with it. The rider presses again to talk.
        // (On iPhone the prompt also takes the app out of the front for a
        // moment, which has already ended this press.)
        if (identical(_talk, talk) || _talk == null) {
          talk.over = true;
          _talk = null;
          _held = false;
          _latched = false;
          _sendOnRelease = false;
          if (_mine == TalkMine.askingMic) _mine = TalkMine.idle;
          if (allowed) _say('The microphone is on. Hold the button to talk.');
        }
        notifyListeners();
        return;
      }
      _mic = TalkMic.granted;
    }
    if (!_current(talk)) return;
    if (!_held && !_latched) {
      // Let go while the phone was being asked.
      _cancelTalk();
      return;
    }
    if (!canTalk) {
      _cancelTalk();
      return;
    }
    if (floor != null) {
      // Someone is talking: wait, still holding, for them to finish.
      _setMine(TalkMine.waiting);
      return;
    }
    _record(talk);
  }

  Future<bool> _micAllowed({required bool ask}) async {
    try {
      return await _audio.micAllowed(ask: ask);
    } catch (_) {
      return false;
    }
  }

  /// "Open Settings" on the microphone card.
  Future<void> openMicSettings() async {
    try {
      await _audio.openSettings();
    } catch (_) {}
  }

  /// Starts the microphone and, beside it, asks the server for the floor. If
  /// the floor turns out to be taken, the recording is thrown away.
  void _record(_Talk talk) {
    _stopPlayback(requeue: true);
    talk.micAsked = true;
    _levels.clear();
    micLevel.value = 0;
    _recordingSince = _clock();
    _setMine(TalkMine.recording);
    _cap?.cancel();
    _cap = Timer(TalkLimits.maxClip, () {
      // The longest clip: it is sent as it is.
      _cap = null;
      if (!_current(talk)) return;
      _held = false;
      _latched = false;
      _sendOnRelease = false;
      _finish();
    });
    unawaited(_askFloor(talk));
    unawaited(_serial(() async {
      if (!_current(talk)) return;
      try {
        if (!await _audio.activate()) throw StateError('sound refused');
        final path = talk.path = await _files.recordingPath();
        await _audio.startRecording(path);
      } catch (_) {
        if (_current(talk)) {
          _cancelTalk();
          _say("The microphone couldn't start. Try again.");
        }
        return;
      }
      talk.micLive = true;
      talk.micSince = _clock();
      if (talk.over) return; // the stop queued behind this one takes it down
      _recordingSince = talk.micSince;
      _levelSub?.cancel();
      _levelSub = _audio.micLevels.listen((level) {
        if (!_current(talk)) return;
        micLevel.value = level;
        if (_levels.length < TalkLimits.maxLevels) {
          _levels.add(talkLevelStep(level));
        }
      });
      notifyListeners();
    }));
  }

  Future<void> _askFloor(_Talk talk) async {
    final ch = _channel;
    final id = _rideId;
    if (ch == null || id == null) return;
    final gen = _gen;
    final reply = await ch.request('requestRideTalkFloor', {'rideId': id},
        timeout: askTimeout);
    if (gen != _gen) return;
    if (reply == null) return; // no answer: the clip itself will find out
    if (reply['ok'] == true) {
      // Granted to a press that is already over, with no clip on its way:
      // hand it straight back, or it would stay taken until the server's
      // own timeout.
      if (talk.over && !talk.sending) ch.emit('releaseRideTalkFloor', {'rideId': id});
      return;
    }
    if (!_current(talk) || talk.sending) return;
    switch (reply['code']) {
      case 'floor_busy':
        _floor = TalkFloor.of(reply['talking']) ?? const TalkFloor();
        // Someone got there first. What was recorded goes; the rider who is
        // still holding waits their turn.
        final stillPressed = _held || _latched;
        final latched = _latched;
        _cancelTalk();
        if (stillPressed) {
          // The button says "waiting" once the microphone is off ([_micOff]).
          _held = !latched;
          _latched = latched;
          _talk = _Talk();
        }
        notifyListeners();
      case 'rate_limited':
        _cancelTalk();
        _say('You are pressing talk very often. Give it a minute.');
      case 'not_joined':
        _cancelTalk();
        reconnect();
      case 'not_member':
        _closeForRide(TalkRideState.notMember);
      case 'ride_not_in_progress':
        _closeForRide(_stateOf('${reply['status'] ?? 'completed'}'));
      default:
        break;
    }
  }

  /// The rider let go (or tapped to send, or reached the cap): the clip is
  /// closed and sent.
  void _finish() {
    final talk = _talk;
    if (talk == null || talk.over) {
      notifyListeners();
      return;
    }
    if (_mine != TalkMine.recording || !talk.micAsked) {
      // Was waiting for the floor, or the phone was still being asked.
      _cancelTalk();
      return;
    }
    _cap?.cancel();
    _cap = null;
    talk.sending = true;
    final rideId = _rideId;
    final gen = _gen;
    unawaited(_serial(() async {
      // The microphone first, whatever else has happened meanwhile.
      final path = talk.path;
      final since = talk.micSince;
      final wasLive = talk.micLive;
      await _stopMic(talk, keep: true);
      Uint8List? bytes;
      if (wasLive && path != null && !talk.over) bytes = await _files.read(path);
      if (path != null) await _files.delete(path);
      if (talk.over || gen != _gen || rideId == null) {
        // Cancelled while it was closing: nothing is sent.
        _micOff();
        return;
      }
      final length = since == null ? Duration.zero : _clock().difference(since);
      String? why;
      if (bytes == null || bytes.isEmpty) {
        why = "That didn't record. Try again.";
      } else if (length < TalkLimits.minClip) {
        why = 'Too short. Hold the button while you talk.';
      } else if (bytes.length > TalkLimits.maxClipBytes) {
        why = 'That clip was too big to send. Try a shorter one.';
      }
      if (why != null) {
        talk.over = true;
        talk.sending = false;
        if (identical(_talk, talk)) _talk = null;
        _releaseFloor();
        _micOff();
        _say(why);
        return;
      }
      talk.over = true;
      if (identical(_talk, talk)) _talk = null;
      _recordingSince = null;
      _pending = OutgoingClip(
        clipId: newTalkClipId(),
        rideId: rideId,
        duration: length > TalkLimits.maxClip ? TalkLimits.maxClip : length,
        audio: bytes!,
        levels: List<int>.of(_levels),
        recordedAt: _clock(),
      );
      _settleSoon();
      unawaited(_sendPending());
    }));
  }

  void _releaseFloor() {
    final ch = _channel;
    final id = _rideId;
    if (ch != null && id != null && ch.connected) {
      ch.emit('releaseRideTalkFloor', {'rideId': id});
    }
  }

  /// Stops the microphone at once and throws away what it recorded. Safe to
  /// call at any time, any number of times. A clip that was already closed
  /// and is on its way is not touched.
  void _cancelTalk() {
    final talk = _talk;
    _held = false;
    _latched = false;
    _sendOnRelease = false;
    _cap?.cancel();
    _cap = null;
    if (talk == null || talk.over) {
      if (_mine == TalkMine.askingMic || _mine == TalkMine.waiting) {
        _setMine(TalkMine.idle);
      }
      return;
    }
    talk.over = true;
    _talk = null;
    if (!talk.micAsked) {
      _recordingSince = null;
      _setMine(TalkMine.idle);
      return;
    }
    // A floor granted to this press from here on is handed straight back.
    final closing = talk.sending;
    talk.sending = false;
    _releaseFloor();
    // Let go a moment ago: the closing step is already stopping the
    // microphone, and now throws the clip away instead of sending it.
    if (closing) return;
    unawaited(_serial(() async {
      await _stopMic(talk, keep: false);
      final path = talk.path;
      if (path != null) await _files.delete(path);
      _micOff();
    }));
  }

  /// Stops the recorder if [talk] started it. With [keep] the file stays.
  Future<void> _stopMic(_Talk talk, {required bool keep}) async {
    // Not waited for: no level arrives after the call, and the recorder is
    // what matters here.
    unawaited(_levelSub?.cancel());
    _levelSub = null;
    if (talk.micLive) {
      talk.micLive = false;
      try {
        if (keep) {
          await _audio.stopRecording();
        } else {
          await _audio.cancelRecording();
        }
      } catch (_) {}
    }
    micLevel.value = 0;
  }

  /// The microphone is known to be off: the recording state ends here, and
  /// not before, unless a newer press has already asked for it again.
  void _micOff() {
    final newer = _talk;
    final waiting = newer != null && !newer.over;
    if (waiting && newer.micAsked) return;
    _recordingSince = null;
    if (_mine == TalkMine.recording) {
      final stillPressed = waiting && (_held || _latched);
      _setMine(stillPressed ? TalkMine.waiting : TalkMine.idle);
      // The other rider finished while the microphone was closing.
      if (stillPressed && floor == null && canTalk) {
        _record(newer);
        return;
      }
    }
    _pump();
    _settleSoon();
  }

  // ── Sending ──────────────────────────────────────────────────────────────

  Future<void> _sendPending() async {
    final clip = _pending;
    if (clip == null) return;
    if (clip.expiredAt(_clock())) {
      _dropPending();
      _say('That clip was too old to send.');
      return;
    }
    _problem = null;
    _retryAt = null;
    _setMine(TalkMine.sending);
    final ch = _channel;
    final reply = ch == null
        ? null
        : await ch.request('sendRideTalkClip', clip.toPayload(),
            timeout: sendTimeout);
    if (!identical(_pending, clip)) return; // dropped or replaced meanwhile
    if (reply != null && reply['ok'] == true) {
      _pending = null;
      _sent++;
      _setMine(TalkMine.idle);
      _pump();
      return;
    }
    switch (reply?['code']) {
      case null:
      case 'server_error':
      case 'unauthorized':
        _fail(TalkProblem.offline);
      case 'floor_busy':
        _floor = TalkFloor.of(reply?['talking']) ?? const TalkFloor();
        _fail(TalkProblem.busy);
      case 'rate_limited':
        final wait = reply?['retryAfterMs'];
        _retryAt = _clock().add(Duration(
            milliseconds: wait is num ? wait.toInt().clamp(1000, 60000) : 60000));
        _fail(TalkProblem.rateLimited);
      case 'not_joined':
        _fail(TalkProblem.offline);
        reconnect();
      case 'not_member':
        _closeForRide(TalkRideState.notMember);
      case 'ride_not_in_progress':
        _closeForRide(_stateOf('${reply?['status'] ?? 'completed'}'));
      default:
        // Refused for what it is: sending it again would change nothing.
        _dropPending();
        _say("That clip couldn't be sent.");
    }
  }

  void _fail(TalkProblem why) {
    _problem = why;
    _setMine(TalkMine.failed);
    _pump();
  }

  /// "Try again" on a clip that has not gone.
  void retrySend() {
    if (_pending == null || _mine != TalkMine.failed) return;
    unawaited(_sendPending());
  }

  /// "Discard" on a clip that has not gone.
  void discardPending() => _dropPending();

  void _dropPending() {
    final had = _pending != null;
    _pending = null;
    _problem = null;
    _retryAt = null;
    if (_mine == TalkMine.sending || _mine == TalkMine.failed) {
      _mine = TalkMine.idle;
    }
    if (had) notifyListeners();
  }

  // ── Listening ────────────────────────────────────────────────────────────

  void _onClip(dynamic data) {
    if (!_joined) return;
    final now = _clock();
    final clip = TalkClip.parse(data, now: now);
    if (clip == null || clip.rideId != _rideId) return;
    // My own voice, from this phone or another of mine, is never played back.
    if (clip.userId == _myId) return;
    if (!_seen.add(clip.id)) return;
    while (_seen.length > 64) {
      _seen.remove(_seen.first);
    }
    if (clip.expiredAt(now)) return;
    if (clip.replay || !_foreground) {
      // Said while this rider was not there to hear it: offered, not played.
      if (!_foreground || _rejoiningAfterAway) _missedAway = true;
      _missed.add(clip);
      notifyListeners();
      return;
    }
    _queue.add(clip);
    notifyListeners();
    _pump();
  }

  /// "Play" on the missed clips: they play in order, then whatever came
  /// after.
  void playMissed() {
    if (_missed.isEmpty) return;
    final now = _clock();
    _queue.insertAll(0, _missed.where((c) => !c.expiredAt(now)));
    _missed.clear();
    _missedAway = false;
    _interrupted = false;
    notifyListeners();
    _pump();
  }

  void dismissMissed() {
    if (_missed.isEmpty) return;
    _missed.clear();
    _missedAway = false;
    notifyListeners();
  }

  /// Stops what is playing and skips to the next clip.
  void skip() {
    if (_playing == null) return;
    _stopPlayback();
    _gap?.cancel();
    _gap = null;
    notifyListeners();
    _pump();
  }

  /// Plays the next clip, when nothing else has the sound.
  void _pump() {
    if (_playing != null || _gap != null) return;
    if (!_joined || !_foreground || _interrupted) return;
    // One thing at a time: clips wait while this rider talks.
    if (_mine == TalkMine.recording || _mine == TalkMine.askingMic) return;
    final now = _clock();
    // Clips are dropped, missed ones too, once the moment has passed.
    _queue.removeWhere((c) => c.expiredAt(now));
    final before = _missed.length;
    _missed.removeWhere((c) => c.expiredAt(now));
    if (_missed.isEmpty) _missedAway = false;
    if (_queue.isEmpty) {
      if (before != _missed.length) notifyListeners();
      _settleSoon();
      return;
    }
    _settle?.cancel();
    _settle = null;
    final clip = _queue.removeAt(0);
    final seq = ++_playSeq;
    _playing = clip;
    _playingSince = null;
    notifyListeners();
    unawaited(_serial(() async {
      if (seq != _playSeq) return; // stopped before it began
      String? path;
      try {
        if (!await _audio.activate()) throw StateError('sound refused');
        path = await _files.write(clip.id, clip.audio);
        if (seq == _playSeq) {
          _playingSince = _clock();
          notifyListeners();
          // Never longer than a clip may be, whatever the file says.
          final most = clip.duration + const Duration(seconds: 2);
          _playCap = Timer(
              most > TalkLimits.maxClip + const Duration(seconds: 2)
                  ? TalkLimits.maxClip + const Duration(seconds: 2)
                  : most, () {
            unawaited(_audio.stopPlayback());
          });
          await _audio.play(path);
        }
      } catch (_) {
        // A clip that will not play is skipped.
      } finally {
        _playCap?.cancel();
        _playCap = null;
        if (path != null) await _files.delete(path);
      }
      if (seq != _playSeq) return; // stopped: whoever stopped it said what next
      _playing = null;
      _playingSince = null;
      notifyListeners();
      _gap = Timer(TalkLimits.gap, () {
        _gap = null;
        _pump();
      });
    }));
  }

  /// Stops the clip being played. With [requeue] it goes back to the front
  /// of the line, to be played from its start later.
  void _stopPlayback({bool requeue = false}) {
    final clip = _playing;
    if (clip == null) return;
    _playSeq++;
    _playing = null;
    _playingSince = null;
    _playCap?.cancel();
    _playCap = null;
    if (requeue) _queue.insert(0, clip);
    // Straight to the player, not behind the queue it is blocking.
    unawaited(() async {
      try {
        await _audio.stopPlayback();
      } catch (_) {}
    }());
  }

  /// Gives the phone's sound back a moment after the last clip, so a run of
  /// clips does not flick music on and off between them.
  void _settleSoon() {
    _settle?.cancel();
    _settle = null;
    if (!_joined) return; // leaving has already given the sound back
    if (_audioArg == null && _audioMade == null) return;
    _settle = Timer(settleAfter, () {
      _settle = null;
      if (_playing != null || _queue.isNotEmpty && _foreground && !_interrupted) return;
      if (_mine == TalkMine.recording) return;
      unawaited(_serial(() => _audio.deactivate()));
    });
  }

  void _onInterruption(TalkInterruption what) {
    if (what == TalkInterruption.micLost) {
      final wasLive = _mine == TalkMine.recording;
      _cancelTalk();
      if (wasLive) _say('Another app took the microphone. Nothing was sent.');
    } else if (what == TalkInterruption.began) {
      // A call, or another app took the sound: the microphone stops and what
      // was playing waits.
      _interrupted = true;
      _cancelTalk();
      _stopPlayback(requeue: true);
      _gap?.cancel();
      _gap = null;
    } else {
      _interrupted = false;
      _pump();
    }
    notifyListeners();
  }

  // ── Small things ─────────────────────────────────────────────────────────

  void _setMine(TalkMine next) {
    if (_mine == next) return;
    _mine = next;
    notifyListeners();
  }

  void _say(String? line) {
    _noticeTimer?.cancel();
    _noticeTimer = null;
    if (_notice == line) return;
    _notice = line;
    if (line != null) {
      _noticeTimer = Timer(noticeFor, () {
        _noticeTimer = null;
        _notice = null;
        notifyListeners();
      });
    }
    notifyListeners();
  }

  Future<void> _serial(Future<void> Function() op) {
    final next = (_ops ?? Future<void>.value()).then((_) async {
      try {
        await op();
      } catch (e) {
        debugPrint('[RideTalk] sound call failed: $e');
      }
    });
    _ops = next;
    return next;
  }

  /// Completes once every sound call made so far has run. For tests.
  @visibleForTesting
  Future<void> get settled => _ops ?? Future<void>.value();

  // ── Lifecycle ────────────────────────────────────────────────────────────

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      // Anything but the front: the microphone is off before anything else.
      _cancelTalk();
    }
    // The notification shade or a system dialog passing over is not leaving:
    // clips carry on playing through it, as the socket stays up through it.
    final away = liveSocketWantedIn(state) == false ||
        state == AppLifecycleState.hidden;
    if (away && _foreground) {
      _foreground = false;
      _stopPlayback(requeue: true);
      _gap?.cancel();
      _gap = null;
      if (_queue.isNotEmpty) {
        // Not played into a pocket: offered on return.
        _missed.addAll(_queue);
        _queue.clear();
        _missedAway = true;
      }
      _settle?.cancel();
      _settle = null;
      if (_joined) unawaited(_serial(() => _audio.deactivate()));
      notifyListeners();
    } else if (state == AppLifecycleState.resumed && !_foreground) {
      _foreground = true;
      _interrupted = false;
      if (_joined) {
        _rejoiningAfterAway = true;
        if (_channel == null) unawaited(_connect(_gen));
      }
      // The rider may have changed the microphone switch in Settings.
      if (_mic == TalkMic.denied) unawaited(_recheckMic());
      final now = _clock();
      _missed.removeWhere((c) => c.expiredAt(now));
      if (_missed.isEmpty) _missedAway = false;
      notifyListeners();
    }
  }

  /// Reads the permission without asking, after a trip to Settings.
  Future<void> _recheckMic() async {
    final account = _account;
    final allowed = await _micAllowed(ask: false);
    if (account != _account || !allowed || _mic == TalkMic.granted) return;
    _mic = TalkMic.granted;
    notifyListeners();
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _retry?.cancel();
    _gap?.cancel();
    _settle?.cancel();
    _cap?.cancel();
    _playCap?.cancel();
    micLevel.dispose();
    super.dispose();
  }
}
