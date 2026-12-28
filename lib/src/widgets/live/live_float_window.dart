import 'package:flutter/material.dart';

import '../../services/live_ride_session.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/map_view_pref.dart';
import '../../utils/live_route.dart';
import '../../utils/ride_schedule.dart';
import '../main_dock.dart';
import '../motion.dart';
import 'film_map.dart';
import 'live_map_view.dart';

/// Puts the floating live-map window over every screen of the app.
///
/// The window is one entry in the root navigator's overlay, so it stays put
/// as pages are pushed and popped over the main screen. It shows while the
/// live session runs, except on the ride's own page and on the full map
/// (they block it through [LiveRideSession.blockFloat]), over a dialog, menu
/// or sheet, and after the rider closed it, until they next open the ride's
/// page or close its full map. Closing it does not stop sharing.
class LiveFloatHost extends StatefulWidget {
  const LiveFloatHost({
    super.key,
    required this.child,
    required this.onOpen,
    this.session,
  });

  final Widget child;

  /// Opens the full live map for [ride].
  final void Function(NavigatorState navigator, Map<String, dynamic> ride) onOpen;

  /// For tests; the app's session otherwise.
  final LiveRideSession? session;

  @override
  State<LiveFloatHost> createState() => _LiveFloatHostState();
}

class _LiveFloatHostState extends State<LiveFloatHost> {
  OverlayEntry? _entry;
  NavigatorState? _navigator;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _install());
  }

  void _install() {
    if (!mounted || _entry != null) return;
    final navigator = Navigator.maybeOf(context, rootNavigator: true);
    final overlay = navigator?.overlay;
    if (navigator == null || overlay == null) return;
    _navigator = navigator;
    _entry = OverlayEntry(
      builder: (_) => LiveFloatWindow(
        session: widget.session ?? LiveRideSession.instance,
        navigator: () => _navigator,
        onOpen: widget.onOpen,
      ),
    );
    overlay.insert(_entry!);
  }

  @override
  void dispose() {
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Where the window's top-left corner may go on a screen like [mq]: clear
/// of the status bar, the side insets, the menu bar and the keyboard. Each
/// range is never empty, however little room there is (a landscape phone
/// with the keyboard up), so clamping to it cannot throw.
({double minLeft, double maxLeft, double minTop, double maxTop}) floatWindowBounds(
    MediaQueryData mq,
    {double width = LiveFloatWindow.width, double height = LiveFloatWindow.height}) {
  final size = mq.size;
  final pad = mq.viewPadding;
  // Above the menu bar (and so clear of its centre button), above the
  // keyboard, and below the status bar.
  final dock = (pad.bottom > AppSpacing.sm ? pad.bottom : AppSpacing.sm) +
      AppSpacing.xxs +
      MainDock.pillHeight +
      MainDock.overhang +
      AppSpacing.xs;
  final keyboard = mq.viewInsets.bottom + AppSpacing.xs;
  final minBottom = dock > keyboard ? dock : keyboard;
  final minTop = pad.top + AppSpacing.xs;
  final maxTop = size.height - minBottom - height;
  final minLeft = pad.left;
  final maxLeft = size.width - pad.right - width;
  return (
    minLeft: minLeft,
    maxLeft: maxLeft < minLeft ? minLeft : maxLeft,
    minTop: minTop,
    maxTop: maxTop < minTop ? minTop : maxTop,
  );
}

/// The window itself, as an overlay entry's content.
class LiveFloatWindow extends StatefulWidget {
  const LiveFloatWindow({
    super.key,
    required this.session,
    required this.navigator,
    required this.onOpen,
  });

  final LiveRideSession session;
  final NavigatorState? Function() navigator;
  final void Function(NavigatorState navigator, Map<String, dynamic> ride) onOpen;

  static const double width = 132;
  static const double mapHeight = 112;
  static const double height = mapHeight + 30;

  @override
  State<LiveFloatWindow> createState() => _LiveFloatWindowState();
}

class _LiveFloatWindowState extends State<LiveFloatWindow>
    with SingleTickerProviderStateMixin {
  bool _right = true;

  /// Runs for about a page transition each time the window comes back (a
  /// page that hid it is being popped): its map waits for it, so a Google
  /// map is not created while that page is still sliding away.
  late final AnimationController _settle = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 350), value: 1);
  bool _wasVisible = false;

  /// Gap between the window's bottom edge and the screen's, when not pushed
  /// up by the dock or the keyboard. Null for the lowest it may go.
  double? _bottom;

  /// While dragging, where the window's top-left corner is.
  Offset? _drag;

  /// False while a dialog, sheet, menu, or a task or form route is on top.
  bool _topIsPage = true;
  bool _checkQueued = false;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_changed);
    _checkTop();
  }

  @override
  void didUpdateWidget(LiveFloatWindow old) {
    super.didUpdateWidget(old);
    if (old.session != widget.session) {
      old.session.removeListener(_changed);
      widget.session.addListener(_changed);
    }
    // The overlay rebuilds its entries whenever a route comes or goes.
    _checkTop();
  }

  @override
  void dispose() {
    widget.session.removeListener(_changed);
    _settle.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
    _checkTop();
  }

  /// Looks at the route on top once the frame is done: a dialog, menu or
  /// sheet is not a page, and the window must not sit on it.
  void _checkTop() {
    if (_checkQueued) return;
    _checkQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkQueued = false;
      if (!mounted) return;
      final nav = widget.navigator();
      if (nav == null || !nav.mounted) return;
      Route<dynamic>? top;
      // Only reads: the predicate accepts the first route it is given.
      nav.popUntil((route) {
        top = route;
        return true;
      });
      // A task or form slid up over everything has its main button at the
      // bottom, where the window sits.
      final page = top == null || (top is PageRoute && top is! TaskPageRoute);
      if (page != _topIsPage) setState(() => _topIsPage = page);
    });
  }

  bool get _visible {
    final s = widget.session;
    return s.active &&
        // A car trip has no live positions to float over the app.
        s.sharesPositions &&
        s.foreground &&
        !s.floatBlocked &&
        !s.floatDismissed &&
        _topIsPage;
  }

  void _open() {
    final nav = widget.navigator();
    final ride = widget.session.ride;
    if (nav == null || ride == null) return;
    widget.onOpen(nav, ride);
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    if (visible && !_wasVisible) {
      // Coming back: nothing listens yet (the body was not built), so the
      // restart notifies no one mid-build.
      _settle.value = 0;
      _settle.forward();
    }
    _wasVisible = visible;
    if (!visible) return const SizedBox.shrink();
    final mq = MediaQuery.of(context);
    // While typing the window would sit on the text field or the send
    // button: it steps aside until the keyboard goes.
    if (mq.viewInsets.bottom > 0) return const SizedBox.shrink();
    final size = mq.size;
    const w = LiveFloatWindow.width;
    const h = LiveFloatWindow.height;
    const margin = AppSpacing.sm;
    final b = floatWindowBounds(mq);

    final drag = _drag;
    final restLeft = _right ? b.maxLeft - margin : b.minLeft + margin;
    final left = drag?.dx ??
        restLeft.clamp(b.minLeft, b.maxLeft);
    final top = drag?.dy ??
        (_bottom == null ? b.maxTop : size.height - _bottom! - h)
            .clamp(b.minTop, b.maxTop);
    final reduced = prefersReducedMotion(context);

    return AnimatedPositioned(
      duration: drag != null || reduced ? Duration.zero : AppDuration.base,
      curve: Curves.easeOutCubic,
      left: left,
      top: top,
      width: w,
      height: h,
      child: GestureDetector(
        onPanStart: (d) => setState(() => _drag = Offset(left, top)),
        onPanUpdate: (d) {
          final at = (_drag ?? Offset(left, top)) + d.delta;
          setState(() => _drag = Offset(
                at.dx.clamp(b.minLeft, b.maxLeft),
                at.dy.clamp(b.minTop, b.maxTop),
              ));
        },
        onPanEnd: (_) => _snap(size, h),
        onPanCancel: () => _snap(size, h),
        child: _WindowBody(
          settle: _settle,
          session: widget.session,
          onOpen: _open,
          onClose: widget.session.dismissFloat,
        ),
      ),
    );
  }

  /// To the nearer side, kept at the height it was let go.
  void _snap(Size size, double h) {
    final at = _drag;
    if (at == null) return;
    setState(() {
      _right = at.dx + LiveFloatWindow.width / 2 > size.width / 2;
      _bottom = size.height - at.dy - h;
      _drag = null;
    });
  }
}

