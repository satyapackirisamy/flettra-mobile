import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/flettra_colors.dart';
import '../motion.dart';

/// The side menu's route: a panel that slides in from the left over the whole
/// app, the dock included, with a dimmed scrim behind it.
///
/// A [PopupRoute], not a page: it is not opaque, and the floating live-map
/// window, which steps aside whenever the top route is not a page, does the
/// same here as it does over a sheet. A tap on the scrim, the system back and
/// a swipe to the left all close it.
class SideMenuRoute<T> extends PopupRoute<T> {
  SideMenuRoute({
    required this.builder,
    required Color scrim,
    super.settings,
  }) : _scrim = scrim;

  /// The menu's contents, drawn inside the panel.
  final WidgetBuilder builder;
  final Color _scrim;

  /// How long the panel takes to slide in or out.
  static const Duration slide = Duration(milliseconds: 260);

  /// The panel's widest: 80 % of the screen up to this.
  static const double maxWidth = 320;

  @override
  Color? get barrierColor => _scrim;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Close menu';

  @override
  Duration get transitionDuration => slide;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation) =>
      _SideMenuPanel(animation: animation, child: Builder(builder: builder));
}

/// The panel itself: placed on the left, sliding with the route (fading
/// instead under reduced motion), and following a finger that drags it back.
class _SideMenuPanel extends StatefulWidget {
  const _SideMenuPanel({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  State<_SideMenuPanel> createState() => _SideMenuPanelState();
}

class _SideMenuPanelState extends State<_SideMenuPanel> {
  /// How far a finger has dragged the panel left, in pixels (zero or less).
  final ValueNotifier<double> _drag = ValueNotifier(0);

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  void _close() {
    final route = ModalRoute.of(context);
    if (route != null && route.isCurrent) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final width =
        math.min(MediaQuery.sizeOf(context).width * 0.8, SideMenuRoute.maxWidth);
    final reduced = prefersReducedMotion(context);

    Widget panel = SizedBox(
      width: width,
      height: double.infinity,
      child: Material(
        color: c.surface,
        clipBehavior: Clip.antiAlias,
        borderRadius: const BorderRadius.horizontal(
            right: Radius.circular(AppRadius.sheet)),
        child: widget.child,
      ),
    );

    panel = GestureDetector(
      onHorizontalDragUpdate: (d) =>
          _drag.value = (_drag.value + d.delta.dx).clamp(-width, 0.0),
      onHorizontalDragEnd: (d) {
        final fling = (d.primaryVelocity ?? 0) < -400;
        if (fling || _drag.value < -width / 3) {
          _close();
        } else {
          _drag.value = 0;
        }
      },
      onHorizontalDragCancel: () => _drag.value = 0,
      child: ValueListenableBuilder<double>(
        valueListenable: _drag,
        child: panel,
        builder: (context, dx, child) =>
            Transform.translate(offset: Offset(dx, 0), child: child),
      ),
    );

    panel = reduced
        ? FadeTransition(opacity: widget.animation, child: panel)
        : SlideTransition(
            position: Tween<Offset>(
                    begin: const Offset(-1, 0), end: Offset.zero)
                .animate(CurvedAnimation(
              parent: widget.animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            )),
            child: panel,
          );

    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: 'Menu',
      child: Align(alignment: Alignment.centerLeft, child: panel),
    );
  }
}
