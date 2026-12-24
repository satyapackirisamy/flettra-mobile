import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../theme/flettra_colors.dart';
import '../../utils/map_view_pref.dart';

/// The dark map: the look of the route film on the app's real maps.
///
/// The ground is near-black, roads and place names are quiet greys, and the
/// route is the one bright thing on it, in the logo's lime. The screens round
/// the map stay in the app's own theme; only what is drawn *on* the map takes
/// its colours from here.

/// The colours of everything drawn on the dark map: riders, hazards, labels.
const FlettraColors filmMapColors = FlettraColors.dark;

/// The map's ground: the deepest surface of the dark palette. [filmMapStyle]
/// spells the same colour out, as Google's style JSON must.
Color get filmMapGround => filmMapColors.surfaceSunken;

/// The route on the dark map. Lime as a fill, never as text.
Color get filmRouteColor => filmMapColors.highlight;

/// Google Maps JSON style for the dark map. Shops, restaurants and transit
/// are left off: on a ride the road, the towns and the water are the map.
const String filmMapStyle = '['
    '{"elementType":"geometry","stylers":[{"color":"#0b0d0a"}]},'
    '{"elementType":"labels.text.fill","stylers":[{"color":"#6b7565"}]},'
    '{"elementType":"labels.text.stroke","stylers":[{"color":"#0b0d0a"}]},'
    '{"featureType":"administrative","elementType":"geometry","stylers":[{"color":"#262b24"}]},'
    '{"featureType":"administrative.country","elementType":"labels.text.fill","stylers":[{"color":"#8d9a85"}]},'
    '{"featureType":"administrative.province","elementType":"labels.text.fill","stylers":[{"color":"#7d8876"}]},'
    '{"featureType":"administrative.locality","elementType":"labels.text.fill","stylers":[{"color":"#a3af9a"}]},'
    '{"featureType":"administrative.neighborhood","stylers":[{"visibility":"off"}]},'
    '{"featureType":"landscape.natural","elementType":"geometry","stylers":[{"color":"#0e110d"}]},'
    '{"featureType":"poi","stylers":[{"visibility":"off"}]},'
    '{"featureType":"poi.park","elementType":"geometry","stylers":[{"visibility":"on"},{"color":"#10160f"}]},'
    '{"featureType":"road","elementType":"geometry","stylers":[{"color":"#1e221d"}]},'
    '{"featureType":"road","elementType":"geometry.stroke","stylers":[{"color":"#0b0d0a"}]},'
    '{"featureType":"road","elementType":"labels.icon","stylers":[{"visibility":"off"}]},'
    '{"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#5c6557"}]},'
    '{"featureType":"road.arterial","elementType":"geometry","stylers":[{"color":"#222621"}]},'
    '{"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#2c312a"}]},'
    '{"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#111410"}]},'
    '{"featureType":"road.highway","elementType":"labels.text.fill","stylers":[{"color":"#7d8876"}]},'
    '{"featureType":"road.local","elementType":"geometry","stylers":[{"color":"#171a16"}]},'
    '{"featureType":"road.local","elementType":"labels","stylers":[{"visibility":"off"}]},'
    '{"featureType":"transit","stylers":[{"visibility":"off"}]},'
    '{"featureType":"water","elementType":"geometry","stylers":[{"color":"#091013"}]},'
    '{"featureType":"water","elementType":"labels.text.fill","stylers":[{"color":"#35444b"}]}'
    ']';

/// The colours for what a map in [look] draws on itself: the dark map's own,
/// else the app's.
FlettraColors mapColorsFor(BuildContext context, MapLook look) =>
    look == MapLook.dark ? filmMapColors : context.c;

/// The style JSON a Google map in [look] takes, or null for Google's own.
String? mapStyleFor(MapLook look) => look == MapLook.dark ? filmMapStyle : null;