class _WindowBody extends StatelessWidget {
  const _WindowBody({
    required this.settle,
    required this.session,
    required this.onOpen,
    required this.onClose,
  });

  final LiveRideSession session;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  /// The map waits for this to complete (see `_settle`).
  final Animation<double> settle;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final s = session;
    final ride = s.ride ?? const {};
    final name = rideTitle(ride, fallback: 'Live ride');
    final route = s.routePreview(max: 120);
    final map = LiveMapView.builder(
      context,
      LiveMapData(
        route: route,
        markers: LiveMapView.markersOf(context, s),
        end: s.destination == null
            ? null
            : (lat: s.destination!.lat, lng: s.destination!.lng),
        compact: true,
      ),
    );
    final next = s.upNext;
    // Where the map goes when there is none, and while it waits.
    // In the map's own ground, so the map does not flash in over a light box.
    final darkMap = mapLook.value.withoutSatellite == MapLook.dark;
    final stand = ColoredBox(
      color: darkMap ? filmMapGround : c.surfaceSunken,
      child: Center(
        child: Icon(Icons.route_rounded,
            size: 28, color: darkMap ? filmMapColors.ink3 : c.route),
      ),
    );

    return Material(
      key: const Key('live-float-window'),
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          borderRadius: AppRadius.cardR,
          border: Border.all(color: c.rule),
          boxShadow: [
            BoxShadow(
              color: c.scrim.withValues(alpha: 0.2),
              blurRadius: 12,
              offset: const Offset(0, AppElevation.raised),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Semantics(
              button: true,
              label: 'Live map, $name. Open full map',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onOpen,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: LiveFloatWindow.mapHeight,
                      child: map == null
                          ? stand
                          : AfterRouteTransition(
                              animation: settle,
                              placeholder: stand,
                              child: map,
                            ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs),
                        child: Row(
                          children: [
                            Container(
                              width: AppSpacing.xs,
                              height: AppSpacing.xs,
                              decoration: BoxDecoration(
                                  color: c.ok, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: AppSpacing.xxs),
                            Expanded(
                              child: Text(name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.caption.copyWith(
                                      color: c.ink, fontWeight: FontWeight.w700)),
                            ),
                            if (next != null) ...[
                              const SizedBox(width: AppSpacing.xxs),
                              Text(formatKm(next.km),
                                  style: AppTypography.caption
                                      .copyWith(color: c.ink2)),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: Semantics(
                button: true,
                label: 'Hide map window',
                excludeSemantics: true,
                child: Pressable(
                  onTap: onClose,
                  scale: 0.9,
                  child: SizedBox(
                    width: AppTouch.min,
                    height: AppTouch.min,
                    child: Align(
                      alignment: const Alignment(0.5, -0.5),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration:
                            BoxDecoration(color: c.photoChip, shape: BoxShape.circle),
                        child: Icon(Icons.close_rounded, size: 14, color: c.onPhotoChip),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
