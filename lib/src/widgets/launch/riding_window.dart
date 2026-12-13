import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'launch_timeline.dart';

/// The riding window beside "Welcome back.": a round window onto a rider on a
/// motorbike, staying in the middle while sun, cloud, hills and road roll past.
///
/// Drawn natively from the mockup's SVG on its 104 × 104 grid, back to front,
/// inside a 108 pt circle (a 2 pt lime outline and a pulsing leaf ring). Every
/// moving part is a phase of one clock, so a single ticker repaints it and
/// nothing rebuilds. [still] draws one fixed frame (reduce motion).
class RidingWindow extends StatelessWidget {
  const RidingWindow({super.key, required this.clock, this.still = false});

  /// Seconds; read on every paint.
  final ValueListenable<double> clock;
  final bool still;

  static const double size = 108;
  static const String semanticsLabel =
      'Animated scene: a rider on a motorbike with hills rolling past';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticsLabel,
      image: true,
      child: RepaintBoundary(
        child: CustomPaint(
          size: const Size.square(size),
          painter: RidingWindowPainter(clock: clock, still: still),
        ),
      ),
    );
  }
}

class RidingWindowPainter extends CustomPainter {
  RidingWindowPainter({required this.clock, required this.still})
      : super(repaint: still ? null : clock);

  final ValueListenable<double> clock;
  final bool still;

  /// The moment drawn when still: the cloud is inside the disc.
  static const double stillAt = 4.5;

  // ── Colours of the scene ─────────────────────────────────────────────────
  static const _sky = Color(0xFFEEF4D9);
  static const _cloud = Color(0xFFFFFFFF);
  static const _backHills = Color(0xFFBCC79E);
  static const _frontHills = Color(0xFF8E9F6B);
  static const _ground = Color(0xFF5E7040);

  // ── Periods (seconds) ────────────────────────────────────────────────────
  static const double raysPeriod = 12;
  static const double cloudPeriod = 9;
  static const double backHillsPeriod = 11;
  static const double frontHillsPeriod = 5;
  static const double dashPeriod = 0.35;
  static const double bobHalf = 0.4;
  static const double spokesPeriod = 0.6;
  static const double ringPeriod = 3.2;

  // ── Shapes (SVG path data, translated) ───────────────────────────────────

  // <path d="M6 44a6 6 0 0 1 1-12 8.5 8.5 0 0 1 16 1 5.5 5.5 0 0 1 1 11z">
  static final Path _cloudPath = Path()
    ..moveTo(6, 44)
    ..relativeArcToPoint(const Offset(1, -12),
        radius: const Radius.circular(6), clockwise: true)
    ..relativeArcToPoint(const Offset(16, 1),
        radius: const Radius.circular(8.5), clockwise: true)
    ..relativeArcToPoint(const Offset(1, 11),
        radius: const Radius.circular(5.5), clockwise: true)
    ..close();

  // <path d="M0 80q26-34 52 0q26-26 52 0q26-34 52 0q26-26 52 0V104H0z">
  static final Path _backHillsPath = Path()
    ..moveTo(0, 80)
    ..relativeQuadraticBezierTo(26, -34, 52, 0)
    ..relativeQuadraticBezierTo(26, -26, 52, 0)
    ..relativeQuadraticBezierTo(26, -34, 52, 0)
    ..relativeQuadraticBezierTo(26, -26, 52, 0)
    ..lineTo(208, 104)
    ..lineTo(0, 104)
    ..close();

  // <path d="M0 90q20-18 40 0q32-24 64 0q20-18 40 0q32-24 64 0V104H0z">
  static final Path _frontHillsPath = Path()
    ..moveTo(0, 90)
    ..relativeQuadraticBezierTo(20, -18, 40, 0)
    ..relativeQuadraticBezierTo(32, -24, 64, 0)
    ..relativeQuadraticBezierTo(20, -18, 40, 0)
    ..relativeQuadraticBezierTo(32, -24, 64, 0)
    ..lineTo(208, 104)
    ..lineTo(0, 104)
    ..close();

  // The eight rays around the sun at (78, 28).
  static const List<(Offset, Offset)> _rays = [
    (Offset(78.0, 14.0), Offset(78.0, 10.0)),
    (Offset(87.9, 18.1), Offset(90.7, 15.3)),
    (Offset(92.0, 28.0), Offset(96.0, 28.0)),
    (Offset(87.9, 37.9), Offset(90.7, 40.7)),
    (Offset(78.0, 42.0), Offset(78.0, 46.0)),
    (Offset(68.1, 37.9), Offset(65.3, 40.7)),
    (Offset(64.0, 28.0), Offset(60.0, 28.0)),
    (Offset(68.1, 18.1), Offset(65.3, 15.3)),
  ];
  static const Offset _sun = Offset(78, 28);

  // Rider group (in its own units; placed at translate(30 67.5) scale(.56)).
  // <path d="M14 32L30 20h22l12 12M54 11l10 21M54 11l-6-3">
  static final Path _frame = Path()
    ..moveTo(14, 32)
    ..lineTo(30, 20)
    ..relativeLineTo(22, 0)
    ..relativeLineTo(12, 12)
    ..moveTo(54, 11)
    ..relativeLineTo(10, 21)
    ..moveTo(54, 11)
    ..relativeLineTo(-6, -3);

  // <path d="M38 19q7-6 15 0">
  static final Path _seat = Path()
    ..moveTo(38, 19)
    ..relativeQuadraticBezierTo(7, -6, 15, 0);

  // <path d="M31 16L37 5M37 7l12 3">
  static final Path _arms = Path()
    ..moveTo(31, 16)
    ..lineTo(37, 5)
    ..moveTo(37, 7)
    ..relativeLineTo(12, 3);

