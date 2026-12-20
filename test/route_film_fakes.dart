import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flettra_mobile/src/services/route_film_encoder.dart';
import 'package:flettra_mobile/src/utils/polyline.dart';
import 'package:flettra_mobile/src/utils/route_film.dart';

/// An encoder that writes nothing but a small file, and records every call.
class FakeRouteFilmEncoder implements RouteFilmEncoder {
  /// What happened, in order: `start 1080x1920`, `frame 0`, `finish`,
  /// `cancel`.
  final List<String> log = [];

  /// The arguments of each `start`.
  final List<({int width, int height, int fps, int bitrate, String path})>
      starts = [];

  /// Sizes of the frames taken, in bytes.
  final List<int> frames = [];

  /// Throw this from `start`.
  RouteFilmEncoderException? failOnStart;

  /// Throw from `start` only at this width.
  int? unsupportedWidth;

  /// Throw from `appendFrame` for this frame index.
  int? failAtFrame;

  /// Throw from `finish`.
  bool failOnFinish = false;

  /// Leave an empty file behind at `finish`.
  bool finishEmpty = false;

  /// When set, each `appendFrame` waits for this to complete.
  Completer<void>? gate;

  /// Called at the start of each `appendFrame`, before it waits.
  void Function(int index)? onAppend;

  int cancels = 0;
  bool open = false;
  String? _path;

  @override
  Future<void> start({
    required int width,
    required int height,
    required int fps,
    required int bitrate,
    required String path,
  }) async {
    log.add('start ${width}x$height');
    starts.add(
        (width: width, height: height, fps: fps, bitrate: bitrate, path: path));
    final failure = failOnStart;
    if (failure != null) throw failure;
    if (unsupportedWidth == width) {
      throw const RouteFilmEncoderException('unsupported', 'too large');
    }
    open = true;
    _path = path;
    frames.clear();
    // A real encoder has the file on disk from the first frame.
    File(path).writeAsBytesSync(const [0]);
  }

  @override
  Future<void> appendFrame(Uint8List rgba) async {
    final index = frames.length;
    log.add('frame $index');
    onAppend?.call(index);
    if (failAtFrame == index) {
      throw const RouteFilmEncoderException('encoder', 'the encoder stopped');
    }
    final wait = gate;
    if (wait != null) await wait.future;
    frames.add(rgba.length);
    log.add('took $index');
  }

  @override
  Future<String> finish() async {
    log.add('finish');
    if (failOnFinish) {
      throw const RouteFilmEncoderException('encoder', 'could not close');
    }
    open = false;
    final path = _path!;
    File(path).writeAsBytesSync(
        finishEmpty ? const [] : List<int>.filled(64, 7));
    return path;
  }

  @override
  Future<void> cancel() async {
    log.add('cancel');
    cancels++;
    open = false;
    final path = _path;
    if (path != null && File(path).existsSync()) File(path).deleteSync();
  }
}

/// A plain-coloured picture, for standing in for a photo.
Future<ui.Image> solidImage(int width, int height,
    [ui.Color color = const ui.Color(0xFF3A6EA5)]) {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()..color = color);
  return recorder.endRecording().toImage(width, height);
}

/// Bengaluru to Mysuru to Madikeri along the highway, town by town.
const List<RoutePoint> bengaluruToMadikeri = [
  (lat: 12.9716, lng: 77.5946), // Bengaluru
  (lat: 12.9080, lng: 77.4870), // Kengeri
  (lat: 12.7850, lng: 77.3800), // Bidadi
  (lat: 12.7209, lng: 77.2810), // Ramanagara
  (lat: 12.6510, lng: 77.2070), // Channapatna
  (lat: 12.5850, lng: 77.0450), // Maddur
  (lat: 12.5223, lng: 76.8970), // Mandya
  (lat: 12.4230, lng: 76.6930), // Srirangapatna
  (lat: 12.2958, lng: 76.6394), // Mysuru
  (lat: 12.3060, lng: 76.2880), // Hunsur
  (lat: 12.4040, lng: 76.0800), // Periyapatna
  (lat: 12.4540, lng: 75.9650), // Kushalnagar
  (lat: 12.4244, lng: 75.7382), // Madikeri
];

/// A 2 km hop across Indiranagar, Bengaluru.
const List<RoutePoint> cityHop = [
  (lat: 12.9719, lng: 77.6412),
  (lat: 12.9738, lng: 77.6465),
  (lat: 12.9784, lng: 77.6408),
  (lat: 12.9833, lng: 77.6393),
  (lat: 12.9860, lng: 77.6440),
];

/// [towns] with [perLeg] points between each pair, a little off the straight
/// line, the way a decoded road route comes.
List<RoutePoint> dense(List<RoutePoint> towns, {int perLeg = 40}) {
  final out = <RoutePoint>[towns.first];
  for (var i = 1; i < towns.length; i++) {
    final a = towns[i - 1], b = towns[i];
    for (var s = 1; s <= perLeg; s++) {
      final t = s / perLeg;
      final bend = (s.isEven ? 1 : -1) * 0.0004 * (s == perLeg ? 0 : 1);
      out.add((
        lat: a.lat + (b.lat - a.lat) * t + bend,
        lng: a.lng + (b.lng - a.lng) * t - bend,
      ));
    }
  }
  return out;
}

RouteFilmSpec specOf(
  List<RoutePoint> route, {
  String title = 'Coorg coffee run',
  double? distanceKm = 265,
  bool planned = false,
  int riders = 4,
  int photoCount = 0,
  List<RouteFilmStop> stops = const [],
  RouteFilmAspect aspect = RouteFilmAspect.story,
  RouteFilmLength length = RouteFilmLength.short,
}) {
  return RouteFilmSpec(
    title: title,
    dateLine: '14 Dec 2026',
    distanceKm: distanceKm,
    distanceIsPlanned: planned,
    durationLine: '6 h 10 min',
    riders: riders,
    route: route,
    startName: 'Bengaluru',
    endName: 'Madikeri',
    stops: stops,
    photoCount: photoCount,
    aspect: aspect,
    length: length,
  );
}
