import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/flettra_colors.dart';
import '../motion.dart' show prefersReducedMotion;

/// The app's page routes.
///
/// - [fadeThroughRoute] (every ordinary detail page) is the platform's own
///   push: on iOS the Cupertino slide with the page beneath shifting left in
///   parallax, the same both ways, so a push, a tap on Back and an edge swipe
///   agree; on Android the theme's `PageTransitionsTheme` builder (predictive
///   back). Reduced motion turns it into a plain cross-fade.
/// - [openCardRoute] grows a page out of the card that was tapped.
/// - `slideUpRoute` (in motion.dart) slides a task up from the bottom.
///
/// The page beneath a card route or a task route stays still: both say no in
/// `canTransitionFrom`, so nothing beneath them is handed their animation.

/// True where the left-edge swipe is the platform's back.
bool _edgeSwipePlatform(BuildContext context) {
  final p = Theme.of(context).platform;
  return p == TargetPlatform.iOS || p == TargetPlatform.macOS;
}

/// The OS reduced-motion setting, for places with no [BuildContext] (a
/// route's `canTransitionFrom`). Widgets use [prefersReducedMotion].
bool get _platformReducedMotion => WidgetsBinding
    .instance.platformDispatcher.accessibilityFeatures.disableAnimations;

/// What [fadeThroughRoute] pushes: a [MaterialPageRoute], so its transition,
/// timing and back gestures are the theme's (`AppTheme`'s
/// `pageTransitionsTheme`): Cupertino on iOS, predictive back on Android.
///
/// Only reduced motion is its own: a cross-fade with the page beneath still,
/// and on iOS the edge swipe still pops.
class FadeThroughPageRoute<T> extends MaterialPageRoute<T> {
  FadeThroughPageRoute(Widget page, {super.settings})
      : super(builder: (_) => page);

  /// Under reduced motion the page beneath is not handed this route's
  /// animation, so it does not slide.
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) =>
      !_platformReducedMotion && super.canTransitionFrom(previousRoute);

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    if (!prefersReducedMotion(context)) {
      return super.buildTransitions(
          context, animation, secondaryAnimation, child);
    }
    final faded = FadeTransition(opacity: animation, child: child);
    if (!_edgeSwipePlatform(context)) return faded;
    return CupertinoRouteTransitionMixin.buildPageTransitions<T>(
        this, context, kAlwaysCompleteAnimation, kAlwaysDismissedAnimation, faded);
  }
}

/// A full-screen page with its own transition and the iOS back swipe.
///
/// Subclasses draw their transition in [buildAppTransition]. Its tree must
/// keep the same shape for every animation value: the back-swipe detector
/// sits above it, and a reshaped tree would drop the finger mid-drag.
abstract class FlettraPageRoute<T> extends PageRoute<T>
    with CupertinoRouteTransitionMixin<T> {
  FlettraPageRoute(this.page, {super.settings});

  /// The screen this route shows.
  final Widget page;

  @override
  Widget buildContent(BuildContext context) => page;

  @override
  String? get title => null;

  @override
  bool get maintainState => true;

  /// No barrier: a subclass draws its own scrim if it wants one.
  @override
  Color? get barrierColor => null;

  /// The page below stays still while this one comes in.
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;

  /// The route's own transition, used for push, pop and Android back.
  Widget buildAppTransition(BuildContext context, Animation<double> animation,
      Widget child);

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    if (prefersReducedMotion(context)) {
      // Reduced motion: a plain cross-fade, and still the swipe on iOS.
      final faded = FadeTransition(opacity: animation, child: child);
      if (!_edgeSwipePlatform(context)) return faded;
      return CupertinoRouteTransitionMixin.buildPageTransitions<T>(this,
          context, kAlwaysCompleteAnimation, kAlwaysDismissedAnimation, faded);
    }
    if (!_edgeSwipePlatform(context)) {
      return buildAppTransition(context, animation, child);
    }
    // While the finger drags, the Cupertino slide follows it and the route's
    // own transition holds at its end; otherwise the slide holds still and
    // the route's transition plays. The secondary animation is always the
    // real one, so this page shifts left in parallax under a detail page
    // pushed on top of it, as the native push does. The tree is the same
    // either way.
    final swiping = popGestureInProgress;
    return CupertinoRouteTransitionMixin.buildPageTransitions<T>(
      this,
      context,
      swiping ? animation : kAlwaysCompleteAnimation,
      secondaryAnimation,
      buildAppTransition(
          context, swiping ? kAlwaysCompleteAnimation : animation, child),
    );
  }
}

