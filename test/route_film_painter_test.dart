import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/services/route_film_exporter.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/polyline.dart';
import 'package:flettra_mobile/src/utils/route_film.dart';
import 'package:flettra_mobile/src/widgets/film/route_film_painter.dart';

import 'route_film_fakes.dart';

const _stops = [
  RouteFilmStop('Ramanagara', (lat: 12.7209, lng: 77.2810)),
  RouteFilmStop('Mysuru', (lat: 12.2958, lng: 76.6394)),
  RouteFilmStop('Kushalnagar', (lat: 12.4540, lng: 75.9650)),
];

/// Moments across every scene, the joins between them included.
List<double> _moments(RouteFilmTimeline t) => [
      0, 0.02, 0.06, 0.1,
      for (final edge in [t.titleEnd, t.drawEnd, t.settleEnd, t.photosEnd])
        for (final nudge in [-0.2, -0.02, 0.0, 0.02, 0.2])
          ((edge + nudge) / t.seconds).clamp(0.0, 1.0),
      0.25, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 0.95, 0.99, 1,
    ];

RouteFilmPainter _painter(RouteFilmScript script, List<ui.Image> photos,
        RouteFilmPaintCache cache) =>
    RouteFilmPainter(
      script: script,
      photos: photos,
      position: const AlwaysStoppedPosition(),
      cache: cache,
    );

/// Paints into a recorder: everything short of turning it into pixels.
void _paint(RouteFilmPainter painter, ui.Size size, double t) {
  final recorder = ui.PictureRecorder();
  painter.paintFrame(ui.Canvas(recorder), size, t);
  recorder.endRecording().dispose();
}

class _Pixels {
  _Pixels(this.bytes, this.width, this.height);

  final Uint8List bytes;
  final int width;
  final int height;

  ({int r, int g, int b, int a}) at(int x, int y) {
    final i = (y * width + x) * 4;
    return (r: bytes[i], g: bytes[i + 1], b: bytes[i + 2], a: bytes[i + 3]);
  }

  /// The route's lime: bright, green over red, hardly any blue.
  bool isLime(int x, int y) {
    final p = at(x, y);
    return p.g > 190 && p.r > 130 && p.r < p.g && p.b < 120;
  }

  int limeIn(int top, int bottom) {
    var n = 0;
    for (var y = top; y < bottom; y++) {
      for (var x = 0; x < width; x++) {
        if (isLime(x, y)) n++;
      }
    }
    return n;
  }

  /// The brightest any pixel gets between two rows.
  int brightestIn(int top, int bottom) {
    var most = 0;
    for (var y = top; y < bottom; y++) {
      for (var x = 0; x < width; x++) {
        final p = at(x, y);
        final v = p.r > p.g ? (p.r > p.b ? p.r : p.b) : (p.g > p.b ? p.g : p.b);
        if (v > most) most = v;
      }
    }
    return most;
  }
}

