import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../services/api_hazards.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/live_route.dart';
import '../utils/map_view_pref.dart';
import '../utils/polyline.dart';
import '../utils/ride_schedule.dart';
import '../utils/road_hazard.dart';
import '../widgets/live/film_map.dart';
import '../widgets/live/hazard_pins.dart';
import '../widgets/ride/ride_page_parts.dart';

/// A stop on the way, as the ride page passes it in.
typedef RouteStop = ({String name, double lat, double lng});

/// The stops of a ride, in order, from `waypoints`. Anything without a
/// position is skipped.
List<RouteStop> rideRouteStops(Map ride) {
  final raw = ride['waypoints'];
  if (raw is! List) return const [];
  final entries = <(num, RouteStop)>[];
  for (var i = 0; i < raw.length; i++) {
    final w = raw[i];
    if (w is! Map) continue;
    final lat = _toDouble(w['lat']);
    final lng = _toDouble(w['lng']);
    if (lat == null || lng == null) continue;
    final order = w['order'] is num ? w['order'] as num : i;
    final name = '${w['name'] ?? ''}'.trim();
    entries.add((order, (name: name.isEmpty ? 'Stop ${i + 1}' : name, lat: lat, lng: lng)));
  }
  entries.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final e in entries) e.$2];
}

double? _toDouble(Object? raw) {
  if (raw is num) return raw.toDouble();
  return double.tryParse('${raw ?? ''}');
}

/// The ride's chosen route on a map: the line, where it starts and ends, and
/// the stops on the way.
///
/// Opened from "See route" on the ride page. It never asks for or shows the
/// rider's own location: this is the plan, not the live map.
///
/// The ride's host and riders also see the hazards reported along the route,
/// to look at only: reporting and answering them is the live map's.
class RideRouteScreen extends StatefulWidget {
  const RideRouteScreen({super.key, required this.ride, this.hazardApi});

  final Map<String, dynamic> ride;

  /// For tests; the real road hazard calls otherwise.
  final HazardApi? hazardApi;

  @override
  State<RideRouteScreen> createState() => _RideRouteScreenState();
}

class _RideRouteScreenState extends State<RideRouteScreen> {
  GoogleMapController? _map;
  late final List<LatLng> _line;
  late final List<RouteStop> _stops;
  late final LatLng? _start;
  late final LatLng? _end;

  /// Hazards reported along the route, for the people on the ride.
  List<RoadHazard> _hazards = const [];
  HazardPinSet? _hazardPins;

  /// This map has no satellite view: it draws the dark map then.
  MapLook get _look => mapLook.value.withoutSatellite;

  /// The start, the stops and the end, labelled, on the dark map.
  Set<Marker> _placeMarkers = const {};

  /// The look was read from the store, or changed: the pins are drawn again
  /// in its colours.
  void _onLook() {
    if (!mounted) return;
    setState(() {});
    unawaited(_loadPins());
  }

  Future<void> _loadPins() async {
    final look = _look;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final palette = mapColorsFor(context, look);
    final ride = widget.ride;
    final places = look != MapLook.dark
        ? const <Marker>{}
        : await filmPlaceMarkers([
            if (_start case final start?)
              (
                id: 'start',
                place: FilmPlace.start,
                name: rideText(ride, 'origin') ?? 'Start',
                lat: start.latitude,
                lng: start.longitude,
              ),
            for (var i = 0; i < _stops.length; i++)
              (
                id: 'stop-$i',
                place: FilmPlace.stop,
                name: _stops[i].name,
                lat: _stops[i].lat,
                lng: _stops[i].lng,
              ),
            if (_end case final end?)
              (
                id: 'end',
                place: FilmPlace.end,
                name: rideText(ride, 'destination') ?? 'End',
                lat: end.latitude,
                lng: end.longitude,
              ),
          ], route: _line, pixelRatio: ratio);
    final hazardPins = _hazards.isEmpty
        ? null
        : await HazardPinSet.load(palette, pixelRatio: ratio);
    if (!mounted || look != _look) return;
    setState(() {
      _placeMarkers = places;
      _hazardPins = hazardPins;
    });
  }

