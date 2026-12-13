import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../services/live_ride_session.dart';
import '../../theme/flettra_colors.dart';
import '../avatar.dart';
import '../motion.dart' show prefersReducedMotion;
import 'live_photo_pin.dart';
import 'pin_glide.dart';

/// Google Maps JSON style for dark mode, in the greys and greens of
/// [FlettraColors.dark], so the map reads as part of the same surface.
const String liveDarkMapStyle = r'''[{"elementType":"geometry","stylers":[{"color":"#1c1f19"}]},{"elementType":"labels.icon","stylers":[{"visibility":"off"}]},{"elementType":"labels.text.fill","stylers":[{"color":"#9aa692"}]},{"elementType":"labels.text.stroke","stylers":[{"color":"#0b0d0a"}]},{"featureType":"administrative","elementType":"geometry","stylers":[{"color":"#3a4034"}]},{"featureType":"administrative.country","elementType":"labels.text.fill","stylers":[{"color":"#b4c0aa"}]},{"featureType":"administrative.locality","elementType":"labels.text.fill","stylers":[{"color":"#c9d4bf"}]},{"featureType":"poi","elementType":"labels.text.fill","stylers":[{"color":"#8d9a85"}]},{"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#20301a"}]},{"featureType":"poi.park","elementType":"labels.text.fill","stylers":[{"color":"#6f8a5e"}]},{"featureType":"road","elementType":"geometry","stylers":[{"color":"#2a2e26"}]},{"featureType":"road","elementType":"geometry.stroke","stylers":[{"color":"#1c1f19"}]},{"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#9aa692"}]},{"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#3d4436"}]},{"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#22261d"}]},{"featureType":"road.highway","elementType":"labels.text.fill","stylers":[{"color":"#d7e3c9"}]},{"featureType":"transit","elementType":"geometry","stylers":[{"color":"#2a2e26"}]},{"featureType":"transit.station","elementType":"labels.text.fill","stylers":[{"color":"#9aa692"}]},{"featureType":"water","elementType":"geometry","stylers":[{"color":"#0e1417"}]},{"featureType":"water","elementType":"labels.text.fill","stylers":[{"color":"#4a5a63"}]}]''';

/// A rider's colour on the live maps: mine is the brand colour, the others
/// take turns through the route, warn, ok and quiet ink tones in a fixed
/// order by id, so each rider keeps one colour on every map.
Color liveColorFor(FlettraColors c, String userId, Iterable<String> allIds,
    {required bool isMe}) {
  if (isMe) return c.brand;
  final palette = [c.route, c.warn, c.ok, c.ink2];
  final sorted = allIds.toSet().toList()..sort();
  final i = sorted.indexOf(userId);
  return palette[(i < 0 ? 0 : i) % palette.length];
}

/// A rider's dot on a live map.
class LiveMapMarker {
  const LiveMapMarker({
    required this.id,
    required this.lat,
    required this.lng,
    required this.label,
    required this.color,
    this.isMe = false,
    this.alert = false,
    this.photoUrl,
    this.onTap,
  });

  final String id;
  final double lat;
  final double lng;

  /// Initials, or "You".
  final String label;
  final Color color;
  final bool isMe;

  /// Drawn larger with a warning ring, for someone who has fallen behind or
  /// sent an SOS.
  final bool alert;

  /// The rider's profile picture, already resolved (`Avatar.resolveUrl`), or
  /// null for none. The pin shows [label] until it has loaded.
  final String? photoUrl;
  final VoidCallback? onTap;
}

/// What a small live map shows.
class LiveMapData {
  const LiveMapData({
    required this.route,
    required this.markers,
    this.end,
    this.compact = false,
  });

  final List<LivePoint> route;
  final List<LiveMapMarker> markers;

  /// The destination, drawn as a small dark dot.
  final LivePoint? end;

  /// The floating window: smaller dots, no labels.
  final bool compact;
}

typedef LiveMapBuilder = Widget? Function(BuildContext context, LiveMapData data);

/// The small, still maps on the ride page and in the floating window.
///
/// [builder] makes the map. It answers null where Google Maps cannot draw,
/// as under `flutter test`, and callers then leave the map out. Tests may
/// put their own in its place.
class LiveMapView {
  LiveMapView._();

  static LiveMapBuilder builder = defaultBuilder;

  static Widget? defaultBuilder(BuildContext context, LiveMapData data) {
    if (_underTest) return null;
    return LiveStillMap(data: data);
  }

