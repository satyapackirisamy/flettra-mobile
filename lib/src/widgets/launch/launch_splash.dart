import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'launch_timeline.dart';

export 'launch_timeline.dart';

/// Seconds since the page appeared, for the ambient motion (the floating
/// headings and the riding window). One ticker feeds every listener, so the
/// motion stays in step and nothing above the listeners rebuilds.
class AmbientClock extends ValueNotifier<double> {
  AmbientClock(TickerProvider vsync) : super(0) {
    _ticker = vsync.createTicker(_tick);
  }

  late final Ticker _ticker;
  Duration _banked = Duration.zero;
  Duration _last = Duration.zero;

  void _tick(Duration elapsed) {
    _last = elapsed;
    value = (_banked + elapsed).inMicroseconds / Duration.microsecondsPerSecond;
  }

  bool get running => _ticker.isActive;

  set running(bool on) {
    if (on == _ticker.isActive) return;
    if (on) {
      _ticker.start();
    } else {
      _banked += _last;
      _last = Duration.zero;
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// Hands the launch timeline and the ambient clock to the pieces of the
/// sign-in page.
class LaunchScope extends InheritedWidget {
  const LaunchScope({
    super.key,
    required this.timeline,
    required this.clock,
    required this.still,
    required super.child,
  });

  /// The 4.8 s launch controller (0..1), or null when the page is simply
  /// shown (a later visit, or reduce motion).
  final Animation<double>? timeline;

  /// Seconds for the ambient motion.
  final ValueListenable<double> clock;

  /// Reduce motion: nothing floats and the riding window is drawn still.
  final bool still;

  static LaunchScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LaunchScope>();

  @override
  bool updateShouldNotify(LaunchScope oldWidget) =>
      timeline != oldWidget.timeline ||
      clock != oldWidget.clock ||
      still != oldWidget.still;
}

/// One piece of the sign-in page: hidden while the splash plays, then fades in
/// while rising into place from [at] seconds. Without a launch timeline it is
/// just [child]. The wrappers stay in the tree after the arrival, so nothing
/// below them (a focused field, its keyboard) is rebuilt from scratch.
class LaunchPiece extends StatelessWidget {
  const LaunchPiece({
    super.key,
    required this.at,
    this.card = false,
    required this.child,
  });

  /// Seconds from the first frame at which this piece starts to arrive.
  final double at;

  /// The card rises further and a little slower than a standard piece.
  final bool card;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final timeline = LaunchScope.maybeOf(context)?.timeline;
    if (timeline == null) return child;
    return AnimatedBuilder(
      animation: timeline,
      child: child,
      builder: (context, child) {
        final s = LaunchTimeline.piece(
            timeline.value * LaunchTimeline.total, at,
            card: card);
        return IgnorePointer(
          ignoring: s.opacity == 0,
          child: Opacity(
            opacity: s.opacity,
            child: Transform.translate(offset: Offset(0, s.dy), child: child),
          ),
        );
      },
    );
  }
}

/// Floats [child] up 6 pt and back, forever, once the page has landed.
/// Only the two headings and the riding window use it.
class LaunchDrift extends StatelessWidget {
  const LaunchDrift({
    super.key,
    required this.period,
    this.lead = 0,
    required this.child,
  });

  /// Seconds per up-and-back.
  final double period;

  /// Seconds the drift is started early, to put it out of phase.
  final double lead;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = LaunchScope.maybeOf(context);
    if (scope == null) return child;
    final still = scope.still;
    return AnimatedBuilder(
      animation: scope.clock,
      child: RepaintBoundary(child: child),
      builder: (context, child) => Transform.translate(
        offset: Offset(
            0,
            still
                ? 0
                : LaunchTimeline.drift(scope.clock.value, period, lead: lead)),
        child: child,
      ),
    );
  }
}

/// Keeps the sign-in page from taking taps or focus until the splash
/// background starts to fade (2.7 s).
class LaunchInputGate extends StatelessWidget {
  const LaunchInputGate({super.key, required this.timeline, required this.child});

