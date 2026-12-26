import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../motion.dart';

// Sizes from the owner's spec (trip action buttons); not on the app's scale.
const double kActionButtonHeight = 44; // owner's spec
const double kActionButtonRadius = 14; // owner's spec
const double kActionButtonGap = 8; // owner's spec
const double kActionIconGap = 7; // owner's spec
const double kActionIconSize = 20; // owner's spec
const double kActionBadgeSize = 22; // owner's spec
const double kActionBadgeOverhang = 6; // owner's spec

/// The icons are drawn on a 24 grid and shown at [kActionIconSize].
const double _grid = 24;

// ── Timing, from the spec's reference CSS ────────────────────────────────────

const Curve _riseCurve = Cubic(.2, .8, .2, 1);
const Curve _popCurve = Cubic(.3, 1.6, .5, 1);
const Curve _tearCurve = Cubic(.6, 0, .3, 1);
const Curve _joinCurve = Cubic(.3, .9, .3, 1);

const double _riseSeconds = .55;
const double _riseStagger = .09;
const double _popDelay = .5;
const double _popSeconds = .45;
const double _pingDelay = 1;
const double _pingPeriod = 2.4;
const double _dotPeriod = 1.2;
const double _dotStagger = .16;
const double _tearPeriod = 3.4;
const double _joinPeriod = 3.6;

/// The left rider starts this long after the right one.
const double kLeftRiderDelay = .28;

/// Intro: the last button's rise ends at .73 s, the badge's pop at .95 s.
const double _introSeconds = _popDelay + _popSeconds;

/// Evaluates a CSS keyframe list at [phase] (0..1). [curve] eases each
/// segment between two stops, as `animation-timing-function` does.
double sampleKeyframes(double phase, List<(double, double)> stops, Curve curve) {
  final p = phase.clamp(0.0, 1.0);
  for (var i = 0; i < stops.length - 1; i++) {
    final a = stops[i];
    final b = stops[i + 1];
    if (p <= b.$1) {
      if (b.$1 <= a.$1 || a.$2 == b.$2) return b.$2;
      final t = (p - a.$1) / (b.$1 - a.$1);
      return a.$2 + (b.$2 - a.$2) * curve.transform(t);
    }
  }
  return stops.last.$2;
}

/// Where a loop is at [seconds] after it was mounted, or null while its
/// `animation-delay` has not run out.
double? loopPhase(double seconds, double delay, double period) {
  if (seconds < delay) return null;
  return ((seconds - delay) % period) / period;
}

/// `@keyframes dot`: the dot's vertical offset in grid units (down is +).
double dotOffset(double phase) => sampleKeyframes(
    phase, const [(0, 1.6), (.28, -3.4), (.55, 1.6), (1, 1.6)], Curves.easeInOut);

/// The [index]th chat dot's offset at [seconds]. Before its delay the dot sits
/// at its drawn position (the CSS has no backwards fill).
double chatDotOffsetAt(double seconds, int index) {
  final p = loopPhase(seconds, _dotStagger * index, _dotPeriod);
  return p == null ? 0 : dotOffset(p);
}

/// `@keyframes tear`: 0 = halves joined, 1 = fully apart (1.7 out, 7° tilt).
double tearAmount(double phase) => sampleKeyframes(phase,
    const [(0, 0), (.22, 0), (.44, 1), (.72, 1), (.92, 0), (1, 0)], _tearCurve);

/// `@keyframes join`: 0 = hidden behind the lead, 1 = out at full (.75).
double joinAmount(double phase) => sampleKeyframes(phase,
    const [(0, 0), (.14, 0), (.38, 1), (.84, 1), (1, 0)], _joinCurve);

/// `@keyframes nod`: the lead rider's vertical offset in grid units.
double nodOffset(double phase) => sampleKeyframes(
    phase, const [(0, 0), (.3, 0), (.4, -.8), (.5, 0), (1, 0)], Curves.easeInOut);

/// A side rider's pose: its opacity and its horizontal offset in grid units.
typedef RiderPose = ({double opacity, double dx});

/// The right rider (no delay) at [seconds]. It slides out from 4 units left.
RiderPose rightRiderAt(double seconds) {
  final f = joinAmount(loopPhase(seconds, 0, _joinPeriod)!);
  return (opacity: .75 * f, dx: -4 * (1 - f));
}

