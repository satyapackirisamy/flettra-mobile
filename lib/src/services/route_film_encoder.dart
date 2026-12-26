import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Turns frames into an MP4 with the phone's own H.264 encoder.
///
/// One film at a time: [start], then [appendFrame] once per frame in order,
/// then [finish]; or [cancel] at any point, which leaves no file behind.
/// Every method throws [RouteFilmEncoderException] when it cannot do its job.
abstract class RouteFilmEncoder {
  /// Opens a film of [width] x [height] pixels at [fps], written to [path].
  Future<void> start({
    required int width,
    required int height,
    required int fps,
    required int bitrate,
    required String path,
  });

  /// Adds the next frame: [width] x [height] pixels, four bytes each, red
  /// green blue alpha, top row first.
  ///
  /// Completes only once the encoder has taken the frame, so awaiting it is
  /// what keeps frames from piling up in memory.
  Future<void> appendFrame(Uint8List rgba);

  /// Closes the film and answers the path of the finished file.
  Future<String> finish();

  /// Stops and deletes whatever was written. Safe to call when nothing is
  /// open.
  Future<void> cancel();
}

/// Why the encoder could not go on.
class RouteFilmEncoderException implements Exception {
  const RouteFilmEncoderException(this.code, [this.message]);

  /// `unavailable`: this build has no encoder. `unsupported`: the phone's
  /// encoder cannot make a film of this size. Anything else: it failed part
  /// way.
  final String code;
  final String? message;

  /// True when trying again at the same size cannot help.
  bool get unsupported => code == 'unavailable' || code == 'unsupported';

  @override
  String toString() => 'RouteFilmEncoderException($code, $message)';
}

/// [RouteFilmEncoder] over `MethodChannel('flettra/route_film_encoder')`.
///
/// Dart to native: `start` (`{width, height, fps, bitrate, path}`),
/// `appendFrame` (the frame's bytes, nothing else), `finish` (answers the
/// path) and `cancel`. iOS answers with `AVAssetWriter`, Android with
/// `MediaCodec` and `MediaMuxer`; both keep the screen on while a film is
/// open. iOS also has `share` (see `route_film_share.dart`).
class MethodChannelRouteFilmEncoder implements RouteFilmEncoder {
  MethodChannelRouteFilmEncoder({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'flettra/route_film_encoder';

  final MethodChannel _channel;

  Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      throw const RouteFilmEncoderException(
          'unavailable', 'No film encoder on this build');
    } on PlatformException catch (e) {
      debugPrint('[RouteFilm] $method failed: ${e.code}');
      throw RouteFilmEncoderException(e.code, e.message);
    }
  }

  @override
  Future<void> start({
    required int width,
    required int height,
    required int fps,
    required int bitrate,
    required String path,
  }) =>
      _call<void>('start', {
        'width': width,
        'height': height,
        'fps': fps,
        'bitrate': bitrate,
        'path': path,
      });

  @override
  Future<void> appendFrame(Uint8List rgba) => _call<void>('appendFrame', rgba);

  @override
  Future<String> finish() async {
    final path = await _call<String>('finish');
    if (path == null || path.isEmpty) {
      throw const RouteFilmEncoderException('encoder', 'No file was written');
    }
    return path;
  }

  @override
  Future<void> cancel() async {
    try {
      await _call<void>('cancel');
    } on RouteFilmEncoderException {
      // Nothing was open, or there is no encoder: either way nothing is left.
    }
  }
}