  final Animation<double>? timeline;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final timeline = this.timeline;
    if (timeline == null) return child;
    return AnimatedBuilder(
      animation: timeline,
      child: child,
      builder: (context, child) {
        final open =
            LaunchTimeline.interactive(timeline.value * LaunchTimeline.total);
        return ExcludeFocus(
          excluding: !open,
          child: IgnorePointer(ignoring: !open, child: child),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// The logo's flight
// ─────────────────────────────────────────────────────────────────────────────

/// The header logo, which is also the logo that drops, splashes and flies.
///
/// It is laid out at its resting place in the header like any other widget;
/// while the launch plays it is painted with a transform measured from that
/// resting place (wherever safe area and padding put it on this device) to the
/// screen centre. So the element that lands in the header is the very one
/// that dropped: no swap, no jump, no resize.
class LaunchLogo extends SingleChildRenderObjectWidget {
  const LaunchLogo({
    super.key,
    required this.timeline,
    required this.screen,
    super.child,
  });

  final Animation<double>? timeline;

  /// The whole screen, in logical pixels; its centre is where the logo lands.
  final Size screen;

  @override
  RenderLaunchLogo createRenderObject(BuildContext context) =>
      RenderLaunchLogo(timeline: timeline, screen: screen);

  @override
  void updateRenderObject(BuildContext context, RenderLaunchLogo renderObject) {
    renderObject
      ..timeline = timeline
      ..screen = screen;
  }
}

class RenderLaunchLogo extends RenderProxyBox {
  RenderLaunchLogo({Animation<double>? timeline, required Size screen})
      : _timeline = timeline,
        _screen = screen;

  Animation<double>? _timeline;
  set timeline(Animation<double>? value) {
    if (identical(value, _timeline)) return;
    if (attached) _timeline?.removeListener(markNeedsPaint);
    _timeline = value;
    if (attached) _timeline?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  Size _screen;
  set screen(Size value) {
    if (value == _screen) return;
    _screen = value;
    markNeedsPaint();
  }

  final LayerHandle<TransformLayer> _layer = LayerHandle<TransformLayer>();

  // Only the logo's own layer repaints while it flies.
  @override
  bool get isRepaintBoundary => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _timeline?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _timeline?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _layer.layer = null;
    super.dispose();
  }

  /// Where the logo is in the sequence right now.
  LogoPose get pose {
    final timeline = _timeline;
    if (timeline == null) return LogoPose.rest;
    return LaunchTimeline.logo(timeline.value * LaunchTimeline.total,
        dropFrom: LaunchTimeline.dropFromFor(_screen));
  }

  /// The tile's resting centre on screen, in logical pixels.
  Offset get restCentre => localToGlobal(size.center(Offset.zero));

  Matrix4? _flight() {
    final pose = this.pose;
    if (pose.isRest || !hasSize) return null;
    final shift = pose.translation(restCentre, _screen.center(Offset.zero));
    final c = size.center(Offset.zero);
    return Matrix4.identity()
      ..translateByDouble(shift.dx + c.dx, shift.dy + c.dy, 0, 1)
      ..scaleByDouble(pose.scaleX, pose.scaleY, 1, 1)
      ..translateByDouble(-c.dx, -c.dy, 0, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final m = _flight();
    if (m == null || child == null) {
      _layer.layer = null;
      super.paint(context, offset);
      return;
    }
    _layer.layer = context.pushTransform(
      needsCompositing,
      offset,
      m,
      super.paint,
      oldLayer: _layer.layer,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final m = _flight();
    if (m != null) transform.multiply(m);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final m = _flight();
    if (m == null) return super.hitTestChildren(result, position: position);
    return result.addWithPaintTransform(
      transform: m,
      position: position,
      hitTest: (result, position) =>
          super.hitTestChildren(result, position: position),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// The splash: canvas, pool, rings, droplets
// ─────────────────────────────────────────────────────────────────────────────

/// Everything of the splash except the logo, drawn in one pass from the
/// launch timeline: the light canvas (fades 2.7–3.2 s), the pool that spreads
/// under the logo and later follows it to the header, the two rings and the
/// sixteen droplets. Never takes a touch.
///
/// It sits under the sign-in page's pieces, which are all fully transparent
/// until the canvas has faded, so to the eye it is on top of the page.
class SplashBackdrop extends StatelessWidget {
  const SplashBackdrop({
    super.key,
    required this.timeline,
    required this.logo,
    this.darkPage = false,
  });

  final Animation<double> timeline;

  /// The header logo, so the pool can travel to wherever it rests.
  final GlobalKey logo;

  /// The page underneath is dark: keep the status and navigation bars legible
  /// against the light canvas while it is up.
  final bool darkPage;

  @override
  Widget build(BuildContext context) {
    Widget backdrop = IgnorePointer(
      child: _SplashCanvas(
        timeline: timeline,
        screen: MediaQuery.sizeOf(context),
        restCentre: () {
          final box = logo.currentContext?.findRenderObject();
          if (box is! RenderLaunchLogo || !box.attached || !box.hasSize) {
            return null;
          }
          return box.restCentre;
        },
      ),
    );
    if (darkPage) {
      backdrop = AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Color(0x00000000),
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
          systemNavigationBarColor: LaunchColors.background,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: backdrop,
      );
    }
    return backdrop;
  }
}

class _SplashCanvas extends LeafRenderObjectWidget {
  const _SplashCanvas({
    required this.timeline,
    required this.screen,
    required this.restCentre,
  });

  final Animation<double> timeline;
  final Size screen;
  final Offset? Function() restCentre;

  @override
  _RenderSplashCanvas createRenderObject(BuildContext context) =>
      _RenderSplashCanvas(timeline, screen, restCentre);

  @override
  void updateRenderObject(
      BuildContext context, _RenderSplashCanvas renderObject) {
    renderObject
      ..timeline = timeline
      ..screen = screen
      ..restCentre = restCentre;
  }
}

class _RenderSplashCanvas extends RenderBox {
  _RenderSplashCanvas(this._timeline, this._screen, this.restCentre);

  Animation<double> _timeline;
  set timeline(Animation<double> value) {
    if (identical(value, _timeline)) return;
    if (attached) _timeline.removeListener(markNeedsPaint);
    _timeline = value;
    if (attached) _timeline.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  Size _screen;
  set screen(Size value) {
    if (value == _screen) return;
    _screen = value;
    markNeedsPaint();
  }

  Offset? Function() restCentre;

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTestSelf(Offset position) => false;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _timeline.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _timeline.removeListener(markNeedsPaint);
    super.detach();
  }

  static final Paint _fill = Paint()..isAntiAlias = true;
  static final Paint _stroke = Paint()
    ..isAntiAlias = true
    ..style = PaintingStyle.stroke;

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final t = _timeline.value * LaunchTimeline.total;

    final bg = LaunchTimeline.backgroundOpacity(t);
    if (bg > 0) {
      canvas.drawRect(offset & size,
          _fill..color = LaunchColors.background.withValues(alpha: bg));
    }

    // The real screen centre, and the logo's resting centre, in this box.
    final origin = localToGlobal(Offset.zero);
    final centre = _screen.center(Offset.zero) - origin + offset;
    final rest = restCentre();
    final restLocal = rest == null ? centre : rest - origin + offset;

    // Pool.
    final pool = LaunchTimeline.pool(t);
    if (pool.scale > 0) {
      canvas.drawCircle(
        Offset.lerp(centre, restLocal, pool.travel)!,
        LaunchTimeline.poolDiameter / 2 * pool.scale,
        _fill..color = LaunchColors.pool,
      );
    }

    // Rings: 3 pt lime, then 2 pt leaf 0.18 s behind.
    for (final (delay, width, color) in const [
      (0.0, 3.0, LaunchColors.lime),
      (LaunchTimeline.ringLag, 2.0, LaunchColors.leaf),
    ]) {
      final ring = LaunchTimeline.ring(t, delay: delay);
      if (ring.opacity <= 0) continue;
      canvas
        ..save()
        ..translate(centre.dx, centre.dy)
        ..scale(ring.scale);
      canvas.drawCircle(
        Offset.zero,
        LaunchTimeline.ringDiameter / 2 - width / 2,
        _stroke
          ..strokeWidth = width
          ..color = color.withValues(alpha: ring.opacity),
      );
      canvas.restore();
    }

    // Droplets.
    final drop = LaunchTimeline.droplet(t);
    if (drop.opacity > 0) {
      final k = LaunchTimeline.widthFactor(_screen.width);
      for (final d in LaunchTimeline.droplets) {
        canvas.drawCircle(
          centre + Offset(d.dx, d.dy) * (k * drop.travel),
          d.size / 2 * drop.scale,
          _fill..color = d.color.withValues(alpha: drop.opacity),
        );
      }
    }
  }
}
