import 'package:flutter/material.dart';

import '../../services/live_ride_session.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/car_ride.dart';
import '../../utils/map_view_pref.dart';
import '../../utils/live_route.dart';
import '../motion.dart';
import 'live_banners.dart';
import 'film_map.dart';
import 'live_map_view.dart';

/// "4 of 5 sharing".
String sharingLabel(int sharing, int riders) => '$sharing of $riders sharing';

/// The live part of the dark "on the road" card: a small map of the route
/// and the riders, what is coming up, and a way to turn location on.
///
/// Tapping the map opens the full live map. When the map cannot be drawn
/// (see [LiveMapView.builder]) the card keeps its "Open live map" button.
class LiveRidePanel extends StatelessWidget {
  const LiveRidePanel({
    super.key,
    required this.rideId,
    required this.riders,
    required this.onOpenMap,
    required this.onShowRider,
    this.showMap = true,
    this.ride,
    this.paused = false,
    this.session,
  });

  /// The ride as the page last loaded it: its route is drawn from here when
  /// the session is not running it (a paused ride).
  final Map<String, dynamic>? ride;

  /// The host paused the ride: the route stays, nobody's position shows,
  /// and the card says why.
  final bool paused;

  /// The ride's own route, decoded once per polyline.
  static String? _cachedPolyline;
  static List<LivePoint> _cachedRoute = const [];
  static LivePoint? _cachedEnd;

  static ({List<LivePoint> route, LivePoint? end}) _ownRoute(Map<String, dynamic>? ride) {
    final encoded = ride?['routePolyline']?.toString();
    if (encoded != _cachedPolyline) {
      _cachedPolyline = encoded;
      final line = RouteLine.decode(encoded);
      _cachedRoute = line == null
          ? const []
          : thinRoute([for (final p in line.points) (lat: p.lat, lng: p.lng)]);
      final end = ride == null ? null : rideDestinationOf(ride, line: line);
      _cachedEnd = end == null ? null : (lat: end.lat, lng: end.lng);
    }
    return (route: _cachedRoute, end: _cachedEnd);
  }

  /// False while the full map is open over the page.
  final bool showMap;

  final String rideId;

  /// Everyone on the ride, host included.
  final int riders;
  final VoidCallback onOpenMap;

  /// "Show on map" on an SOS: opens the full map centred on them.
  final void Function(String userId) onShowRider;

  /// For tests; the app's session otherwise.
  final LiveRideSession? session;

