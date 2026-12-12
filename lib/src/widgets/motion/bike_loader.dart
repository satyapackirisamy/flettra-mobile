import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../motion.dart' show prefersReducedMotion;

/// A small rider on a motorbike: wheels turn, the body bobs, the road runs
/// past and three wind lines stream behind.
///
/// Drawn natively from a 124 × 72 reference; colours are tokens only (`ink`
/// for the bike, `brand` for the rider, `rule` for the road, `ink3` for the
/// wind, `highlight` for the hubs, tank, headlight and visor), so it reads on
/// light and dark surfaces alike.
///
/// One ticker, one painter that repaints from it; it pauses with [TickerMode]
/// and shows the still drawing (no wind lines) under reduced motion. Give
/// [value] (0 to 1) to roll the wheels to a fixed point instead of riding, as
/// the pull-to-refresh does while the finger is still pulling.
class BikeLoader extends StatefulWidget {
  const BikeLoader({super.key, this.width = 124, this.label, this.value});

  /// Width of the drawing. Its height follows the 124:72 ratio.
  final double width;

  /// Optional words under the bike ("Finding rides").
  final String? label;

  /// A fixed roll (0..1 = one wheel turn) instead of the loop.
  final double? value;

  /// The reference drawing's size.
  static const Size artboard = Size(124, 72);

  /// One loop of the ticker: the least common multiple of the part timings
  /// (0.55 s spin, 0.42 s bob, 0.38 s road, 0.7 s wind), so it repeats
  /// without a seam.
  static const Duration period = Duration(milliseconds: 438900);

  @override
  State<BikeLoader> createState() => _BikeLoaderState();
}

