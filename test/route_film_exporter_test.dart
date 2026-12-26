import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/services/route_film_encoder.dart';
import 'package:flettra_mobile/src/services/route_film_exporter.dart';
import 'package:flettra_mobile/src/utils/route_film.dart';
import 'package:flettra_mobile/src/widgets/film/route_film_painter.dart';

import 'route_film_fakes.dart';

/// One export with everything around it faked: the encoder, the drawing, the
/// temp folder and the clock.
class _Rig {
  final FakeRouteFilmEncoder encoder = FakeRouteFilmEncoder();
  final Directory temp = Directory.systemTemp.createTempSync('route_film_test');

  /// How long the fake clock says each frame takes to draw.
  int frameMillis = 20;

  /// Every frame drawn: its time in the film and its size.
  final List<({double t, int width, int height})> drawn = [];

  /// Draw and encoder calls together, in order.
  final List<String> order = [];
  final List<RouteFilmProgress> progress = [];
  void Function(int index)? onDraw;
  bool failDrawing = false;

  int _micros = 0;

  late final RouteFilmExporter exporter = RouteFilmExporter(
    encoder: encoder,
    directory: () async => temp,
    clockMicros: () => _micros,
    renderFrame: (RouteFilmPainter painter, int width, int height, double t) async {
      final index = drawn.length;
      order.add('draw $index');
      drawn.add((t: t, width: width, height: height));
      onDraw?.call(index);
      if (failDrawing) throw StateError('could not draw');
      _micros += frameMillis * 1000;
      return Uint8List(8);
    },
  );

  Directory get folder => Directory('${temp.path}/${RouteFilmExporter.folderName}');

  List<String> get files => folder.existsSync()
      ? [for (final f in folder.listSync()) f.path.split('/').last]
      : const [];

  Future<RouteFilmExport> run(
    RouteFilmScript script, {
    RouteFilmQuality quality = RouteFilmQuality.full,
    bool allowStepDown = true,
    RouteFilmCancelToken? cancel,
  }) {
    encoder.onAppend = (i) => order.add('encode $i');
    return exporter.export(
      script: script,
      photos: const [],
      quality: quality,
      allowStepDown: allowStepDown,
      cancel: cancel,
      onProgress: progress.add,
    );
  }

  void dispose() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  }
}

RouteFilmScript _script({
  RouteFilmAspect aspect = RouteFilmAspect.story,
  RouteFilmLength length = RouteFilmLength.short,
}) =>
    RouteFilmScript.of(specOf(cityHop, aspect: aspect, length: length))!;