/// The left rider at [seconds]: 280 ms behind, held at its first frame until
/// then (`backwards` fill). It slides out from 4 units right.
RiderPose leftRiderAt(double seconds) {
  final f = joinAmount(loopPhase(seconds, kLeftRiderDelay, _joinPeriod) ?? 0);
  return (opacity: .75 * f, dx: 4 * (1 - f));
}

/// The banknote at [seconds]: 0 joined, 1 apart.
double tearAt(double seconds) => tearAmount(loopPhase(seconds, 0, _tearPeriod)!);

/// The lead rider's lift at [seconds].
double nodAt(double seconds) => nodOffset(loopPhase(seconds, 0, _joinPeriod)!);

/// What the badge shows: the count, "99+" above 99.
String chatBadgeText(int n) => n > 99 ? '99+' : '$n';

/// What a screen reader says for the Chat button.
String chatButtonLabel(int n) => n <= 0
    ? 'Chat'
    : 'Chat, $n new ${n == 1 ? 'message' : 'messages'}';

/// Chat, Expenses, Riders: three equal dark buttons with moving icons.
///
/// The Chat badge overhangs its button by [kActionBadgeOverhang] at the top
/// and the right; the row reserves that strip at its top so the badge is
/// neither clipped nor out of reach of a tap.
class RideActionButtons extends StatelessWidget {
  const RideActionButtons({
    super.key,
    required this.unreadChat,
    required this.onChat,
    required this.onExpenses,
    required this.onRiders,
    this.ridersLabel = 'Riders',
  });

  final int unreadChat;
  final VoidCallback onChat;
  final VoidCallback onExpenses;
  final VoidCallback onRiders;

  /// "People" on a car trip.
  final String ridersLabel;