class _BikeLoaderState extends State<BikeLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop =
      AnimationController(vsync: this, duration: BikeLoader.period);

  bool get _still => widget.value != null || prefersReducedMotion(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant BikeLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (_still) {
      if (_loop.isAnimating) _loop.stop();
    } else if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final reduced = prefersReducedMotion(context);
    final painter = _BikePainter(
      loop: widget.value != null || reduced ? null : _loop,
      roll: widget.value ?? (reduced ? 0 : null),
      ink: c.ink,
      rider: c.brand,
      road: c.rule,
      wind: c.ink3,
      accent: c.highlight,
    );
    final w = widget.width;
    final bike = RepaintBoundary(
      child: CustomPaint(
        size: Size(w, w * BikeLoader.artboard.height / BikeLoader.artboard.width),
        painter: painter,
      ),
    );
    final label = widget.label;
    // "Loading" on its own; with words under it, the words are what is read.
    return Semantics(
      label: label ?? 'Loading',
      child: ExcludeSemantics(
        child: label == null
            ? bike
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  bike,
                  const SizedBox(height: AppSpacing.xs),
                  Text(label,
                      textAlign: TextAlign.center,
                      style: AppTypography.footnote.copyWith(color: c.ink2)),
                ],
              ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// The motion, as pure functions of elapsed seconds
// ─────────────────────────────────────────────────────────────────────────────

const double _spin = 0.55, _bob = 0.42, _road = 0.38, _wind = 0.7;

/// Delay before each wind line starts, in seconds.
const List<double> bikeWindDelays = [0, 0.23, 0.46];

double _phase(double t, double period) => (t % period) / period;

/// Spoke rotation in radians (clockwise) at [t] seconds: one turn per 0.55 s.
double bikeWheelAngle(double t) => 2 * math.pi * _phase(t, _spin);

/// Vertical offset of the body at [t] seconds: 0 → −1.2 → 0 over 0.42 s,
/// eased in and out each way.
double bikeBobOffset(double t) {
  final p = _phase(t, _bob);
  final half = p < 0.5 ? p * 2 : (1 - p) * 2;
  return -1.2 * Curves.easeInOut.transform(half);
}

/// How far the road's 10/9 dashes have run to the left at [t] seconds:
/// 0 → 19 over 0.38 s.
double bikeRoadDashOffset(double t) => 19 * _phase(t, _road);

/// Wind line [index] (0..2) at [t] seconds: x offset 8 → −10 over 0.7 s,
/// opacity 0 → 0.9 at 30 % → 0, each line starting after its
/// [bikeWindDelays] delay (hidden until then).
({double dx, double opacity}) bikeWindFrame(int index, double t) {
  final local = t - bikeWindDelays[index];
  if (local < 0) return (dx: 8, opacity: 0);
  final p = _phase(local, _wind);
  final opacity = p < 0.3 ? 0.9 * p / 0.3 : 0.9 * (1 - (p - 0.3) / 0.7);
  return (dx: 8 - 18 * p, opacity: opacity);
}

// ─────────────────────────────────────────────────────────────────────────────
// Painter
// ─────────────────────────────────────────────────────────────────────────────

class _BikePainter extends CustomPainter {
  _BikePainter({
    required this.loop,
    required this.roll,
    required this.ink,
    required this.rider,
    required this.road,
    required this.wind,
    required this.accent,
  }) : super(repaint: loop);

  final Animation<double>? loop;

  /// A fixed roll (0..1 of a wheel turn): no wind, no bob.
  final double? roll;
  final Color ink, rider, road, wind, accent;

  static final Path _frame = Path()
    ..moveTo(32, 52)
    ..lineTo(54, 46)
    ..moveTo(80, 27)
    ..lineTo(94, 52)
    ..moveTo(75, 23)
    ..lineTo(83, 25)
    ..moveTo(22, 39)
    ..quadraticBezierTo(31, 32, 42, 37)
    ..moveTo(44, 51)
    ..lineTo(24, 49);
  static final Path _engine = Path()
    ..moveTo(50, 40)
    ..lineTo(68, 40)
    ..lineTo(72, 50)
    ..lineTo(54, 51)
    ..close();
  static final Path _tank = Path()
    ..moveTo(54, 34)
    ..quadraticBezierTo(64, 25, 77, 31)
    ..lineTo(72, 40)
    ..lineTo(54, 40)
    ..close();

  Paint _stroke(Color color, double width) => Paint()
    ..style = PaintingStyle.stroke
    ..color = color
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    final fixed = roll;
    final t = loop == null
        ? 0.0
        : loop!.value * BikeLoader.period.inMicroseconds / 1e6;
    final angle = fixed != null ? 2 * math.pi * fixed : bikeWheelAngle(t);
    final dash = fixed != null ? 19 * fixed : bikeRoadDashOffset(t);
    final bob = fixed != null ? 0.0 : bikeBobOffset(t);

    canvas.save();
    canvas.scale(size.width / BikeLoader.artboard.width,
        size.height / BikeLoader.artboard.height);

    // Road: 10-long dashes every 19, running right to left.
    final roadPaint = _stroke(road, 2.5);
    for (var x = 2 - dash; x < 122; x += 19) {
      final a = math.max(x, 2.0), b = math.min(x + 10, 122.0);
      if (b > a) canvas.drawLine(Offset(a, 66), Offset(b, 66), roadPaint);
    }

    // Wind, only while riding.
    if (fixed == null && loop != null) {
      const lines = [(4.0, 16.0, 26.0), (0.0, 10.0, 36.0), (6.0, 14.0, 46.0)];
      for (var i = 0; i < 3; i++) {
        final f = bikeWindFrame(i, t);
        if (f.opacity <= 0) continue;
        final (x1, x2, y) = lines[i];
        canvas.drawLine(
            Offset(x1 + f.dx, y),
            Offset(x2 + f.dx, y),
            _stroke(wind.withValues(alpha: wind.a * f.opacity), 2.5));
      }
    }

    // Wheels, spokes, hubs.
    final tyre = _stroke(ink, 3.2);
    final spoke = _stroke(ink, 1.6);
    final hub = Paint()..color = accent;
    for (final cx in const [32.0, 94.0]) {
      final centre = Offset(cx, 52);
      canvas.drawCircle(centre, 12, tyre);
      canvas.save();
      canvas.translate(cx, 52);
      canvas.rotate(angle);
      canvas.drawLine(const Offset(-10, 0), const Offset(10, 0), spoke);
      canvas.drawLine(const Offset(0, -10), const Offset(0, 10), spoke);
      canvas.restore();
      canvas.drawCircle(centre, 2.6, hub);
    }

    // Body: frame, engine, seat, tank, headlight, rider, helmet.
    canvas.save();
    canvas.translate(0, bob);
    canvas.drawPath(_frame, _stroke(ink, 3.2));
    canvas.drawPath(_engine, Paint()..color = ink);
    canvas.drawLine(const Offset(33, 35), const Offset(55, 37), _stroke(ink, 5));
    canvas.drawPath(_tank, hub);
    canvas.drawPath(_tank, _stroke(ink, 2.2)..strokeCap = StrokeCap.butt);
    canvas.drawCircle(const Offset(86, 29), 3, hub);
    canvas.drawCircle(const Offset(86, 29), 3, _stroke(ink, 1.6));
    canvas.drawLine(
        const Offset(48, 33), const Offset(61, 15), _stroke(rider, 7.5));
    canvas.drawLine(
        const Offset(48, 34), const Offset(60, 46), _stroke(rider, 6));
    canvas.drawLine(
        const Offset(60, 18), const Offset(76, 23), _stroke(rider, 4.2));
    canvas.drawCircle(const Offset(65, 9), 6.5, Paint()..color = ink);
    canvas.drawLine(
        const Offset(66, 9), const Offset(71.5, 9), _stroke(accent, 2.4));
    canvas.restore();

    canvas.restore();
  }

  @override
  bool shouldRepaint(_BikePainter old) =>
      old.roll != roll ||
      old.loop != loop ||
      old.ink != ink ||
      old.rider != rider ||
      old.road != road ||
      old.wind != wind ||
      old.accent != accent;
}
