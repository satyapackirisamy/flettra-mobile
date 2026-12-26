import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/flettra_colors.dart';
import 'bike_loader.dart';

/// A drop-in for [RefreshIndicator] that shows the [BikeLoader] as the pull
/// indicator.
///
/// Built on [RefreshIndicator.noSpinner], so the pull distance, the arming and
/// the overscroll behaviour are Flutter's own; this only draws the bike in a
/// small pill at the top: its wheels roll with the pull, it rides while
/// [onRefresh] runs (at least [minShow], so it never just flashes) and fades
/// away when it is done. [color] and [backgroundColor] are accepted so
/// the swap is a rename; the loader keeps its own colours.
class RouteRefresh extends StatefulWidget {
  const RouteRefresh({
    super.key,
    required this.child,
    required this.onRefresh,
    this.color,
    this.backgroundColor,
    this.edgeOffset = 0,
    this.displacement = 40,
    this.notificationPredicate = defaultScrollNotificationPredicate,
  });

  final Widget child;
  final RefreshCallback onRefresh;

  /// Ignored: kept so `RefreshIndicator(color: …)` swaps by renaming.
  final Color? color;

  /// Ignored: kept so `RefreshIndicator(backgroundColor: …)` swaps by
  /// renaming.
  final Color? backgroundColor;

  /// Where the pill starts from, below anything covering the list's top.
  final double edgeOffset;

  /// Where the pill rests while refreshing, below [edgeOffset].
  final double displacement;

  final ScrollNotificationPredicate notificationPredicate;

  /// The least time the indicator stays once a refresh has started. The data is applied as soon as it arrives; only
  /// the indicator lingers.
  static const Duration minShow = Duration(milliseconds: 700);

  @override
  State<RouteRefresh> createState() => _RouteRefreshState();
}

class _RouteRefreshState extends State<RouteRefresh> {
  /// How far the list has been pulled, 0..1 of what arms a refresh.
  final ValueNotifier<double> _pull = ValueNotifier<double>(0);
  RefreshIndicatorStatus? _status;
  bool _running = false;
  double _overscroll = 0;
  double _armAt = 140;

  /// The indicator's minimum time on screen, and its end.
  Timer? _holdTimer;
  Completer<void>? _hold;

  @override
  void dispose() {
    _holdTimer?.cancel();
    if (_hold?.isCompleted == false) _hold!.complete();
    _pull.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (!widget.notificationPredicate(n)) return false;
    if (_running) return false;
    if (n.metrics.axis != Axis.vertical) return false;
    final m = n.metrics;
    if (n is ScrollUpdateNotification || n is OverscrollNotification) {
      final dragging = (n is ScrollUpdateNotification && n.dragDetails != null) ||
          (n is OverscrollNotification && n.dragDetails != null);
      if (m.pixels < m.minScrollExtent) {
        // Bouncing physics: the list itself has moved down.
        _overscroll = m.minScrollExtent - m.pixels;
      } else if (n is OverscrollNotification && n.overscroll < 0 && dragging) {
        // Clamping physics: the list stays put and reports the overscroll.
        _overscroll -= n.overscroll;
      } else if (dragging) {
        _overscroll = 0;
      }
      _pull.value = (_overscroll / _armAt).clamp(0.0, 1.0);
    } else if (n is ScrollEndNotification) {
      _overscroll = 0;
      if (!_running) _pull.value = 0;
    }
    return false;
  }

  void _onStatus(RefreshIndicatorStatus? status) {
    if (!mounted || status == _status) return;
    _status = status;
    if (status == RefreshIndicatorStatus.canceled ||
        status == RefreshIndicatorStatus.done ||
        status == null) {
      if (!_running) _pull.value = 0;
    }
  }

  Future<void> _refresh() async {
    setState(() => _running = true);
    _pull.value = 1;
    _holdTimer?.cancel();
    final hold = _hold = Completer<void>();
    _holdTimer = Timer(RouteRefresh.minShow, () {
      if (!hold.isCompleted) hold.complete();
    });
    try {
      await widget.onRefresh();
    } finally {
      // The data is already in; only the indicator waits out the rest.
      if (mounted) await hold.future;
      _overscroll = 0;
      if (mounted) {
        setState(() => _running = false);
        _pull.value = 0;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      // RefreshIndicator arms at a sixth of the height it is given.
      if (box.hasBoundedHeight) _armAt = box.maxHeight * 0.25 / 1.5;
      return Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: RefreshIndicator.noSpinner(
              onRefresh: _refresh,
              onStatusChange: _onStatus,
              notificationPredicate: widget.notificationPredicate,
              semanticsLabel: 'Refresh',
              child: widget.child,
            ),
          ),
          Positioned(
            top: widget.edgeOffset,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: ValueListenableBuilder<double>(
                valueListenable: _pull,
                builder: (context, pull, _) {
                  final shown = _running || pull > 0;
                  final y = -48 + (widget.displacement + 48) *
                      Curves.easeOut.transform(_running ? 1 : pull);
                  return Transform.translate(
                    offset: Offset(0, y),
                    child: AnimatedOpacity(
                      opacity: shown ? 1 : 0,
                      duration: AppDuration.fast,
                      child: Center(
                        child: _RefreshBikePill(
                          running: _running,
                          value: pull,
                          visible: shown,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      );
    });
  }
}

/// The pill the bike sits in: it rolls with the pull, rides while refreshing.
class _RefreshBikePill extends StatelessWidget {
  const _RefreshBikePill({
    required this.running,
    required this.value,
    required this.visible,
  });

  final bool running;

  /// The pull, 0..1: one wheel turn by the time a refresh arms.
  final double value;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: 64,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.pillR,
        border: Border.all(color: c.rule),
        boxShadow: [
          BoxShadow(
              color: c.scrim.withValues(alpha: 0.12),
              blurRadius: 12,
              offset: const Offset(0, 4)),
        ],
      ),
      // Nothing ticks while the pill is hidden.
      child: !visible
          ? null
          : BikeLoader(width: 52, value: running ? null : value),
    );
  }
}