  @override
  Widget build(BuildContext context) {
    // A compact fixed-height row: hold text scaling to the app's range.
    final scaler = AppTypography.clampScaler(MediaQuery.textScalerOf(context));
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: scaler),
      child: LayoutBuilder(builder: (context, box) {
        final w = (box.maxWidth - 2 * kActionButtonGap) / 3;
        const o = kActionBadgeOverhang;
        return SizedBox(
          height: o + kActionButtonHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: w + kActionButtonGap,
                top: o,
                width: w,
                height: kActionButtonHeight,
                child: _ActionButton(
                  key: const Key('ride-action-expenses'),
                  index: 1,
                  icon: _Glyph.expenses,
                  label: 'Expenses',
                  semanticLabel: 'Split expenses',
                  onTap: onExpenses,
                ),
              ),
              Positioned(
                left: 2 * (w + kActionButtonGap),
                top: o,
                width: w,
                height: kActionButtonHeight,
                child: _ActionButton(
                  key: const Key('ride-action-riders'),
                  index: 2,
                  icon: _Glyph.riders,
                  label: ridersLabel,
                  semanticLabel: ridersLabel,
                  onTap: onRiders,
                ),
              ),
              // Last, so its badge and pulse paint over the gap beside it.
              Positioned(
                left: 0,
                top: 0,
                width: w + o,
                height: o + kActionButtonHeight,
                child: _ActionButton(
                  key: const Key('ride-action-chat'),
                  index: 0,
                  icon: _Glyph.chat,
                  label: 'Chat',
                  semanticLabel: chatButtonLabel(unreadChat),
                  onTap: onChat,
                  overhang: o,
                  badge: unreadChat > 0 ? chatBadgeText(unreadChat) : null,
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}

enum _Glyph { chat, expenses, riders }

/// A clock for the loops: its value is the seconds since it started.
class _Clock extends Simulation {
  @override
  double x(double time) => time;
  @override
  double dx(double time) => 1;
  @override
  bool isDone(double time) => false;
}

class _ActionButton extends StatefulWidget {
  const _ActionButton({
    super.key,
    required this.index,
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    this.overhang = 0,
    this.badge,
  });

  final int index;
  final _Glyph icon;
  final String label;
  final String semanticLabel;
  final VoidCallback onTap;

  /// Room at the top and right for the badge; the button sits below-left.
  final double overhang;
  final String? badge;

  @override
  State<_ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<_ActionButton>
    with TickerProviderStateMixin {
  /// Seconds since mount; drives the icon loops. Repaints only the painter.
  late final AnimationController _clock = AnimationController.unbounded(vsync: this);

  /// The one-off entrance: the rise, and for Chat the badge's pop.
  late final AnimationController _intro = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: (_introSeconds * 1000).round()));

  late final Animation<double> _rise = CurvedAnimation(
    parent: _intro,
    curve: Interval(
      _riseStagger * widget.index / _introSeconds,
      (_riseStagger * widget.index + _riseSeconds) / _introSeconds,
      curve: _riseCurve,
    ),
  );

  bool _held = false;
  bool? _reduced;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = prefersReducedMotion(context);
    if (reduced == _reduced) return;
    _reduced = reduced;
    if (reduced) {
      _clock.stop();
      _intro.stop();
      _intro.value = 1;
    } else {
      _clock.animateWith(_Clock());
      // Only the first time: turning motion back on does not replay it.
      if (_intro.value == 0) _intro.forward();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _intro.dispose();
    super.dispose();
  }

  void _setHeld(bool v) {
    if (_held != v && mounted) setState(() => _held = v);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final reduced = _reduced ?? false;
    final o = widget.overhang;
    // A pale brand wash with brand-green icons and ink labels, so the row
    // reads apart from the dark live card above it. The same tokens give a
    // deep green ground with lime icons in the dark theme.
    final ground = c.brandWash;
    final onGround = c.ink;

    final button = DecoratedBox(
      decoration: BoxDecoration(
        color: ground,
        borderRadius: BorderRadius.circular(kActionButtonRadius),
        // The spec's 1 px inset ring.
        border: Border.all(color: c.brand.withValues(alpha: .14)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RepaintBoundary(
              child: CustomPaint(
                size: const Size.square(kActionIconSize),
                painter: _IconPainter(
                  glyph: widget.icon,
                  clock: _clock,
                  still: reduced,
                  lime: c.brand,
                  dots: c.brand,
                ),
              ),
            ),
            const SizedBox(width: kActionIconGap),
            // The label gives way before the icon does.
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  widget.label,
                  maxLines: 1,
                  style: AppTypography.dmSans(
                      fontSize: 14, fontWeight: FontWeight.w600, color: onGround),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final cell = Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(left: 0, top: o, right: o, bottom: 0, child: button),
        if (widget.badge != null)
          Positioned(
            top: 0,
            right: 0,
            child: _Badge(
              key: const Key('ride-action-badge'),
              text: widget.badge!,
              clock: _clock,
              intro: _intro,
              still: reduced,
            ),
          ),
      ],
    );

    return LayoutBuilder(builder: (context, box) {
      // Press scales around the button's own centre, not the cell's.
      final bw = box.maxWidth - o;
      final align = box.maxWidth > 0 && box.maxHeight > 0
          ? Alignment(bw / box.maxWidth - 1,
              2 * (o + (box.maxHeight - o) / 2) / box.maxHeight - 1)
          : Alignment.center;
      return Semantics(
        container: true,
        button: true,
        label: widget.semanticLabel,
        onTap: widget.onTap,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.deferToChild,
          onTap: () {
            HapticFeedback.lightImpact();
            widget.onTap();
          },
          onTapDown: (_) => _setHeld(true),
          onTapUp: (_) => _setHeld(false),
          onTapCancel: () => _setHeld(false),
          child: AnimatedScale(
            scale: _held && !reduced ? .95 : 1,
            alignment: align,
            // In at 80 ms; back out at the buttons' 280 ms.
            duration: Duration(milliseconds: _held ? 80 : 280),
            curve: _riseCurve,
            child: reduced
                ? cell
                : FadeTransition(
                    opacity: _rise,
                    child: _Rise(rise: _rise, child: cell),
                  ),
          ),
        ),
      );
    });
  }
}

/// Lifts its child the last 12 px into place as [rise] runs 0 → 1.
class _Rise extends AnimatedWidget {
  const _Rise({required Animation<double> rise, required this.child})
      : super(listenable: rise);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final v = (listenable as Animation<double>).value;
    return Transform.translate(offset: Offset(0, 12 * (1 - v)), child: child);
  }
}

class _Badge extends StatefulWidget {
  const _Badge({
    super.key,
    required this.text,
    required this.clock,
    required this.intro,
    required this.still,
  });

  final String text;
  final Animation<double> clock;
  final AnimationController intro;
  final bool still;

  @override
  State<_Badge> createState() => _BadgeState();
}

class _BadgeState extends State<_Badge> with SingleTickerProviderStateMixin {
  /// A badge that arrives after the intro pops on its own.
  late final AnimationController _pop = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: (_introSeconds * 1000).round()));

  /// The clock's reading when this badge appeared; the pulse starts 1 s on.
  late final double _born;

