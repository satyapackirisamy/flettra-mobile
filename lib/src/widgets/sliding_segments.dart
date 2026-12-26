import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import 'motion.dart';

/// One choice in a [SlidingSegments] control.
@immutable
class SlidingSegment<T> {
  const SlidingSegment({
    required this.value,
    required this.label,
    this.count,
    this.dot,
    this.icon,
    this.spokenAs,
  });

  final T value;
  final String label;

  /// A small icon before the label, in the label's colour. Null for none.
  final IconData? icon;

  /// What a screen reader says in place of the label, when the label alone
  /// ("Auto") would not say enough. Null reads the label.
  final String? spokenAs;

  /// A figure after the label, drawn a little quieter than it. Null for none.
  final int? count;

  /// A small dot before the label, for "something here is live". Null for
  /// none.
  final Color? dot;

  /// What a screen reader says: "My rides, 11".
  String get spoken =>
      spokenAs ?? (count == null ? label : '$label, $count');
}

/// A row of equal choices on one track, with a dark thumb that slides under
/// the chosen one.
///
/// The choice itself is the caller's: a tap calls [onChanged] at once and the
/// caller rebuilds with the new [selected]. Only the thumb takes its time,
/// settling like a spring with a slight overshoot, so whatever the choice
/// filters never waits on it. Under reduced motion the thumb jumps.
///
/// Every segment is as wide as the others. When the labels do not fit (a
/// narrow phone, large text) they all scale down together, so no label is
/// cut and none ends up a different size from its neighbours. The track is
/// drawn [height] tall inside a touch target of at least [AppTouch.min].
class SlidingSegments<T> extends StatefulWidget {
  const SlidingSegments({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.height = trackHeight,
    this.trackColor,
  }) : assert(segments.length > 1);

  final List<SlidingSegment<T>> segments;

  /// The chosen segment's value. With a value no segment has, no thumb is
  /// drawn.
  final T selected;
  final ValueChanged<T> onChanged;

  /// How tall this one's track is drawn: [trackHeight] unless told otherwise.
  /// The touch target stays at least [AppTouch.min] whatever this is.
  final double height;

  /// The track's fill. Null is the raised surface the Home filters sit on.
  final Color? trackColor;

  /// How tall the track is drawn.
  static const double trackHeight = AppTouch.iosMin;

  /// The thumb, keyed for tests.
  static const Key thumbKey = ValueKey('sliding-segments-thumb');

  /// The tap target of the segment with [value], keyed for tests.
  static Key segmentKey(Object? value) => ValueKey('sliding-segment-$value');

  @override
  State<SlidingSegments<T>> createState() => _SlidingSegmentsState<T>();
}

