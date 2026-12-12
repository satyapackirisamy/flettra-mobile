import 'package:flutter/material.dart';

import '../motion.dart' show prefersReducedMotion;

/// Shows [placeholder] while the page it is on is still animating in, then
/// cross-fades [child] in.
///
/// For anything costly to build or to move: a Google map (a platform view,
/// expensive to clip and transform every frame), a long list of sections. A
/// page transition that has to build and move that content at the same time
/// stutters; one that moves a still placeholder does not.
///
/// When there is no animating route (the first page, a deep link, a test that
/// pumps the page as `home`) or the rider asked for reduced motion, [child]
/// shows at once. [animation] replaces the enclosing route's animation, for
/// content that lives outside any route (an overlay window).
///
/// Once it has shown [child] it never goes back to the placeholder, not even
/// while the page is popped.
class AfterRouteTransition extends StatefulWidget {
  const AfterRouteTransition({
    super.key,
    required this.placeholder,
    required this.child,
    this.animation,
    this.fade = const Duration(milliseconds: 150),
  });

  /// Still and cheap: a coloured box, a skeleton. Its `Hero`s take no part in
  /// flights once [child] is showing.
  final Widget placeholder;
  final Widget child;
  final Animation<double>? animation;
  final Duration fade;

  @override
  State<AfterRouteTransition> createState() => _AfterRouteTransitionState();
}

class _AfterRouteTransitionState extends State<AfterRouteTransition>
    with SingleTickerProviderStateMixin {
  Animation<double>? _waitingOn;
  bool _ready = false;
  bool _fadingIn = false;

  /// 0 while waiting, 1 once [child] is fully shown.
  late final AnimationController _fade =
      AnimationController(vsync: this, duration: widget.fade)
        ..addStatusListener((status) {
          // Drops the placeholder once the child is fully in.
          if (status != AnimationStatus.completed || !_fadingIn) return;
          _fadingIn = false;
          if (mounted) setState(() {});
        });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _watch();
  }

  @override
  void didUpdateWidget(covariant AfterRouteTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) _watch();
  }

  void _watch() {
    if (_ready) return;
    final route = widget.animation == null ? ModalRoute.of(context) : null;
    final animation = widget.animation ?? route?.animation;
    // A pushed page's first frame is laid out offstage (for its Heroes), and
    // its animation then reads as complete: it has not started yet.
    final measuring = route?.offstage ?? false;
    if (animation == null ||
        (animation.isCompleted && !measuring) ||
        prefersReducedMotion(context)) {
      _stopWaiting();
      _ready = true;
      _fade.value = 1;
      return;
    }
    if (identical(animation, _waitingOn)) return;
    _stopWaiting();
    _waitingOn = animation..addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted || _ready) return;
    _stopWaiting();
    setState(() => _ready = true);
    _fadingIn = true;
    _fade.forward();
  }

  void _stopWaiting() {
    _waitingOn?.removeStatusListener(_onStatus);
    _waitingOn = null;
  }

  @override
  void dispose() {
    _stopWaiting();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The same shape from the first frame to the last, the child keyed, so
    // dropping the placeholder never rebuilds the child from scratch.
    return Stack(
      fit: StackFit.passthrough,
      children: [
        if (!_ready || !_fade.isCompleted)
          KeyedSubtree(
            key: const ValueKey('after-route-placeholder'),
            child: HeroMode(enabled: !_ready, child: widget.placeholder),
          ),
        if (_ready)
          KeyedSubtree(
            key: const ValueKey('after-route-child'),
            child: FadeTransition(opacity: _fade, child: widget.child),
          ),
      ],
    );
  }
}