  @override
  void initState() {
    super.initState();
    _born = widget.clock.value;
    if (widget.still) {
      _pop.value = 1;
    } else if (widget.intro.isCompleted) {
      // Arrived after the row's intro: pop on its own. Otherwise the row's
      // intro pops it, 500 ms in.
      _pop.forward();
    }
  }

  @override
  void didUpdateWidget(covariant _Badge old) {
    super.didUpdateWidget(old);
    if (widget.still && _pop.isAnimating) {
      _pop.stop();
      _pop.value = 1;
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  Animation<double> get _driver {
    if (widget.still) return kAlwaysCompleteAnimation;
    // Mounted with the row: ride the row's intro. Later: its own.
    final own = _pop.isAnimating || _pop.value > 0;
    return own ? _pop : widget.intro;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final scale = widget.still
        ? kAlwaysCompleteAnimation
        : CurvedAnimation(
            parent: _driver,
            curve: const Interval(_popDelay / _introSeconds, 1, curve: _popCurve),
          );
    return ExcludeSemantics(
      child: ScaleTransition(
        scale: scale,
        child: Container(
          height: kActionBadgeSize,
          constraints: const BoxConstraints(minWidth: kActionBadgeSize),
          decoration: BoxDecoration(
            color: c.brand,
            borderRadius: BorderRadius.circular(kActionBadgeSize / 2),
            // The 2 px ring in the page's own background.
            border: Border.all(
                color: c.surface,
                width: 2,
                strokeAlign: BorderSide.strokeAlignOutside),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (!widget.still)
                Positioned.fill(
                  child: CustomPaint(
                    painter: _PingPainter(
                        clock: widget.clock, born: _born, color: c.brand),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  widget.text,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: AppTypography.dmSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      height: 1,
                      color: c.onBrand),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `@keyframes ping`: a lime ring that grows to 1.9× and fades, behind the
/// badge's number. Returns (scale, opacity), or null before its 1 s delay.
(double, double)? pingAt(double secondsSinceBadge) {
  final p = loopPhase(secondsSinceBadge, _pingDelay, _pingPeriod);
  if (p == null) return null;
  final s = sampleKeyframes(p, const [(0, 1), (.7, 1.9), (1, 1.9)], Curves.easeOut);
  final a = sampleKeyframes(p, const [(0, .55), (.7, 0), (1, 0)], Curves.easeOut);
  return (s, a);
}

class _PingPainter extends CustomPainter {
  _PingPainter({required this.clock, required this.born, required this.color})
      : super(repaint: clock);

  final Animation<double> clock;
  final double born;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final ping = pingAt(clock.value - born);
    if (ping == null || ping.$2 <= 0) return;
    final (s, a) = ping;
    final rect = Offset.zero & size;
    canvas.save();
    canvas.translate(rect.center.dx, rect.center.dy);
    canvas.scale(s);
    canvas.translate(-rect.center.dx, -rect.center.dy);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(kActionBadgeSize / 2)),
      Paint()..color = color.withValues(alpha: a),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PingPainter old) =>
      old.color != color || old.born != born || old.clock != clock;
}

// ── Icons ────────────────────────────────────────────────────────────────────

class _IconPainter extends CustomPainter {
  _IconPainter({
    required this.glyph,
    required this.clock,
    required this.still,
    required this.lime,
    required this.dots,
  }) : super(repaint: still ? null : clock);

  final _Glyph glyph;
  final Animation<double> clock;
  final bool still;
  final Color lime;
  final Color dots;

  Paint _stroke([double alpha = 1]) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = lime.withValues(alpha: lime.a * alpha);

  Paint _fill(double alpha) => Paint()..color = lime.withValues(alpha: lime.a * alpha);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / _grid, size.height / _grid);
    final t = still ? null : clock.value;
    switch (glyph) {
      case _Glyph.chat:
        _chat(canvas, t);
      case _Glyph.expenses:
        _expenses(canvas, t);
      case _Glyph.riders:
        _riders(canvas, t);
    }
    canvas.restore();
  }

  void _chat(Canvas canvas, double? t) {
    final bubble = Path()
      ..moveTo(21, 15)
      ..arcToPoint(const Offset(19, 17), radius: const Radius.circular(2))
      ..lineTo(8, 17)
      ..lineTo(3, 21)
      ..lineTo(3, 5)
      ..arcToPoint(const Offset(5, 3), radius: const Radius.circular(2))
      ..lineTo(19, 3)
      ..arcToPoint(const Offset(21, 5), radius: const Radius.circular(2))
      ..close();
    canvas.drawPath(bubble, _fill(.16));
    canvas.drawPath(bubble, _stroke());
    final dot = Paint()..color = dots;
    for (var i = 0; i < 3; i++) {
      final dy = t == null ? 0.0 : chatDotOffsetAt(t, i);
      canvas.drawCircle(Offset(8.0 + 4 * i, 10 + dy), 1.5, dot);
    }
  }

  void _expenses(Canvas canvas, double? t) {
    final f = t == null ? 0.0 : tearAt(t);
    const r2 = Radius.circular(2);
    const r26 = Radius.circular(2.6);
    // Each half moves about its own box centre: x 3..12 and 12..21, y 6.5..17.5.
    for (final left in [true, false]) {
      final sign = left ? -1.0 : 1.0;
      final cx = left ? 7.5 : 16.5;
      const cy = 12.0;
      canvas.save();
      canvas.translate(cx + sign * 1.7 * f, cy);
      canvas.rotate(sign * 7 * math.pi / 180 * f);
      canvas.translate(-cx, -cy);
      final note = left
          ? (Path()
            ..moveTo(12, 6.5)
            ..lineTo(5, 6.5)
            ..arcToPoint(const Offset(3, 8.5), radius: r2, clockwise: false)
            ..lineTo(3, 15.5)
            ..arcToPoint(const Offset(5, 17.5), radius: r2, clockwise: false)
            ..lineTo(12, 17.5)
            ..close())
          : (Path()
            ..moveTo(12, 6.5)
            ..lineTo(19, 6.5)
            ..arcToPoint(const Offset(21, 8.5), radius: r2)
            ..lineTo(21, 15.5)
            ..arcToPoint(const Offset(19, 17.5), radius: r2)
            ..lineTo(12, 17.5)
            ..close());
      canvas.drawPath(note, _fill(left ? .45 : .14));
      canvas.drawPath(note, _stroke());
      final arc = Path()
        ..moveTo(12, 9.4)
        ..arcToPoint(const Offset(12, 14.6), radius: r26, clockwise: !left);
      canvas.drawPath(arc, _stroke());
      final dx = left ? 6.0 : 18.0;
      canvas.drawLine(Offset(dx, 12), Offset(dx + .01, 12), _stroke());
      canvas.restore();
    }
  }

  void _riders(Canvas canvas, double? t) {
    // At rest (reduced motion) the side riders show at their drawn 0.7.
    final RiderPose left = t == null ? (opacity: .7, dx: 0) : leftRiderAt(t);
    final RiderPose right = t == null ? (opacity: .7, dx: 0) : rightRiderAt(t);
    if (left.opacity > 0) {
      final p = _stroke(left.opacity);
      canvas.save();
      canvas.translate(left.dx, 0);
      canvas.drawPath(
          Path()
            ..moveTo(7.5, 5.6)
            ..arcToPoint(const Offset(7.5, 11),
                radius: const Radius.circular(2.8), clockwise: false),
          p);
      canvas.drawPath(
          Path()
            ..moveTo(5, 14.6)
            ..arcToPoint(const Offset(2, 20),
                radius: const Radius.circular(5.5), clockwise: false),
          p);
      canvas.restore();
    }
    if (right.opacity > 0) {
      final p = _stroke(right.opacity);
      canvas.save();
      canvas.translate(right.dx, 0);
      canvas.drawPath(
          Path()
            ..moveTo(16.5, 5.6)
            ..arcToPoint(const Offset(16.5, 11), radius: const Radius.circular(2.8)),
          p);
      canvas.drawPath(
          Path()
            ..moveTo(19, 14.6)
            ..arcToPoint(const Offset(22, 20), radius: const Radius.circular(5.5)),
          p);
      canvas.restore();
    }
    final lift = t == null ? 0.0 : nodAt(t);
    canvas.save();
    canvas.translate(0, lift);
    const head = Offset(12, 8.5);
    canvas.drawCircle(head, 3.2, _fill(.16));
    canvas.drawCircle(head, 3.2, _stroke());
    final body = Path()
      ..moveTo(6, 20)
      ..arcToPoint(const Offset(18, 20), radius: const Radius.circular(6))
      ..close();
    canvas.drawPath(body, _fill(.16));
    canvas.drawPath(body, _stroke());
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IconPainter old) =>
      old.glyph != glyph ||
      old.still != still ||
      old.lime != lime ||
      old.dots != dots ||
      old.clock != clock;
}