void main() {
  late _Rig rig;
  setUp(() => rig = _Rig());
  tearDown(() => rig.dispose());

  group('a finished film', () {
    test('is every frame, once, in order, first to last', () async {
      final made = await rig.run(_script());

      expect(rig.drawn.length, 360);
      expect(rig.encoder.frames.length, 360);
      expect(made.frames, 360);
      expect(rig.drawn.first.t, 0);
      expect(rig.drawn.last.t, 1);
      for (var i = 1; i < rig.drawn.length; i++) {
        expect(rig.drawn[i].t, greaterThan(rig.drawn[i - 1].t));
      }
      expect(rig.encoder.log.first, 'start 1080x1920');
      expect(rig.encoder.log.last, 'finish');
      expect(rig.encoder.cancels, 0);
    });

    test('fifteen seconds is 450 frames', () async {
      final made = await rig.run(_script(length: RouteFilmLength.long));
      expect(rig.encoder.frames.length, 450);
      expect(made.frames, 450);
    });

    test('opens the encoder at the right size, rate and bitrate', () async {
      await rig.run(_script());
      final start = rig.encoder.starts.single;
      expect((start.width, start.height), (1080, 1920));
      expect(start.fps, 30);
      expect(start.bitrate, inInclusiveRange(8000000, 10500000));
      expect(start.path, endsWith('.mp4'));
      expect(start.path, startsWith(rig.folder.path));
      expect(rig.drawn.every((d) => d.width == 1080 && d.height == 1920), isTrue);
    });

    test('a square post, and the smaller size, are sized to match', () async {
      await rig.run(_script(aspect: RouteFilmAspect.post));
      expect((rig.encoder.starts.single.width, rig.encoder.starts.single.height),
          (1080, 1080));

      expect(RouteFilmQuality.small.sizeFor(RouteFilmAspect.story),
          (width: 720, height: 1280));
      expect(RouteFilmQuality.small.sizeFor(RouteFilmAspect.post),
          (width: 720, height: 720));
      expect(RouteFilmQuality.full.sizeFor(RouteFilmAspect.story),
          (width: 1080, height: 1920));
      // H.264 wants even sides, and the bitrate follows the size.
      for (final q in RouteFilmQuality.values) {
        for (final a in RouteFilmAspect.values) {
          final s = q.sizeFor(a);
          expect(s.width.isEven && s.height.isEven, isTrue);
        }
      }
      expect(routeFilmBitrate(1080, 1920), closeTo(9950000, 50000));
      expect(routeFilmBitrate(720, 1280), lessThan(routeFilmBitrate(1080, 1920)));
    });

    test('answers the file the encoder wrote, and it is there', () async {
      final made = await rig.run(_script());
      expect(made.path, rig.encoder.starts.single.path);
      expect(File(made.path).existsSync(), isTrue);
      expect(File(made.path).lengthSync(), greaterThan(0));
      expect((made.width, made.height), (1080, 1920));
      expect(made.quality, RouteFilmQuality.full);
      expect(made.steppedDown, isFalse);
      expect(made.elapsed, const Duration(milliseconds: 360 * 20));
      expect(rig.files.length, 1);
    });
  });

  group('back-pressure', () {
    test('a frame is not drawn until the encoder has taken the one before',
        () async {
      await rig.run(_script());
      // Draw, encode, draw, encode: never two draws running.
      expect(rig.order.length, 720);
      for (var i = 0; i < 360; i++) {
        expect(rig.order[i * 2], 'draw $i');
        expect(rig.order[i * 2 + 1], 'encode $i');
      }
    });

    test('while the encoder is busy, nothing more is drawn', () async {
      final gate = Completer<void>();
      rig.encoder.gate = gate;
      final run = rig.run(_script());
      // Give the exporter every chance to run ahead.
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(rig.drawn.length, 1, reason: 'one frame in flight, no more');
      expect(rig.encoder.frames, isEmpty);
      expect(rig.progress, isEmpty);

      gate.complete();
      await run;
      expect(rig.drawn.length, 360);
    });
  });

  group('progress', () {
    test('counts up one frame at a time to the end', () async {
      await rig.run(_script());
      expect(rig.progress.length, 360);
      for (var i = 0; i < 360; i++) {
        expect(rig.progress[i].frame, i + 1);
        expect(rig.progress[i].frames, 360);
      }
      expect(rig.progress.first.percent, 0);
      expect(rig.progress[179].percent, 50);
      expect(rig.progress.last.percent, 100);
      expect(rig.progress.last.fraction, 1);
    });

    test('says how long is left from the frames it has timed', () async {
      rig.frameMillis = 50;
      await rig.run(_script());
      // Too few frames timed to say anything truthful yet.
      expect(rig.progress[0].secondsLeft, isNull);
      expect(rig.progress[4].secondsLeft, isNull);
      // 50 ms a frame: after frame 60, 300 are left, 15 seconds.
      expect(rig.progress[59].secondsLeft, 15);
      expect(rig.progress[179].secondsLeft, 9);
      expect(rig.progress[339].secondsLeft, 1);
      expect(rig.progress.last.secondsLeft, 0);
      // It only ever comes down.
      int? last;
      for (final p in rig.progress) {
        final left = p.secondsLeft;
        if (left == null) continue;
        if (last != null) expect(left, lessThanOrEqualTo(last));
        last = left;
      }
    });

    test('follows the phone when it slows down part way', () async {
      rig.frameMillis = 20;
      rig.onDraw = (i) {
        if (i == 200) rig.frameMillis = 100;
      };
      await rig.run(_script(), allowStepDown: false);
      expect(rig.progress[199].secondsLeft, 4); // 160 frames at 20 ms
      // 24 frames later the estimate is all slow frames: 130 at 100 ms.
      expect(rig.progress[229].secondsLeft, 13);
    });
  });

  group('stopping', () {
    test('cancel part way: no more frames, the encoder closed, no file',
        () async {
      final token = RouteFilmCancelToken();
      rig.onDraw = (i) {
        if (i == 100) token.cancel();
      };
      await expectLater(
        rig.run(_script(), cancel: token),
        throwsA(isA<RouteFilmStopped>()
            .having((e) => e.reason, 'reason', RouteFilmStopReason.cancelled)),
      );
      expect(rig.drawn.length, 101);
      expect(rig.encoder.frames.length, 100,
          reason: 'the frame being drawn when Cancel came is not encoded');
      expect(rig.encoder.cancels, 1);
      expect(rig.encoder.log, isNot(contains('finish')));
      expect(rig.files, isEmpty);
    });

    test('cancel before it starts: the encoder is never opened', () async {
      final token = RouteFilmCancelToken()..cancel();
      await expectLater(
          rig.run(_script(), cancel: token), throwsA(isA<RouteFilmStopped>()));
      expect(rig.encoder.starts, isEmpty);
      expect(rig.drawn, isEmpty);
      expect(rig.files, isEmpty);
    });

    test('cancel while the encoder holds a frame: it stops after that frame',
        () async {
      final token = RouteFilmCancelToken();
      final gate = Completer<void>();
      rig.encoder.gate = gate;
      final run = rig.run(_script(), cancel: token);
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      token.cancel();
      gate.complete();
      await expectLater(run, throwsA(isA<RouteFilmStopped>()));
      expect(rig.drawn.length, 1);
      expect(rig.encoder.cancels, 1);
      expect(rig.files, isEmpty);
    });

    test('the app leaving the screen stops it cleanly, and says why',
        () async {
      final token = RouteFilmCancelToken();
      rig.onDraw = (i) {
        if (i == 40) token.cancel(RouteFilmStopReason.appPaused);
      };
      await expectLater(
        rig.run(_script(), cancel: token),
        throwsA(isA<RouteFilmStopped>()
            .having((e) => e.reason, 'reason', RouteFilmStopReason.appPaused)),
      );
      expect(rig.encoder.cancels, 1);
      expect(rig.files, isEmpty);
    });

    test('the first reason given is the one kept', () {
      final token = RouteFilmCancelToken();
      expect(token.isCancelled, isFalse);
      token.cancel(RouteFilmStopReason.appPaused);
      token.cancel();
      expect(token.reason, RouteFilmStopReason.appPaused);
    });
  });

  group('failure leaves nothing behind', () {
    test('the encoder failing part way', () async {
      rig.encoder.failAtFrame = 10;
      await expectLater(
        rig.run(_script()),
        throwsA(isA<RouteFilmExportFailure>()
            .having((e) => e.unsupported, 'unsupported', isFalse)),
      );
      expect(rig.drawn.length, 11);
      expect(rig.encoder.cancels, 1);
      expect(rig.files, isEmpty);
    });

    test('the drawing failing', () async {
      rig.failDrawing = true;
      await expectLater(
          rig.run(_script()), throwsA(isA<RouteFilmExportFailure>()));
      expect(rig.encoder.cancels, 1);
      expect(rig.files, isEmpty);
    });

    test('the encoder failing to close the file', () async {
      rig.encoder.failOnFinish = true;
      await expectLater(
          rig.run(_script()), throwsA(isA<RouteFilmExportFailure>()));
      expect(rig.encoder.frames.length, 360);
      expect(rig.encoder.cancels, 1);
      expect(rig.files, isEmpty);
    });

    test('a film that came out empty is a failure, and is deleted', () async {
      rig.encoder.finishEmpty = true;
      await expectLater(
          rig.run(_script()), throwsA(isA<RouteFilmExportFailure>()));
      expect(rig.files, isEmpty);
    });

    test('an encoder that cannot make this size says so', () async {
      rig.encoder.failOnStart =
          const RouteFilmEncoderException('unsupported', 'no encoder');
      await expectLater(
        rig.run(_script()),
        throwsA(isA<RouteFilmExportFailure>()
            .having((e) => e.unsupported, 'unsupported', isTrue)),
      );
      expect(rig.drawn, isEmpty);
      expect(rig.files, isEmpty);
    });

    test('a build with no encoder says so', () async {
      rig.encoder.failOnStart =
          const RouteFilmEncoderException('unavailable');
      await expectLater(
        rig.run(_script()),
        throwsA(isA<RouteFilmExportFailure>()
            .having((e) => e.unsupported, 'unsupported', isTrue)),
      );
    });

    test('a temp folder that cannot be had is a failure, not a crash',
        () async {
      final exporter = RouteFilmExporter(
        encoder: rig.encoder,
        directory: () async => throw const FileSystemException('no temp'),
        renderFrame: (_, __, ___, ____) async => Uint8List(8),
      );
      await expectLater(
        exporter.export(script: _script(), photos: const []),
        throwsA(isA<RouteFilmExportFailure>()),
      );
      expect(rig.encoder.starts, isEmpty);
    });
  });

  group('a slow phone', () {
    test('gets the film at 720 instead of a long wait', () async {
      // 200 ms a frame is 72 seconds for 360 frames: too long.
      rig.frameMillis = 200;
      final made = await rig.run(_script());

      expect(rig.encoder.log.where((l) => l.startsWith('start')).toList(),
          ['start 1080x1920', 'start 720x1280']);
      expect(rig.encoder.cancels, 1, reason: 'the first try is closed');
      expect(made.steppedDown, isTrue);
      expect(made.quality, RouteFilmQuality.small);
      expect((made.width, made.height), (720, 1280));
      expect(rig.encoder.frames.length, 360);
      // It gave up after the probe, not after the whole film.
      expect(rig.drawn.where((d) => d.width == 1080).length,
          RouteFilmExporter.probeFrames + 1);
      expect(rig.drawn.where((d) => d.width == 720).length, 360);
      expect(rig.files.single, made.path.split('/').last);
      expect(rig.encoder.starts.last.path, made.path);
      // Progress starts again for the smaller film, and says which it is.
      expect(rig.progress.last.quality, RouteFilmQuality.small);
      expect(rig.progress.last.frame, 360);
    });

    test('a fast phone is left at full size', () async {
      rig.frameMillis = 100; // 36 seconds: inside the limit
      final made = await rig.run(_script());
      expect(made.steppedDown, isFalse);
      expect(rig.encoder.starts.length, 1);
    });

    test('the slow first frame, which warms things up, is not held against it',
        () async {
      rig.frameMillis = 3000;
      rig.onDraw = (i) {
        if (i == 0) rig.frameMillis = 20;
      };
      final made = await rig.run(_script());
      expect(made.steppedDown, isFalse);
    });

    test('is not stepped down when it was asked not to be', () async {
      rig.frameMillis = 200;
      final made = await rig.run(_script(), allowStepDown: false);
      expect(made.steppedDown, isFalse);
      expect(made.quality, RouteFilmQuality.full);
      expect(rig.encoder.starts.length, 1);
    });

    test('asked for 720 from the start, it is made once at 720', () async {
      rig.frameMillis = 200;
      final made = await rig.run(_script(), quality: RouteFilmQuality.small);
      expect(rig.encoder.starts.length, 1);
      expect((made.width, made.height), (720, 1280));
      expect(made.steppedDown, isFalse);
    });

    test('an encoder too small for 1080 fails as unsupported, to be retried',
        () async {
      rig.encoder.unsupportedWidth = 1080;
      await expectLater(
        rig.run(_script()),
        throwsA(isA<RouteFilmExportFailure>()
            .having((e) => e.unsupported, 'unsupported', isTrue)),
      );
      final made = await rig.run(_script(), quality: RouteFilmQuality.small);
      expect((made.width, made.height), (720, 1280));
    });
  });

  group('the file name', () {
    test('is the ride, so the share sheet shows something human', () {
      expect(routeFilmFileName('Chennai to Pondicherry'),
          'Flettra - Chennai to Pondicherry.mp4');
      expect(routeFilmFileName('Coorg coffee run'),
          'Flettra - Coorg coffee run.mp4');
    });

    test('keeps only characters safe in a file name', () {
      expect(routeFilmFileName('QA check: Chennai to Pondicherry'),
          'Flettra - QA check Chennai to Pondicherry.mp4');
      expect(routeFilmFileName(r'a/b\\c*d?e"f<g>h|i'),
          'Flettra - a b c d e f g h i.mp4');
      expect(routeFilmFileName('  Night\nride\t  out  '),
          'Flettra - Night ride out.mp4');
      expect(routeFilmFileName("Sam's ride (day 2), Ooty & back"),
          "Flettra - Sam's ride (day 2), Ooty & back.mp4");
      // A leading dot would hide the file; a trailing one muddles the
      // extension.
      expect(routeFilmFileName('..hidden ride..'), 'Flettra - hidden ride.mp4');
    });

    test('drops emoji, keeps letters of any script', () {
      expect(routeFilmFileName('Sunrise ride \u{1F305}\u{1F3CD}\u{FE0F}'),
          'Flettra - Sunrise ride.mp4');
      expect(routeFilmFileName('\u{1F3CD}\u{FE0F} to Ooty'),
          'Flettra - to Ooty.mp4');
      expect(routeFilmFileName('சென்னை to Mysuru'),
          'Flettra - சென்னை to Mysuru.mp4');
    });

    test('a very long title is cut short', () {
      final name = routeFilmFileName('Ride ' * 40);
      final title = name.substring('Flettra - '.length, name.length - 4);
      expect(title.length, lessThanOrEqualTo(routeFilmFileTitleMax));
      expect(title, isNot(endsWith(' ')));
      expect(name, startsWith('Flettra - Ride Ride'));
      expect(name, endsWith('.mp4'));
    });

    test('with nothing left it is the plain name', () {
      expect(routeFilmFileName(''), 'Flettra route film.mp4');
      expect(routeFilmFileName('   '), 'Flettra route film.mp4');
      expect(routeFilmFileName('\u{1F3CD}\u{FE0F}\u{1F525}'),
          'Flettra route film.mp4');
      expect(routeFilmFileName('/:*?'), 'Flettra route film.mp4');
    });

    test('is the name the film is written under', () async {
      final made = await rig.run(_script());
      expect(made.path.split('/').last, 'Flettra - Coorg coffee run.mp4');
      expect(rig.encoder.starts.single.path, made.path);
    });
  });

  group('old films', () {
    test('are deleted when a new one starts', () async {
      rig.folder.createSync(recursive: true);
      File('${rig.folder.path}/flettra-route-film-old.mp4').writeAsBytesSync([1, 2, 3]);
      File('${rig.folder.path}/another.mp4').writeAsBytesSync([1]);
      final made = await rig.run(_script());
      expect(rig.files, [made.path.split('/').last]);
    });

    test('only one film is ever kept', () async {
      final first = await rig.run(_script());
      await Future<void>.delayed(const Duration(milliseconds: 3));
      final second = await rig.run(_script());
      expect(File(first.path).existsSync(), first.path == second.path);
      expect(rig.files.length, 1);
    });

    test('deleteAll clears the folder, and is safe when there is none',
        () async {
      await rig.exporter.deleteAll();
      await rig.run(_script());
      expect(rig.files.length, 1);
      await rig.exporter.deleteAll();
      expect(rig.files, isEmpty);
    });

    test('nothing outside the film folder is touched', () async {
      final keep = File('${rig.temp.path}/flettra-ride-recap.png')
        ..writeAsBytesSync([1]);
      await rig.run(_script());
      await rig.exporter.deleteAll();
      expect(keep.existsSync(), isTrue);
    });
  });

  group('the real drawing', () {
    test('gives a full frame of solid pixels', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final script = _script();
      final cache = RouteFilmPaintCache();
      final painter = RouteFilmPainter(
        script: script,
        photos: const [],
        position: const AlwaysStoppedPosition(),
        cache: cache,
      );
      final pixels = await renderRouteFilmFrame(painter, 72, 128, 0.6);
      expect(pixels.length, 72 * 128 * 4);
      expect(pixels[3], 255);
      expect(pixels[pixels.length - 1], 255);
      cache.dispose();
    });
  });

  group('the channel', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('flettra/route_film_encoder');
    final calls = <MethodCall>[];

    void answer(Future<Object?> Function(MethodCall call)? handler) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, handler == null
              ? null
              : (call) {
                  calls.add(call);
                  return handler(call);
                });
    }

    setUp(calls.clear);
    tearDown(() => answer(null));

    test('speaks the agreed methods and arguments', () async {
      answer((call) async => call.method == 'finish' ? '/tmp/film.mp4' : null);
      final encoder = MethodChannelRouteFilmEncoder();
      await encoder.start(
          width: 1080, height: 1920, fps: 30, bitrate: 9950000, path: '/tmp/film.mp4');
      await encoder.appendFrame(Uint8List.fromList([1, 2, 3, 4]));
      expect(await encoder.finish(), '/tmp/film.mp4');
      await encoder.cancel();

      expect([for (final c in calls) c.method],
          ['start', 'appendFrame', 'finish', 'cancel']);
      expect(calls[0].arguments, {
        'width': 1080,
        'height': 1920,
        'fps': 30,
        'bitrate': 9950000,
        'path': '/tmp/film.mp4',
      });
      expect(calls[1].arguments, isA<Uint8List>());
      expect(calls[1].arguments, [1, 2, 3, 4]);
    });

    test('a native error comes back with its code', () async {
      answer((call) async =>
          throw PlatformException(code: 'unsupported', message: 'too big'));
      final encoder = MethodChannelRouteFilmEncoder();
      await expectLater(
        encoder.start(width: 2, height: 2, fps: 30, bitrate: 1, path: 'x'),
        throwsA(isA<RouteFilmEncoderException>()
            .having((e) => e.code, 'code', 'unsupported')
            .having((e) => e.unsupported, 'unsupported', isTrue)),
      );
      // Cancel never throws: there is nothing left to clean up either way.
      await encoder.cancel();
    });

    test('no native side at all is "unavailable", not a crash', () async {
      final encoder = MethodChannelRouteFilmEncoder();
      await expectLater(
        encoder.start(width: 2, height: 2, fps: 30, bitrate: 1, path: 'x'),
        throwsA(isA<RouteFilmEncoderException>()
            .having((e) => e.code, 'code', 'unavailable')),
      );
      await encoder.cancel();
    });

    test('a finish that names no file is a failure', () async {
      answer((call) async => null);
      await expectLater(MethodChannelRouteFilmEncoder().finish(),
          throwsA(isA<RouteFilmEncoderException>()));
    });
  });
}
