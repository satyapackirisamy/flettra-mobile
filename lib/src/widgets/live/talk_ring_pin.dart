import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/ride_talk_models.dart';
import '../ride_talk/talking_ring.dart';
import 'film_map.dart';
import 'live_map_view.dart';

/// The talking ring on the live map.
///
/// A rider's pin there is a Google Maps marker: a bitmap, not a widget. So
/// the ring is a second marker under the pin, at the same place, and the tag
/// a third above it. The pin's own bitmap is never drawn again for this.
///
/// The halo's beat is [talkRingFrames] small bitmaps, drawn once per look and
/// kept; while someone talks, [TalkRingPulse] steps through them and only
/// that one marker's picture changes. No bitmap is made per frame, and the
/// ring goes wherever the pin goes because the map draws both at one point.

/// How many pictures one beat of the halo is cut into.
const int talkRingFrames = 20;

/// The colours and size of one rider's ring on the map.
@immutable
class TalkRingPinSpec {
  const TalkRingPinSpec({
    required this.pin,
    required this.ring,
    required this.ground,
    required this.pixelRatio,
  });

  /// The diameter of the pin the ring goes round, alert ring included.
  final double pin;

  /// The ring and its halo: the lime, as a fill.
  final Color ring;

  /// The gap between pin and ring: the map's ground colour.
  final Color ground;
  final double pixelRatio;

  /// The ring's outer radius.
  double get outer => pin / 2 + TalkRingLook.gap + TalkRingLook.width;

  /// The side of the square every frame is drawn in: the halo at its widest.
  double get box => (outer * 2 * TalkRingLook.reach).ceilToDouble() + 2;

  String get key =>
      '$pin|${ring.toARGB32()}|${ground.toARGB32()}|$pixelRatio';
}

/// The ring for [m]'s pin as the map draws that pin now. [c] is the app's
/// palette; with [film], the dark map's own colours are used instead, as
/// for the pins.
TalkRingPinSpec talkRingSpecFor(LiveMapMarker m,
    {required FlettraColors c, required double pixelRatio, bool film = false}) {
  return TalkRingPinSpec(
    pin: livePinDiameter(m, c: c, pixelRatio: pixelRatio, film: film),
    ring: (film ? filmMapColors : c).highlight,
    // What the pins themselves are edged with on each map.
    ground: film ? filmMapGround : c.surfaceRaised,
    pixelRatio: pixelRatio,
  );
}

/// The tag for [label] above a pin ringed with [spec]: ink with on-ink
/// words, in the palette of the map it is drawn on.
Future<TalkTagPin> talkTagFor(String label, TalkRingPinSpec spec,
    {required FlettraColors c, bool film = false}) {
  final on = film ? filmMapColors : c;
  return talkTagPin(
    label: label,
    fill: on.ink,
    text: on.onInk,
    edge: spec.ground,
    lift: spec.outer + AppSpacing.xxs,
    pixelRatio: spec.pixelRatio,
  );
}

/// One rider's ring on the map, ready to draw: the pin it goes round, the
/// ring's pictures (one for a steady ring, [talkRingFrames] for the beat),
/// and the tag, which this rider's own pin does not get.
@immutable
class TalkRingPin {
  const TalkRingPin({required this.marker, required this.frames, this.tag});

  final LiveMapMarker marker;
  final List<BitmapDescriptor> frames;
  final TalkTagPin? tag;
}

/// The riders among [pins] who wear the ring, by [air]: nobody else's pin is
/// touched.
List<LiveMapMarker> talkRingRiders(Iterable<LiveMapMarker> pins, TalkOnAir air) =>
    [for (final m in pins) if (air.rings(m.id)) m];

/// Everything the rings for [pins] are drawn from, as one string: the same
/// string means the same pictures. Empty when nobody is on air.
String talkRingKey(
  Iterable<LiveMapMarker> pins,
  TalkOnAir air, {
  required FlettraColors c,
  required double pixelRatio,
  required bool film,
  required bool beat,
}) {
  final riders = talkRingRiders(pins, air);
  if (riders.isEmpty) return '';
  final on = film ? filmMapColors : c;
  return [
    for (final m in riders)
      '${m.id}:${talkRingSpecFor(m, c: c, pixelRatio: pixelRatio, film: film).key}:'
          '${air.tagFor(m.id)}',
    on.ink.toARGB32(),
    on.onInk.toARGB32(),
    beat,
  ].join('|');
}

