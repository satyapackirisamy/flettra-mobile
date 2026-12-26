import 'package:flutter/material.dart';

import '../../theme/flettra_colors.dart';
import '../motion.dart';

/// The talking ring's measurements and timing, shared by every place it is
/// drawn: round a face in the app, and round a rider's pin on the map.
abstract final class TalkRingLook {
  /// Between the face and the ring, in the colour of the ground behind.
  static const double gap = 2;

  /// The ring's own width.
  static const double width = 3;

  /// One beat of the halo: it leaves the ring, grows and fades.
  static const Duration period = Duration(milliseconds: 1300);

  /// How far the halo grows, as a multiple of the ring's size.
  static const double reach = 1.75;

  /// How solid the halo is as it leaves the ring. It ends at nothing.
  static const double haloAlpha = 0.55;

  /// The halo's size (a multiple of the ring's) and how solid it is, [t]
  /// (0 to 1) of the way through a beat. It eases out: quick off the ring,
  /// slow to its edge.
  static ({double scale, double alpha}) haloAt(double t) {
    final e = Curves.easeOut.transform(t.clamp(0.0, 1.0));
    return (scale: 1 + (reach - 1) * e, alpha: haloAlpha * (1 - e));
  }
}

/// A ring round the face of a rider who is talking, with a lime halo that
/// beats outward from it.
///
/// Who gets one is not decided here: see `talkOnAir`. With [on] false this
/// draws [child] alone, kept in the same place in the tree so a photo is not
/// loaded again when the ring comes and goes.
///
/// The ring and halo are painted outside [child], which keeps its size and
/// its place: nothing around it moves when someone starts talking. Leave
/// [TalkRingLook.gap] + [TalkRingLook.width] of room round the face for the
/// ring itself; the halo passes over whatever is beside it and fades.
///
/// One beat is [TalkRingLook.period]. Every ring on screen beats together.
/// Only the paint changes from frame to frame: nothing is rebuilt and
/// nothing is said to a screen reader after [semanticLabel] is first read.
/// Under reduced motion the ring is steady, with no halo.
class TalkingRing extends StatefulWidget {
  const TalkingRing({
    super.key,
    required this.child,
    required this.size,
    this.on = true,
    this.ringColor,
    this.gapColor,
    this.gap = TalkRingLook.gap,
    this.semanticLabel,
  });

  /// The face. A circle [size] across.
  final Widget child;
  final double size;

  /// Whether this rider is on air.
  final bool on;

  /// The ring. The brand colour when not given: dark green on a light
  /// surface, where lime would not read.
  final Color? ringColor;

  /// The gap between face and ring: the colour of whatever the face sits on.
  /// The page's surface when not given.
  final Color? gapColor;
  final double gap;

  /// "Kabir is talking", said once when the ring appears on this face.
  final String? semanticLabel;

  /// The ring and halo, keyed for tests. There only while [on].
  static const Key ringKey = ValueKey('talking-ring');

  @override
  State<TalkingRing> createState() => _TalkingRingState();
}

class _TalkingRingState extends State<TalkingRing>
    with SingleTickerProviderStateMixin {
  /// One clock for every ring, so two faces ringed at once beat as one.
  static final Stopwatch _clock = Stopwatch()..start();

  late final AnimationController _beat =
      AnimationController(vsync: this, duration: TalkRingLook.period);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(TalkingRing old) {
    super.didUpdateWidget(old);
    if (old.on != widget.on) _sync();
  }

  /// Beating while the ring is on and motion is allowed; still otherwise.
  void _sync() {
    final beat = widget.on && !prefersReducedMotion(context);
    if (beat && !_beat.isAnimating) {
      final period = TalkRingLook.period.inMicroseconds;
      _beat.value = (_clock.elapsedMicroseconds % period) / period;
      _beat.repeat();
    } else if (!beat && _beat.isAnimating) {
      _beat.stop();
    }
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final on = widget.on;
    final reduced = prefersReducedMotion(context);
    // Room for the halo at its widest, so its layer is as big as what it
    // paints. None of it counts in the layout.
    final ringSize = widget.size + 2 * (widget.gap + TalkRingLook.width);
    final spill = (ringSize * TalkRingLook.reach - widget.size) / 2 + 1;
    final label = on ? widget.semanticLabel : null;
    // The same shape on or off, so the face under it is never built anew.
    return Semantics(
      label: label,
      // Said as one thing, "Kabir is talking", not that and his initials.
      excludeSemantics: label != null,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            if (on)
              Positioned(
                left: -spill,
                top: -spill,
                right: -spill,
                bottom: -spill,
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      key: TalkingRing.ringKey,
                      painter: TalkRingPainter(
                        face: widget.size,
                        gap: widget.gap,
                        ring: widget.ringColor ?? c.brand,
                        ground: widget.gapColor ?? c.surface,
                        halo: c.highlight,
                        beat: reduced ? null : _beat,
                      ),
                    ),
                  ),
                ),
              )
            else
              const SizedBox.shrink(),
            widget.child,
          ],
        ),
      ),
    );
  }
}

/// Paints the gap, the ring and, with a [beat], the halo leaving it, centred
/// in whatever box it is given.
@visibleForTesting
class TalkRingPainter extends CustomPainter {
  TalkRingPainter({
    required this.face,
    required this.gap,
    required this.ring,
    required this.ground,
    required this.halo,
    required this.beat,
  }) : super(repaint: beat);

  /// The face's diameter.
  final double face;
  final double gap;
  final Color ring;
  final Color ground;
  final Color halo;

  /// Null for a steady ring.
  final Animation<double>? beat;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final inner = face / 2 + gap;
    final outer = inner + TalkRingLook.width;
    RRect circle(double radius) => RRect.fromRectAndRadius(
        Rect.fromCircle(center: centre, radius: radius),
        Radius.circular(radius));

    // Each band starts half a point under the one drawn after it, so no
    // soft seam shows where two edges meet: halo, then ring, then gap, and
    // the gap tucked a hair under the face.
    final t = beat?.value;
    if (t != null) {
      final h = TalkRingLook.haloAt(t);
      if (h.alpha > 0 && h.scale > 1) {
        // Only what shows outside the ring: nothing is laid over the face.
        canvas.drawDRRect(
          circle(outer * h.scale),
          circle(outer - 0.5),
          Paint()..color = halo.withValues(alpha: h.alpha),
        );
      }
    }
    canvas.drawDRRect(
        circle(outer), circle(inner - 0.5), Paint()..color = ring);
    canvas.drawDRRect(
        circle(inner), circle(face / 2 - 0.5), Paint()..color = ground);
  }

  @override
  bool shouldRepaint(TalkRingPainter old) =>
      old.face != face ||
      old.gap != gap ||
      old.ring != ring ||
      old.ground != ground ||
      old.halo != halo ||
      old.beat != beat;
}
