import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../theme/app_spacing.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/road_hazard.dart';

/// Road hazards on the live maps: what each kind looks like, the round
/// markers, and the gentle way they come and go.

/// The icon for [kind], in the report sheet and on a report's card.
IconData hazardIcon(HazardKind kind) => switch (kind) {
      HazardKind.pothole => Icons.texture_rounded,
      HazardKind.landslide => Icons.landslide_rounded,
      HazardKind.roadClosed => Icons.remove_road_rounded,
      HazardKind.waterlogging => Icons.flood_rounded,
      HazardKind.accident => Icons.car_crash_rounded,
      HazardKind.animals => Icons.pets_rounded,
      HazardKind.other => Icons.warning_amber_rounded,
    };

/// The colour a hazard is drawn in: red for a closed road, amber for the
/// rest. `wash` is the soft fill behind an icon in that colour.
({Color fill, Color wash}) hazardColors(FlettraColors c, {required bool closed}) =>
    closed ? (fill: c.bad, wash: c.badWash) : (fill: c.warn, wash: c.warnWash);

/// Marker bitmaps by look: one bitmap however many hazards are on the map.
final Map<String, Future<BitmapDescriptor>> _hazardPinCache = {};

@visibleForTesting
int get hazardPinCacheSize => _hazardPinCache.length;

@visibleForTesting
void debugClearHazardPins() => _hazardPinCache.clear();

/// A round hazard marker: amber with a warning triangle, or red with a bar
/// for a closed road, with a light ring so it reads on any map. [selected],
/// the one whose card is open, is drawn larger. Drawn at [pixelRatio] so it
/// is crisp, at the same on-screen size on every phone.
Future<BitmapDescriptor> hazardPin(
  FlettraColors c, {
  required bool closed,
  bool selected = false,
  double pixelRatio = 2,
}) {
  final colors = hazardColors(c, closed: closed);
  final fill = colors.fill;
  final ring = c.surfaceRaised;
  final on = c.onInk;
  final key =
      '$closed|$selected|$pixelRatio|${fill.toARGB32()}|${ring.toARGB32()}|${on.toARGB32()}';
  return _hazardPinCache.putIfAbsent(key, () async {
    final d = selected ? 44.0 : 36.0; // the disc, ring included
    const pad = 4.0; // room for the shadow
    final size = d + pad * 2;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
        recorder, Rect.fromLTWH(0, 0, size * pixelRatio, size * pixelRatio));
    canvas.scale(pixelRatio);
    final centre = Offset(size / 2, size / 2);

    canvas.drawCircle(
      centre.translate(0, 1.5),
      d / 2,
      Paint()
        ..color = const Color(0x40000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(centre, d / 2, Paint()..color = ring);
    canvas.drawCircle(centre, d / 2 - 2.5, Paint()..color = fill);

    if (closed) {
      // The bar of a "no entry" sign.
      final w = d * 0.46, h = d * 0.15;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(center: centre, width: w, height: h),
            Radius.circular(h / 2)),
        Paint()..color = on,
      );
    } else {
      const icon = Icons.warning_rounded;
      final tp = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            color: on,
            fontSize: d * 0.56,
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      // The triangle's weight sits low in its box: lift it a touch.
      tp.paint(canvas, centre - Offset(tp.width / 2, tp.height / 2 + d * 0.03));
    }

    final img = await recorder
        .endRecording()
        .toImage((size * pixelRatio).ceil(), (size * pixelRatio).ceil());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return BitmapDescriptor.bytes(data!.buffer.asUint8List(),
        imagePixelRatio: pixelRatio);
  });
}

/// Hazard markers are drawn above every rider's avatar (your own is the
/// highest of those, at 99), and the open one above the rest.
const int hazardMarkerZ = 120;
const int hazardMarkerSelectedZ = 130;

/// How far, in screen points, a hazard's marker moves off your own avatar.
const double hazardNudge = 24;

/// Where a hazard marker's bitmap is pinned to the map: its middle on the
/// spot, as a rule. A report that would sit under your own avatar at this
/// [zoom] (yours from where you stand, most often) moves [hazardNudge]
/// points up and to the right of it instead, like a badge on the avatar, so
/// both can be seen and tapped. Zoom in and it settles back on its spot.
Offset hazardPinAnchor({
  required double lat,
  required double lng,
  required ({double lat, double lng})? me,
  required double zoom,
  bool selected = false,
}) {
  const centre = Offset(0.5, 0.5);
  if (me == null) return centre;
  // Metres per screen point at this zoom and latitude (Web Mercator).
  final perPoint =
      156543.03392 * math.cos(lat * math.pi / 180) / math.pow(2, zoom);
  final dy = (lat - me.lat) * 111320;
  final dx = (lng - me.lng) * 111320 * math.cos(lat * math.pi / 180);
  final apart = math.sqrt(dx * dx + dy * dy) / perPoint;
  // Your avatar's radius plus the hazard's: 20 + 18.
  if (apart >= 38) return centre;
  final size = (selected ? 44.0 : 36.0) + 8; // the bitmap, shadow room too
  return Offset(0.5 - hazardNudge / size, 0.5 + hazardNudge / size);
}