Future<_Pixels> _render(RouteFilmPainter painter, int w, int h, double t) async =>
    _Pixels(await renderRouteFilmFrame(painter, w, h, t), w, h);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the painter draws every scene without complaint', () {
    const sizes = <ui.Size>[
      ui.Size(1080, 1920),
      ui.Size(1080, 1080),
      ui.Size(720, 1280),
      ui.Size(720, 720),
      ui.Size(223, 397), // the preview on a phone
    ];

    test('at every size, with no photos and with four', () async {
      final photos = [
        await solidImage(1200, 900),
        await solidImage(900, 1200),
        await solidImage(64, 64),
        await solidImage(1600, 400),
      ];
      for (final size in sizes) {
        for (final count in [0, 4]) {
          final script = RouteFilmScript.of(specOf(
            dense(bengaluruToMadikeri),
            stops: _stops,
            photoCount: count,
            aspect: size.height > size.width
                ? RouteFilmAspect.story
                : RouteFilmAspect.post,
          ))!;
          final cache = RouteFilmPaintCache();
          final painter = _painter(script, count == 0 ? const [] : photos, cache);
          for (final t in _moments(script.timeline)) {
            _paint(painter, size, t);
          }
          cache.dispose();
        }
      }
      for (final p in photos) {
        p.dispose();
      }
    });

    test('with titles of every length', () {
      for (final title in [
        'A',
        'Coorg',
        'Bengaluru to Madikeri over the ghats with the Sunday breakfast crew',
        'Supercalifragilisticexpialidocious-and-one-more-unbroken-word-to-be-sure',
        'कूर्ग की सवारी',
        'Ride  with\nnew lines\tand tabs',
        'Leh-Ladakh ' * 30,
      ]) {
        final script = RouteFilmScript.of(specOf(cityHop, title: title))!;
        final cache = RouteFilmPaintCache();
        final painter = _painter(script, const [], cache);
        for (final size in const [ui.Size(1080, 1920), ui.Size(1080, 1080), ui.Size(223, 397)]) {
          for (final t in _moments(script.timeline)) {
            _paint(painter, size, t);
          }
        }
        cache.dispose();
      }
    });

    test('with whatever a ride may be missing', () {
      final cases = <RouteFilmSpec>[
        specOf(cityHop, distanceKm: null),
        specOf(cityHop, distanceKm: null, riders: 0),
        specOf(cityHop, planned: true),
        specOf(cityHop, riders: 0),
        const RouteFilmSpec(
          title: 'Your ride',
          route: [(lat: 12.9, lng: 77.5), (lat: 13.1, lng: 77.7)],
        ),
        // A loop: home again.
        specOf([...dense(bengaluruToMadikeri), ...dense(bengaluruToMadikeri).reversed]),
        // A stop whose name is longer than the frame is wide.
        specOf(dense(bengaluruToMadikeri), stops: const [
          RouteFilmStop(
              'Sri Chamarajendra Zoological Gardens and Karanji Lake Nature Park',
              (lat: 12.2958, lng: 76.6394)),
        ]),
        // Places joined up, no road route.
        RouteFilmSpec(
          title: 'Sketch',
          routeIsRoad: false,
          route: joinedPlaces(const [
            (lat: 12.9716, lng: 77.5946),
            (lat: 12.2958, lng: 76.6394),
            (lat: 12.4244, lng: 75.7382),
          ]),
        ),
        // Leh to Kanyakumari: the length of the country.
        specOf(const <RoutePoint>[
          (lat: 34.1526, lng: 77.5771),
          (lat: 28.6139, lng: 77.2090),
          (lat: 17.3850, lng: 78.4867),
          (lat: 8.0883, lng: 77.5385),
        ], distanceKm: 3650),
      ];
      for (final spec in cases) {
        final script = RouteFilmScript.of(spec)!;
        final cache = RouteFilmPaintCache();
        final painter = _painter(script, const [], cache);
        for (final size in const [ui.Size(1080, 1920), ui.Size(1080, 1080)]) {
          for (final t in _moments(script.timeline)) {
            _paint(painter, size, t);
          }
        }
        cache.dispose();
      }
    });

    test('with fewer photos than the film expects, the cards are left out',
        () async {
      final one = await solidImage(40, 30);
      final script = RouteFilmScript.of(specOf(cityHop, photoCount: 4))!;
      final cache = RouteFilmPaintCache();
      final painter = _painter(script, [one], cache);
      for (final t in _moments(script.timeline)) {
        _paint(painter, const ui.Size(540, 960), t);
      }
      cache.dispose();
      one.dispose();
    });

    test('an empty frame, or a time outside the film, draws nothing wrong', () {
      final script = RouteFilmScript.of(specOf(cityHop))!;
      final cache = RouteFilmPaintCache();
      final painter = _painter(script, const [], cache);
      _paint(painter, ui.Size.zero, 0.5);
      _paint(painter, const ui.Size(540, 960), -1);
      _paint(painter, const ui.Size(540, 960), 4);
      _paint(painter, const ui.Size(540, 960), double.nan);
      cache.dispose();
    });

    test('the cache can be dropped and the film drawn again', () {
      final script = RouteFilmScript.of(specOf(cityHop))!;
      final cache = RouteFilmPaintCache();
      final painter = _painter(script, const [], cache);
      _paint(painter, const ui.Size(540, 960), 0.6);
      cache.dispose();
      _paint(painter, const ui.Size(540, 960), 0.6);
      cache.dispose();
    });
  });

  group('what ends up in the pixels', () {
    const w = 270, h = 480;

    test('every frame is solid: no see-through pixels for the encoder',
        () async {
      final script = RouteFilmScript.of(specOf(dense(bengaluruToMadikeri)))!;
      final cache = RouteFilmPaintCache();
      final painter = _painter(script, const [], cache);
      for (final t in [0.0, 0.3, script.timeline.posterT, 1.0]) {
        final px = await _render(painter, w, h, t);
        expect(px.bytes.length, w * h * 4);
        for (var i = 3; i < px.bytes.length; i += 4 * 37) {
          expect(px.bytes[i], 255);
        }
      }
      cache.dispose();
    });

    test('the canvas is the dark ground, not a blank', () async {
      final script = RouteFilmScript.of(specOf(dense(bengaluruToMadikeri)))!;
      final cache = RouteFilmPaintCache();
      final px = await _render(_painter(script, const [], cache), w, h, 0);
      // A corner at the very start: the ground, darkened by the vignette.
      final corner = px.at(2, 2);
      expect(corner.r, lessThan(24));
      expect(corner.g, lessThan(24));
      expect(corner.b, lessThan(24));
      cache.dispose();
    });

    test('no lime before the route starts, plenty once it is drawn', () async {
      final script = RouteFilmScript.of(specOf(dense(bengaluruToMadikeri)))!;
      final cache = RouteFilmPaintCache();
      final painter = _painter(script, const [], cache);
      final layout = RouteFilmLayout(const ui.Size(270, 480));
      final top = layout.routeBox.top.floor() - 8;
      final bottom = layout.routeBox.bottom.ceil() + 8;

      // The first frame is a poster with the title already up, so the only
      // lime on it is the title's short dash; none of the route is lit.
      final opening = await _render(painter, w, h, 0);
      final dashTop = layout.titleCardTop.floor() - 2;
      final dashBottom = (layout.titleCardTop + layout.px(0.0085)).ceil() + 2;
      expect(opening.limeIn(0, dashTop), 0);
      expect(opening.limeIn(dashBottom, h), 0);
      expect(opening.limeIn(dashTop, dashBottom), greaterThan(0));

      final half = await _render(
          painter, w, h, (script.timeline.titleEnd + 3.0) / script.timeline.seconds);
      final whole = await _render(painter, w, h, script.timeline.posterT);
      expect(half.limeIn(0, h), greaterThan(20));
      expect(whole.limeIn(top, bottom), greaterThan(150));
      cache.dispose();
    });

    test('the route stays out of the bands Instagram covers', () async {
      final script = RouteFilmScript.of(specOf(dense(bengaluruToMadikeri), stops: _stops))!;
      final cache = RouteFilmPaintCache();
      final painter = _painter(script, const [], cache);
      final safeTop = (h * RouteFilmLayout.storySafeTop).floor();
      final safeBottom = (h * (1 - RouteFilmLayout.storySafeBottom)).ceil();
      for (var i = 0; i < script.timeline.frameCount; i += 9) {
        final px = await _render(painter, w, h, script.timeline.tOfFrame(i));
        // Nothing drawn in bright ink or lime up there or down there: no
        // words, no pins, no line. (The canvas's own faint texture is far
        // dimmer than this.)
        expect(px.brightestIn(0, safeTop - 2), lessThan(110),
            reason: 'top band at frame $i');
        expect(px.brightestIn(safeBottom + 2, h), lessThan(110),
            reason: 'bottom band at frame $i');
      }
      cache.dispose();
    });

    test('a photo card shows its photo', () async {
      const red = ui.Color(0xFFD03030);
      final photo = await solidImage(400, 500, red);
      final script = RouteFilmScript.of(specOf(cityHop, photoCount: 1))!;
      final cache = RouteFilmPaintCache();
      final painter = _painter(script, [photo], cache);
      final t = script.timeline;
      final mid = (t.settleEnd + (t.photosEnd - t.settleEnd) / 2) / t.seconds;
      final px = await _render(painter, w, h, mid);
      final box = RouteFilmLayout(const ui.Size(270, 480)).photoBox;
      final centre = px.at(box.center.dx.round(), box.center.dy.round());
      expect(centre.r, greaterThan(180));
      expect(centre.g, lessThan(90));
      // And before the photos, that spot is not the photo.
      final before = await _render(painter, w, h, 0.3);
      expect(before.at(box.center.dx.round(), box.center.dy.round()).r,
          lessThan(170));
      cache.dispose();
      photo.dispose();
    });

    test('the preview and the finished film draw the same frame', () async {
      final image = await solidImage(300, 400, const ui.Color(0xFF805030));
      final script = RouteFilmScript.of(
          specOf(dense(bengaluruToMadikeri), stops: _stops, photoCount: 1))!;
      final timeline = script.timeline;
      // A frame from every beat, as the exporter steps to them.
      for (final index in [0, 20, 40, 110, 200, 225, 250, 290, 330, 359]) {
        final t = timeline.tOfFrame(index);

        // The preview: the painter as a widget paints it, from its position.
        final position = ValueNotifier<double>(t);
        final previewCache = RouteFilmPaintCache();
        final preview = RouteFilmPainter(
            script: script, photos: [image], position: position, cache: previewCache);
        final recorder = ui.PictureRecorder();
        preview.paint(ui.Canvas(recorder), ui.Size(w.toDouble(), h.toDouble()));
        final picture = recorder.endRecording();
        final shown = await picture.toImage(w, h);
        final previewPixels =
            (await shown.toByteData(format: ui.ImageByteFormat.rawRgba))!
                .buffer
                .asUint8List();
        picture.dispose();
        shown.dispose();

        // The film: the exporter's own drawing, asked for the same frame.
        final exportCache = RouteFilmPaintCache();
        final exported = await renderRouteFilmFrame(
            _painter(script, [image], exportCache), w, h, t);

        expect(previewPixels, exported, reason: 'frame $index');
        position.dispose();
        previewCache.dispose();
        exportCache.dispose();
      }
      image.dispose();
    });

    test('a frame drawn after any other is the same frame', () async {
      // One painter and one cache, frames asked for out of order: nothing is
      // carried from one frame to the next.
      final script = RouteFilmScript.of(specOf(dense(bengaluruToMadikeri), stops: _stops))!;
      final cache = RouteFilmPaintCache();
      final painter = _painter(script, const [], cache);
      final first = await renderRouteFilmFrame(painter, w, h, 0.31);
      await renderRouteFilmFrame(painter, w, h, 0.9);
      await renderRouteFilmFrame(painter, w, h, 0.05);
      expect(await renderRouteFilmFrame(painter, w, h, 0.31), first);
      cache.dispose();
    });

    test('the camera is close while the route draws and back for the reveal',
        () async {
      final script = RouteFilmScript.of(specOf(dense(bengaluruToMadikeri)))!;
      final cache = RouteFilmPaintCache();
      final painter = _painter(script, const [], cache);
      final t = script.timeline;
      final layout = RouteFilmLayout(const ui.Size(270, 480));

      // Mid ride: the bright head is near the middle of the route's box, a
      // little behind it, and the line runs off the frame behind.
      final mid = await _render(painter, w, h, (t.titleEnd + t.drawEnd) / 2 / t.seconds);
      final box = layout.routeBox;
      var edge = 0;
      for (var y = box.top.round(); y < box.bottom.round(); y++) {
        if (mid.isLime(w - 2, y) || mid.isLime(1, y)) edge++;
      }
      expect(edge, greaterThan(0), reason: 'the drawn line leaves by a side');

      // The reveal: all of it inside its box, nothing lime at the sides.
      final reveal = await _render(painter, w, h, t.posterT);
      for (var y = 0; y < h; y++) {
        expect(reveal.isLime(1, y) || reveal.isLime(w - 2, y), isFalse);
      }
      expect(reveal.limeIn(box.top.floor() - 6, box.bottom.ceil() + 6),
          greaterThan(150));
      expect(reveal.limeIn(box.bottom.ceil() + 6, h), 0);
      // Above it there is only the small lime dash by the ride's name.
      expect(
          reveal.limeIn(layout.header.bottom.ceil(), box.top.floor() - 6), 0);
      cache.dispose();
    });

    test('the film ends on the lime bar and the name, the route folded away',
        () async {
      final script = RouteFilmScript.of(specOf(dense(bengaluruToMadikeri)))!;
      final cache = RouteFilmPaintCache();
      final painter = _painter(script, const [], cache);
      final layout = RouteFilmLayout(const ui.Size(270, 480));
      final bar = layout.markBar.inflate(3);
      final end = await _render(painter, w, h, 1);

      var inBar = 0, elsewhere = 0;
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          if (!end.isLime(x, y)) continue;
          if (bar.contains(ui.Offset(x + 0.5, y + 0.5))) {
            inBar++;
          } else {
            elsewhere++;
          }
        }
      }
      expect(inBar, greaterThan(40), reason: 'the bar is there');
      expect(elsewhere, 0, reason: 'and it is all that is left of the route');
      // The name is under it, in ink.
      final name = layout.wordmarkCentre;
      expect(
          end.brightestIn((name.dy - 12).round(), (name.dy + 12).round()),
          greaterThan(200));
      cache.dispose();
    });

    test('the same moment draws the same picture', () async {
      final script = RouteFilmScript.of(specOf(dense(bengaluruToMadikeri), stops: _stops))!;
      final a = RouteFilmPaintCache(), b = RouteFilmPaintCache();
      final first = await renderRouteFilmFrame(_painter(script, const [], a), w, h, 0.47);
      final again = await renderRouteFilmFrame(_painter(script, const [], b), w, h, 0.47);
      expect(first, again);
      a.dispose();
      b.dispose();
    });
  });

  group('the film keeps to the brand', () {
    test('its colours are Nightshift tokens, lime only as the line', () {
      const night = FlettraColors.dark;
      expect(RouteFilmPalette.ground, night.surfaceSunken);
      expect(RouteFilmPalette.ink, night.ink);
      expect(RouteFilmPalette.ink2, night.ink2);
      expect(RouteFilmPalette.line, night.highlight);
      expect(RouteFilmPalette.onLine, night.onHighlight);
    });

    test('the ending is the recap card\'s own line', () {
      expect(routeFilmWordmark, 'flettra');
      expect(routeFilmBrandLine, 'Ride with us · flettra.com');
      final card = File('lib/src/widgets/recap/recap_share_card.dart').readAsStringSync();
      expect(card, contains("'$routeFilmBrandLine'"));
      expect(card, contains("Text('$routeFilmWordmark'"));
    });

    test('no word is ever drawn in lime, and no colour is spelled out in hex',
        () {
      final source =
          File('lib/src/widgets/film/route_film_painter.dart').readAsStringSync();
      // Every text style takes its colour as the third argument of _style.
      final styles = RegExp(r'_style\(([^;]*?)\)', dotAll: true).allMatches(source);
      expect(styles.length, greaterThan(6));
      for (final m in styles) {
        expect(m.group(1), isNot(contains('RouteFilmPalette.line')),
            reason: 'lime is a line and a fill, never a text colour');
        expect(m.group(1), isNot(contains('lime')));
      }
      expect(RegExp(r'Color\(0x').hasMatch(source), isFalse,
          reason: 'colours come from RouteFilmPalette');
    });

    test('the film never asks where the phone is', () {
      final banned = RegExp(
          r'geolocator|geocoding|ride_locator|Geolocator|getCurrentPosition|'
          r'getLastKnownPosition|requestPermission|live_ride_session|live_socket|'
          r'permission_handler');
      for (final path in [
        'lib/src/utils/route_film.dart',
        'lib/src/utils/route_film_share.dart',
        'lib/src/services/route_film_encoder.dart',
        'lib/src/services/route_film_exporter.dart',
        'lib/src/widgets/film/route_film_painter.dart',
        'lib/src/widgets/film/route_film_export_sheet.dart',
        'lib/src/widgets/film/route_film_photo_row.dart',
        'lib/src/screens/route_film_screen.dart',
        'lib/main_route_film_demo.dart',
        'ios/Runner/RouteFilmEncoderBridge.swift',
        'android/app/src/main/kotlin/com/flettra/app/RouteFilmEncoder.kt',
      ]) {
        final file = File(path);
        expect(file.existsSync(), isTrue, reason: '$path is missing');
        final hit = banned.firstMatch(file.readAsStringSync());
        expect(hit, isNull, reason: '$path mentions "${hit?.group(0)}"');
      }
      // The native side adds no permission and touches neither the photo
      // library nor the microphone.
      final swift = File('ios/Runner/RouteFilmEncoderBridge.swift').readAsStringSync();
      expect(swift, isNot(contains('import Photos')));
      expect(swift, isNot(contains('PHPhotoLibrary')));
      expect(swift, isNot(contains('CoreLocation')));
      final kotlin = File('android/app/src/main/kotlin/com/flettra/app/RouteFilmEncoder.kt')
          .readAsStringSync();
      expect(kotlin, isNot(contains('Manifest.permission')));
      expect(kotlin, isNot(contains('WakeLock')));
    });
  });
}
