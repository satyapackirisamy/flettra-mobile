import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart' show Geolocator;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/ride_talk_models.dart';
import 'live_socket.dart';
import 'ride_talk.dart';

/// Ride talk on a real phone: the socket, the microphone, the speaker, the
/// temporary files and the saved choice. [RideTalk] decides everything; this
/// file only does what it is told, so the rules can be tested without a
/// phone and this is the one place the audio packages are named.

// ── The socket ───────────────────────────────────────────────────────────────

/// [TalkChannel] over a [LiveSocket] of its own.
///
/// It leaves the server while the app is in the background, as every socket
/// in the app does, and has no reason to stay: ride talk neither records nor
/// plays there. On return it connects again and the service joins again,
/// which is when the server sends what was said meanwhile.
class SocketTalkChannel implements TalkChannel {
  SocketTalkChannel(this._live);

  final LiveSocket _live;

  static Future<TalkChannel?> open() async {
    final live = await LiveSocket.open();
    return live == null ? null : SocketTalkChannel(live);
  }

  @override
  bool get connected => _live.connected;

  @override
  void onConnected(void Function() handler) =>
      _live.socket.on('connect', (_) => handler());

  @override
  void onDisconnected(void Function() handler) =>
      _live.socket.on('disconnect', (_) => handler());

  @override
  void listen(String event, void Function(dynamic data) handler) =>
      _live.socket.on(event, handler);

  @override
  void emit(String event, Object? data) {
    // Not connected: dropped, never queued to go out later by surprise.
    if (_live.connected) _live.socket.emit(event, data);
  }

  @override
  Future<Map<String, dynamic>?> request(String event, Object? data,
      {Duration timeout = const Duration(seconds: 8)}) {
    if (!_live.connected) return Future.value(null);
    final done = Completer<Map<String, dynamic>?>();
    final timer = Timer(timeout, () {
      if (!done.isCompleted) done.complete(null);
    });
    try {
      _live.socket.emitWithAck(event, data, ack: ([dynamic reply]) {
        timer.cancel();
        if (done.isCompleted) return;
        done.complete(reply is Map ? Map<String, dynamic>.from(reply) : null);
      });
    } catch (_) {
      timer.cancel();
      if (!done.isCompleted) done.complete(null);
    }
    return done.future;
  }

  @override
  void start() {
    _live.leaveWhileAway();
    _live.start();
  }

  @override
  void reconnect() => unawaited(_live.reconnectNow());

  @override
  void close() => _live.close();
}

// ── Sound ────────────────────────────────────────────────────────────────────

/// [TalkAudio] with `record`, `just_audio` and `audio_session`.
///
/// Nothing is created until it is first needed, so a rider who never opens
/// ride talk never touches the microphone, the player or the audio session.
///
/// The audio session is set for two-way voice: on iPhone play-and-record,
/// through the speaker unless a headset is connected, with Bluetooth headsets
/// allowed for both hearing and speaking. On Android the clips play as media
/// (so they follow the phone to a Bluetooth headset) and the phone asks other
/// apps to lower or pause while one plays. The session is active only while
/// recording or playing; letting go of it is what lets music carry on.
///
/// On Android the microphone is the phone's own, or a wired headset's. Using
/// a Bluetooth headset's microphone needs the phone to open a call-style
/// link, which takes the MODIFY_AUDIO_SETTINGS permission this app does not
/// declare, so [AndroidRecordConfig.manageBluetooth] is off.
class DeviceTalkAudio implements TalkAudio {
  AudioRecorder? _recorder;
  AudioPlayer? _player;
  AudioSession? _session;
  bool _configured = false;
  bool _recording = false;

  final StreamController<double> _levels = StreamController<double>.broadcast();
  final StreamController<TalkInterruption> _interruptions =
      StreamController<TalkInterruption>.broadcast();
  final StreamController<TalkOutput> _outputs =
      StreamController<TalkOutput>.broadcast();

  StreamSubscription<Amplitude>? _ampSub;
  StreamSubscription<RecordState>? _stateSub;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<AudioDevicesChangedEvent>? _devicesSub;

  AudioRecorder get _rec => _recorder ??= AudioRecorder();

  static final AudioSessionConfiguration _voice = AudioSessionConfiguration(
    avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
    avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.allowBluetooth |
        AVAudioSessionCategoryOptions.defaultToSpeaker,
    avAudioSessionMode: AVAudioSessionMode.defaultMode,
    avAudioSessionRouteSharingPolicy:
        AVAudioSessionRouteSharingPolicy.defaultPolicy,
    // Tells a music app it may carry on once a clip has played.
    avAudioSessionSetActiveOptions:
        AVAudioSessionSetActiveOptions.notifyOthersOnDeactivation,
    androidAudioAttributes: const AndroidAudioAttributes(
      contentType: AndroidAudioContentType.speech,
      usage: AndroidAudioUsage.media,
    ),
    androidAudioFocusGainType: AndroidAudioFocusGainType.gainTransientMayDuck,
    androidWillPauseWhenDucked: false,
  );

  Future<AudioSession> _ready() async {
    final session = _session ??= await AudioSession.instance;
    if (_configured) return session;
    await session.configure(_voice);
    _configured = true;
    _interruptionSub = session.interruptionEventStream.listen((event) {
      // Being asked to play more quietly is not a reason to stop.
      if (event.type == AudioInterruptionType.duck) return;
      _interruptions
          .add(event.begin ? TalkInterruption.began : TalkInterruption.ended);
    });
    _devicesSub = session.devicesChangedEventStream.listen((_) async {
      _outputs.add(await currentOutput());
    });
    return session;
  }

  @override
  Future<bool> micAllowed({required bool ask}) =>
      _rec.hasPermission(request: ask);

