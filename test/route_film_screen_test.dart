import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/ride_recap_screen.dart';
import 'package:flettra_mobile/src/screens/route_film_screen.dart';
import 'package:flettra_mobile/src/services/api_recap.dart';
import 'package:flettra_mobile/src/services/route_film_exporter.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/route_film.dart';
import 'package:flettra_mobile/src/widgets/film/route_film_export_sheet.dart';
import 'package:flettra_mobile/src/widgets/film/route_film_painter.dart';
import 'package:flettra_mobile/src/widgets/film/route_film_photo_row.dart';
import 'package:flettra_mobile/src/widgets/motion.dart';

import 'route_film_fakes.dart';

/// An exporter the test drives by hand: it makes nothing until told to
/// finish, fail or notice it was asked to stop.
class _HandExporter extends RouteFilmExporter {
  _HandExporter(this.temp)
      : super(encoder: FakeRouteFilmEncoder(), directory: () async => temp);

  final Directory temp;
  final List<({RouteFilmQuality quality, RouteFilmScript script, int photos})>
      calls = [];
  int deletes = 0;

  Completer<RouteFilmExport>? _pending;
  RouteFilmCancelToken? token;
  void Function(RouteFilmProgress progress)? _onProgress;

  bool get running => _pending != null && !_pending!.isCompleted;

  @override
  Future<RouteFilmExport> export({
    required RouteFilmScript script,
    required List<ui.Image> photos,
    RouteFilmQuality quality = RouteFilmQuality.full,
    bool allowStepDown = true,
    RouteFilmCancelToken? cancel,
    void Function(RouteFilmProgress progress)? onProgress,
  }) {
    calls.add((quality: quality, script: script, photos: photos.length));
    token = cancel;
    _onProgress = onProgress;
    return (_pending = Completer<RouteFilmExport>()).future;
  }

  void progress(int frame, {int? secondsLeft, RouteFilmQuality? quality}) {
    final last = calls.last;
    _onProgress!(RouteFilmProgress(
      frame: frame,
      frames: last.script.timeline.frameCount,
      quality: quality ?? last.quality,
      secondsLeft: secondsLeft,
    ));
  }

  String finish() {
    final last = calls.last;
    final size = last.quality.sizeFor(last.script.spec.aspect);
    final path = '${temp.path}/film-${calls.length}.mp4';
    File(path).writeAsBytesSync(const [1, 2, 3]);
    _pending!.complete(RouteFilmExport(
      path: path,
      width: size.width,
      height: size.height,
      frames: last.script.timeline.frameCount,
      elapsed: const Duration(seconds: 9),
      quality: last.quality,
      steppedDown: false,
    ));
    return path;
  }

  void fail({bool unsupported = false}) =>
      _pending!.completeError(RouteFilmExportFailure(unsupported: unsupported));

  /// What the real exporter does before its next frame.
  void noticeStop() {
    final reason = token?.reason;
    if (reason != null) _pending!.completeError(RouteFilmStopped(reason));
  }

  @override
  Future<void> deleteAll() async => deletes++;
}

RideRecap _recap({bool route = true, int photos = 0}) => RideRecap.fromJson({
      'rideId': 'r1',
      'name': 'Coorg coffee run',
      'origin': 'Bengaluru',
      'destination': 'Madikeri',
      // Google's own sample line; any real line will do.
      'routePolyline': route ? '_p~iF~ps|U_ulLnnqC_mqNvxq`@' : null,
      'startDate': '2026-12-14',
      'endDate': '2026-12-14',
      'days': 1,
      'distanceKm': 265,
      'riders': [
        {'id': 'u1', 'firstName': 'Vikram', 'lastName': 'Rao', 'isHost': true},
        {'id': 'u2', 'firstName': 'Priya', 'lastName': 'Sharma'},
        {'id': 'u3', 'firstName': 'Arun', 'lastName': 'K'},
        {'id': 'u4', 'firstName': 'Sara', 'lastName': 'M'},
      ],
      'photos': [
        for (var i = 0; i < photos; i++)
          {'url': 'https://example.com/$i.jpg', 'senderId': 'u1'},
      ],
      'photoCount': photos,
    });

