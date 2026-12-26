import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../utils/route_film.dart';
import '../widgets/film/route_film_painter.dart';
import 'route_film_encoder.dart';

/// How large the finished film is.
enum RouteFilmQuality {
  /// 1080 pixels wide.
  full(1080),

  /// 720 pixels wide: for a phone too slow, or an encoder too small, for
  /// [full].
  small(720);

  const RouteFilmQuality(this.width);

  final int width;

  /// The frame for [aspect], both sides even as H.264 needs.
  ({int width, int height}) sizeFor(RouteFilmAspect aspect) {
    final height = (width * aspect.height / aspect.width / 2).round() * 2;
    return (width: width, height: height);
  }
}

/// Bits per second for a film of this size: about 10 Mbps at 1080 x 1920,
/// which keeps thin lines and small words clean after Instagram and WhatsApp
/// squeeze the film again.
int routeFilmBitrate(int width, int height) =>
    (width * height * routeFilmFps * 0.16).round();

/// The longest ride title a film's file name keeps.
const int routeFilmFileTitleMax = 60;

/// The file name a film is shared under: "Flettra - Chennai to
/// Pondicherry.mp4". Only letters, digits and a few plain marks are kept,
/// so it is a safe name on every phone; with nothing left it is "Flettra
/// route film.mp4".
String routeFilmFileName(String title) {
  var name = title
      // Emoji joiners and variation selectors first: they count as marks,
      // which the letters below may keep.
      .replaceAll(RegExp(r'[\u200D\uFE00-\uFE0F\u{E0020}-\u{E007F}]',
          unicode: true), '')
      .replaceAll(RegExp(r"[^\p{L}\p{N}\p{M} '&,.()_-]+", unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final runes = name.runes.toList();
  if (runes.length > routeFilmFileTitleMax) {
    name = String.fromCharCodes(runes.take(routeFilmFileTitleMax)).trim();
  }
  // No leading or trailing dots, dashes or commas: a name that starts with
  // a dot is hidden, and one that ends with one confuses the extension.
  name = name.replaceAll(RegExp(r'^[\s.,_-]+|[\s.,_-]+$'), '');
  if (name.isEmpty) return 'Flettra route film.mp4';
  return 'Flettra - $name.mp4';
}

/// How far along the making is.
class RouteFilmProgress {
  const RouteFilmProgress({
    required this.frame,
    required this.frames,
    required this.quality,
    this.secondsLeft,
  });

  /// Frames done.
  final int frame;
  final int frames;
  final RouteFilmQuality quality;

  /// Measured from the frames made so far; null until enough have been.
  final int? secondsLeft;

  double get fraction => frames == 0 ? 0 : (frame / frames).clamp(0.0, 1.0);
  int get percent => (fraction * 100).floor();
}

/// A finished film.
class RouteFilmExport {
  const RouteFilmExport({
    required this.path,
    required this.width,
    required this.height,
    required this.frames,
    required this.elapsed,
    required this.quality,
    required this.steppedDown,
  });

  final String path;
  final int width;
  final int height;
  final int frames;
  final Duration elapsed;
  final RouteFilmQuality quality;

  /// True when the phone was too slow for full size and the film was made
  /// smaller instead.
  final bool steppedDown;
}

/// Why a film was stopped before it was done.
enum RouteFilmStopReason {
  /// The rider tapped Cancel.
  cancelled,

  /// The app left the screen. The phone's encoder and drawing both stop in
  /// the background, so the film cannot go on.
  appPaused,
}

/// Asks a running export to stop. It stops before its next frame.
class RouteFilmCancelToken {
  RouteFilmStopReason? _reason;

  RouteFilmStopReason? get reason => _reason;
  bool get isCancelled => _reason != null;

  void cancel([RouteFilmStopReason reason = RouteFilmStopReason.cancelled]) {
    _reason ??= reason;
  }
}

/// The export was stopped on purpose. Nothing is left on disk.
class RouteFilmStopped implements Exception {
  const RouteFilmStopped(this.reason);

  final RouteFilmStopReason reason;

  @override
  String toString() => 'RouteFilmStopped(${reason.name})';
}

/// The export failed. Nothing is left on disk.
class RouteFilmExportFailure implements Exception {
  const RouteFilmExportFailure({required this.unsupported, this.cause});

  /// True when this phone's encoder cannot make a film of the size asked
  /// for, so trying again the same way cannot help.
  final bool unsupported;
  final Object? cause;

  @override
  String toString() =>
      'RouteFilmExportFailure(unsupported: $unsupported, $cause)';
}

/// Draws one frame of the film and answers its pixels: [width] x [height],
/// four bytes each, red green blue alpha.
typedef RouteFilmFrameRender = Future<Uint8List> Function(
    RouteFilmPainter painter, int width, int height, double t);

/// Draws [painter] at [t] off screen and reads the pixels back.
Future<Uint8List> renderRouteFilmFrame(
    RouteFilmPainter painter, int width, int height, double t) async {
  final size = ui.Size(width.toDouble(), height.toDouble());
  final recorder = ui.PictureRecorder();
  painter.paintFrame(ui.Canvas(recorder, ui.Offset.zero & size), size, t);
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) throw StateError('The frame came out empty');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

class _TooSlow implements Exception {
  const _TooSlow();
}

/// Makes the film: draws each frame with the painter the preview uses, hands
/// it to the encoder, and waits for the encoder before drawing the next, so
/// only one frame is ever in memory.
class RouteFilmExporter {
  RouteFilmExporter({
    required this.encoder,
    this.renderFrame = renderRouteFilmFrame,
    Future<Directory> Function()? directory,
    int Function()? clockMicros,
  })  : _directory = directory ?? getTemporaryDirectory,
        _clock = clockMicros ?? _stopwatchClock();

  /// Films live in this folder of the temp directory, one at a time.
  static const String folderName = 'route_film';

  /// Frames timed before deciding whether the phone is fast enough.
  static const int probeFrames = 8;

  /// A full-size film that would take longer than this is made smaller
  /// instead of making the rider wait.
  static const Duration slowLimit = Duration(seconds: 45);

  final RouteFilmEncoder encoder;
  final RouteFilmFrameRender renderFrame;
  final Future<Directory> Function() _directory;
  final int Function() _clock;

  static int Function() _stopwatchClock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsedMicroseconds;
  }

  /// Makes the film of [script] with [photos].
  ///
  /// Films made earlier are deleted first. [onProgress] is called after each
  /// frame. Throws [RouteFilmStopped] when [cancel] asked it to stop, and
  /// [RouteFilmExportFailure] when it could not be made; in both cases no
  /// file is left behind.
  ///
  /// At [RouteFilmQuality.full] with [allowStepDown], a phone that turns out
  /// too slow gets the film at [RouteFilmQuality.small] instead.
  Future<RouteFilmExport> export({
    required RouteFilmScript script,
    required List<ui.Image> photos,
    RouteFilmQuality quality = RouteFilmQuality.full,
    bool allowStepDown = true,
    RouteFilmCancelToken? cancel,
    void Function(RouteFilmProgress progress)? onProgress,
  }) async {
    final token = cancel ?? RouteFilmCancelToken();
    final started = _clock();
    final Directory folder;
    try {
      final temp = await _directory();
      folder = Directory('${temp.path}/$folderName');
      await _clear(folder);
      await folder.create(recursive: true);
    } catch (e) {
      throw RouteFilmExportFailure(unsupported: false, cause: e);
    }

    var steppedDown = false;
    var current = quality;
    while (true) {
      try {
        final made = await _make(script, photos, current, folder, token,
            onProgress, allowStepDown && current == RouteFilmQuality.full);
        return RouteFilmExport(
          path: made.path,
          width: made.width,
          height: made.height,
          frames: script.timeline.frameCount,
          elapsed: Duration(microseconds: _clock() - started),
          quality: current,
          steppedDown: steppedDown,
        );
      } on _TooSlow {
        steppedDown = true;
        current = RouteFilmQuality.small;
      }
    }
  }

  /// Deletes every film in the temp folder. Films are large; none should
  /// outlive the screen that made it.
  Future<void> deleteAll() async {
    try {
      final temp = await _directory();
      await _clear(Directory('${temp.path}/$folderName'));
    } catch (_) {
      // Nothing to delete, or the system already did.
    }
  }

  Future<void> _clear(Directory folder) async {
    if (!await folder.exists()) return;
    await for (final entry in folder.list()) {
      try {
        await entry.delete(recursive: true);
      } catch (_) {
        // In use or already gone; the next film tries again.
      }
    }
  }

  Future<({String path, int width, int height})> _make(
    RouteFilmScript script,
    List<ui.Image> photos,
    RouteFilmQuality quality,
    Directory folder,
    RouteFilmCancelToken token,
    void Function(RouteFilmProgress progress)? onProgress,
    bool mayStepDown,
  ) async {
    final size = quality.sizeFor(script.spec.aspect);
    final frames = script.timeline.frameCount;
    // The folder is cleared before each film, so the ride's name alone is
    // unique, and it is the name the share sheet shows.
    final path = '${folder.path}/${routeFilmFileName(script.spec.title)}';
    final cache = RouteFilmPaintCache();
    final painter = RouteFilmPainter(
      script: script,
      photos: photos,
      position: const AlwaysStoppedPosition(),
      cache: cache,
    );

    void stopIfAsked() {
      final reason = token.reason;
      if (reason != null) throw RouteFilmStopped(reason);
    }

    var opened = false;
    try {
      stopIfAsked();
      opened = true;
      await encoder.start(
        width: size.width,
        height: size.height,
        fps: routeFilmFps,
        bitrate: routeFilmBitrate(size.width, size.height),
        path: path,
      );

      // Microseconds each recent frame took, newest last.
      final recent = <int>[];
      var probeTotal = 0;
      for (var i = 0; i < frames; i++) {
        stopIfAsked();
        final began = _clock();
        final pixels = await renderFrame(
            painter, size.width, size.height, script.timeline.tOfFrame(i));
        stopIfAsked();
        // Waiting here is the back-pressure: the next frame is not drawn
        // until the encoder has taken this one.
        await encoder.appendFrame(pixels);
        final took = _clock() - began;

        // The first frame pays for warming up shaders and the encoder, so
        // it says little about the rest.
        if (i > 0) {
          recent.add(took);
          if (recent.length > 24) recent.removeAt(0);
          if (i <= probeFrames) probeTotal += took;
        }
        if (mayStepDown && i == probeFrames) {
          final whole = probeTotal / probeFrames * frames;
          if (whole > slowLimit.inMicroseconds) throw const _TooSlow();
        }

        if (onProgress != null) {
          int? left;
          if (recent.length >= 6) {
            final average = recent.reduce((a, b) => a + b) / recent.length;
            left = (average * (frames - i - 1) / 1e6).ceil();
          }
          onProgress(RouteFilmProgress(
            frame: i + 1,
            frames: frames,
            quality: quality,
            secondsLeft: left,
          ));
        }
        // Let the screen draw and taps land between frames.
        await Future<void>.delayed(Duration.zero);
      }

      stopIfAsked();
      final written = await encoder.finish();
      opened = false;
      final file = File(written);
      if (!await file.exists() || await file.length() == 0) {
        throw const RouteFilmEncoderException('encoder', 'The film is empty');
      }
      return (path: written, width: size.width, height: size.height);
    } catch (e) {
      if (opened) {
        try {
          await encoder.cancel();
        } catch (_) {
          // Already closed; the file is removed below either way.
        }
      }
      await _remove(path);
      if (e is _TooSlow || e is RouteFilmStopped) rethrow;
      if (e is RouteFilmEncoderException) {
        throw RouteFilmExportFailure(unsupported: e.unsupported, cause: e);
      }
      throw RouteFilmExportFailure(unsupported: false, cause: e);
    } finally {
      cache.dispose();
    }
  }

  Future<void> _remove(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Cleared with the folder next time.
    }
  }
}

/// A film position that never moves: the exporter passes each frame's time
/// to the painter directly.
class AlwaysStoppedPosition implements ValueListenable<double> {
  const AlwaysStoppedPosition([this.value = 0]);

  @override
  final double value;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