/// The rings for the riders among [pins] who are on air. With [beat] each
/// has every frame of the halo; without, the ring alone, which is quick to
/// make and is what reduced motion shows.
Future<List<TalkRingPin>> loadTalkRingPins(
  Iterable<LiveMapMarker> pins,
  TalkOnAir air, {
  required FlettraColors c,
  required double pixelRatio,
  required bool film,
  required bool beat,
}) async {
  final out = <TalkRingPin>[];
  for (final m in talkRingRiders(pins, air)) {
    final spec = talkRingSpecFor(m, c: c, pixelRatio: pixelRatio, film: film);
    final words = air.tagFor(m.id);
    out.add(TalkRingPin(
      marker: m,
      frames: beat ? await talkRingBeat(spec) : [await talkRingFrame(spec, 0)],
      tag: words == null ? null : await talkTagFor(words, spec, c: c, film: film),
    ));
  }
  return out;
}

/// The markers for [pins] with the halo at [frame]: under each pin its ring,
/// and above it the tag. [at] is where the pin itself is drawn now, so ring
/// and tag glide with it. A tap on either is a tap on the rider.
Set<Marker> talkRingMarkers(
  Iterable<TalkRingPin> pins, {
  required int frame,
  required LatLng Function(LiveMapMarker marker) at,
}) =>
    {
      for (final p in pins) ...[
        Marker(
          markerId: MarkerId('talk-ring-${p.marker.id}'),
          position: at(p.marker),
          icon: p.frames[frame % p.frames.length],
          anchor: const Offset(0.5, 0.5),
          // Under every rider's pin.
          zIndexInt: 0,
          onTap: p.marker.onTap,
        ),
        if (p.tag != null)
          Marker(
            markerId: MarkerId('talk-tag-${p.marker.id}'),
            position: at(p.marker),
            icon: p.tag!.icon,
            anchor: p.tag!.anchor,
            // Over every rider's pin, mine included.
            zIndexInt: 100,
            onTap: p.marker.onTap,
          ),
      ],
    };

final Map<String, Future<BitmapDescriptor>> _frameCache = {};
final Map<String, Future<TalkTagPin>> _tagCache = {};

@visibleForTesting
int get talkRingCacheSize => _frameCache.length;

@visibleForTesting
void debugClearTalkRingPins() {
  _frameCache.clear();
  _tagCache.clear();
}

/// What frame [frame] of the beat shows: the halo's radius and how solid it
/// is. Frame 0 is the ring alone, which is also the steady ring of reduced
/// motion.
({double radius, double alpha}) talkRingFrameLook(TalkRingPinSpec spec, int frame) {
  final h = TalkRingLook.haloAt(frame / talkRingFrames);
  return (radius: spec.outer * h.scale, alpha: frame == 0 ? 0 : h.alpha);
}

/// Draws the ring for [spec] with its halo at [frame] of the beat.
///
/// Everything is drawn outside the pin's own circle, so whichever of the two
/// markers the map puts on top, nothing covers the rider's face.
void paintTalkRing(Canvas canvas, TalkRingPinSpec spec, int frame) {
  final centre = Offset(spec.box / 2, spec.box / 2);
  RRect circle(double radius) => RRect.fromRectAndRadius(
      Rect.fromCircle(center: centre, radius: radius), Radius.circular(radius));
  final look = talkRingFrameLook(spec, frame);
  final inner = spec.pin / 2 + TalkRingLook.gap;
  // Each band starts a point under the one drawn after it, so no soft seam
  // of map shows where two edges meet: halo, then ring, then gap. The gap
  // is tucked a point under the pin's own edge for the same reason.
  if (look.alpha > 0 && look.radius > spec.outer) {
    canvas.drawDRRect(circle(look.radius), circle(spec.outer - 1),
        Paint()..color = spec.ring.withValues(alpha: look.alpha));
  }
  canvas.drawDRRect(
      circle(spec.outer), circle(inner - 1), Paint()..color = spec.ring);
  canvas.drawDRRect(
      circle(inner), circle(spec.pin / 2 - 1), Paint()..color = spec.ground);
}

/// Frame [frame] of the ring for [spec], as a marker's picture. Drawn once
/// and kept.
Future<BitmapDescriptor> talkRingFrame(TalkRingPinSpec spec, int frame) {
  final key = '${spec.key}|$frame';
  return _frameCache.putIfAbsent(key, () async {
    final px = spec.box * spec.pixelRatio;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, px, px));
    canvas.scale(spec.pixelRatio);
    paintTalkRing(canvas, spec, frame);
    final img = await recorder.endRecording().toImage(px.ceil(), px.ceil());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return BitmapDescriptor.bytes(data!.buffer.asUint8List(),
        imagePixelRatio: spec.pixelRatio);
  });
}

