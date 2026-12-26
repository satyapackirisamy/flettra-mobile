import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../motion.dart' show prefersReducedMotion;
import 'haptics.dart';

/// Where an [AnswerButton] is in its walk.
enum AnswerPhase {
  /// At rest: the label, ready for a tap.
  idle,

  /// The call is running: the button narrows to a row of dots.
  busy,

  /// The call went through: a tick and the short done label, briefly.
  done,
}

/// A primary button that answers: it narrows into a row of dots while its
/// call runs, shows a tick and a short done label ("Request sent", "Saved",
/// "Sent") when it went through, then settles back. A failure gives it a light
/// shake and returns it to rest.
///
/// [onPressed] returns whether the call went through. A throw counts as a
/// failure, so show the error yourself (a snackbar) before returning false.
/// Null means nothing was tried (the rider backed out of a question the tap
/// asked): the button goes back to rest with no tick and no shake.
/// While busy only this button ignores taps: nothing else on the page is
/// blocked. When [onPressed] is null and the button is at rest it shows its
/// disabled look, with [disabledLabel] if given — so a bar whose state flips
/// on success ("Request to join" becomes "Request sent") can keep the same
/// button and let it finish its tick first.
///
/// At rest it draws the app's primary button: the `FilledButton` theme's
/// brand fill, `onBrand` text in `AppTypography.bodyStrong`, a card radius,
/// 48 high. Pass [background], [foreground], [borderRadius], [height] and
/// [textStyle] to match a different look (the ride page's ink pill).
class AnswerButton extends StatefulWidget {
  const AnswerButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.doneLabel,
    this.disabledLabel,
    this.icon,
    this.trailingIcon,
    this.iconSize = 20,
    this.background,
    this.foreground,
    this.disabledBackground,
    this.disabledForeground,
    this.borderRadius = AppRadius.cardR,
    this.height = AppTouch.min,
    this.expand = true,
    this.textStyle,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
    this.semanticLabel,
    this.onDone,
  });

  final String label;

  /// The call. True when it went through, false when it failed, null when
  /// the rider backed out before anything was tried.
  final Future<bool?> Function()? onPressed;

  /// Shown beside the tick after success. Plain and short: "Request sent",
  /// "Saved", "Sent". Null for a tick alone.
  final String? doneLabel;

  /// The label of the disabled look, when it differs from [label].
  final String? disabledLabel;

  final IconData? icon;
  final IconData? trailingIcon;
  final double iconSize;

  final Color? background;
  final Color? foreground;
  final Color? disabledBackground;
  final Color? disabledForeground;
  final BorderRadius borderRadius;
  final double height;

  /// Fill the width it is given (a full-width bar button). Otherwise it is as
  /// wide as its label.
  final bool expand;

  final TextStyle? textStyle;
  final EdgeInsetsGeometry padding;

  /// What a screen reader says at rest, when it differs from [label].
  final String? semanticLabel;

  /// Called once the done state has been shown and the button settles.
  final VoidCallback? onDone;

  /// How long the tick and done label stay.
  static const Duration doneHold = Duration(milliseconds: 1200);

  @override
  State<AnswerButton> createState() => AnswerButtonState();
}