  static bool get _underTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  /// The markers for the riders [session] has positions for.
  static List<LiveMapMarker> markersOf(
    BuildContext context,
    LiveRideSession session, {
    Set<String> alerts = const {},
    void Function(String userId)? onTap,
  }) {
    final c = context.c;
    final ids = [
      for (final p in session.participants) '${p['id']}',
      ...session.members.keys,
    ];
    return [
      for (final m in session.members.values)
        LiveMapMarker(
          id: m.userId,
          lat: m.lat,
          lng: m.lng,
          isMe: m.userId == session.myId,
          label: m.userId == session.myId
              ? 'You'
              : (Avatar.initialsOf(session.nameOf(m.userId)) ?? '•'),
          color: liveColorFor(c, m.userId, ids, isMe: m.userId == session.myId),
          alert: alerts.contains(m.userId),
          photoUrl: Avatar.resolveUrl(session.photoOf(m.userId)),
          onTap: onTap == null ? null : () => onTap(m.userId),
        ),
    ];
  }
}

// ── Pins ─────────────────────────────────────────────────────────────────────

final Map<String, Future<BitmapDescriptor>> _pinCache = {};

/// A round pin with [label] in it, drawn once per look and kept.
Future<BitmapDescriptor> livePin({
  required String label,
  required Color fill,
  required Color ring,
  required Color text,
  double size = 30,
  Color? alertRing,
  double pixelRatio = 2,
}) {
  final key = '$label|${fill.toARGB32()}|${ring.toARGB32()}|${text.toARGB32()}|$size|'
      '${alertRing?.toARGB32()}|$pixelRatio';
  return _pinCache.putIfAbsent(key, () async {
    final outer = alertRing == null ? size : size + 8;
    final px = outer * pixelRatio;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, px, px));
    canvas.scale(pixelRatio);
    final centre = Offset(outer / 2, outer / 2);
    if (alertRing != null) {
      canvas.drawCircle(centre, outer / 2, Paint()..color = alertRing);
    }
    canvas.drawCircle(centre, size / 2, Paint()..color = ring);
    canvas.drawCircle(centre, size / 2 - 2, Paint()..color = fill);
    if (label.isNotEmpty) {
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: text,
            fontFamily: 'DMSans',
            fontSize: label.length > 2 ? size * 0.3 : size * 0.38,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, centre - Offset(tp.width / 2, tp.height / 2));
    }
    final img = await recorder.endRecording().toImage(px.ceil(), px.ceil());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.bytes(data!.buffer.asUint8List(),
        imagePixelRatio: pixelRatio);
  });
}

/// The initials pin for [m] in the app's colours.
Future<BitmapDescriptor> livePinFor(BuildContext context, LiveMapMarker m,
        {bool compact = false}) =>
    liveInitialsPin(m,
        c: context.c,
        pixelRatio: MediaQuery.devicePixelRatioOf(context),
        compact: compact);

/// [m]'s initials (or "You") on their colour; a small unlabeled dot when
/// [compact].
Future<BitmapDescriptor> liveInitialsPin(LiveMapMarker m,
    {required FlettraColors c, required double pixelRatio, bool compact = false}) {
  return livePin(
    label: compact ? '' : m.label,
    fill: m.color,
    ring: c.surfaceRaised,
    text: m.isMe ? c.onBrand : c.onInk,
    size: compact ? 16 : (m.isMe ? 30 : 26),
    alertRing: m.alert ? c.warnWash : null,
    pixelRatio: pixelRatio,
  );
}

/// The look of [m]'s photo pin, or null when there is no photo to show:
/// none set, or the compact window, which keeps its small dots.
LivePhotoPinSpec? livePhotoSpecFor(LiveMapMarker m,
    {required FlettraColors c, required double pixelRatio, bool compact = false}) {
  final url = m.photoUrl;
  if (compact || url == null || url.isEmpty) return null;
  return LivePhotoPinSpec(
    url: url,
    // A touch larger than the initials, so a face can be made out.
    size: m.isMe ? 40 : 36,
    ring: m.color,
    alertRing: m.alert ? c.warnWash : null,
    pixelRatio: pixelRatio,
  );
}

/// Riders' pins for one map. Every pin shows at once with initials; a rider
/// with a photo gets it in place of them once it has loaded, and [onPhoto]
/// then asks the map to build its pins again. Only the bitmap changes: where
/// a pin is drawn is the glider's, so a glide carries on untouched. A photo
/// that is slow or fails leaves the initials.
class LiveRiderPins {
  LiveRiderPins({required this.onPhoto});