/// The route as a Google map draws it.
///
/// On the dark map [points] is a lime line with a soft glow: three lines one
/// on another, the widest the faintest. [ahead], the road still to ride on a
/// live ride, continues from it as a row of lime dots in [aheadPattern] (see
/// [filmAheadPattern]), or as a thin faint line without one. On the other
/// looks it is the one plain line in [plain] the maps have always drawn,
/// [points] and [ahead] together.
Set<Polyline> routeLinesFor(
  MapLook look, {
  required List<LatLng> points,
  List<LatLng> ahead = const [],
  List<PatternItem>? aheadPattern,
  required Color plain,
  int width = 4,
  String id = 'route',
}) {
  if (look != MapLook.dark) {
    final all = [
      ...points,
      // The two parts share the point of the cut.
      ...ahead.skip(points.isEmpty ? 0 : 1),
    ];
    return {
      if (all.length >= 2)
        Polyline(
          polylineId: PolylineId(id),
          points: all,
          color: plain,
          width: width,
        ),
    };
  }
  final lime = filmRouteColor;
  return {
    if (ahead.length >= 2)
      Polyline(
        polylineId: PolylineId('$id-ahead'),
        points: ahead,
        color: lime.withValues(alpha: aheadPattern == null ? 0.4 : 0.7),
        width: aheadPattern == null ? 2 : (width > 3 ? width - 1 : width),
        patterns: aheadPattern ?? const [],
        zIndex: 1,
      ),
    if (points.length >= 2) ...[
      Polyline(
        polylineId: PolylineId('$id-glow'),
        points: points,
        color: lime.withValues(alpha: 0.10),
        width: (width * 3.4).round(),
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        jointType: JointType.round,
        zIndex: 2,
      ),
      Polyline(
        polylineId: PolylineId('$id-halo'),
        points: points,
        color: lime.withValues(alpha: 0.22),
        width: width * 2,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        jointType: JointType.round,
        zIndex: 3,
      ),
      Polyline(
        polylineId: PolylineId(id),
        points: points,
        color: lime,
        width: width,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        jointType: JointType.round,
        zIndex: 4,
      ),
    ],
  };
}

/// The dots of the road ahead, for a line [width] points wide.
///
/// The two phones measure a pattern differently. Android counts screen
/// pixels and has a round dot of its own. The iPhone counts metres on the
/// ground and has only dashes, so there a dot is a dash as long as the line
/// is wide at this [zoom] and [lat], and the pattern is made again when the
/// zoom changes.
List<PatternItem> filmAheadPattern({
  required int width,
  required double zoom,
  required double lat,
  required double pixelRatio,
  TargetPlatform? platform,
}) {
  final w = width > 3 ? width - 1 : width;
  if ((platform ?? defaultTargetPlatform) != TargetPlatform.iOS) {
    return [PatternItem.dot, PatternItem.gap(w * 1.6 * pixelRatio)];
  }
  // Metres under one point of screen, on the 256-point tiles Google uses.
  final metres = 156543.03392 *
      math.cos(lat.clamp(-85.0, 85.0) * math.pi / 180) /
      math.pow(2, zoom);
  return [PatternItem.dash(w * metres), PatternItem.gap(w * 1.6 * metres)];
}

// ── Place labels ─────────────────────────────────────────────────────────────

/// What a named place on the dark map is: where the route starts, where it
/// ends, or a stop on the way.
enum FilmPlace { start, end, stop }

/// A place's marker on the dark map: its dot and its name in a dark pill
/// above or below it, as the route film labels a town. [anchor] is where the
/// dot's middle is in the bitmap, for `Marker.anchor`.
class FilmPlacePin {
  const FilmPlacePin(this.icon, this.anchor);

  final BitmapDescriptor icon;
  final Offset anchor;
}

final Map<String, Future<FilmPlacePin>> _placePinCache = {};

@visibleForTesting
int get filmPlacePinCacheSize => _placePinCache.length;

@visibleForTesting
void debugClearFilmPlacePins() => _placePinCache.clear();

/// The longest a place's name is drawn before it is cut with an ellipsis.
const double filmPlaceLabelMaxWidth = 150;