/// Opens [page] by growing it out of the card that was tapped.
///
/// [from] is the tapped card's context (wrap the card in a `Builder` to get
/// one). The page starts clipped to the card's rect and corner radius, grows
/// to the full screen as its content fades in, and shrinks back into the same
/// place on pop. Give the card's cover and the page's cover the same `Hero`
/// tag and the picture travels with it.
///
/// Falls back to [fadeThroughRoute] when the card's rect cannot be read (no
/// render box yet, or the context is gone).
Route<T> openCardRoute<T>(Widget page,
    {required BuildContext from, double radius = AppRadius.card}) {
  final rect = cardRectOf(from);
  if (rect == null) return FadeThroughPageRoute<T>(page);
  return CardPageRoute<T>(page, from: from, rect: rect, radius: radius);
}

/// The `Hero` tag for a ride's cover on a card in [place] (a screen and
/// section, such as 'home-soon'). The place keeps two cards of the same ride
/// on one screen from sharing a tag; pass the same tag to the ride page.
String rideCoverHeroTag(Object? rideId, String place) =>
    'ride-cover:$place:$rideId';

/// A ride cover's `Hero` for a card and the page it opens: use it on both
/// sides of an [openCardRoute].
///
/// The flying cover sits above both pages, so it would hide whatever is drawn
/// over the cover (a card's pills and info panel, the page's buttons and
/// status pill) for the whole flight and then let them pop back. Instead each
/// side keeps its own cover drawn during the flight, and the flying one fades
/// in as it leaves and out as it lands: the labels cross-fade with it.
Hero cardCoverHero({required Object tag, required Widget child}) => Hero(
      tag: tag,
      flightShuttleBuilder: _cardCoverShuttle,
      placeholderBuilder: (_, __, child) => child,
      child: child,
    );

Widget _cardCoverShuttle(BuildContext flight, Animation<double> animation,
    HeroFlightDirection direction, BuildContext from, BuildContext to) {
  // [animation] is how open the ride page is: 0 at the card, 1 full screen,
  // on push and on pop alike. A push fades in over its first 20 % and out
  // over its last 25 %; a pop fades in over its first 20 % and out over its
  // last 30 %, as the cover lands on the card.
  final push = direction == HeroFlightDirection.push;
  final atCard = push ? 0.2 : 0.3;
  final atPage = push ? 0.75 : 0.8;
  final opacity = animation.drive(_ShuttleOpacity(atCard, atPage));
  return FadeTransition(opacity: opacity, child: (to.widget as Hero).child);
}

class _ShuttleOpacity extends Animatable<double> {
  const _ShuttleOpacity(this.atCard, this.atPage);

  final double atCard;
  final double atPage;

  @override
  double transform(double t) {
    final rise = (t / atCard).clamp(0.0, 1.0);
    final fall = ((1 - t) / (1 - atPage)).clamp(0.0, 1.0);
    return rise < fall ? rise : fall;
  }
}