  final VoidCallback onPhoto;

  /// Photo pins asked for and not back yet, so each is waited on once.
  final Set<String> _waiting = {};
  bool _disposed = false;

  /// The pin to draw for [m] now.
  Future<BitmapDescriptor> pinFor(LiveMapMarker m,
      {required FlettraColors c, required double pixelRatio, bool compact = false}) {
    final spec =
        livePhotoSpecFor(m, c: c, pixelRatio: pixelRatio, compact: compact);
    if (spec != null) {
      final ready = LivePhotoPins.ready(spec);
      if (ready != null) return Future.value(ready);
      if (!LivePhotoPins.failedRecently(spec.url) && _waiting.add(spec.key)) {
        unawaited(LivePhotoPins.load(spec).then((pin) {
          _waiting.remove(spec.key);
          if (pin != null && !_disposed) onPhoto();
        }));
      }
    }
    return liveInitialsPin(m, c: c, pixelRatio: pixelRatio, compact: compact);
  }

  void dispose() => _disposed = true;
}

// ── The still map ────────────────────────────────────────────────────────────

/// The camera that shows all of [pts] in a map [size] logical pixels big,
/// with [padding] round the edge. Null with nothing to show. Worked out
/// before the map exists, so its very first frame is already the ride rather
/// than the middle of the country.
CameraPosition? liveCameraFor(List<LivePoint> pts, Size size, {double padding = 16}) {
  if (pts.isEmpty) return null;
  var minLat = 90.0, maxLat = -90.0, minLng = 180.0, maxLng = -180.0;
  for (final p in pts) {
    minLat = math.min(minLat, p.lat);
    maxLat = math.max(maxLat, p.lat);
    minLng = math.min(minLng, p.lng);
    maxLng = math.max(maxLng, p.lng);
  }
  double mercY(double lat) {
    final s = math.sin(lat * math.pi / 180).clamp(-0.9999, 0.9999);
    return math.log((1 + s) / (1 - s)) / 2;
  }

  final centreY = (mercY(minLat) + mercY(maxLat)) / 2;
  final centreLat = (2 * math.atan(math.exp(centreY)) - math.pi / 2) * 180 / math.pi;
  final target = LatLng(centreLat, (minLng + maxLng) / 2);
  final w = math.max(1.0, size.width - 2 * padding);
  final h = math.max(1.0, size.height - 2 * padding);
  final lngSpan = maxLng - minLng;
  final ySpan = mercY(maxLat) - mercY(minLat);
  double log2(num x) => math.log(x) / math.ln2;
  final zLng = lngSpan <= 0 ? 21.0 : log2(w * 360 / (256 * lngSpan));
  final zLat = ySpan <= 0 ? 21.0 : log2(h * 2 * math.pi / (256 * ySpan));
  final zoom = math.min(zLng, zLat).clamp(2.0, 13.0);
  return CameraPosition(target: target, zoom: zoom.toDouble());
}

/// A Google map that cannot be panned: it frames the route and the riders
/// and redraws as they move. Taps go to whatever is under it.
class LiveStillMap extends StatefulWidget {
  const LiveStillMap({super.key, required this.data});

  final LiveMapData data;

  @override
  State<LiveStillMap> createState() => _LiveStillMapState();
}