/// The dot for [place] with [label] in a pill above it, or under it with
/// [labelBelow]. The name is centred on the dot, so it is cut by the map's
/// edge only when the dot itself is at the edge. An empty [label] is the dot
/// alone. Drawn once per look and kept.
Future<FilmPlacePin> filmPlacePin({
  required FilmPlace place,
  required String label,
  bool labelBelow = false,
  double pixelRatio = 2,
}) {
  final name = label.trim();
  final key = '${place.name}|$name|$labelBelow|$pixelRatio';
  return _placePinCache.putIfAbsent(key, () async {
    const c = filmMapColors;
    final lime = filmRouteColor;
    // The square the dot is drawn in: room for the end's halo.
    const dotBox = 30.0;
    const gap = 1.0;
    const pillHeight = 24.0;
    const padX = 10.0;

    TextPainter? tp;
    if (name.isNotEmpty) {
      tp = TextPainter(
        text: TextSpan(
          text: name,
          style: TextStyle(
            color: c.ink,
            fontFamily: 'DMSans',
            fontSize: 12,
            fontWeight: FontWeight.w600,
            height: 1.2,
          ),
        ),
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: filmPlaceLabelMaxWidth);
    }
    final pillWidth = tp == null ? 0.0 : tp.width + padX * 2;
    final width = math.max(dotBox, pillWidth + 1);
    final height = tp == null ? dotBox : dotBox + gap + pillHeight;
    final dotCentre = Offset(
        width / 2, tp != null && !labelBelow ? height - dotBox / 2 : dotBox / 2);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
        recorder, Rect.fromLTWH(0, 0, width * pixelRatio, height * pixelRatio));
    canvas.scale(pixelRatio);

    if (tp != null) {
      final top = labelBelow ? dotBox + gap : 0.0;
      final pill = RRect.fromRectAndRadius(
        Rect.fromLTWH((width - pillWidth) / 2, top, pillWidth, pillHeight),
        const Radius.circular(pillHeight / 2),
      );
      canvas.drawRRect(pill, Paint()..color = c.surface.withValues(alpha: 0.94));
      canvas.drawRRect(
        pill.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = c.rule,
      );
      tp.paint(canvas,
          Offset((width - tp.width) / 2, top + (pillHeight - tp.height) / 2));
    }

    switch (place) {
      case FilmPlace.start:
        canvas.drawCircle(dotCentre, 6.5, Paint()..color = filmMapGround);
        canvas.drawCircle(
          dotCentre,
          5.5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = c.ink,
        );
      case FilmPlace.end:
        canvas.drawCircle(
            dotCentre, 14, Paint()..color = lime.withValues(alpha: 0.10));
        canvas.drawCircle(
          dotCentre,
          13.5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = lime.withValues(alpha: 0.34),
        );
        canvas.drawCircle(dotCentre, 7, Paint()..color = lime);
        canvas.drawCircle(dotCentre, 2.6, Paint()..color = filmMapGround);
      case FilmPlace.stop:
        canvas.drawCircle(dotCentre, 5.5, Paint()..color = filmMapGround);
        canvas.drawCircle(
          dotCentre,
          4.5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = lime,
        );
    }

    final img = await recorder
        .endRecording()
        .toImage((width * pixelRatio).ceil(), (height * pixelRatio).ceil());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return FilmPlacePin(
      BitmapDescriptor.bytes(data!.buffer.asUint8List(),
          imagePixelRatio: pixelRatio),
      Offset(0.5, dotCentre.dy / height),
    );
  });
}

/// A place to mark on the dark map.
typedef FilmSpot = ({
  String id,
  FilmPlace place,
  String name,
  double lat,
  double lng,
});

/// The short name a place is labelled with: "Madikeri" of "Madikeri,
/// Karnataka, India". A map label has room for the town and no more.
String filmPlaceName(String raw) => raw.split(',').first.trim();

/// The markers for [spots] on the dark map.
///
/// The start and the end carry their names. Each name sits on the side of
/// its dot the route does not leave by, so it is not drawn over the line:
/// above when the route heads south from there, below when it heads north.
/// [route] says which way that is; without it, the other end does. A stop is
/// its dot alone, and shows its name when tapped: the map already names the
/// town, and three labels in a row bury the route.
Future<Set<Marker>> filmPlaceMarkers(
  List<FilmSpot> spots, {
  List<LatLng> route = const [],
  required double pixelRatio,
}) async {
  if (spots.isEmpty) return const {};
  // A little way along the line from each end: the very next point may be a
  // few metres off in any direction.
  final step = route.length < 2 ? 0 : math.max(1, route.length ~/ 8);
  double? headingLat(FilmSpot s) {
    if (route.length >= 2) {
      return s.place == FilmPlace.start
          ? route[step].latitude
          : route[route.length - 1 - step].latitude;
    }
    final other = spots
        .where((o) => o.place != FilmPlace.stop && o.id != s.id)
        .firstOrNull;
    return other?.lat;
  }

  final out = <Marker>{};
  for (final s in spots) {
    final stop = s.place == FilmPlace.stop;
    final toward = stop ? null : headingLat(s);
    final pin = await filmPlacePin(
      place: s.place,
      label: stop ? '' : filmPlaceName(s.name),
      labelBelow: toward != null && toward > s.lat,
      pixelRatio: pixelRatio,
    );
    out.add(Marker(
      markerId: MarkerId('place-${s.id}'),
      position: LatLng(s.lat, s.lng),
      icon: pin.icon,
      anchor: pin.anchor,
      // Under the riders and the hazards: a label never hides a person.
      zIndexInt: 0,
      infoWindow: stop && s.name.trim().isNotEmpty
          ? InfoWindow(title: filmPlaceName(s.name))
          : InfoWindow.noText,
      consumeTapEvents: !stop,
    ));
  }
  return out;
}