  /// The app's own page in the phone's Settings, where the microphone switch
  /// is. Geolocator is only the door: it opens the page and asks for nothing.
  @override
  Future<void> openSettings() async {
    try {
      await Geolocator.openAppSettings();
    } catch (_) {}
  }

  @override
  Future<bool> activate() async {
    final session = await _ready();
    return session.setActive(true);
  }

  @override
  Future<void> deactivate() async {
    try {
      await _session?.setActive(false);
    } catch (_) {
      // The system refuses while something of ours is still running; the
      // next quiet moment tries again.
    }
  }

  @override
  Future<void> startRecording(String path) async {
    await _rec.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: TalkLimits.bitRate,
        sampleRate: TalkLimits.sampleRate,
        numChannels: 1,
        androidConfig: AndroidRecordConfig(manageBluetooth: false),
        iosConfig: IosRecordConfig(categoryOptions: [
          IosAudioCategoryOption.defaultToSpeaker,
          IosAudioCategoryOption.allowBluetooth,
        ]),
        // A call or another app taking the microphone pauses the recorder;
        // [RideTalk] hears of it below and throws the clip away.
        audioInterruption: AudioInterruptionMode.pause,
      ),
      path: path,
    );
    _recording = true;
    _ampSub = _rec
        .onAmplitudeChanged(TalkLimits.levelEvery)
        .listen((a) => _levels.add(talkLevelOf(a.current)), onError: (_) {});
    _stateSub = _rec.onStateChanged().listen((state) {
      if (_recording && state == RecordState.pause) {
        _interruptions.add(TalkInterruption.micLost);
      }
    }, onError: (_) {});
  }

  Future<void> _stopListening() async {
    _recording = false;
    await _ampSub?.cancel();
    _ampSub = null;
    await _stateSub?.cancel();
    _stateSub = null;
  }

  @override
  Future<void> stopRecording() async {
    await _stopListening();
    await _recorder?.stop();
  }

  @override
  Future<void> cancelRecording() async {
    await _stopListening();
    // Stops and deletes the file.
    await _recorder?.cancel();
  }

  @override
  Stream<double> get micLevels => _levels.stream;

  @override
  Future<void> play(String path) async {
    // This class activates the session and hears interruptions itself, so
    // the player must not do either behind its back.
    final player = _player ??= AudioPlayer(
      handleInterruptions: false,
      handleAudioSessionActivation: false,
    );
    try {
      await player.setFilePath(path);
      // Completes when the clip ends, or when [stopPlayback] stops it.
      await player.play();
    } finally {
      try {
        await player.stop();
      } catch (_) {}
    }
  }

  @override
  Future<void> stopPlayback() async {
    try {
      await _player?.stop();
    } catch (_) {}
  }

  @override
  Stream<TalkInterruption> get interruptions => _interruptions.stream;

  @override
  Stream<TalkOutput> get outputs => _outputs.stream;

  @override
  Future<TalkOutput> currentOutput() async {
    try {
      final session = await _ready();
      return talkOutputOf(
          {for (final d in await session.getDevices()) d.type.name});
    } catch (_) {
      return TalkOutput.phone;
    }
  }

  @override
  Future<void> dispose() async {
    await _stopListening();
    await _interruptionSub?.cancel();
    await _devicesSub?.cancel();
    _interruptionSub = null;
    _devicesSub = null;
    _configured = false;
    try {
      await _recorder?.dispose();
    } catch (_) {}
    _recorder = null;
    try {
      await _player?.dispose();
    } catch (_) {}
    _player = null;
    await deactivate();
  }
}

/// What the rider hears through, from the kinds of audio device the phone
/// reports (`AudioDeviceType` names): a Bluetooth headset, a wired one, or
/// the phone itself.
@visibleForTesting
TalkOutput talkOutputOf(Set<String> deviceTypes) {
  const bluetooth = {'bluetoothSco', 'bluetoothA2dp', 'bluetoothLe', 'hearingAid'};
  const wired = {'wiredHeadset', 'wiredHeadphones', 'headsetMic', 'usbAudio'};
  if (deviceTypes.any(bluetooth.contains)) return TalkOutput.bluetooth;
  if (deviceTypes.any(wired.contains)) return TalkOutput.wired;
  return TalkOutput.phone;
}

// ── Temporary files ──────────────────────────────────────────────────────────

/// Clips on their way in or out, in a folder of their own under the system's
/// temporary directory. Each file is deleted as soon as it has been sent or
/// played, and the whole folder when ride talk is left or the app starts.
class DiskTalkFiles implements TalkFiles {
  Directory? _dir;
  int _n = 0;

  Future<Directory> _folder() async {
    final known = _dir;
    if (known != null && known.existsSync()) return known;
    final base = await getTemporaryDirectory();
    final dir = Directory('${base.path}/ride_talk');
    await dir.create(recursive: true);
    return _dir = dir;
  }

  @override
  Future<String> recordingPath() async {
    final dir = await _folder();
    return '${dir.path}/out_${DateTime.now().microsecondsSinceEpoch}_${_n++}.m4a';
  }

  @override
  Future<String> write(String name, Uint8List bytes) async {
    final dir = await _folder();
    final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final file = File('${dir.path}/in_${safe}_${_n++}.m4a');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  @override
  Future<Uint8List?> read(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> delete(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  @override
  Future<void> clear() async {
    try {
      final base = await getTemporaryDirectory();
      final dir = Directory('${base.path}/ride_talk');
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
    _dir = null;
  }
}

// ── The saved choice ─────────────────────────────────────────────────────────

/// The rides this rider turned ride talk on for, in shared preferences, so
/// the choice is still there after a restart of the app.
class PrefsTalkStore implements TalkStore {
  const PrefsTalkStore();

  static const String key = 'ride_talk_on_rides';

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
