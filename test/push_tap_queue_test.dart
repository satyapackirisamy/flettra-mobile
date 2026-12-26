import 'package:flettra_mobile/src/utils/push_tap_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PushTapQueue', () {
    late DateTime now;
    late PushTapQueue<String> taps;

    setUp(() {
      now = DateTime(2026, 12, 15, 9);
      taps = PushTapQueue<String>(clock: () => now);
    });

    test('nothing held: nothing to open', () {
      expect(taps.hasPending, isFalse);
      expect(taps.take(), isNull);
    });

    test('a held tap is opened once', () {
      taps.hold('ride chat');
      expect(taps.hasPending, isTrue);
      expect(taps.take(), 'ride chat');
      expect(taps.hasPending, isFalse);
      expect(taps.take(), isNull);
    });

    test('the latest tap wins', () {
      taps.hold('first');
      taps.hold('second');
      expect(taps.take(), 'second');
    });

    test('a tap held for a few minutes still opens', () {
      taps.hold('circle chat');
      now = now.add(const Duration(minutes: 4, seconds: 59));
      expect(taps.take(), 'circle chat');
    });

    test('a tap older than that is dropped', () {
      taps.hold('circle chat');
      now = now.add(pushTapMaxAge + const Duration(seconds: 1));
      expect(taps.hasPending, isFalse);
      expect(taps.take(), isNull);
    });

    test('sign-out drops the held tap', () {
      taps.hold('last rider\'s chat');
      taps.clear();
      expect(taps.take(), isNull);
    });

    test('the same tap is taken in only once', () {
      // The launch tap and the "opened the app" tap may be the same message.
      expect(taps.accept('m1'), isTrue);
      expect(taps.accept('m1'), isFalse);
      expect(taps.accept('m2'), isTrue);
      // Sign-out does not let an opened tap open again.
      taps.clear();
      expect(taps.accept('m1'), isFalse);
    });

    test('a tap without an id is always taken in', () {
      expect(taps.accept(null), isTrue);
      expect(taps.accept(null), isTrue);
      expect(taps.accept(''), isTrue);
    });
  });
}
