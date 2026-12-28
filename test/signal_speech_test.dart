import 'package:flettra_mobile/src/services/signal_speech.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'signal_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeSpeaker speaker;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    speaker = FakeSpeaker();
  });

  SignalSpeech speech({
    bool audioTaken = false,
    bool micLive = false,
    bool inFront = true,
  }) =>
      SignalSpeech(
        speaker: speaker,
        audioTaken: () => audioTaken,
        micLive: () => micLive,
        appInFront: () => inFront,
      );

  test('reading aloud is on until the rider turns it off', () async {
    final s = speech();
    await s.load();
    expect(s.readAloud.value, isTrue);
    expect(await s.sayOnce('s-1', 'Arjun says fuel stop'), isTrue);
    expect(speaker.said, ['Arjun says fuel stop']);
    expect(speaker.owned, [true]);
  });

  test('a signal is said once, however often it is heard of', () async {
    final s = speech();
    expect(await s.sayOnce('s-1', 'Arjun says fuel stop'), isTrue);
    expect(await s.sayOnce('s-1', 'Arjun says fuel stop'), isFalse);
    expect(await s.sayOnce('s-2', 'Priya says regroup'), isTrue);
    expect(speaker.said, ['Arjun says fuel stop', 'Priya says regroup']);
  });

  test('two that learn of it at the same moment still say it once', () async {
    final s = speech();
    final both = await Future.wait([
      s.sayOnce('s-1', 'Arjun says fuel stop'),
      s.sayOnce('s-1', 'Arjun says fuel stop'),
    ]);
    expect(both.where((spoke) => spoke), hasLength(1));
    expect(speaker.said, hasLength(1));
  });

  test('nothing is said for a signal with no id', () async {
    expect(await speech().sayOnce('', 'Arjun says fuel stop'), isFalse);
    expect(speaker.said, isEmpty);
  });

  test('turned off, nothing is said, and the phone remembers', () async {
    final s = speech();
    await s.setReadAloud(false);
    expect(speaker.stops, 1);
    expect(await s.sayOnce('s-1', 'Arjun says fuel stop'), isFalse);
    expect(speaker.said, isEmpty);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(SignalSpeech.prefKey), isFalse);

    // The app starts again: a new one reads what was saved.
    final next = speech();
    await next.load();
    expect(next.readAloud.value, isFalse);
    expect(await next.sayOnce('s-2', 'Priya says regroup'), isFalse);

    await next.setReadAloud(true);
    expect(await next.sayOnce('s-3', 'Priya says all good'), isTrue);
    expect(speaker.said, ['Priya says all good']);
  });

  test('a saved "off" is read before the first signal is said', () async {
    SharedPreferences.setMockInitialValues({SignalSpeech.prefKey: false});
    expect(await speech().sayOnce('s-1', 'Arjun says fuel stop'), isFalse);
    expect(speaker.said, isEmpty);
  });

  test('with a screen reader on, the banner is announced and the voice stays out',
      () async {
    final s = speech();
    expect(await s.sayOnce('s-1', 'Arjun says fuel stop', screenReader: true),
        isFalse);
    expect(speaker.said, isEmpty);
    // And not said later either: it has been announced.
    expect(await s.sayOnce('s-1', 'Arjun says fuel stop'), isFalse);
  });

  test('nothing is said while the app is not in front', () async {
    expect(await speech(inFront: false).sayOnce('s-1', 'Arjun says fuel stop'),
        isFalse);
    expect(speaker.said, isEmpty);
  });

  test("nothing is said over the rider's own live microphone", () async {
    expect(await speech(micLive: true).sayOnce('s-1', 'Arjun says fuel stop'),
        isFalse);
    expect(speaker.said, isEmpty);
  });

  test("in a ride talk room it speaks, and leaves the phone's audio as it is",
      () async {
    expect(await speech(audioTaken: true).sayOnce('s-1', 'Arjun says fuel stop'),
        isTrue);
    expect(speaker.owned, [false]);
  });
}
