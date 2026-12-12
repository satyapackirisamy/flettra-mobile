import 'package:flettra_mobile/src/widgets/live/pin_glide.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// About 111 m per 0.001 degree of latitude.
const a = (lat: 12.9716, lng: 77.5946);
const b = (lat: 12.9726, lng: 77.5946);
const far = (lat: 12.9816, lng: 77.5946); // ~1.1 km from a

void main() {
  group('glideMeters', () {
    test('measures along the ground', () {
      expect(glideMeters(a, b), closeTo(111, 2));
      expect(glideMeters(a, a), 0);
      expect(glideMeters(a, far), greaterThan(snapMeters));
    });
  });

  group('glideDuration', () {
    test('takes the gap between fixes', () {
      expect(
          glideDuration(from: a, to: b, sinceLast: const Duration(milliseconds: 600)),
          const Duration(milliseconds: 600));
    });

    test('is capped at a second', () {
      expect(glideDuration(from: a, to: b, sinceLast: const Duration(seconds: 5)),
          maxGlide);
    });

    test('snaps a new pin, a long jump, no move and reduced motion', () {
      expect(glideDuration(from: a, to: b, sinceLast: null), isNull);
      expect(
          glideDuration(from: a, to: far, sinceLast: const Duration(seconds: 1)),
          isNull);
      expect(glideDuration(from: a, to: a, sinceLast: const Duration(seconds: 1)),
          isNull);
      expect(
          glideDuration(
              from: a, to: b, sinceLast: const Duration(seconds: 1), reduced: true),
          isNull);
    });
  });

  group('glidePoint', () {
    test('starts at the old position and ends on the fix', () {
      expect(glidePoint(a, b, 0), a);
      expect(glidePoint(a, b, -1), a);
      expect(glidePoint(a, b, 1), b);
      expect(glidePoint(a, b, 2), b);
    });

    test('eases out: past halfway at the halfway time, and only forward', () {
      final half = glidePoint(a, b, 0.5);
      final share = (half.lat - a.lat) / (b.lat - a.lat);
      expect(share, greaterThan(0.5));
      expect(share, lessThan(1));
      var last = a.lat;
      for (var t = 0.0; t <= 1.0; t += 0.05) {
        final p = glidePoint(a, b, t);
        expect(p.lat, greaterThanOrEqualTo(last));
        expect(p.lng, a.lng);
        last = p.lat;
      }
    });
  });

  group('PinGlider', () {
    late Duration now;
    late PinGlider glider;

    setUp(() {
      now = Duration.zero;
      glider = PinGlider(vsync: const _TestVSync(), clock: () => now);
    });

    tearDown(() => glider.dispose());

    test('a new pin sits on its fix', () {
      glider.retarget({'r1': a}, reduced: false);
      expect(glider.moving, isFalse);
      expect(glider.positionOf('r1', far), a);
    });

    test('a next fix glides from where the pin is drawn', () {
      glider.retarget({'r1': a}, reduced: false);
      now = const Duration(seconds: 3);
      glider.retarget({'r1': b}, reduced: false);
      expect(glider.moving, isTrue);
      expect(glider.positionOf('r1', far), a);
      now += const Duration(milliseconds: 500);
      final mid = glider.positionOf('r1', far);
      expect(mid.lat, greaterThan(a.lat));
      expect(mid.lat, lessThan(b.lat));
      now += const Duration(milliseconds: 500);
      expect(glider.positionOf('r1', far), b);
    });

    test('several riders move at once on one glider', () {
      const c2 = (lat: 13.0, lng: 77.6);
      const c3 = (lat: 13.0005, lng: 77.6);
      glider.retarget({'r1': a, 'r2': c2}, reduced: false);
      now = const Duration(seconds: 2);
      glider.retarget({'r1': b, 'r2': c3}, reduced: false);
      now += const Duration(milliseconds: 300);
      expect(glider.positionOf('r1', far).lat, inExclusiveRange(a.lat, b.lat));
      expect(glider.positionOf('r2', far).lat, inExclusiveRange(c2.lat, c3.lat));
    });

    test('a fix mid-glide carries on from the drawn spot', () {
      glider.retarget({'r1': a}, reduced: false);
      now = const Duration(seconds: 2);
      glider.retarget({'r1': b}, reduced: false);
      now += const Duration(milliseconds: 400);
      final drawn = glider.positionOf('r1', far);
      const c = (lat: 12.9730, lng: 77.5946);
      glider.retarget({'r1': c}, reduced: false);
      expect(glider.positionOf('r1', far), drawn);
      now += const Duration(seconds: 1);
      expect(glider.positionOf('r1', far), c);
    });

    test('the same fix again does not restart the glide', () {
      glider.retarget({'r1': a}, reduced: false);
      now = const Duration(seconds: 2);
      glider.retarget({'r1': b}, reduced: false);
      now += const Duration(milliseconds: 500);
      final drawn = glider.positionOf('r1', far);
      glider.retarget({'r1': b}, reduced: false);
      expect(glider.positionOf('r1', far), drawn);
    });

    test('a long jump and reduced motion snap', () {
      glider.retarget({'r1': a}, reduced: false);
      now = const Duration(seconds: 2);
      glider.retarget({'r1': far}, reduced: false);
      expect(glider.moving, isFalse);
      expect(glider.positionOf('r1', a), far);
      now += const Duration(seconds: 2);
      glider.retarget({'r1': (lat: far.lat + 0.001, lng: far.lng)}, reduced: true);
      expect(glider.moving, isFalse);
    });

    test('a rider who leaves is forgotten', () {
      glider.retarget({'r1': a}, reduced: false);
      glider.retarget({}, reduced: false);
      expect(glider.positionOf('r1', far), far);
    });
  });

  testWidgets('the ticker runs only while a pin moves', (tester) async {
    late PinGlider glider;
    var frames = 0;
    final start = tester.binding.clock.now();
    await tester.pumpWidget(_Host(
      clock: () => tester.binding.clock.now().difference(start),
      onGlider: (g) => glider = g,
    ));
    glider.addListener(() => frames++);
    glider.retarget({'r1': a}, reduced: false);
    expect(tester.binding.transientCallbackCount, 0);

    await tester.pump(const Duration(seconds: 2));
    glider.retarget({'r1': b}, reduced: false);
    expect(tester.binding.transientCallbackCount, 1);

    // Frames are thinned to about 30 a second, then the ticker stops.
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(glider.moving, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    expect(frames, greaterThan(5));
    expect(frames, lessThan(45));
    expect(glider.positionOf('r1', far), b);
  });
}

class _TestVSync implements TickerProvider {
  const _TestVSync();

  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

class _Host extends StatefulWidget {
  const _Host({required this.clock, required this.onGlider});

  final Duration Function() clock;
  final void Function(PinGlider) onGlider;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> with SingleTickerProviderStateMixin {
  late final PinGlider _glider = PinGlider(vsync: this, clock: widget.clock);

  @override
  void initState() {
    super.initState();
    widget.onGlider(_glider);
  }

  @override
  void dispose() {
    _glider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