  static final Paint _fill = Paint()..isAntiAlias = true;
  static final Paint _line = Paint()
    ..isAntiAlias = true
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static double _phase(double t, double period) => (t % period) / period;

  Paint _stroke(Color color, double width) => _line
    ..color = color
    ..strokeWidth = width;

  @override
  void paint(Canvas canvas, Size size) {
    final t = still ? stillAt : clock.value;
    canvas.save();
    canvas.scale(size.width / RidingWindow.size, size.height / RidingWindow.size);

    // Outer pulse ring: 2 pt leaf, grows to 1.22× and fades from 70 %.
    if (!still) {
      final e = LaunchTimeline.easeOut.transform(_phase(t, ringPeriod));
      canvas
        ..save()
        ..translate(54, 54)
        ..scale(1 + 0.22 * e);
      canvas.drawCircle(Offset.zero, 53,
          _stroke(LaunchColors.leaf.withValues(alpha: 0.7 * (1 - e)), 2));
      canvas.restore();
    }

    // The disc's 2 pt lime outline.
    canvas.drawCircle(const Offset(54, 54), 53, _stroke(LaunchColors.lime, 2));

    // The disc itself: 104 pt, clipped round.
    canvas
      ..save()
      ..translate(2, 2)
      ..clipPath(Path()
        ..addOval(Rect.fromCircle(center: const Offset(52, 52), radius: 52)));
    canvas.drawRect(const Rect.fromLTWH(0, 0, 104, 104), _fill..color = _sky);

    // Sun and rays (the rays turn once every 12 s).
    canvas
      ..save()
      ..translate(_sun.dx, _sun.dy)
      ..rotate(2 * math.pi * _phase(t, raysPeriod))
      ..translate(-_sun.dx, -_sun.dy);
    final rays = _stroke(LaunchColors.leaf, 2);
    for (final (a, b) in _rays) {
      canvas.drawLine(a, b, rays);
    }
    canvas.restore();
    canvas.drawCircle(_sun, 10, _fill..color = LaunchColors.lime);

    // Cloud, right to left across the disc every 9 s.
    canvas
      ..save()
      ..translate(110 - 160 * _phase(t, cloudPeriod), 0)
      ..drawPath(_cloudPath, _fill..color = _cloud)
      ..restore();

    // Hills: one 104-unit period to the left, seamless.
    canvas
      ..save()
      ..translate(-104 * _phase(t, backHillsPeriod), 0)
      ..drawPath(_backHillsPath, _fill..color = _backHills)
      ..restore()
      ..save()
      ..translate(-104 * _phase(t, frontHillsPeriod), 0)
      ..drawPath(_frontHillsPath, _fill..color = _frontHills)
      ..restore();

    // Ground strip and its dashed centre line (8 on, 6 off), sliding left.
    canvas.drawRect(const Rect.fromLTWH(0, 90, 104, 14), _fill..color = _ground);
    final dash = _stroke(_sky, 1.8);
    final shift = 14 * _phase(t, dashPeriod);
    for (var k = 0; k <= 10; k++) {
      final x = -14 + 14.0 * k - shift;
      canvas.drawLine(Offset(x, 97.5), Offset(x + 8, 97.5), dash);
    }

    // Rider, in the middle; bobs 1.5 units each way every 0.4 s.
    final bobPhase = _phase(t, bobHalf * 2);
    final bob = bobPhase < 0.5
        ? LaunchTimeline.easeInOut.transform(bobPhase / 0.5)
        : 1 - LaunchTimeline.easeInOut.transform((bobPhase - 0.5) / 0.5);
    canvas
      ..save()
      ..translate(30, 67.5)
      ..scale(0.56)
      ..translate(0, -1.5 * bob);
    _paintRider(canvas, 2 * math.pi * _phase(t, spokesPeriod));
    canvas.restore();

    canvas.restore(); // disc clip
    canvas.restore(); // scale
  }

  void _paintRider(Canvas canvas, double spin) {
    final ink = LaunchColors.ink;
    for (final hub in const [Offset(14, 32), Offset(64, 32)]) {
      canvas.drawCircle(hub, 10, _stroke(ink, 3));
      canvas
        ..save()
        ..translate(hub.dx, hub.dy)
        ..rotate(spin);
      final spokes = _stroke(ink, 1.4);
      canvas
        ..drawLine(const Offset(-7, 0), const Offset(7, 0), spokes)
        ..drawLine(const Offset(0, -7), const Offset(0, 7), spokes)
        ..restore();
      canvas.drawCircle(hub, 2.2, _fill..color = LaunchColors.lime);
      canvas.drawCircle(hub, 2.2, _stroke(ink, 1.2));
    }
    canvas.drawPath(_frame, _stroke(ink, 2.4));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          const Rect.fromLTWH(31, 22, 12, 8), const Radius.circular(2)),
      _fill..color = ink,
    );
    canvas.drawLine(const Offset(22, 18), const Offset(38, 18), _stroke(ink, 4));
    canvas.drawPath(_seat, _stroke(LaunchColors.moss, 5));
    canvas.drawCircle(const Offset(58, 13), 2.4, _fill..color = LaunchColors.lime);
    canvas.drawCircle(const Offset(58, 13), 2.4, _stroke(ink, 1.2));
    canvas.drawPath(_arms, _stroke(ink, 3.2));
    canvas.drawCircle(const Offset(38, -1), 4.6, _fill..color = LaunchColors.lime);
    canvas.drawCircle(const Offset(38, -1), 4.6, _stroke(ink, 2));
  }

  @override
  bool shouldRepaint(RidingWindowPainter oldDelegate) =>
      oldDelegate.clock != clock || oldDelegate.still != still;
}