  /// Reads the route's hazards once. Anyone not on the ride gets none, and
  /// so does a ride that is over; offline shows the route without them.
  Future<void> _loadHazards() async {
    final ride = widget.ride;
    final id = '${ride['id'] ?? ''}';
    final status = '${ride['status'] ?? ''}'.toLowerCase();
    if (id.isEmpty ||
        const {'completed', 'cancelled', 'canceled', 'deleted'}.contains(status)) {
      return;
    }
    List<RoadHazard> list;
    try {
      list = await (widget.hazardApi ?? HazardApi.real).along(id);
    } catch (_) {
      return;
    }
    list = hazardsAlong(list,
        RouteLine.decode(ride['routePolyline']?.toString()), DateTime.now());
    if (!mounted || list.isEmpty) return;
    setState(() => _hazards = list);
    await _loadPins();
  }

  @override
  void initState() {
    super.initState();
    mapLook.addListener(_onLook);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadHazards();
      // The saved look first, so the pins are drawn once, in the right one.
      loadMapLook().whenComplete(() {
        if (mounted) _loadPins();
      });
    });
    final ride = widget.ride;
    _line = [
      for (final p in decodePolyline(ride['routePolyline']?.toString()))
        LatLng(p.lat, p.lng),
    ];
    _stops = rideRouteStops(ride);
    _start = _pointOf(ride['originLat'], ride['originLng']) ??
        (_line.isEmpty ? null : _line.first);
    _end = _pointOf(ride['destinationLat'], ride['destinationLng']) ??
        (_line.isEmpty ? null : _line.last);
  }

  @override
  void dispose() {
    mapLook.removeListener(_onLook);
    _map?.dispose();
    super.dispose();
  }

  LatLng? _pointOf(Object? lat, Object? lng) {
    final a = _toDouble(lat);
    final b = _toDouble(lng);
    return (a == null || b == null) ? null : LatLng(a, b);
  }

  List<LatLng> get _allPoints => [
        ..._line,
        if (_start case final start?) start,
        if (_end case final end?) end,
        for (final s in _stops) LatLng(s.lat, s.lng),
      ];

  LatLngBounds? get _bounds {
    final points = _allPoints;
    if (points.isEmpty) return null;
    var minLat = points.first.latitude, maxLat = minLat;
    var minLng = points.first.longitude, maxLng = minLng;
    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    return LatLngBounds(
        southwest: LatLng(minLat, minLng), northeast: LatLng(maxLat, maxLng));
  }

  Future<void> _fit() async {
    final map = _map;
    final bounds = _bounds;
    if (map == null || bounds == null) return;
    // The platform view may not have its size on the first frame; a camera
    // update with bounds then throws. Try again once it has.
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        if (bounds.southwest == bounds.northeast) {
          await map.moveCamera(CameraUpdate.newLatLngZoom(bounds.southwest, 11));
        } else {
          // A little more room on the dark map, for the names by the ends.
          await map.moveCamera(CameraUpdate.newLatLngBounds(
              bounds, _look == MapLook.dark ? 72 : 56));
        }
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (!mounted) return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ride = widget.ride;
    final origin = rideText(ride, 'origin') ?? 'Start';
    final destination = rideText(ride, 'destination') ?? 'End';
    final via = rideText(ride, 'routeVia');
    final facts = [
      if (rideDistanceLabel(ride) case final d?) d,
      if (rideDriveTimeLabel(ride) case final t?) t,
    ].join(' · ');

    final look = _look;
    final film = look == MapLook.dark;
    final markers = <Marker>{
      // The dark map names its places itself; the light one keeps Google's
      // pins, which open a name when tapped.
      if (film) ..._placeMarkers,
      if (!film)
      if (_start case final start?)
        Marker(
          markerId: const MarkerId('start'),
          position: start,
          infoWindow: InfoWindow(title: origin),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        ),
      if (!film)
      if (_end case final end?)
        Marker(
          markerId: const MarkerId('end'),
          position: end,
          infoWindow: InfoWindow(title: destination),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
        ),
      if (!film)
      for (var i = 0; i < _stops.length; i++)
        Marker(
          markerId: MarkerId('stop-$i'),
          position: LatLng(_stops[i].lat, _stops[i].lng),
          infoWindow: InfoWindow(title: _stops[i].name),
          icon:
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        ),
      if (_hazardPins case final pins?)
        for (final h in _hazards)
          Marker(
            markerId: MarkerId('hazard-${h.id}'),
            position: LatLng(h.lat, h.lng),
            icon: pins.of(h),
            anchor: const Offset(0.5, 0.5),
            zIndexInt: 20,
            infoWindow: InfoWindow(
              title: h.title,
              snippet:
                  '${h.reporterName}, ${hazardAge(h.createdAt, DateTime.now())}',
            ),
          ),
    };

    final bounds = _bounds;
    final centre = bounds == null
        ? const LatLng(20.5937, 78.9629)
        : LatLng(
            (bounds.southwest.latitude + bounds.northeast.latitude) / 2,
            (bounds.southwest.longitude + bounds.northeast.longitude) / 2);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The clock and battery sit on the map: light on the dark one.
      value: film ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
      backgroundColor: film ? filmMapGround : c.surface,
      body: LayoutBuilder(builder: (context, box) {
        final cardRoom = (box.maxHeight * 0.36).clamp(160.0, 320.0);
        return Stack(
          children: [
            Positioned.fill(
              child: GoogleMap(
                initialCameraPosition:
                    CameraPosition(target: centre, zoom: bounds == null ? 4 : 6),
                onMapCreated: (map) {
                  _map = map;
                  _fit();
                },
                polylines: routeLinesFor(look,
                    points: _line, plain: c.route, width: 5),
                markers: markers,
                style: mapStyleFor(look),
                // The plan, not the live map: no location, no prompt for it.
                myLocationEnabled: false,
                myLocationButtonEnabled: false,
                zoomControlsEnabled: false,
                mapToolbarEnabled: false,
                tiltGesturesEnabled: false,
                padding: EdgeInsets.only(
                    top: MediaQuery.paddingOf(context).top + AppTouch.min,
                    bottom: cardRoom),
              ),
            ),
            Positioned(
              top: MediaQuery.paddingOf(context).top + AppSpacing.xxs,
              left: AppSpacing.xs,
              child: RideRoundButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Back',
                onTap: () => Navigator.of(context).maybePop(),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: cardRoom),
                child: Container(
                  decoration: BoxDecoration(
                    color: c.surfaceRaised,
                    borderRadius: AppRadius.sheetR,
                    border: Border(top: BorderSide(color: c.rule)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(AppSpacing.md,
                          AppSpacing.md, AppSpacing.md, AppSpacing.md),
                      children: [
                        Text('$origin to $destination',
                            style: AppTypography.footnote.copyWith(color: c.ink2)),
                        const SizedBox(height: 2),
                        Text(via == null ? 'The route' : 'Via $via',
                            style: AppTypography.title.copyWith(color: c.ink)),
                        if (facts.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.xxs),
                          Text(facts,
                              style: AppTypography.callout
                                  .copyWith(color: c.route, fontWeight: FontWeight.w600)),
                        ],
                        if (_hazards.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.xs),
                          RouteHazardsLine(count: _hazards.length),
                        ],
                        if (_stops.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Text('Stops',
                              style: AppTypography.footnote
                                  .copyWith(color: c.ink3, fontWeight: FontWeight.w600)),
                          for (final s in _stops)
                            Padding(
                              padding: const EdgeInsets.only(top: AppSpacing.xs),
                              child: Row(
                                children: [
                                  Icon(Icons.place_outlined, size: 16, color: c.route),
                                  const SizedBox(width: AppSpacing.xs),
                                  Expanded(
                                    child: Text(s.name,
                                        style: AppTypography.callout
                                            .copyWith(color: c.ink)),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      }),
    ));
  }
}

/// "2 hazards reported on this route", with the warning triangle.
class RouteHazardsLine extends StatelessWidget {
  const RouteHazardsLine({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      children: [
        ExcludeSemantics(
          child: Icon(Icons.warning_amber_rounded, size: 16, color: c.warn),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(hazardCountLine(count),
              key: const Key('route-hazard-count'),
              style: AppTypography.callout
                  .copyWith(color: c.warn, fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }
}