  @override
  Widget build(BuildContext context) {
    final s = session ?? LiveRideSession.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => _build(context, s),
    );
  }

  Widget _build(BuildContext context, LiveRideSession s) {
    final c = context.c;
    final mine = !paused && s.rideId == rideId;
    // A car trip: the route only. Nobody's position is read or shown.
    final routeOnly = !ridesWithLivePositions(ride);
    final own = mine ? null : _ownRoute(ride);
    // Only one Google map at a time: the card's map goes while the full map
    // or another page covers the ride page.
    final current = showMap && TickerMode.of(context);
    final sos = mine ? s.sos : const <LiveSos>[];
    final route = mine ? s.routePreview() : own!.route;
    final dest = mine
        ? (s.destination == null
            ? null
            : (lat: s.destination!.lat, lng: s.destination!.lng))
        : own!.end;
    final map = current
        ? LiveMapView.builder(
            context,
            LiveMapData(
              route: route,
              markers: mine ? LiveMapView.markersOf(context, s) : const [],
              end: dest,
            ),
          )
        : null;
    final next = mine ? s.upNext : null;
    final needsLocation = mine &&
        (s.sharing == LiveSharing.noPermission ||
            s.sharing == LiveSharing.servicesOff);
    // Still for a while: my own sending has stopped until I move.
    final asleep = mine && s.sharing == LiveSharing.asleep;
    final muted = c.onStrong.withValues(alpha: 0.72);
    final sharingCount = mine ? s.sharingCount : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sos.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
            child: LiveSosBanner(
              sos: sos.first,
              mine: sos.first.userId == s.myId,
              onShow: () => onShowRider(sos.first.userId),
              onDismiss: () => s.dismissSos(sos.first),
            ),
          ),
        if (map != null)
          SizedBox(
            height: 168,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Built once the ride page has finished coming in: a map
                // is a platform view, too costly to create and move while a
                // card grows into the page.
                ExcludeSemantics(
                  child: AfterRouteTransition(
                    placeholder: ColoredBox(
                        color: mapLook.value.withoutSatellite == MapLook.dark
                            ? filmMapGround
                            : c.surfaceSunken),
                    child: map,
                  ),
                ),
                if (!paused && !routeOnly)
                  Positioned(
                    left: AppSpacing.sm - 2,
                    top: AppSpacing.sm - 2,
                    child: _SharingChip(sharing: sharingCount, riders: riders),
                  ),
                Positioned.fill(
                  child: Semantics(
                    button: true,
                    label: paused
                        ? 'Route map, ride paused. Open full map'
                        : routeOnly
                            ? 'Route map. Open full map'
                            : 'Live map, ${sharingLabel(sharingCount, riders)}. Open full map',
                    excludeSemantics: true,
                    child: GestureDetector(
                      key: const Key('live-mini-map'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onOpenMap,
                    ),
                  ),
                ),
                Positioned(
                  right: AppSpacing.xxs,
                  bottom: AppSpacing.xxs,
                  child: Pressable(
                    onTap: onOpenMap,
                    scale: 0.9,
                    child: SizedBox(
                      width: AppTouch.min,
                      height: AppTouch.min,
                      child: Center(
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                              color: c.surfaceRaised, shape: BoxShape.circle),
                          child: Icon(Icons.open_in_full_rounded,
                              size: 18, color: c.ink),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: _OpenMapButton(
                label: routeOnly ? 'Open route map' : 'Open live map',
                onTap: onOpenMap),
          ),
        if (paused)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, AppSpacing.sm - 2, AppSpacing.md, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.pause_circle_outline_rounded, size: 16, color: muted),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    routeOnly
                        ? 'Trip paused until the host resumes.'
                        : 'Ride paused. Location sharing is off until the host resumes.',
                    key: const Key('live-paused-line'),
                    style: AppTypography.footnote.copyWith(color: c.onStrong),
                  ),
                ),
              ],
            ),
          ),
        if (next != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, AppSpacing.sm - 2, AppSpacing.md, 0),
            child: Row(
              children: [
                Icon(next.isStop ? Icons.flag_outlined : Icons.place_outlined,
                    size: 16, color: muted),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    next.isStop ? 'Next stop, ${next.name}' : 'To ${next.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.footnote.copyWith(color: c.onStrong),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(formatKm(next.km),
                    style: AppTypography.footnote
                        .copyWith(color: c.onStrong, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        if (needsLocation)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, AppSpacing.xs, AppSpacing.xs, 0),
            child: Row(
              children: [
                Icon(Icons.location_off_outlined, size: 16, color: muted),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text('Turn on location to share yours',
                      style: AppTypography.footnote.copyWith(color: c.onStrong)),
                ),
                _PillButton(
                  label: 'Turn on',
                  semantics: 'Turn on location',
                  onTap: () => s.turnOnLocation(),
                ),
              ],
            ),
          ),
        if (asleep)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, AppSpacing.xs, AppSpacing.xs, 0),
            child: Row(
              children: [
                Icon(Icons.pause_circle_outline_rounded, size: 16, color: muted),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                      "You've stopped. Sharing resumes when you move.",
                      key: const Key('live-asleep-line'),
                      style: AppTypography.footnote.copyWith(color: c.onStrong)),
                ),
                _PillButton(
                  label: 'Share now',
                  semantics: 'Share my location now',
                  onTap: s.shareNow,
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
      ],
    );
  }
}

/// A small lime pill button on the dark card, with a full-height touch area.
class _PillButton extends StatelessWidget {
  const _PillButton(
      {required this.label, required this.semantics, required this.onTap});

  final String label;
  final String semantics;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: SizedBox(
          height: AppTouch.min,
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm, vertical: AppSpacing.xxs + 2),
              decoration:
                  BoxDecoration(color: c.highlight, borderRadius: AppRadius.pillR),
              child: Text(label,
                  style: AppTypography.footnote.copyWith(
                      color: c.onHighlight, fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      ),
    );
  }
}

class _SharingChip extends StatelessWidget {
  const _SharingChip({required this.sharing, required this.riders});

  final int sharing;
  final int riders;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm - 2, vertical: AppSpacing.xxs),
      decoration:
          BoxDecoration(color: c.surfaceRaised, borderRadius: AppRadius.pillR),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: AppSpacing.xs,
            height: AppSpacing.xs,
            decoration: BoxDecoration(
                color: sharing > 0 ? c.ok : c.ink3, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpacing.xxs),
          Text(sharingLabel(sharing, riders),
              style: AppTypography.footnote
                  .copyWith(color: c.ink, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// The lime "Open live map" button: for a paused ride, and wherever the
/// small map cannot be drawn.
class _OpenMapButton extends StatelessWidget {
  const _OpenMapButton({required this.onTap, this.label = 'Open live map'});

  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        borderRadius: AppRadius.pillR,
        child: Container(
          height: AppTouch.min,
          decoration:
              BoxDecoration(color: c.highlight, borderRadius: AppRadius.pillR),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.map_outlined, size: 18, color: c.onHighlight),
              const SizedBox(width: AppSpacing.xs),
              Text(label,
                  style: AppTypography.callout
                      .copyWith(color: c.onHighlight, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}