/// Public so tests can read [phase].
class AnswerButtonState extends State<AnswerButton>
    with TickerProviderStateMixin {
  AnswerPhase _phase = AnswerPhase.idle;
  bool _held = false;

  /// Runs while the done state shows; the tick draws over its first part.
  late final AnimationController _hold =
      AnimationController(vsync: this, duration: AnswerButton.doneHold)
        ..addStatusListener(_onHoldStatus);

  late final AnimationController _shake = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 360));

  AnswerPhase get phase => _phase;

  bool get _tappable =>
      _phase == AnswerPhase.idle && widget.onPressed != null;

  @override
  void dispose() {
    _hold.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _onHoldStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    setState(() => _phase = AnswerPhase.idle);
    widget.onDone?.call();
  }

  Future<void> _tap() async {
    final call = widget.onPressed;
    if (_phase != AnswerPhase.idle || call == null) return;
    Haptic.light();
    setState(() {
      _phase = AnswerPhase.busy;
      _held = false;
    });
    bool? ok = false;
    try {
      ok = await call();
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    if (ok == null) {
      setState(() => _phase = AnswerPhase.idle);
    } else if (ok) {
      Haptic.success();
      setState(() => _phase = AnswerPhase.done);
      _hold.forward(from: 0);
    } else {
      Haptic.warning();
      setState(() => _phase = AnswerPhase.idle);
      if (!prefersReducedMotion(context)) _shake.forward(from: 0);
    }
  }

  void _setHeld(bool v) {
    if (_held != v && mounted) setState(() => _held = v);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final reduced = prefersReducedMotion(context);
    final disabled = _phase == AnswerPhase.idle && widget.onPressed == null;
    final bg = disabled
        ? (widget.disabledBackground ?? c.surfaceSunken)
        : (widget.background ?? c.brand);
    final fg = disabled
        ? (widget.disabledForeground ?? c.ink2)
        : (widget.foreground ?? c.onBrand);
    final style =
        (widget.textStyle ?? AppTypography.bodyStrong).copyWith(color: fg);
    final motion = reduced ? Duration.zero : AppDuration.base;

    final Widget content;
    final String says;
    switch (_phase) {
      case AnswerPhase.idle:
        final text = disabled ? (widget.disabledLabel ?? widget.label) : widget.label;
        says = disabled ? text : (widget.semanticLabel ?? text);
        content = Row(
          key: ValueKey<String>('idle:$text:$disabled'),
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.icon != null && !disabled) ...[
              Icon(widget.icon, size: widget.iconSize, color: fg),
              const SizedBox(width: AppSpacing.xs),
            ],
            Flexible(
              child: Text(text,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
            ),
            if (widget.trailingIcon != null && !disabled) ...[
              const SizedBox(width: AppSpacing.xxs + 2),
              Icon(widget.trailingIcon, size: widget.iconSize, color: fg),
            ],
          ],
        );
      case AnswerPhase.busy:
        says = '${widget.label}, in progress';
        content = AnswerDots(key: const ValueKey('busy'), color: fg);
      case AnswerPhase.done:
        says = widget.doneLabel ?? 'Done';
        content = Row(
          key: const ValueKey('done'),
          mainAxisSize: MainAxisSize.min,
          children: [
            _Tick(
                progress: reduced ? kAlwaysCompleteAnimation : _hold,
                color: fg,
                size: widget.iconSize),
            if (widget.doneLabel != null) ...[
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                child: Text(widget.doneLabel!,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
              ),
            ],
          ],
        );
    }

    final switched = AnimatedSwitcher(
      duration: motion,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
            scale: Tween<double>(begin: 0.85, end: 1).animate(anim),
            child: child),
      ),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.center,
        children: [...previous, if (current != null) current],
      ),
      child: content,
    );

    Widget body(double? width) => AnimatedContainer(
          duration: motion,
          curve: Curves.easeOutCubic,
          width: width,
          height: widget.height,
          padding: widget.padding,
          alignment: widget.expand ? Alignment.center : null,
          decoration: BoxDecoration(color: bg, borderRadius: widget.borderRadius),
          // AnimatedSize cannot run at zero duration (it re-dirties its own
          // layout), so reduced motion simply resizes.
          child: widget.expand || reduced
              ? switched
              : AnimatedSize(
                  duration: motion,
                  curve: Curves.easeOutCubic,
                  child: switched,
                ),
        );

    final busyWidth = widget.height * 2;
    final Widget shaped = widget.expand
        ? LayoutBuilder(builder: (context, box) {
            final full = box.hasBoundedWidth ? box.maxWidth : null;
            final w = _phase == AnswerPhase.busy && full != null
                ? math.min(busyWidth, full)
                : full;
            return Align(alignment: Alignment.center, child: body(w));
          })
        : body(null);

    return Semantics(
      button: true,
      enabled: _tappable,
      label: says,
      liveRegion: _phase == AnswerPhase.done,
      onTap: _tappable ? _tap : null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        onTapDown: (_) => _setHeld(_tappable),
        onTapUp: (_) => _setHeld(false),
        onTapCancel: () => _setHeld(false),
        child: AnimatedBuilder(
          animation: _shake,
          builder: (context, child) {
            final t = _shake.value;
            final dx = _shake.isAnimating
                ? math.sin(t * math.pi * 4) * 6 * (1 - t)
                : 0.0;
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: AnimatedScale(
            scale: _held && !reduced ? 0.97 : 1.0,
            duration: AppDuration.fast,
            curve: Curves.easeOut,
            child: shaped,
          ),
        ),
      ),
    );
  }
}

/// Three dots that rise in turn: the busy state of [AnswerButton]. Still under
/// reduced motion; stops with [TickerMode].
class AnswerDots extends StatefulWidget {
  const AnswerDots({super.key, required this.color, this.dot = 6});

  final Color color;
  final double dot;

  @override
  State<AnswerDots> createState() => _AnswerDotsState();
}

class _AnswerDotsState extends State<AnswerDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (prefersReducedMotion(context)) {
      _loop.stop();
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
    final still = prefersReducedMotion(context);
    final d = widget.dot;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size(d * 5, d * 2.4),
        painter: _DotsPainter(
            loop: still ? null : _loop, color: widget.color, dot: d),
      ),
    );
  }
}

class _DotsPainter extends CustomPainter {
  _DotsPainter({required this.loop, required this.color, required this.dot})
      : super(repaint: loop);

  final Animation<double>? loop;
  final Color color;
  final double dot;

  @override
  void paint(Canvas canvas, Size size) {
    final t = loop?.value;
    final paint = Paint();
    for (var i = 0; i < 3; i++) {
      double lift = 0, alpha = 1;
      if (t != null) {
        final p = ((t - i * 0.16) % 1.0 + 1.0) % 1.0;
        final wave = p < 0.5 ? math.sin(p * 2 * math.pi) : 0.0;
        lift = wave * dot * 0.55;
        alpha = 0.55 + 0.45 * wave;
      }
      paint.color = color.withValues(alpha: color.a * alpha);
      canvas.drawCircle(
          Offset(dot / 2 + i * dot * 2, size.height / 2 - lift + dot * 0.2),
          dot / 2,
          paint);
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) =>
      old.loop != loop || old.color != color || old.dot != dot;
}

/// A tick drawn stroke by stroke over the first fifth of [progress].
class _Tick extends StatelessWidget {
  const _Tick({required this.progress, required this.color, required this.size});

  final Animation<double> progress;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _TickPainter(progress: progress, color: color),
      );
}

class _TickPainter extends CustomPainter {
  _TickPainter({required this.progress, required this.color})
      : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeOutCubic
        .transform((progress.value / 0.2).clamp(0.0, 1.0));
    if (t <= 0) return;
    final s = size.width;
    final path = Path()
      ..moveTo(s * 0.2, s * 0.52)
      ..lineTo(s * 0.42, s * 0.73)
      ..lineTo(s * 0.8, s * 0.3);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * t),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = s * 0.12
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) =>
      old.progress != progress || old.color != color;
}