void main() {
  late Directory temp;
  late _HandExporter exporter;
  late List<({String path, Rect? origin})> shared;
  late int recapShares;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('route_film_screen_test');
    exporter = _HandExporter(temp);
    shared = [];
    recapShares = 0;
  });
  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  Future<void> share(String path, Rect? origin) async =>
      shared.add((path: path, origin: origin));

  /// The wide button at the foot of the editor, by what it says.
  Finder shareButton(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((w) => w is FilledButton));

  /// Finds a control by what a screen reader calls it.
  Finder named(Pattern label) => find.byWidgetPredicate((w) {
        if (w is! Semantics) return false;
        final said = w.properties.label;
        if (said == null) return false;
        return label is RegExp ? label.hasMatch(said) : said == label;
      });

  Future<void> pumpSample(
    WidgetTester tester, {
    ThemeData? theme,
    Size size = const Size(390, 844),
    double textScale = 1,
    bool reducedMotion = false,
    RouteFilmPhotoPick? pickPhotos,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reducedMotion,
        ),
        child: child!,
      ),
      home: RouteFilmScreen.sample(
        exporter: exporter,
        share: share,
        pickPhotos: pickPhotos,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> pumpRecap(
    WidgetTester tester,
    RideRecap recap, {
    Future<Map<dynamic, dynamic>?> Function(String rideId)? rideLoader,
    Future<ui.Image?> Function(String url)? loadPhoto,
    RouteFilmPhotoPick? pickPhotos,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: RouteFilmScreen(
        recap: recap,
        rideLoader: rideLoader ?? (_) async => null,
        exporter: exporter,
        share: share,
        loadPhoto: loadPhoto,
        pickPhotos: pickPhotos,
        shareRecap: (_, __) async => recapShares++,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Lets the sheet, a state change or a route finish moving. The preview
  /// plays for ever, so there is no settling to wait for.
  Future<void> beat(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Takes the screen down, so its film stops and its photos are let go.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  }

  RouteFilmPainter previewPainter(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((p) => p.painter)
      .whereType<RouteFilmPainter>()
      .first;

  group('the editor', () {
    testWidgets('shows the film, the photo row, the choices and Share film',
        (tester) async {
      await pumpSample(tester);

      expect(find.text('Route film'), findsOneWidget);
      expect(find.text('Photos'), findsOneWidget);
      expect(find.text('Up to 4, after the route'), findsOneWidget);
      expect(find.text('Story 9:16'), findsOneWidget);
      expect(find.text('Post 1:1'), findsOneWidget);
      expect(find.text('15 sec'), findsOneWidget);
      expect(shareButton('Share film'), findsOneWidget);
      expect(find.byIcon(Icons.ios_share_rounded), findsOneWidget);
      expect(named('Add photos'), findsOneWidget);
      expect(find.text('0:12'), findsOneWidget);
      expect(
        named(RegExp(
            r'Route film preview\. Coorg coffee run\. 265 km · 6 h 10 min · 4 riders')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('the preview is the film itself, playing', (tester) async {
      await pumpSample(tester);
      final painter = previewPainter(tester);
      expect(painter.script.spec.title, 'Coorg coffee run');
      expect(painter.script.timeline.frameCount, 360);

      final before = painter.position.value;
      await tester.pump(const Duration(seconds: 2));
      expect(painter.position.value, greaterThan(before));
      expect(named('Pause'), findsOneWidget);
      await close(tester);
    });

    testWidgets('the round button pauses and plays', (tester) async {
      await pumpSample(tester);
      await tester.tap(named('Pause'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(named('Play'), findsOneWidget);

      final held = previewPainter(tester).position.value;
      await tester.pump(const Duration(seconds: 1));
      expect(previewPainter(tester).position.value, held);

      await tester.tap(named('Play'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(named('Pause'), findsOneWidget);
      expect(previewPainter(tester).position.value, greaterThan(held));
      await close(tester);
    });

    testWidgets('dragging the bar stops the film at that moment',
        (tester) async {
      await pumpSample(tester);
      final slider = find.byType(Slider);
      final box = tester.getRect(slider);
      await tester.tapAt(Offset(box.left + box.width * 0.75, box.center.dy));
      await tester.pump(const Duration(milliseconds: 300));
      expect(previewPainter(tester).position.value, closeTo(0.75, 0.06));
      expect(named('Play'), findsOneWidget);
      expect(find.text('0:09'), findsOneWidget);
      await close(tester);
    });

    testWidgets('with reduced motion it waits on its best frame',
        (tester) async {
      await pumpSample(tester, reducedMotion: true);
      final painter = previewPainter(tester);
      expect(painter.position.value, painter.script.timeline.posterT);
      await tester.pump(const Duration(seconds: 2));
      expect(painter.position.value, painter.script.timeline.posterT);
      expect(named('Play'), findsOneWidget);
      await close(tester);
    });

    testWidgets('Post 1:1 makes the film square, Story 9:16 tall again',
        (tester) async {
      await pumpSample(tester);
      expect(previewPainter(tester).script.spec.aspect, RouteFilmAspect.story);
      final film = find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is RouteFilmPainter);
      final tall = tester.getSize(film);
      expect(tall.height / tall.width, closeTo(16 / 9, 0.01));

      await tester.tap(find.text('Post 1:1'));
      await beat(tester);
      expect(previewPainter(tester).script.spec.aspect, RouteFilmAspect.post);
      final square = tester.getSize(film);
      expect(square.width, closeTo(square.height, 1));

      await tester.tap(find.text('Story 9:16'));
      await beat(tester);
      expect(previewPainter(tester).script.spec.aspect, RouteFilmAspect.story);
      await close(tester);
    });

    testWidgets('15 sec makes a longer film, and a second tap a short one',
        (tester) async {
      await pumpSample(tester);
      await tester.ensureVisible(find.text('15 sec'));
      await tester.pump();
      await tester.tap(find.text('15 sec'));
      await beat(tester);
      expect(previewPainter(tester).script.timeline.frameCount, 450);
      expect(find.text('0:15'), findsOneWidget);

      await tester.tap(find.text('15 sec'));
      await beat(tester);
      expect(previewPainter(tester).script.timeline.frameCount, 360);
      expect(find.text('0:12'), findsOneWidget);
      await close(tester);
    });

    testWidgets('fits a small phone with large text', (tester) async {
      await pumpSample(tester, size: const Size(320, 568), textScale: 2);
      expect(tester.takeException(), isNull);
      expect(shareButton('Share film'), findsOneWidget);
      // Everything below the preview can be reached.
      await tester.scrollUntilVisible(find.text('15 sec'), 120,
          scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('draws in Nightshift too', (tester) async {
      await pumpSample(tester, theme: AppTheme.dark);
      expect(find.text('Route film'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('Close leaves, and the film it made is deleted',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push<void>(slideUpRoute(
                  RouteFilmScreen.sample(exporter: exporter, share: share))),
              child: const Text('Open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open'));
      await beat(tester);
      expect(find.text('Route film'), findsOneWidget);

      await tester.tap(named('Close'));
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Route film'), findsNothing);
      expect(exporter.deletes, 1);
    });
  });

  group('a real ride', () {
    testWidgets('plays from the recap at once, and gains the stops and the '
        'real time when the ride arrives', (tester) async {
      final ride = Completer<Map<dynamic, dynamic>?>();
      await pumpRecap(tester, _recap(), rideLoader: (_) => ride.future);

      // Already a film, from the recap alone.
      expect(shareButton('Share film'), findsOneWidget);
      expect(previewPainter(tester).script.spec.statsLine,
          '265 km · 1 day · 4 riders');
      expect(previewPainter(tester).script.path.stops, isEmpty);

      ride.complete({
        'actualStartTime': '2026-12-14T01:00:00.000Z',
        'actualEndTime': '2026-12-14T07:10:00.000Z',
        'waypoints': [
          {'name': 'Mysore', 'lat': 39.8, 'lng': -121.0},
        ],
      });
      await beat(tester);
      expect(previewPainter(tester).script.spec.statsLine,
          '265 km · 6 h 10 min · 4 riders');
      expect([for (final s in previewPainter(tester).script.path.stops) s.name],
          ['Mysore']);
      await close(tester);
    });

    testWidgets('the film names the count of riders, never the riders',
        (tester) async {
      await pumpRecap(tester, _recap());
      final spec = previewPainter(tester).script.spec;
      final words = '${spec.title} ${spec.statsLine} ${spec.placesLine} '
          '${spec.dateLine}';
      for (final name in ['Vikram', 'Rao', 'Priya', 'Sharma', 'Arun', 'Sara']) {
        expect(words, isNot(contains(name)));
        expect(find.textContaining(name), findsNothing);
      }
      expect(words, contains('4 riders'));
      await close(tester);
    });

    testWidgets('a ride the server cannot give still makes its film',
        (tester) async {
      await pumpRecap(tester, _recap(),
          rideLoader: (_) async => throw StateError('offline'));
      expect(shareButton('Share film'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('with no stored route it waits for the ride, then draws from '
        'its places', (tester) async {
      final ride = Completer<Map<dynamic, dynamic>?>();
      await pumpRecap(tester, _recap(route: false),
          rideLoader: (_) => ride.future);
      expect(find.byType(BikeLoader), findsOneWidget);
      expect(find.text('Share film'), findsNothing);

      ride.complete({
        'originLat': 12.9716,
        'originLng': 77.5946,
        'destinationLat': 12.4244,
        'destinationLng': 75.7382,
      });
      await beat(tester);
      expect(find.byType(BikeLoader), findsNothing);
      expect(shareButton('Share film'), findsOneWidget);
      expect(previewPainter(tester).script.spec.routeIsRoad, isFalse);
      await close(tester);
    });

    testWidgets('with nothing to draw it says so and offers the recap picture',
        (tester) async {
      await pumpRecap(tester, _recap(route: false));
      await beat(tester);

      expect(find.text('Not enough route for a film'), findsOneWidget);
      expect(
          find.text('This ride has no saved route to draw. '
              'You can share the recap picture instead.'),
          findsOneWidget);
      expect(find.text('Share film'), findsNothing);
      expect(find.byType(Slider), findsNothing);

      await tester.tap(find.text('Share recap picture'));
      await tester.pump();
      expect(recapShares, 1);
      expect(exporter.calls, isEmpty);
      await close(tester);
    });
  });

  group('photos', () {
    testWidgets('none are in the film until the rider puts them there',
        (tester) async {
      await pumpRecap(tester, _recap(photos: 3));
      expect(find.text('Up to 4, after the route'), findsOneWidget);
      expect(previewPainter(tester).photos, isEmpty);
      expect(previewPainter(tester).script.timeline.photoCount, 0);
      // The ride's photos are offered, not used.
      for (var i = 1; i <= 3; i++) {
        expect(named('Add ride photo $i to the film'),
            findsOneWidget);
      }
      expect(named(RegExp('Remove photo')), findsNothing);
      await close(tester);
    });

    testWidgets('a tap on a ride photo adds it', (tester) async {
      final asked = <String>[];
      final image = await tester.runAsync(() => solidImage(40, 30));
      await pumpRecap(tester, _recap(photos: 2), loadPhoto: (url) async {
        asked.add(url);
        return image;
      });

      await tester.tap(named('Add ride photo 1 to the film'));
      await beat(tester);
      expect(asked, ['https://example.com/0.jpg']);
      expect(find.text('1 of 4'), findsOneWidget);
      expect(previewPainter(tester).photos.length, 1);
      expect(previewPainter(tester).script.timeline.photoCount, 1);
      // It is no longer offered; the other one still is.
      expect(named(RegExp(r'Add ride photo \d to the film')),
          findsOneWidget);
      expect(named('Remove photo 1'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a ride photo that will not load says so and adds nothing',
        (tester) async {
      await pumpRecap(tester, _recap(photos: 1), loadPhoto: (_) async => null);
      await tester.tap(named('Add ride photo 1 to the film'));
      await beat(tester);
      expect(find.text("That photo didn't load. Try another."), findsOneWidget);
      expect(find.text('Up to 4, after the route'), findsOneWidget);
      expect(previewPainter(tester).photos, isEmpty);
      await close(tester);
    });

    testWidgets('the dashed tile adds from the phone, up to four in all',
        (tester) async {
      final limits = <int>[];
      final images = await tester.runAsync(() async =>
          [for (var i = 0; i < 6; i++) await solidImage(30, 30)]);
      var given = 0;
      await pumpSample(tester, pickPhotos: (limit) async {
        limits.add(limit);
        final count = given == 0 ? 3 : 3; // more than there is room for
        final out = images!.sublist(given, given + count);
        given += count;
        return out;
      });

      await tester.tap(named('Add photos'));
      await beat(tester);
      expect(limits, [4]);
      expect(find.text('3 of 4'), findsOneWidget);
      expect(previewPainter(tester).script.timeline.photoCount, 3);

      await tester.tap(named('Add photos'));
      await beat(tester);
      expect(limits, [4, 1], reason: 'it asks only for what there is room for');
      expect(find.text('4 of 4'), findsOneWidget);
      expect(previewPainter(tester).photos.length, 4);
      // Full: nothing more can be added.
      expect(named('Add photos'), findsNothing);
      await close(tester);
    });

    testWidgets('adding a photo jumps to where the photos come in',
        (tester) async {
      final image = await tester.runAsync(() => solidImage(30, 30));
      await pumpSample(tester, pickPhotos: (_) async => [image!]);
      await tester.tap(named('Add photos'));
      await tester.pump();
      final painter = previewPainter(tester);
      final t = painter.script.timeline;
      expect(painter.position.value * t.seconds,
          closeTo(t.settleEnd - 0.4, 0.1));
      await close(tester);
    });

    testWidgets('the small cross takes a photo out again', (tester) async {
      final images = await tester.runAsync(
          () async => [await solidImage(30, 30), await solidImage(30, 30)]);
      await pumpSample(tester, pickPhotos: (_) async => images!);
      await tester.tap(named('Add photos'));
      await beat(tester);
      expect(find.text('2 of 4'), findsOneWidget);

      await tester.tap(named('Remove photo 1'));
      await beat(tester);
      expect(find.text('1 of 4'), findsOneWidget);
      expect(previewPainter(tester).photos, [images![1]]);

      await tester.tap(named('Remove photo 1'));
      await beat(tester);
      expect(find.text('Up to 4, after the route'), findsOneWidget);
      expect(previewPainter(tester).photos, isEmpty);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('a picker that fails says so', (tester) async {
      await pumpSample(tester,
          pickPhotos: (_) async => throw StateError('no picker'));
      await tester.tap(named('Add photos'));
      await beat(tester);
      expect(find.text("Couldn't open your photos. Try again."), findsOneWidget);
      await close(tester);
    });

    testWidgets('the row keeps the order it is given and reports a move',
        (tester) async {
      final images = await tester.runAsync(() async =>
          [for (var i = 0; i < 3; i++) await solidImage(30, 30)]);
      final photos = [for (final i in images!) RouteFilmPhoto(i)];
      final moves = <(int, int)>[];
        await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: RouteFilmPhotoRow(
            photos: photos,
            suggestions: const [],
            loadingUrl: null,
            onAddFromGallery: () {},
            onAddSuggestion: (_) {},
            onRemove: (_) {},
            onReorder: (from, to) => moves.add((from, to)),
          ),
        ),
      ));
      expect(
          named(
              'Photo 2 of 3 in the film. Hold and drag to move it.'),
          findsOneWidget);

      final first = tester.getCenter(named(RegExp('Photo 1 of 3')));
      final gesture = await tester.startGesture(first);
      await tester.pump(const Duration(milliseconds: 700)); // hold
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(130, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(moves.length, 1);
      expect(moves.single.$1, 0);
      expect(moves.single.$2, greaterThan(1));
      for (final i in images) {
        i.dispose();
      }
    });
  });

  group('sharing', () {
    testWidgets('Share film makes the film, then opens the share sheet',
        (tester) async {
      await pumpSample(tester);
      await tester.tap(find.text('Share film'));
      await beat(tester);

      expect(find.text('Making your film'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      expect(find.text('Working out how long it will take'), findsOneWidget);
      expect(find.text('Keep Flettra open until it is done.'), findsOneWidget);
      expect(exporter.calls.single.quality, RouteFilmQuality.full);
      expect(exporter.calls.single.script.timeline.frameCount, 360);
      expect(shared, isEmpty, reason: 'nothing is shared until it is made');

      exporter.progress(90, secondsLeft: 14);
      await beat(tester);
      expect(find.text('25%'), findsOneWidget);
      expect(find.text('About 14 seconds left'), findsOneWidget);

      exporter.progress(355, secondsLeft: 1);
      await beat(tester);
      expect(find.text('98%'), findsOneWidget);
      expect(find.text('Nearly done'), findsOneWidget);

      final path = exporter.finish();
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Making your film'), findsNothing);
      expect(shared.single.path, path);
      expect(shared.single.origin, isNotNull,
          reason: 'iOS needs to know where the sheet comes from');
      expect(find.text('Share again'), findsOneWidget);
      await close(tester);
    });

    testWidgets('Share again shares the film already made', (tester) async {
      await pumpSample(tester);
      await tester.tap(find.text('Share film'));
      await beat(tester);
      final path = exporter.finish();
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Share again'));
      await beat(tester);
      expect(exporter.calls.length, 1, reason: 'it is not made twice');
      expect([for (final s in shared) s.path], [path, path]);
      expect(find.text('Making your film'), findsNothing);
      await close(tester);
    });

    testWidgets('a change to the film means it is made again', (tester) async {
      await pumpSample(tester);
      await tester.tap(find.text('Share film'));
      await beat(tester);
      exporter.finish();
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Share again'), findsOneWidget);

      await tester.tap(find.text('Post 1:1'));
      await beat(tester);
      expect(find.text('Share film'), findsOneWidget);

      await tester.tap(find.text('Share film'));
      await beat(tester);
      expect(exporter.calls.length, 2);
      expect(exporter.calls.last.script.spec.aspect, RouteFilmAspect.post);
      exporter.finish();
      await beat(tester);
      await close(tester);
    });

    testWidgets('a film the phone has since cleared away is made again',
        (tester) async {
      await pumpSample(tester);
      await tester.tap(find.text('Share film'));
      await beat(tester);
      final path = exporter.finish();
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));

      File(path).deleteSync();
      await tester.tap(find.byWidgetPredicate((w) => w is FilledButton));
      await beat(tester);
      expect(exporter.calls.length, 2);
      exporter.finish();
      await beat(tester);
      await close(tester);
    });

    testWidgets('the photos chosen go into the film', (tester) async {
      final images = await tester.runAsync(
          () async => [await solidImage(30, 30), await solidImage(30, 30)]);
      await pumpSample(tester, pickPhotos: (_) async => images!);
      await tester.tap(named('Add photos'));
      await beat(tester);
      await tester.tap(find.text('Share film'));
      await beat(tester);
      expect(exporter.calls.single.photos, 2);
      expect(exporter.calls.single.script.timeline.photoCount, 2);
      exporter.finish();
      await beat(tester);
      await close(tester);
    });

    testWidgets('Cancel stops the making and shares nothing', (tester) async {
      await pumpSample(tester);
      await tester.tap(find.text('Share film'));
      await beat(tester);
      exporter.progress(120, secondsLeft: 9);
      await beat(tester);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(exporter.token!.reason, RouteFilmStopReason.cancelled);
      exporter.noticeStop();
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Making your film'), findsNothing);
      expect(shared, isEmpty);
      expect(find.text('Share film'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a quick second tap on Share film does not cancel it',
        (tester) async {
      await pumpSample(tester);
      final at = tester.getCenter(shareButton('Share film'));
      await tester.tapAt(at);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      Finder cancel() => find.ancestor(
          of: find.text('Cancel'), matching: find.byType(OutlinedButton));
      // Cancel is up, but not yet taking taps, and says so.
      expect(cancel(), findsOneWidget);
      expect(tester.widget<OutlinedButton>(cancel()).enabled, isFalse);
      final semantics = tester.ensureSemantics();
      await tester.pump();
      expect(tester.getSemantics(cancel()), containsSemantics(
          label: 'Cancel', isButton: true, hasEnabledState: true,
          isEnabled: false));
      semantics.dispose();
      await tester.tap(cancel(), warnIfMissed: false);
      await tester.tapAt(at);
      await tester.pump();
      expect(exporter.token!.isCancelled, isFalse);
      expect(find.text('Making your film'), findsOneWidget);

      // A moment later it works as ever.
      await tester.pump(routeFilmCancelGrace);
      expect(tester.widget<OutlinedButton>(cancel()).enabled, isTrue);
      await tester.tap(cancel());
      await tester.pump();
      expect(exporter.token!.reason, RouteFilmStopReason.cancelled);
      exporter.noticeStop();
      await beat(tester);
      await close(tester);
    });

    testWidgets('the sheet cannot be swiped or tapped away', (tester) async {
      await pumpSample(tester);
      await tester.tap(find.text('Share film'));
      await beat(tester);

      await tester.tapAt(const Offset(195, 60)); // the dimmed screen above
      await beat(tester);
      expect(find.text('Making your film'), findsOneWidget);
      await tester.drag(find.text('Making your film'), const Offset(0, 500));
      await beat(tester);
      expect(find.text('Making your film'), findsOneWidget);
      expect(exporter.token!.isCancelled, isFalse);

      exporter.finish();
      await beat(tester);
      await close(tester);
    });

    testWidgets('a failure says nothing was shared and offers another try',
        (tester) async {
      await pumpSample(tester);
      await tester.tap(find.text('Share film'));
      await beat(tester);
      exporter.fail();
      await beat(tester);

      expect(find.text("Couldn't make the film"), findsOneWidget);
      expect(
          find.text('Something went wrong while making the video. '
              'Nothing was shared.'),
          findsOneWidget);
      expect(shared, isEmpty);

      await tester.tap(find.text('Try again'));
      await beat(tester);
      expect(find.text('Making your film'), findsOneWidget);
      expect([for (final c in exporter.calls) c.quality],
          [RouteFilmQuality.full, RouteFilmQuality.full]);

      final path = exporter.finish();
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(shared.single.path, path);
      await close(tester);
    });

    testWidgets('after a failure the film can be made smaller instead',
        (tester) async {
      await pumpSample(tester);
      await tester.tap(find.text('Share film'));
      await beat(tester);
      exporter.fail();
      await beat(tester);

      await tester.tap(find.text('Try a smaller size'));
      await beat(tester);
      expect(exporter.calls.last.quality, RouteFilmQuality.small);
      expect(
          find.text('Making it a little smaller so it is ready sooner. '
              'Keep Flettra open until it is done.'),
          findsOneWidget);

      // A second failure, already small: no smaller size left to offer.
      exporter.fail();
      await beat(tester);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Try a smaller size'), findsNothing);

      await tester.tap(find.text('Close'));
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text("Couldn't make the film"), findsNothing);
      expect(shared, isEmpty);
      await close(tester);
    });

    testWidgets('a slow phone is told the film is being made smaller',
        (tester) async {
      await pumpSample(tester);
      await tester.tap(find.text('Share film'));
      await beat(tester);
      expect(find.text('Keep Flettra open until it is done.'), findsOneWidget);
      // The exporter stepped down by itself: its progress says so.
      exporter.progress(30, secondsLeft: 20, quality: RouteFilmQuality.small);
      await beat(tester);
      expect(
          find.textContaining('Making it a little smaller'), findsOneWidget);
      exporter.finish();
      await beat(tester);
      await close(tester);
    });

    testWidgets('an encoder too small for full size is tried at 720 unasked',
        (tester) async {
      await pumpSample(tester);
      await tester.tap(find.text('Share film'));
      await beat(tester);
      exporter.fail(unsupported: true);
      await beat(tester);

      expect(find.text('Making your film'), findsOneWidget);
      expect([for (final c in exporter.calls) c.quality],
          [RouteFilmQuality.full, RouteFilmQuality.small]);

      final path = exporter.finish();
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(shared.single.path, path);
      await close(tester);
    });

    testWidgets('a phone that cannot make video at all is told so',
        (tester) async {
      await pumpSample(tester);
      await tester.tap(find.text('Share film'));
      await beat(tester);
      exporter.fail(unsupported: true);
      await beat(tester);
      exporter.fail(unsupported: true);
      await beat(tester);

      expect(find.text("This phone can't make the film"), findsOneWidget);
      expect(find.text("Its video encoder isn't able to make this film."),
          findsOneWidget);
      // Trying again cannot help, so it is not offered. The sample has no
      // recap picture to fall back on either.
      expect(find.text('Try again'), findsNothing);
      expect(find.text('Share recap picture'), findsNothing);

      await tester.tap(find.text('Close'));
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(shared, isEmpty);
      await close(tester);
    });

    testWidgets('on a real ride that phone is offered the recap picture',
        (tester) async {
      await pumpRecap(tester, _recap());
      await tester.tap(find.text('Share film'));
      await beat(tester);
      exporter.fail(unsupported: true);
      await beat(tester);
      exporter.fail(unsupported: true);
      await beat(tester);

      expect(
          find.text("Its video encoder isn't able to make this film. "
              'You can share the recap picture instead.'),
          findsOneWidget);
      await tester.tap(find.text('Share recap picture'));
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(recapShares, 1);
      expect(find.text("This phone can't make the film"), findsNothing);
      expect(shared, isEmpty);
      await close(tester);
    });

    testWidgets('leaving the app stops the film cleanly and says why',
        (tester) async {
      await pumpSample(tester);
      await tester.tap(find.text('Share film'));
      await beat(tester);
      exporter.progress(100, secondsLeft: 10);
      await beat(tester);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(exporter.token!.isCancelled, isFalse,
          reason: 'a call banner or the share sheet is not leaving');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(exporter.token!.reason, RouteFilmStopReason.appPaused);
      exporter.noticeStop();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await beat(tester);

      expect(find.text('The film stopped'), findsOneWidget);
      expect(
          find.text('Flettra has to stay open while the film is made. '
              'Nothing was shared.'),
          findsOneWidget);
      expect(shared, isEmpty);

      await tester.tap(find.text('Try again'));
      await beat(tester);
      expect(exporter.calls.length, 2);
      expect(exporter.token!.isCancelled, isFalse);
      final path = exporter.finish();
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(shared.single.path, path);
      await close(tester);
    });

    testWidgets('a share sheet that will not open says so, and the film is kept',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var tries = 0;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: RouteFilmScreen.sample(
          exporter: exporter,
          share: (_, __) async {
            tries++;
            throw StateError('no share sheet');
          },
        ),
      ));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Share film'));
      await beat(tester);
      exporter.finish();
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));

      expect(tries, 1);
      expect(find.text("Couldn't open the share sheet. Try again."),
          findsOneWidget);
      expect(find.text('Share again'), findsOneWidget);
      await close(tester);
    });

    testWidgets('the making sheet fits a small phone with large text',
        (tester) async {
      await pumpSample(tester, size: const Size(320, 568), textScale: 2);
      await tester.tap(find.text('Share film'));
      await beat(tester);
      exporter.progress(200, secondsLeft: 75);
      await beat(tester);
      expect(find.text('About 2 minutes left'), findsOneWidget);
      expect(tester.takeException(), isNull);
      exporter.fail();
      await beat(tester);
      expect(find.text("Couldn't make the film"), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Taller than this phone with text this large: it scrolls.
      await tester.ensureVisible(find.text('Close'));
      await tester.pump();
      await tester.tap(find.text('Close'));
      await beat(tester);
      await close(tester);
    });
  });

  group('from the ride recap', () {
    Future<void> showRecap(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: RideRecapScreen(rideId: 'r1', loader: (_) async => _recap()),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('"Make route film" opens the film of that ride',
        (tester) async {
      await showRecap(tester);
      expect(find.text('Make route film'), findsOneWidget);
      // It sits with the recap's own share button, above it.
      expect(tester.getTopLeft(find.text('Make route film')).dy,
          lessThan(tester.getTopLeft(find.text('Share recap')).dy));

      await tester.tap(find.text('Make route film'));
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(RouteFilmScreen), findsOneWidget);
      expect(find.text('Route film'), findsOneWidget);
      expect(previewPainter(tester).script.spec.title, 'Coorg coffee run');
      expect(previewPainter(tester).script.spec.statsLine,
          '265 km · 1 day · 4 riders');
      expect(find.text('Share film'), findsOneWidget);
      await close(tester);
    });

    testWidgets('in a debug build a long press opens the sample film',
        (tester) async {
      await showRecap(tester);
      await tester.longPress(find.text('Make route film'));
      await beat(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(RouteFilmScreen), findsOneWidget);
      final spec = previewPainter(tester).script.spec;
      expect(spec.statsLine, '265 km · 6 h 10 min · 4 riders');
      expect(spec.placesLine, 'Bengaluru to Madikeri');
      await close(tester);
    });
  });

  test('time left is said plainly', () {
    expect(routeFilmTimeLeft(null), 'Working out how long it will take');
    expect(routeFilmTimeLeft(0), 'Nearly done');
    expect(routeFilmTimeLeft(1), 'Nearly done');
    expect(routeFilmTimeLeft(2), 'About 2 seconds left');
    expect(routeFilmTimeLeft(59), 'About 59 seconds left');
    expect(routeFilmTimeLeft(60), 'About a minute left');
    expect(routeFilmTimeLeft(61), 'About 2 minutes left');
  });
}
