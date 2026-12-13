import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Turns a photo URL into a decoded image about [sizePx] physical pixels
/// across, or fails. Replaceable, so tests can hand in an image or a failure.
typedef LivePhotoLoader = Future<ui.Image> Function(String url, int sizePx);

/// One rider's photo pin: their picture in a circle, ringed in their colour.
@immutable
class LivePhotoPinSpec {
  const LivePhotoPinSpec({
    required this.url,
    required this.size,
    required this.ring,
    required this.pixelRatio,
    this.alertRing,
  });

  /// Already resolved, as `Avatar.resolveUrl` gives it.
  final String url;

  /// The ringed circle's diameter in logical pixels.
  final double size;
  final Color ring;
  final double pixelRatio;

  /// An outer ring for SOS or lagging.
  final Color? alertRing;

  /// The photo's diameter in physical pixels, what the loader is asked for.
  int get photoPx => (size * pixelRatio).ceil();

  String get key => '$url|$size|${ring.toARGB32()}|${alertRing?.toARGB32()}|$pixelRatio';
}

/// Rider photo pins for the live maps, drawn once per look and kept.
///
/// A pin is never waited on: the maps draw initials at once and ask here
/// with [ready]; [load] fetches in the background, and a photo that is slow
/// or fails just leaves the initials in place.
class LivePhotoPins {
  LivePhotoPins._();

  /// How photos are fetched: through the app's image cache by default.
  static LivePhotoLoader loader = loadNetworkPhoto;

  /// How long a photo that failed is left alone before it is tried again.
  static Duration retryAfter = const Duration(minutes: 5);

  static final Map<String, BitmapDescriptor> _ready = {};
  static final Map<String, Future<BitmapDescriptor?>> _loading = {};
  static final Map<String, DateTime> _failedAt = {};

  /// The finished pin for [spec], or null while it is not there yet.
  static BitmapDescriptor? ready(LivePhotoPinSpec spec) => _ready[spec.key];

  /// True when [url] failed a moment ago: not worth asking again yet.
  static bool failedRecently(String url) {
    final at = _failedAt[url];
    return at != null && DateTime.now().difference(at) < retryAfter;
  }

  /// The pin for [spec] once its photo has loaded, or null if it could not
  /// be had. One fetch per look, however often it is asked for.
  static Future<BitmapDescriptor?> load(LivePhotoPinSpec spec) {
    final done = _ready[spec.key];
    if (done != null) return Future.value(done);
    final pending = _loading[spec.key];
    if (pending != null) return pending;
    final fetch = _fetch(spec);
    _loading[spec.key] = fetch;
    // _fetch never throws, so neither does this.
    unawaited(fetch.whenComplete(() => _loading.remove(spec.key)));
    return fetch;
  }

  static Future<BitmapDescriptor?> _fetch(LivePhotoPinSpec spec) async {
    ui.Image? img;
    try {
      img = await loader(spec.url, spec.photoPx);
      final pin = await drawLivePhotoPin(img, spec);
      _ready[spec.key] = pin;
      _failedAt.remove(spec.url);
      return pin;
    } catch (_) {
      _failedAt[spec.url] = DateTime.now();
      return null;
    } finally {
      img?.dispose();
    }
  }

  @visibleForTesting
  static void debugClear() {
    _ready.clear();
    _loading.clear();
    _failedAt.clear();
  }
}

/// [img] cropped to a circle inside a ring of [LivePhotoPinSpec.ring], with
/// the alert ring round it when there is one: the same footprint as the
/// initials pin of that size, drawn at the screen's pixel ratio.
Future<BitmapDescriptor> drawLivePhotoPin(ui.Image img, LivePhotoPinSpec spec) async {
  final size = spec.size;
  final outer = spec.alertRing == null ? size : size + 8;
  final px = outer * spec.pixelRatio;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, px, px));
  canvas.scale(spec.pixelRatio);
  final centre = Offset(outer / 2, outer / 2);
  if (spec.alertRing != null) {
    canvas.drawCircle(centre, outer / 2, Paint()..color = spec.alertRing!);
  }
  canvas.drawCircle(centre, size / 2, Paint()..color = spec.ring);
  final photo = Rect.fromCircle(center: centre, radius: size / 2 - 2.5);
  // Cover: the middle square of the photo, so a face is not squashed.
  final side = math.min(img.width, img.height).toDouble();
  final src = Rect.fromLTWH(
      (img.width - side) / 2, (img.height - side) / 2, side, side);
  canvas.save();
  canvas.clipPath(Path()..addOval(photo));
  canvas.drawImageRect(
    img,
    src,
    photo,
    Paint()
      ..isAntiAlias = true
      ..filterQuality = FilterQuality.medium,
  );
  canvas.restore();
  final out = await recorder.endRecording().toImage(px.ceil(), px.ceil());
  final data = await out.toByteData(format: ui.ImageByteFormat.png);
  out.dispose();
  return BitmapDescriptor.bytes(data!.buffer.asUint8List(),
      imagePixelRatio: spec.pixelRatio);
}

/// The default [LivePhotoLoader]: the photo through the app's disk and memory
/// image cache, decoded no bigger than the pin needs.
Future<ui.Image> loadNetworkPhoto(String url, int sizePx) {
  // Fit inside twice the pin's size: the shorter side of most photos still
  // covers the circle, without holding a full-size picture for a 40 pt dot.
  final provider = ResizeImage(
    CachedNetworkImageProvider(url),
    width: sizePx * 2,
    height: sizePx * 2,
    policy: ResizeImagePolicy.fit,
  );
  final stream = provider.resolve(ImageConfiguration.empty);
  final done = Completer<ui.Image>();
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      stream.removeListener(listener);
      if (!done.isCompleted) done.complete(info.image.clone());
      info.dispose();
    },
    onError: (Object e, StackTrace? st) {
      stream.removeListener(listener);
      if (!done.isCompleted) done.completeError(e, st);
    },
  );
  stream.addListener(listener);
  return done.future.timeout(const Duration(seconds: 20), onTimeout: () {
    stream.removeListener(listener);
    throw TimeoutException('Photo took too long', const Duration(seconds: 20));
  });
}
