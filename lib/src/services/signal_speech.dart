import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ride_talk.dart';

/// Says a line out loud. The phone's own voice in the app; a list in tests.
abstract class SignalSpeaker {
  /// [ownsAudio] is false while something else in the app (ride talk) has
  /// set the phone's audio up for itself and must be left as it is.
  Future<void> say(String text, {bool ownsAudio = true});
  Future<void> stop();
}

/// [SignalSpeaker] with the phone's built-in voice. It needs no permission
/// on either platform: it only plays sound.
///
/// Music keeps playing, quieter, while a line is said, as with a map app's
/// directions. Nothing here is allowed to break the map: a phone with no
/// voice installed just stays silent.
class PhoneSignalSpeaker implements SignalSpeaker {
  FlutterTts? _tts;
  bool _ready = false;

  Future<FlutterTts> _voice() async {
    final tts = _tts ??= FlutterTts();
    if (_ready) return tts;
    _ready = true;
    try {
      // Indian English when the phone has it; its own default otherwise.
      if (await tts.isLanguageAvailable('en-IN') == true) {
        await tts.setLanguage('en-IN');
      }
      await tts.setVolume(1.0);
      await tts.setPitch(1.0);
      if (!kIsWeb && Platform.isAndroid) {
        // Spoken like directions: over the music, which dips for it.
        await tts.setAudioAttributesForNavigation();
      }
    } catch (e) {
      debugPrint('[Signals] voice set-up: $e');
    }
    return tts;
  }

  @override
  Future<void> say(String text, {bool ownsAudio = true}) async {
    try {
      final tts = await _voice();
      if (!kIsWeb && Platform.isIOS && ownsAudio) {
        // Heard with the ring switch off, and over music, which dips and
        // comes back when the line is done.
        await tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playback,
          [
            IosTextToSpeechAudioCategoryOptions.duckOthers,
            IosTextToSpeechAudioCategoryOptions
                .interruptSpokenAudioAndMixWithOthers,
          ],
          IosTextToSpeechAudioMode.voicePrompt,
        );
      }
      await tts.stop();
      await tts.speak(text, focus: true);
    } catch (e) {
      debugPrint('[Signals] could not speak: $e');
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}

/// Reading signals aloud: the rider's choice, and saying each one once.
///
/// One for the app, so a signal heard on the map is not said again by
/// anything else that learns of it.
class SignalSpeech {
  SignalSpeech({
    SignalSpeaker? speaker,
    bool Function()? audioTaken,
    bool Function()? micLive,
    bool Function()? appInFront,
  })  : _speaker = speaker ?? PhoneSignalSpeaker(),
        _audioTaken = audioTaken ?? (() => false),
        _micLive = micLive ?? (() => false),
        _appInFront = appInFront ?? _resumed;

  static SignalSpeech? _instance;

  /// The app's own. It knows about ride talk: while the rider is in a talk
  /// room the phone's audio is set up for voice and is left as it is, and
  /// nothing is said while their own microphone is live.
  static SignalSpeech get instance => _instance ??= SignalSpeech(
        audioTaken: () => RideTalk.instance.joined,
        micLive: () => RideTalk.instance.micLive,
      );

  /// Puts one with fakes in place for a test; null goes back to a real one.
  @visibleForTesting
  static set debugInstance(SignalSpeech? speech) => _instance = speech;

  static const String prefKey = 'signals_read_aloud';

  final SignalSpeaker _speaker;
  final bool Function() _audioTaken;
  final bool Function() _micLive;
  final bool Function() _appInFront;

  /// "Read signals aloud". On until the rider turns it off; remembered on
  /// this phone.
  final ValueNotifier<bool> readAloud = ValueNotifier<bool>(true);

  final List<String> _said = [];
  Future<void>? _loading;

  static bool _resumed() {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  /// Reads the saved choice. Safe to call often: it reads once.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      readAloud.value = prefs.getBool(prefKey) ?? true;
    } catch (_) {
      // No storage: stay on, the default.
    }
  }

  Future<void> setReadAloud(bool on) async {
    readAloud.value = on;
    if (!on) unawaited(_speaker.stop());
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefKey, on);
    } catch (_) {}
  }

  /// Says [text] for the signal [id], once ever. Silent when the rider has
  /// turned reading aloud off, when the app is not in front (no speech from
  /// the background), while this rider's own microphone is live on ride
  /// talk, and with [screenReader] on: the banner is announced by the screen
  /// reader then, and two voices at once would say it twice.
  ///
  /// True when it spoke.
  Future<bool> sayOnce(String id, String text, {bool screenReader = false}) async {
    if (id.isEmpty || _said.contains(id)) return false;
    _said.add(id);
    if (_said.length > 60) _said.removeAt(0);
    await load();
    if (!readAloud.value || screenReader) return false;
    if (!_appInFront() || _micLive()) return false;
    await _speaker.say(text, ownsAudio: !_audioTaken());
    return true;
  }
}