/// The four marker bitmaps a map needs, drawn once per theme.
class HazardPinSet {
  const HazardPinSet._(this._hazard, this._hazardSelected, this._closed,
      this._closedSelected);

  final BitmapDescriptor _hazard;
  final BitmapDescriptor _hazardSelected;
  final BitmapDescriptor _closed;
  final BitmapDescriptor _closedSelected;

  static Future<HazardPinSet> load(FlettraColors c, {double pixelRatio = 2}) async {
    final pins = await Future.wait([
      hazardPin(c, closed: false, pixelRatio: pixelRatio),
      hazardPin(c, closed: false, selected: true, pixelRatio: pixelRatio),
      hazardPin(c, closed: true, pixelRatio: pixelRatio),
      hazardPin(c, closed: true, selected: true, pixelRatio: pixelRatio),
    ]);
    return HazardPinSet._(pins[0], pins[1], pins[2], pins[3]);
  }

  BitmapDescriptor of(RoadHazard hazard, {bool selected = false}) => hazard.closesRoad
      ? (selected ? _closedSelected : _closed)
      : (selected ? _hazardSelected : _hazard);
}

/// The pin a report's spot is placed with: it stands still while the map
/// moves under it, its foot on the middle of the space it is given.
class HazardCentrePin extends StatelessWidget {
  const HazardCentrePin({super.key});

  static const double _head = 40;
  static const double _stem = 14;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Transform.translate(
      // The foot of the stem, not the middle of the pin, marks the spot.
      offset: const Offset(0, -(_head + _stem) / 2),
      child: Column(
        key: const Key('hazard-centre-pin'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: _head,
            height: _head,
            decoration: BoxDecoration(
              color: c.warn,
              shape: BoxShape.circle,
              border: Border.all(color: c.surfaceRaised, width: 2.5),
              boxShadow: [
                BoxShadow(
                    color: c.scrim.withValues(alpha: 0.28),
                    blurRadius: 10,
                    offset: const Offset(0, 3)),
              ],
            ),
            child: Icon(Icons.warning_rounded, size: 20, color: c.onInk),
          ),
          Container(
            width: 3,
            height: _stem,
            decoration: BoxDecoration(
              color: c.ink,
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(2)),
            ),
          ),
        ],
      ),
    );
  }
}

class _Fade {
  _Fade(this.hazard, this.t, this.target);

  RoadHazard hazard;

  /// 0 (not drawn) to 1 (fully drawn).
  double t;
  double target;
}

/// Hazard markers that fade in when reported and fade out when cleared,
/// instead of blinking on and off.
///
/// [sync] takes the hazards the map should show now; [drawn] is what to draw
/// this frame, the ones on their way out included, each with how solid it
/// is. One ticker serves every marker and stops as soon as nothing is
/// fading. With reduced motion everything snaps.
class HazardPinFader extends ChangeNotifier {
  HazardPinFader({required TickerProvider vsync, this.duration = AppDuration.slow}) {
    _ticker = vsync.createTicker(_onTick);
  }

  final Duration duration;
  late final Ticker _ticker;
  final Map<String, _Fade> _fades = {};
  Duration _last = Duration.zero;

  /// True while a marker is fading. For tests.
  @visibleForTesting
  bool get fading => _ticker.isActive;

  void sync(Iterable<RoadHazard> shown, {bool reduced = false}) {
    final ids = <String>{};
    for (final h in shown) {
      ids.add(h.id);
      final f = _fades[h.id];
      if (f == null) {
        _fades[h.id] = _Fade(h, reduced ? 1 : 0, 1);
      } else {
        f
          ..hazard = h
          ..target = 1;
        if (reduced) f.t = 1;
      }
    }
    for (final f in _fades.values) {
      if (ids.contains(f.hazard.id)) continue;
      f.target = 0;
      if (reduced) f.t = 0;
    }
    _fades.removeWhere((_, f) => f.target == 0 && f.t <= 0);
    final moving = _fades.values.any((f) => f.t != f.target);
    if (moving && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!moving && _ticker.isActive) {
      _ticker.stop();
    }
    notifyListeners();
  }

  void _onTick(Duration elapsed) {
    final step = (elapsed - _last).inMicroseconds / duration.inMicroseconds;
    _last = elapsed;
    var moving = false;
    for (final f in _fades.values) {
      if (f.t < f.target) {
        f.t = (f.t + step).clamp(0.0, 1.0);
      } else if (f.t > f.target) {
        f.t = (f.t - step).clamp(0.0, 1.0);
      }
      if (f.t != f.target) moving = true;
    }
    _fades.removeWhere((_, f) => f.target == 0 && f.t <= 0);
    if (!moving) _ticker.stop();
    notifyListeners();
  }

  /// What to draw now. `leaving` ones are on their way out: drawn, not
  /// tappable.
  List<({RoadHazard hazard, double alpha, bool leaving})> get drawn => [
        for (final f in _fades.values)
          (
            hazard: f.hazard,
            alpha: Curves.easeOut.transform(f.t.clamp(0.0, 1.0)),
            leaving: f.target == 0,
          ),
      ];

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}