class _SlidingSegmentsState<T> extends State<SlidingSegments<T>>
    with SingleTickerProviderStateMixin {
  /// A little under critically damped: the thumb passes its mark by about a
  /// twentieth of the way and is at rest in about 400 ms.
  static const SpringDescription _spring =
      SpringDescription(mass: 1, stiffness: 380, damping: 27);

  /// Close enough to count as arrived, in segments and segments a second.
  static const Tolerance _rest = Tolerance(distance: 0.002, velocity: 0.02);

  /// Room between the track's edge and the thumb.
  static const double _inset = AppSpacing.xxs;
  static const double _dot = 7;
  static const double _icon = 16;
  static const double _gap = AppSpacing.xxs + 2;
  static const double _labelPad = AppSpacing.xs;

  static final TextStyle _labelStyle =
      AppTypography.callout.copyWith(fontWeight: FontWeight.w600);
  static const TextStyle _countStyle = AppTypography.callout;

  /// Where the thumb is, counted in segments from the first: 1.0 is exactly
  /// under the second. Unbounded, so the spring can pass its mark.
  late final AnimationController _thumb = AnimationController.unbounded(
      vsync: this, value: (_index ?? 0).toDouble());

  int? get _index {
    final i = widget.segments.indexWhere((s) => s.value == widget.selected);
    return i < 0 ? null : i;
  }

  @override
  void didUpdateWidget(SlidingSegments<T> old) {
    super.didUpdateWidget(old);
    final to = _index;
    if (to == null) return;
    final from = old.segments.indexWhere((s) => s.value == old.selected);
    if (from == to && old.segments.length == widget.segments.length) return;
    // Nothing was chosen before, or motion is off: the thumb is simply there.
    if (from < 0 || prefersReducedMotion(context)) {
      _thumb.value = to.toDouble();
      return;
    }
    // From wherever it is drawn now, at the speed it has: a second tap while
    // it is still on its way turns it round without a jolt.
    _thumb.animateWith(SpringSimulation(
      _spring,
      _thumb.value,
      to.toDouble(),
      _thumb.velocity,
      tolerance: _rest,
      snapToEnd: true,
    ));
  }

  @override
  void dispose() {
    _thumb.dispose();
    super.dispose();
  }

  void _tap(SlidingSegment<T> segment) {
    Haptic.selection();
    if (segment.value != widget.selected) widget.onChanged(segment.value);
  }

  /// How wide [s] draws at full size, for the scale every label shares.
  double _naturalWidth(SlidingSegment<T> s, TextScaler scaler) {
    double of(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    return (s.dot == null ? 0 : _dot + _gap) +
        (s.icon == null ? 0 : _icon + _gap) +
        of(s.label, _labelStyle) +
        (s.count == null ? 0 : _gap + of('${s.count}', _countStyle));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final reduced = prefersReducedMotion(context);
    final scaler = MediaQuery.textScalerOf(context);
    final segments = widget.segments;
    final selected = _index;
    final rtl = Directionality.of(context) == TextDirection.rtl;

    // The widest label sets one box for all of them: each is then fitted
    // into its segment by the same amount.
    var widest = 0.0;
    for (final s in segments) {
      final w = _naturalWidth(s, scaler);
      if (w > widest) widest = w;
    }
    widest = widest.ceilToDouble() + 1;

    final track = Container(
      height: widget.height,
      padding: const EdgeInsets.all(_inset),
      decoration: BoxDecoration(
        color: widget.trackColor ?? c.surfaceRaised,
        borderRadius: AppRadius.pillR,
        border: Border.all(color: c.rule),
      ),
      child: LayoutBuilder(builder: (context, inner) {
        final slot = inner.maxWidth / segments.length;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (selected != null)
              AnimatedBuilder(
                animation: _thumb,
                builder: (context, child) {
                  final at = rtl
                      ? segments.length - 1 - _thumb.value
                      : _thumb.value;
                  // Past the end of the track the thumb presses against it
                  // rather than leaving it.
                  final left = (at * slot).clamp(0.0, inner.maxWidth);
                  final right = (at * slot + slot).clamp(left, inner.maxWidth);
                  return Positioned(
                    left: left,
                    width: right - left,
                    top: 0,
                    bottom: 0,
                    child: child!,
                  );
                },
                child: DecoratedBox(
                  key: SlidingSegments.thumbKey,
                  decoration: BoxDecoration(
                    color: c.solid,
                    borderRadius: AppRadius.pillR,
                  ),
                ),
              ),
            Row(
              children: [
                for (var i = 0; i < segments.length; i++)
                  Expanded(
                    child: _SegmentLabel(
                      segment: segments[i],
                      selected: i == selected,
                      width: widest,
                      fade: reduced ? Duration.zero : AppDuration.base,
                      labelStyle: _labelStyle,
                      countStyle: _countStyle,
                      dot: _dot,
                      icon: _icon,
                      gap: _gap,
                      pad: _labelPad,
                    ),
                  ),
              ],
            ),
          ],
        );
      }),
    );

    return SizedBox(
      height: widget.height > AppTouch.min ? widget.height : AppTouch.min,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Its own layer: the thumb's slide repaints the track and nothing
          // of the page around it.
          Center(child: RepaintBoundary(child: track)),
          // What is pressed, and what a screen reader finds: the full height
          // of the control, not just the track drawn inside it.
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < segments.length; i++)
                Expanded(
                  child: Semantics(
                    key: SlidingSegments.segmentKey(segments[i].value),
                    button: true,
                    selected: i == selected,
                    inMutuallyExclusiveGroup: true,
                    label: segments[i].spoken,
                    onTap: () => _tap(segments[i]),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: () => _tap(segments[i]),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A segment's dot, icon, label and count, in the colours of its state. The colours
/// cross-fade when the state changes; nothing here moves.
class _SegmentLabel<T> extends StatelessWidget {
  const _SegmentLabel({
    required this.segment,
    required this.selected,
    required this.width,
    required this.fade,
    required this.labelStyle,
    required this.countStyle,
    required this.dot,
    required this.icon,
    required this.gap,
    required this.pad,
  });

  final SlidingSegment<T> segment;
  final bool selected;

  /// The box every label is drawn in before it is fitted to its segment.
  final double width;
  final Duration fade;
  final TextStyle labelStyle;
  final TextStyle countStyle;
  final double dot;
  final double icon;
  final double gap;
  final double pad;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final count = segment.count;
    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: pad),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: width,
            child: Center(
              // The measured width is a whisker off what the row lays out to
              // with some fonts; this keeps that from ever overflowing.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: selected ? 1 : 0),
                  duration: fade,
                  curve: Curves.easeOut,
                  builder: (context, t, _) {
                    final ink = Color.lerp(c.ink2, c.onSolid, t)!;
                    // About seven tenths of the label's strength: the next
                    // ink down at rest, a thinned on-ink over the thumb.
                    final quiet = Color.lerp(
                        c.ink3, c.onSolid.withValues(alpha: 0.7), t)!;
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (segment.dot != null) ...[
                          Container(
                            width: dot,
                            height: dot,
                            decoration: BoxDecoration(
                                color: segment.dot, shape: BoxShape.circle),
                          ),
                          SizedBox(width: gap),
                        ],
                        if (segment.icon != null) ...[
                          Icon(segment.icon, size: icon, color: ink),
                          SizedBox(width: gap),
                        ],
                        Text(segment.label,
                            maxLines: 1,
                            softWrap: false,
                            style: labelStyle.copyWith(color: ink)),
                        if (count != null) ...[
                          SizedBox(width: gap),
                          Text('$count',
                              maxLines: 1,
                              softWrap: false,
                              style: countStyle.copyWith(color: quiet)),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
