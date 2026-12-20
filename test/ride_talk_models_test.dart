import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flettra_mobile/src/services/ride_talk.dart';
import 'package:flettra_mobile/src/services/ride_talk_device.dart';
import 'package:flettra_mobile/src/utils/ride_talk_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ride_talk_fakes.dart';

void main() {
  final now = DateTime(2026, 12, 20, 10);

  group('a clip that arrives', () {
    test('is read with its sound, its length, its loudness and its age', () {
      final audio = fakeM4a(900);
      final clip = TalkClip.parse(
        clipEvent(
          id: 'c1',
          durationMs: 4200,
          ageMs: 30000,
          replay: true,
          levels: const [0, 15, 30, -4],
          audio: audio,
        ),
        now: now,
      )!;

      expect(clip.id, 'c1');
      expect(clip.rideId, 'ride-1');
      expect(clip.userId, 'arun-1');
      expect(clip.name, 'Arun');
      expect(clip.duration, const Duration(milliseconds: 4200));
      expect(clip.audio, audio);
      expect(clip.replay, isTrue);
      expect(clip.sentAt, now.subtract(const Duration(seconds: 30)));
      // Loudness is 0 to 1, whatever was sent.
      expect(clip.levels, [0, 1, 1, 0]);
    });

    test('is refused when it is not a playable clip', () {
      TalkClip? read(Map<String, dynamic> change) =>
          TalkClip.parse({...clipEvent(), ...change}, now: now);

      expect(read({}), isNotNull);
      expect(read({'id': ''}), isNull);
      expect(read({'id': null}), isNull);
      expect(read({'rideId': ''}), isNull);
      expect(read({'userId': null}), isNull);
      expect(read({'codec': 'opus'}), isNull);
      expect(read({'codec': null}), isNull);
      expect(read({'durationMs': 0}), isNull);
      expect(read({'durationMs': -5}), isNull);
      expect(read({'durationMs': '3000'}), isNull);
      expect(read({'durationMs': 32001}), isNull);
      expect(read({'durationMs': 31500}), isNotNull);
      expect(read({'audio': ''}), isNull);
      expect(read({'audio': 12}), isNull);
      expect(read({'audio': 'not base64 !!'}), isNull);
      expect(read({'audio': base64Encode(Uint8List(8))}), isNull);
      expect(TalkClip.parse('clip', now: now), isNull);
      expect(TalkClip.parse(null, now: now), isNull);
      expect(TalkClip.parse(const [1, 2], now: now), isNull);
    });

    test('is refused when it is bigger than a clip may be', () {
      final big = base64Encode(Uint8List(TalkLimits.maxClipBytes + 1));
      expect(TalkClip.parse({...clipEvent(), 'audio': big}, now: now), isNull);
      final most = base64Encode(fakeM4a(TalkLimits.maxClipBytes));
      expect(TalkClip.parse({...clipEvent(), 'audio': most}, now: now),
          isNotNull);
    });

    test('has a name even when the server sent none', () {
      expect(TalkClip.parse({...clipEvent(), 'name': null}, now: now)!.name,
          'A rider');
      expect(TalkClip.parse({...clipEvent(), 'name': '  '}, now: now)!.name,
          'A rider');
    });

    test('is too old two minutes after it was said', () {
      final clip = TalkClip.parse(clipEvent(ageMs: 100000), now: now)!;
      expect(clip.expiredAt(now), isFalse);
      expect(clip.expiredAt(now.add(const Duration(seconds: 19))), isFalse);
      expect(clip.expiredAt(now.add(const Duration(seconds: 20))), isTrue);
    });

    test('says how loud it is at any moment', () {
      final clip =
          TalkClip.parse(clipEvent(levels: const [0, 15, 6]), now: now)!;
      expect(clip.levelAt(Duration.zero), 0);
      expect(clip.levelAt(const Duration(milliseconds: 150)), 1);
      expect(clip.levelAt(const Duration(milliseconds: 299)), closeTo(0.4, 1e-9));
      expect(clip.levelAt(const Duration(milliseconds: 300)), 0);
      expect(clip.levelAt(const Duration(milliseconds: -1)), 0);
      final silent = TalkClip.parse({...clipEvent(), 'levels': null}, now: now)!;
      expect(silent.levelAt(const Duration(milliseconds: 100)), 0);
    });

    test('keeps no more loudness than a clip can have', () {
      final clip = TalkClip.parse(
          clipEvent(levels: List<int>.filled(1000, 7)), now: now)!;
      expect(clip.levels, hasLength(TalkLimits.maxLevels));
    });
  });

  group('who is there and who is talking', () {
    test('the list drops what is not a rider and anyone listed twice', () {
      final riders = TalkRider.listOf([
        {'userId': 'a', 'name': 'Arun'},
        {'userId': 'a', 'name': 'Arun again'},
        {'userId': '', 'name': 'Nobody'},
        {'name': 'No id'},
        'text',
        {'userId': 'b'},
      ]);
      expect([for (final r in riders) '${r.userId}:${r.name}'],
          ['a:Arun', 'b:A rider']);
      expect(TalkRider.listOf(null), isEmpty);
      expect(TalkRider.listOf('x'), isEmpty);
    });

    test('the floor is a name, or "another rider" when it may not be said', () {
      expect(TalkFloor.of(null), isNull);
      expect(TalkFloor.of('x'), isNull);
      expect(TalkFloor.of({'userId': 'a', 'name': ' Arun '})!.line,
          'Arun is talking');
      final hidden = TalkFloor.of({'userId': null, 'name': null})!;
      expect(hidden.userId, isNull);
      expect(hidden.line, 'Another rider is talking');
    });
  });

  group('a clip on its way out', () {
    test('is sent in the shape the server checks', () {
      final clip = OutgoingClip(
        clipId: newTalkClipId(),
        rideId: 'ride-1',
        duration: const Duration(milliseconds: 2500),
        audio: fakeM4a(1200),
        levels: const [1, 2, 3],
        recordedAt: now,
      );
      final sent = clip.toPayload();
      expect(sent.keys.toSet(),
          {'rideId', 'clipId', 'codec', 'durationMs', 'audio', 'levels'});
      expect(sent['codec'], 'aac-m4a');
      expect(sent['durationMs'], 2500);
      expect(base64Decode(sent['audio'] as String), clip.audio);
      expect(sent['levels'], [1, 2, 3]);
      // It survives the trip as JSON.
      expect(jsonDecode(jsonEncode(sent)), sent);
      expect(clip.expiredAt(now.add(const Duration(seconds: 119))), isFalse);
      expect(clip.expiredAt(now.add(TalkLimits.keep)), isTrue);
    });

    test('ids are the server\'s kind and do not repeat', () {
      final ids = {for (var i = 0; i < 500; i++) newTalkClipId()};
      expect(ids, hasLength(500));
      for (final id in ids) {
        expect(id, matches(RegExp(r'^[A-Za-z0-9_-]{8,48}$')));
      }
    });
  });

  group('small things', () {
    test('a microphone level becomes a bar height', () {
      expect(talkLevelOf(-160), 0);
      expect(talkLevelOf(-55), 0);
      expect(talkLevelOf(0), 1);
      expect(talkLevelOf(6), 1);
      expect(talkLevelOf(double.nan), 0);
      expect(talkLevelOf(double.negativeInfinity), 0);
      // Normal speech moves the bars well up.
      expect(talkLevelOf(-20), inInclusiveRange(0.6, 0.9));
      expect(talkLevelOf(-30) < talkLevelOf(-20), isTrue);
    });

    test('a bar height becomes the whole number that is sent', () {
      expect(talkLevelStep(0), 0);
      expect(talkLevelStep(1), 15);
      expect(talkLevelStep(0.5), 8);
      expect(talkLevelStep(7), 15);
      expect(talkLevelStep(-1), 0);
    });

    test('times read as minutes and seconds', () {
      expect(talkClock(Duration.zero), '0:00');
      expect(talkClock(const Duration(milliseconds: 7900)), '0:07');
      expect(talkClock(const Duration(seconds: 30)), '0:30');
      expect(talkClock(const Duration(seconds: 75)), '1:15');
      expect(talkClock(const Duration(seconds: -3)), '0:00');
    });

    test('the limits hold together', () {
      expect(TalkLimits.maxClip, const Duration(seconds: 30));
      expect(TalkLimits.tap < TalkLimits.doubleTap, isTrue);
      expect(TalkLimits.minClip > TalkLimits.tap, isTrue);
      // A full clip at the chosen bit rate fits under the size cap.
      final fullClip =
          TalkLimits.bitRate / 8 * TalkLimits.maxClip.inSeconds * 1.25;
      expect(fullClip, lessThan(TalkLimits.maxClipBytes));
      // One level every tenth of a second covers the longest clip.
      expect(TalkLimits.maxLevels * TalkLimits.levelEvery.inMilliseconds,
          greaterThanOrEqualTo(TalkLimits.maxClip.inMilliseconds));
    });

    test('a headset is told from the kinds of sound device the phone lists', () {
      expect(talkOutputOf({}), TalkOutput.phone);
      expect(talkOutputOf({'builtInSpeaker', 'builtInMic', 'builtInEarpiece'}),
          TalkOutput.phone);
      expect(talkOutputOf({'builtInSpeaker', 'bluetoothSco'}),
          TalkOutput.bluetooth);
      expect(talkOutputOf({'bluetoothA2dp'}), TalkOutput.bluetooth);
      expect(talkOutputOf({'bluetoothLe'}), TalkOutput.bluetooth);
      expect(talkOutputOf({'wiredHeadset'}), TalkOutput.wired);
      expect(talkOutputOf({'wiredHeadphones', 'builtInSpeaker'}),
          TalkOutput.wired);
      // Both: the Bluetooth one is what the phone uses.
      expect(talkOutputOf({'wiredHeadset', 'bluetoothA2dp'}),
          TalkOutput.bluetooth);
    });
  });

  group('the saved choice', () {
    test('is kept between runs of the app and can be emptied', () async {
      SharedPreferences.setMockInitialValues({});
      const store = PrefsTalkStore();
      expect(await store.load(), isEmpty);

      await store.save({'ride-2', 'ride-1'});
      expect(await store.load(), {'ride-1', 'ride-2'});
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(PrefsTalkStore.key), ['ride-1', 'ride-2']);

      await store.save({});
      expect(await store.load(), isEmpty);
      expect(prefs.containsKey(PrefsTalkStore.key), isFalse);
    });
  });

  // What the owner agreed to, held in place: the microphone is asked for in
  // one place only, ride talk never goes near location, and the app declares
  // nothing it was not allowed to.
  group('permissions', () {
    final lib = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    String read(String path) => File(path).readAsStringSync();
    List<String> filesWith(Pattern what) => [
          for (final f in lib)
            if (f.readAsStringSync().contains(what)) f.path
        ]..sort();

    const talkFiles = [
      'lib/src/services/ride_talk.dart',
      'lib/src/services/ride_talk_device.dart',
      'lib/src/utils/ride_talk_models.dart',
      'lib/src/screens/ride_talk_screen.dart',
      'lib/src/widgets/ride_talk/talk_button.dart',
      'lib/src/widgets/ride_talk/talk_level_bars.dart',
      'lib/src/widgets/ride_talk/ride_talk_pill.dart',
    ];

    test('the microphone prompt has one caller: a press of the talk button', () {
      // The one line that may show the system prompt...
      expect(filesWith('micAllowed(ask: true)'),
          ['lib/src/services/ride_talk.dart']);
      final service = read('lib/src/services/ride_talk.dart');
      expect('micAllowed(ask: true)'.allMatches(service), hasLength(1));

      // ...is inside _begin, which only the talk button reaches.
      final begin = service.indexOf('Future<void> _begin() async {');
      final ask = service.indexOf('micAllowed(ask: true)');
      final next = service.indexOf('\n  Future<bool> _micAllowed', begin);
      expect(begin, greaterThan(0));
      expect(ask, inExclusiveRange(begin, next));
      expect(RegExp(r'unawaited\(_begin\(\)\)').allMatches(service), hasLength(2));
      String body(String signature) {
        final at = service.indexOf(signature);
        expect(at, greaterThan(0), reason: signature);
        return service.substring(at, service.indexOf('\n  }\n', at));
      }

      expect(body('  void press() {'), contains('unawaited(_begin())'));
      expect(body('  void toggleForAccessibility() {'),
          contains('unawaited(_begin())'));

      // The recorder's own permission call is made in one place.
      expect(filesWith(RegExp(r'hasPermission\(request:')),
          ['lib/src/services/ride_talk_device.dart']);
    });

    test('only the device file knows the audio packages', () {
      for (final package in ['record', 'just_audio', 'audio_session']) {
        expect(filesWith("package:$package/"),
            ['lib/src/services/ride_talk_device.dart'],
            reason: package);
      }
    });

    test('ride talk never asks for, reads or watches location', () {
      final location = RegExp(
          r'requestPermission|checkPermission|LocationPermission|'
          r'getCurrentPosition|getLastKnownPosition|getPositionStream|'
          r'LiveLocationSource|ride_locator|location_service');
      for (final path in talkFiles) {
        expect(location.hasMatch(read(path)), isFalse, reason: path);
      }
      // Geolocator appears once, as the door to the app's page in Settings.
      final device = read('lib/src/services/ride_talk_device.dart');
      expect(RegExp(r'Geolocator\.\w+').allMatches(device).map((m) => m[0]),
          ['Geolocator.openAppSettings']);
      for (final path in talkFiles.where((p) => !p.endsWith('_device.dart'))) {
        expect(read(path).contains('Geolocator'), isFalse, reason: path);
      }
    });

    test('the iPhone microphone line says both uses, and nothing runs in the '
        'background for sound', () {
      final plist = read('ios/Runner/Info.plist');
      final line = RegExp(
              r'<key>NSMicrophoneUsageDescription</key>\s*<string>([^<]+)</string>')
          .firstMatch(plist)!
          .group(1)!;
      expect(line, contains('trip expense'));
      expect(line, contains('ride group'));
      expect(line, contains('only while'));

      final modes = RegExp(r'<key>UIBackgroundModes</key>\s*<array>(.*?)</array>',
              dotAll: true)
          .firstMatch(plist)!
          .group(1)!;
      expect(modes, isNot(contains('audio')));
      expect(modes, isNot(contains('voip')));
      expect(plist, isNot(contains('push-to-talk')));
    });

    test('Android declares the microphone and none of the extras', () {
      final manifest = read('android/app/src/main/AndroidManifest.xml');
      expect(manifest, contains('android.permission.RECORD_AUDIO'));
      for (final extra in [
        'BLUETOOTH_CONNECT',
        'BLUETOOTH_SCAN',
        'MODIFY_AUDIO_SETTINGS',
        'FOREGROUND_SERVICE_MICROPHONE',
        'FOREGROUND_SERVICE_MEDIA_PLAYBACK',
        'CAPTURE_AUDIO_OUTPUT',
      ]) {
        expect(manifest, isNot(contains(extra)), reason: extra);
      }
      // The recorder is told not to open a Bluetooth call link, which is
      // the one thing that would need MODIFY_AUDIO_SETTINGS.
      expect(read('lib/src/services/ride_talk_device.dart'),
          contains('AndroidRecordConfig(manageBluetooth: false)'));
    });
  });
}