/// Every frame of the beat for [spec], in order. One after another, so the
/// first time a ring is needed does not ask for twenty pictures at once.
Future<List<BitmapDescriptor>> talkRingBeat(TalkRingPinSpec spec) async {
  final out = <BitmapDescriptor>[];
  for (var i = 0; i < talkRingFrames; i++) {
    out.add(await talkRingFrame(spec, i));
  }
  return out;
}

/// The tag above a talking rider's pin, and where the pin's middle is in its
/// bitmap, for `Marker.anchor`.
class TalkTagPin {
  const TalkTagPin(this.icon, this.anchor, this.size);

  final BitmapDescriptor icon;
  final Offset anchor;

  /// The bitmap's size in logical pixels: the pill, and the clear room under
  /// it that lifts it above the pin.
  final Size size;
}

/// The longest a name on the tag is drawn before it is cut with an ellipsis.
const double talkTagMaxWidth = 168;

/// The tag's height.
const double talkTagHeight = 22;

/// "[label]" ("Kabir is talking") in a small pill of [fill] with [text] on
/// it, to sit [lift] above the middle of a pin. [edge] is a hairline round
/// it in the map's ground colour, so it parts from whatever is under it.
/// Drawn once per look and kept.
Future<TalkTagPin> talkTagPin({
  required String label,
  required Color fill,
  required Color text,
  required Color edge,
  required double lift,
  required double pixelRatio,
}) {
  final key = '$label|${fill.toARGB32()}|${text.toARGB32()}|${edge.toARGB32()}|'
      '$lift|$pixelRatio';
  return _tagCache.putIfAbsent(key, () async {
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: AppTypography.caption.copyWith(color: text),
      ),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: talkTagMaxWidth - 2 * AppSpacing.xs);
    const hair = 1.0;
    final pillWidth = tp.width + 2 * AppSpacing.xs;
    final width = (pillWidth + 2 * hair).ceilToDouble();
    final height = (talkTagHeight + 2 * hair + lift).ceilToDouble();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
        recorder, Rect.fromLTWH(0, 0, width * pixelRatio, height * pixelRatio));
    canvas.scale(pixelRatio);
    final pill = RRect.fromRectAndRadius(
      Rect.fromLTWH((width - pillWidth) / 2, hair, pillWidth, talkTagHeight),
      const Radius.circular(talkTagHeight / 2),
    );
    canvas.drawRRect(pill.inflate(hair), Paint()..color = edge);
    canvas.drawRRect(pill, Paint()..color = fill);
    tp.paint(
        canvas,
        Offset((width - tp.width) / 2,
            hair + (talkTagHeight - tp.height) / 2));
    tp.dispose();

    final img = await recorder
        .endRecording()
        .toImage((width * pixelRatio).ceil(), (height * pixelRatio).ceil());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return TalkTagPin(
      BitmapDescriptor.bytes(data!.buffer.asUint8List(),
          imagePixelRatio: pixelRatio),
      // The bottom middle: the pin's own middle on the map.
      const Offset(0.5, 1),
      Size(width, height),
    );
  });
}

/// Steps the halo through its frames while someone is talking.
///
/// It tells its listeners only when the frame to show changes:
/// [talkRingFrames] times a beat, about fifteen a second, not once per
/// screen frame. Stopped, it rests on frame 0, the ring alone, and no ticker
/// runs.
class TalkRingPulse extends ChangeNotifier {
  TalkRingPulse({required TickerProvider vsync}) {
    _ticker = vsync.createTicker(_onTick);
  }

  late final Ticker _ticker;
  int _frame = 0;

  /// The frame to draw now, 0 to [talkRingFrames] - 1.
  int get frame => _frame;

  bool get running => _ticker.isActive;

  /// Starts the beat, or stops it and goes back to the ring alone.
  void run(bool on) {
    if (on == _ticker.isActive) return;
    if (on) {
      _ticker.start();
      return;
    }
    _ticker.stop();
    if (_frame != 0) {
      _frame = 0;
      notifyListeners();
    }
  }

  /// Which frame shows [elapsed] into the beating.
  static int frameAt(Duration elapsed) {
    final period = TalkRingLook.period.inMicroseconds;
    return (elapsed.inMicroseconds % period) * talkRingFrames ~/ period;
  }

  void _onTick(Duration elapsed) {
    final next = frameAt(elapsed);
    if (next == _frame) return;
    _frame = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}