class _LiveStillMapState extends State<LiveStillMap>
    with SingleTickerProviderStateMixin {
  GoogleMapController? _map;

  /// Each rider and their pin bitmap; where the pin is drawn comes from
  /// [_glider], so a new fix moves it without drawing a new bitmap.
  List<(LiveMapMarker, BitmapDescriptor)> _pins = const [];
  late final PinGlider _glider = PinGlider(vsync: this);
  late final LiveRiderPins _riderPins = LiveRiderPins(onPhoto: () {
    if (mounted) _buildMarkers();
  });
  int _markerGen = 0;
  String _framed = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _buildMarkers();
  }

  @override
  void didUpdateWidget(LiveStillMap old) {
    super.didUpdateWidget(old);
    _buildMarkers();
    _frame();
  }

  @override
  void dispose() {
    _riderPins.dispose();
    _glider.dispose();
    _map?.dispose();
    super.dispose();
  }

  Future<void> _buildMarkers() async {
    final gen = ++_markerGen;
    final data = widget.data;
    _glider.retarget(
      {for (final m in data.markers) m.id: (lat: m.lat, lng: m.lng)},
      // Android draws these small maps in lite mode, a still image redrawn
      // whole on every change: there the pins move straight to each fix.
      reduced: prefersReducedMotion(context) || _lite,
    );
    final c = context.c;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final out = <(LiveMapMarker, BitmapDescriptor)>[];
    for (final m in data.markers) {
      final icon = await _riderPins.pinFor(m,
          c: c, pixelRatio: ratio, compact: data.compact);
      if (!mounted || gen != _markerGen) return;
      out.add((m, icon));
    }
    if (mounted && gen == _markerGen) setState(() => _pins = out);
  }

  static bool get _lite => defaultTargetPlatform == TargetPlatform.android;

  /// The pins where they are drawn this frame.
  Set<Marker> _markersNow() => {
        for (final (m, icon) in _pins)
          Marker(
            markerId: MarkerId(m.id),
            position: () {
              final p = _glider.positionOf(m.id, (lat: m.lat, lng: m.lng));
              return LatLng(p.lat, p.lng);
            }(),
            icon: icon,
            anchor: const Offset(0.5, 0.5),
            zIndexInt: m.isMe ? 9 : (m.alert ? 8 : 1),
            consumeTapEvents: true,
          ),
      };

  /// Fits the route and the riders, again only when that set has grown or
  /// moved noticeably, so the map is not jumping at every fix.
  void _frame() {
    final map = _map;
    if (map == null) return;
    final pts = _pointsOf(widget.data);
    if (pts.isEmpty) return;
    var minLat = 90.0, maxLat = -90.0, minLng = 180.0, maxLng = -180.0;
    for (final p in pts) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lng < minLng) minLng = p.lng;
      if (p.lng > maxLng) maxLng = p.lng;
    }
    final key = [minLat, maxLat, minLng, maxLng]
        .map((v) => v.toStringAsFixed(2))
        .join(',');
    if (key == _framed) return;
    _framed = key;
    if (maxLat - minLat < 0.01 && maxLng - minLng < 0.01) {
      map.moveCamera(CameraUpdate.newLatLngZoom(LatLng(minLat, minLng), 13));
      return;
    }
    map.moveCamera(CameraUpdate.newLatLngBounds(
      LatLngBounds(
          southwest: LatLng(minLat, minLng), northeast: LatLng(maxLat, maxLng)),
      widget.data.compact ? 16 : 28,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final data = widget.data;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(builder: (context, box) {
      final size = box.biggest.isFinite ? box.biggest : const Size(160, 160);
      final camera = liveCameraFor(_pointsOf(data), size,
              padding: data.compact ? 16 : 28) ??
          // Nothing at all to show yet: the country, until there is.
          const CameraPosition(target: LatLng(20.5937, 78.9629), zoom: 4);
      return _googleMap(context, c, data, dark, camera);
    });
  }

  /// The route, the riders and the end: what the camera must take in.
  static List<LivePoint> _pointsOf(LiveMapData data) => [
        ...data.route,
        for (final m in data.markers) (lat: m.lat, lng: m.lng),
        if (data.end != null) data.end!,
      ];

  Widget _googleMap(BuildContext context, FlettraColors c, LiveMapData data, bool dark,
      CameraPosition camera) {
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: _glider,
        builder: (context, _) => GoogleMap(
          initialCameraPosition: camera,
          onMapCreated: (ctrl) {
            _map = ctrl;
            _framed = '';
            // Frame once the platform view has a size.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _frame();
            });
          },
          liteModeEnabled: _lite,
          zoomGesturesEnabled: false,
          scrollGesturesEnabled: false,
          rotateGesturesEnabled: false,
          tiltGesturesEnabled: false,
          zoomControlsEnabled: false,
          mapToolbarEnabled: false,
          compassEnabled: false,
          myLocationEnabled: false,
          myLocationButtonEnabled: false,
          buildingsEnabled: false,
          trafficEnabled: false,
          markers: _markersNow(),
          polylines: {
            if (data.route.length >= 2)
              Polyline(
                polylineId: const PolylineId('route'),
                points: [for (final p in data.route) LatLng(p.lat, p.lng)],
                color: c.route,
                width: data.compact ? 3 : 4,
              ),
          },
          circles: {
            if (data.end != null)
              Circle(
                circleId: const CircleId('end'),
                center: LatLng(data.end!.lat, data.end!.lng),
                radius: 400,
                fillColor: c.ink,
                strokeColor: c.surfaceRaised,
                strokeWidth: 2,
              ),
          },
          style: dark ? liveDarkMapStyle : null,
        ),
      ),
    );
  }
}