/// The on-screen rect of [context]'s render box, or null when it has none.
Rect? cardRectOf(BuildContext context) {
  if (context is Element && !context.mounted) return null;
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  if (box.size.isEmpty) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// What [openCardRoute] pushes.
class CardPageRoute<T> extends FlettraPageRoute<T> {
  CardPageRoute(super.page,
      {required BuildContext from, required Rect rect, this.radius = AppRadius.card})
      : _from = from,
        _rect = rect;

  final BuildContext _from;
  Rect _rect;

  /// The card's corner radius, eased to square as the page fills the screen.
  final double radius;

  /// Where the page grows from and shrinks back to.
  Rect get cardRect => _rect;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 380);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 320);

  @override
  bool didPop(T? result) {
    // The card may have moved since (the list scrolled): shrink into where it
    // is now, if it is still on screen.
    final now = cardRectOf(_from);
    if (now != null) _rect = now;
    return super.didPop(result);
  }

  @override
  Widget buildAppTransition(
      BuildContext context, Animation<double> animation, Widget child) {
    return _CardGrow(
      animation: CurvedAnimation(
        parent: animation,
        // Even growth across the push: easeOutCubic had the card at 70 % of
        // its travel a third of the way in, so the grow read as a jump.
        curve: Curves.fastOutSlowIn,
        // On the way back the page leaves at a steady pace and settles into
        // the card: fastOutSlowIn did most of the shrink in a third of the
        // time, which read as a snap.
        reverseCurve: Curves.easeIn,
      ),
      rect: () => _rect,
      radius: radius,
      child: child,
    );
  }
}

/// Reveals the page through a clip that grows from the card's rect to the
/// screen, corners easing square, the content fading in, and a light scrim
/// coming up over the page beneath.
///
/// Only cheap things move: the clip, an offset and opacity. The page is never
/// scaled (a scale re-rasterises it every frame) and sits behind a
/// [RepaintBoundary], so a frame of the grow composites the same picture
/// rather than repainting the page.
class _CardGrow extends StatelessWidget {
  const _CardGrow({
    required this.animation,
    required this.rect,
    required this.radius,
    required this.child,
  });

  final Animation<double> animation;
  final Rect Function() rect;
  final double radius;
  final Widget child;

  /// How dark the page beneath gets, in ink, at the end of the grow.
  static const double _scrim = 0.08;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final page = RepaintBoundary(child: child);
    return LayoutBuilder(builder: (context, box) {
      final full = Offset.zero & box.biggest;
      return AnimatedBuilder(
        animation: animation,
        child: page,
        builder: (context, page) {
          final t = animation.value.clamp(0.0, 1.0);
          final done = t >= 1.0;
          final r = Rect.lerp(rect(), full, t)!;
          // The content fades in over the first 60 % of the growth, so the
          // card's shape leads and the page arrives inside it; on the way
          // back it is gone over the first 60 %, before the clip nears the
          // card's size.
          final closing = animation.status == AnimationStatus.reverse;
          final fade = closing
              ? Curves.easeIn.transform(((t - 0.4) / 0.6).clamp(0.0, 1.0))
              : Curves.easeOut.transform((t / 0.6).clamp(0.0, 1.0));
          // The clip's own fill comes and goes over the 20 % nearest the
          // card, so the card's labels show through rather than cut.
          final fill = (t / 0.2).clamp(0.0, 1.0);
          return Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: done
                        ? Colors.transparent
                        : c.ink.withValues(alpha: _scrim * t),
                  ),
                ),
              ),
              Positioned.fromRect(
                rect: r,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(radius * (1 - t)),
                  clipBehavior: done ? Clip.none : Clip.antiAlias,
                  child: ColoredBox(
                    color: done
                        ? Colors.transparent
                        : c.surfaceRaised.withValues(
                            alpha: c.surfaceRaised.a * fill),
                    // The page at its full size, its top at the clip's top,
                    // so the clip reveals it from the cover down.
                    child: OverflowBox(
                      alignment: Alignment.topLeft,
                      minWidth: full.width,
                      maxWidth: full.width,
                      minHeight: full.height,
                      maxHeight: full.height,
                      child: Transform.translate(
                        offset: Offset(-r.left, 0),
                        child: Opacity(opacity: fade, child: page),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    });
  }
}
