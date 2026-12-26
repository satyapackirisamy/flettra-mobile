import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/recap_format.dart';
import '../../utils/route_film.dart';

/// The film's colours, all in one place.
///
/// The film is always dark, whatever theme the app is in: it is watched in a
/// story or a chat, not inside Flettra. Every colour is a Nightshift token,
/// so the film and the shared recap card are the same family. Lime is the
/// route and nothing else: it is a line and a fill, never the colour of a
/// word.
abstract final class RouteFilmPalette {
  static const FlettraColors _night = FlettraColors.dark;

  /// The canvas.
  static final Color ground = _night.surfaceSunken;

  /// A touch lighter, for the soft lift in the middle of the canvas.
  static final Color groundLift = _night.surface;

  /// Words, the start dot, the head of the line.
  static final Color ink = _night.ink;

  /// Supporting words.
  static final Color ink2 = _night.ink2;

  /// The route.
  static final Color line = _night.highlight;

  /// What sits on a lime fill.
  static final Color onLine = _night.onHighlight;
}

/// The line under the Flettra name at the end, the same one the shared recap
/// card carries.
const String routeFilmBrandLine = 'Ride with us · flettra.com';

/// The Flettra name as the recap card writes it.
const String routeFilmWordmark = 'flettra';

/// What a painter works out once and reuses on every frame: laid-out words,
/// the background's contour lines, where each place name goes.
///
/// One cache serves one film at any number of sizes. Call [dispose] when the
/// film is done with.
class RouteFilmPaintCache {
  final Map<String, TextPainter> _text = {};
  final Map<String, ui.Path> _contours = {};
  final Map<String, List<_LabelPlace>> _labels = {};
  final Map<String, _TitleBlock> _titles = {};

  // Reused from frame to frame, so the grain and the grid cost no garbage.
  Float32List _grain = Float32List(0);
  Float32List _grid = Float32List(0);

  TextPainter _words(
    String text,
    TextStyle style, {
    double maxWidth = double.infinity,
    int maxLines = 1,
    TextAlign align = TextAlign.left,
  }) {
    final key = '$text|${style.fontSize}|${style.fontWeight?.value}|'
        '${style.color?.toARGB32()}|${style.letterSpacing}|'
        '${style.fontFeatures?.length ?? 0}|$maxWidth|$maxLines|${align.index}';
    return _text[key] ??= _layOut(text, style,
        maxWidth: maxWidth, maxLines: maxLines, align: align);
  }

  void dispose() {
    for (final painter in _text.values) {
      painter.dispose();
    }
    _text.clear();
    _contours.clear();
    _labels.clear();
    _titles.clear();
  }
}

TextPainter _layOut(
  String text,
  TextStyle style, {
  double maxWidth = double.infinity,
  int maxLines = 1,
  TextAlign align = TextAlign.left,
}) {
  return TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textAlign: align,
    maxLines: maxLines,
    ellipsis: '…',
    // A film is not a screen: the phone's text size setting does not apply.
    textScaler: TextScaler.noScaling,
  )..layout(maxWidth: maxWidth);
}

TextStyle _style(
  double size,
  FontWeight weight,
  Color color, {
  double tracking = 0,
  double height = 1.14,
  bool tabular = false,
}) {
  return TextStyle(
    fontFamily: AppTypography.fontFamily,
    fontSize: size,
    fontWeight: weight,
    color: color,
    letterSpacing: size * tracking,
    height: height,
    fontFeatures: tabular ? const [ui.FontFeature.tabularFigures()] : null,
  );
}

Color _fade(Color color, double opacity) =>
    color.withValues(alpha: color.a * opacity.clamp(0.0, 1.0));

double _unit(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

class _LabelPlace {
  const _LabelPlace(this.onRight, this.shift);

  /// Which side of its dot the name sits on.
  final bool onRight;

  /// How far it is moved down, in pill heights, to clear another name.
  final double shift;
}

/// One line of the opening title, as the fitted title broke it.
class _TitleLine {
  const _TitleLine(this.words, this.top, this.height);

  /// The line's own words; null when the title is drawn as one block.
  final String? words;
  final double top;
  final double height;
}

class _TitleBlock {
  const _TitleBlock(this.fitted, this.size, this.lines);

  /// The whole title, laid out at the size that fits.
  final TextPainter fitted;

  /// The font size it fitted at.
  final double size;
  final List<_TitleLine> lines;
}

/// One frame's worth of working: where things are and how the camera sits.
class _Shot {
  _Shot(this.layout, this.frame, this.camera, this.fit, this.head);

  final RouteFilmLayout layout;
  final RouteFilmFrame frame;
  final RouteFilmCamera camera;

  /// The camera at rest: the whole route in its box.
  final RouteFilmCamera fit;

  /// Where the head of the line is on the frame.
  final Offset head;
}

/// Draws one moment of a route film.
///
/// The same painter draws the preview on screen and every frame of the
/// finished video, so what the rider sees is what gets shared. It measures
/// everything as a share of the frame, so it draws the same film at any size.
///
/// Back to front: the canvas, with its light and two sheets of contour lines
/// and a grid that slide past at different speeds as the camera moves; the
/// route; the photos; the dark edges and the grain; the words.
class RouteFilmPainter extends CustomPainter {
  RouteFilmPainter({
    required this.script,
    required this.photos,
    required this.position,
    required this.cache,
  }) : super(repaint: position);

  final RouteFilmScript script;

  /// The photos, decoded, in film order. Fewer than the script expects is
  /// fine: a card with no photo is left out.
  final List<ui.Image> photos;

  /// Where in the film to draw, 0 to 1.
  final ValueListenable<double> position;

  final RouteFilmPaintCache cache;

  @override
  void paint(Canvas canvas, Size size) => paintFrame(canvas, size, position.value);

  @override
  bool shouldRepaint(RouteFilmPainter old) =>
      !identical(old.script, script) ||
      !identical(old.photos, photos) ||
      !identical(old.position, position);

  /// Draws the film at [t], 0 to 1, filling [size].
  void paintFrame(Canvas canvas, Size size, double t) {
    if (size.isEmpty) return;
    final layout = RouteFilmLayout(size);
    final frame = script.timeline.at(t);
    final path = script.path;
    final camera = RouteFilmCamera.at(path, layout, frame);
    final shot = _Shot(
      layout,
      frame,
      camera,
      RouteFilmCamera.fit(path.bounds, layout.routeBox),
      camera.toScreen(path.pointAt(frame.routeProgress)),
    );

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    _ground(canvas, shot);
    _route(canvas, shot);
    if (frame.routeDim > 0) {
      canvas.drawRect(Offset.zero & size,
          Paint()..color = _fade(RouteFilmPalette.ground, 0.74 * frame.routeDim));
    }
    for (final photo in frame.photos) {
      if (photo.index < photos.length) {
        _photo(canvas, layout, photos[photo.index], photo);
      }
    }
    _shade(canvas, layout);
    _grain(canvas, layout, frame);
    _titleCard(canvas, layout, frame);
    _header(canvas, layout, frame);
    _footer(canvas, layout, frame);
    _ending(canvas, layout, frame);
    canvas.restore();
  }

  // ── Background ────────────────────────────────────────────────────────────

  void _ground(Canvas canvas, _Shot shot) {
    final layout = shot.layout;
    final frame = shot.frame;
    final size = layout.size;
    final rect = Offset.zero & size;
    final box = layout.routeBox;
    final ink = RouteFilmPalette.ink;
    canvas.drawRect(rect, Paint()..color = RouteFilmPalette.ground);

    // The light: a soft lift that leans towards the head while the camera is
    // with it, so the canvas is never a flat black.
    final lit = Offset.lerp(box.center, shot.head, 0.30 * frame.follow)!;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          lit,
          size.longestSide * 0.62,
          [RouteFilmPalette.groundLift, _fade(RouteFilmPalette.groundLift, 0)],
        ),
    );

    // Depth. Each sheet sees a share of the camera's move: the far contours
    // barely stir, the near ones more, the grid nearly as much as the route.
    final zoom = shot.camera.scale / shot.fit.scale;
    final look = (box.center - shot.camera.offset) / shot.camera.scale;
    final home = script.path.bounds.center;
    final hair = math.max(1.0, layout.px(0.0014));

    void sheet(double depth, void Function(double scale, Offset origin) draw) {
      final scale = shot.fit.scale * (1 + (zoom - 1) * depth);
      final at = home + (look - home) * depth;
      draw(scale, box.center - at * scale);
    }

    for (final (layer, depth, strength) in const [(0, 0.22, 0.042), (1, 0.50, 0.062)]) {
      sheet(depth, (scale, origin) {
        canvas.save();
        canvas.translate(origin.dx, origin.dy);
        canvas.scale(scale);
        canvas.drawPath(
          _contours(shot, layer),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = hair / scale
            ..color = _fade(ink, strength),
        );
        canvas.restore();
      });
    }

    sheet(0.78, (scale, origin) {
      const every = 0.09;
      final gap = every * scale;
      if (gap < 4) return;
      final cols = (size.width / gap).ceil() + 2;
      final rows = (size.height / gap).ceil() + 2;
      final count = cols * rows;
      if (count > 6000) return;
      if (cache._grid.length < count * 2) cache._grid = Float32List(count * 2);
      final dots = cache._grid;
      final left = origin.dx % gap - gap;
      final top = origin.dy % gap - gap;
      var n = 0;
      for (var r = 0; r < rows; r++) {
        for (var c = 0; c < cols; c++) {
          dots[n++] = left + c * gap;
          dots[n++] = top + r * gap;
        }
      }
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(dots, 0, count * 2),
        Paint()
          ..strokeWidth = layout.px(0.0034)
          ..strokeCap = StrokeCap.round
          ..color = _fade(ink, 0.10),
      );
    });

    // A broad band of light crossing the frame, corner to corner, once in
    // the film.
    final way = Offset(size.width, size.height * 0.55);
    final unit = way / way.distance;
    final span = size.width * unit.dx + size.height * unit.dy;
    final mid = unit * (span * (-0.35 + 1.7 * frame.t));
    final reach = unit * (span * 0.28);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          mid - reach,
          mid + reach,
          [_fade(ink, 0), _fade(ink, 0.05), _fade(ink, 0)],
          const [0, 0.5, 1],
        ),
    );
  }

  /// Contour lines, like the ground on a walking map, in the route's own
  /// units. Seeded by the ride, so a ride always gets the same ground.
  ui.Path _contours(_Shot shot, int layer) {
    final layout = shot.layout;
    final key = '${(layout.w / layout.h).toStringAsFixed(3)}|$layer';
    return cache._contours[key] ??= () {
      final fit = shot.fit;
      // Enough ground to cover the frame wherever the camera takes it.
      final centre = (layout.size.center(Offset.zero) - fit.offset) / fit.scale;
      final halfW = layout.w / fit.scale / 2 + 0.3;
      final halfH = layout.h / fit.scale / 2 + 0.3;
      final seed =
          script.spec.title.hashCode ^ script.path.points.length ^ (layer * 7919);
      final random = math.Random(seed & 0x3fffffff);
      final hills = (halfW * halfH * 4 / 1.1).round().clamp(4, 9);
      final path = ui.Path();
      for (var hill = 0; hill < hills; hill++) {
        final at = Offset(
          centre.dx + (random.nextDouble() * 2 - 1) * halfW,
          centre.dy + (random.nextDouble() * 2 - 1) * halfH,
        );
        final stretch = 0.8 + 0.5 * random.nextDouble();
        final p1 = random.nextDouble() * math.pi * 2;
        final p2 = random.nextDouble() * math.pi * 2;
        final p3 = random.nextDouble() * math.pi * 2;
        final rings = 4 + random.nextInt(3);
        for (var ring = 0; ring < rings; ring++) {
          final radius = 0.09 + 0.10 * ring;
          const steps = 56;
          for (var s = 0; s <= steps; s++) {
            final a = s / steps * math.pi * 2;
            final wobble = 1 +
                0.11 * math.sin(a * 2 + p1 + ring * 0.21) +
                0.06 * math.sin(a * 3 + p2 - ring * 0.17) +
                0.03 * math.sin(a * 5 + p3);
            final x = at.dx + math.cos(a) * radius * wobble * stretch;
            final y = at.dy + math.sin(a) * radius * wobble / stretch;
            if (s == 0) {
              path.moveTo(x, y);
            } else {
              path.lineTo(x, y);
            }
          }
          path.close();
        }
      }
      return path;
    }();
  }

  /// Darkens the edges, and the bands the words sit in, so they read over
  /// whatever the route does behind them. While the camera is close the
  /// route runs off under these bands and fades as it goes.
  void _shade(Canvas canvas, RouteFilmLayout layout) {
    final size = layout.size;
    final rect = Offset.zero & size;
    final ground = RouteFilmPalette.ground;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          rect.center,
          size.longestSide * 0.72,
          [_fade(ground, 0), _fade(ground, 0.66)],
          const [0.52, 1.0],
        ),
    );
    // Each band is darkest behind its words and lets go slowly towards the
    // route, so there is no edge to see.
    final header = layout.header;
    final top = header.bottom + layout.h * 0.09;
    canvas.drawRect(
      Rect.fromLTRB(0, 0, size.width, top),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, top),
          [
            _fade(ground, 0.95),
            _fade(ground, 0.88),
            _fade(ground, 0.74),
            _fade(ground, 0.42),
            _fade(ground, 0.12),
            _fade(ground, 0),
          ],
          [
            0,
            header.top / top,
            (header.bottom - header.height * 0.3) / top,
            header.bottom / top,
            (header.bottom + layout.h * 0.04) / top,
            1,
          ],
        ),
    );
    final footer = layout.footer;
    final bottom = footer.top - layout.h * 0.09;
    final depth = size.height - bottom;
    canvas.drawRect(
      Rect.fromLTRB(0, bottom, size.width, size.height),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height),
          Offset(0, bottom),
          [
            _fade(ground, 0.95),
            _fade(ground, 0.88),
            _fade(ground, 0.76),
            _fade(ground, 0.42),
            _fade(ground, 0.12),
            _fade(ground, 0),
          ],
          [
            0,
            (size.height - footer.bottom) / depth,
            (size.height - footer.top - footer.height * 0.3) / depth,
            (size.height - footer.top) / depth,
            (size.height - footer.top + layout.h * 0.04) / depth,
            1,
          ],
        ),
    );
  }

  /// A very light grain over the picture. The specks are placed from the
  /// frame's number, so frame 120 has the same grain in the preview, in the
  /// film, and at every size.
  void _grain(Canvas canvas, RouteFilmLayout layout, RouteFilmFrame frame) {
    const count = 2200;
    if (cache._grain.length != count * 2) cache._grain = Float32List(count * 2);
    final specks = cache._grain;
    var seed = (frame.index * 2654435761 + 97) & 0x7fffffff;
    for (var i = 0; i < count; i++) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      specks[i * 2] = seed / 0x7fffffff * layout.w;
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      specks[i * 2 + 1] = seed / 0x7fffffff * layout.h;
    }
    final paint = Paint()
      ..strokeWidth = layout.px(0.0019)
      ..strokeCap = StrokeCap.square;
    canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(specks, 0, count),
        paint..color = _fade(RouteFilmPalette.ink, 0.055));
    canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(specks, count),
        paint..color = const Color.fromRGBO(0, 0, 0, 0.12));
  }

  // ── The route ─────────────────────────────────────────────────────────────

  ui.Path _line(List<Offset> points, RouteFilmCamera camera) {
    final path = ui.Path();
    for (var i = 0; i < points.length; i++) {
      final p = camera.toScreen(points[i]);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    return path;
  }

  /// The whole route part way into the lime bar of the Flettra mark. The
  /// start of the line goes first and the rest follows it in.
  ui.Path _folded(_Shot shot, double fold) {
    final points = script.path.points;
    final bar = shot.layout.markBar;
    final path = ui.Path();
    for (var i = 0; i < points.length; i++) {
      final along = script.path.fractionAt(i);
      final x = _unit(fold * 1.3 - 0.3 * along);
      final local = x * x * (3 - 2 * x);
      final p = Offset.lerp(
        shot.camera.toScreen(points[i]),
        Offset(bar.left + bar.width * along, bar.center.dy),
        local,
      )!;
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    return path;
  }

  Paint _stroke(Color color, double width) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = color;

  Paint _glow(Offset at, double radius, Color color, double strength) => Paint()
    ..shader = ui.Gradient.radial(
        at, radius, [_fade(color, strength), _fade(color, 0)]);

  void _route(Canvas canvas, _Shot shot) {
    final layout = shot.layout;
    final frame = shot.frame;
    final camera = shot.camera;
    final path = script.path;
    final lime = RouteFilmPalette.line;
    final ink = RouteFilmPalette.ink;
    final ground = RouteFilmPalette.ground;
    final fold = frame.collapse;
    // The dots and rings leave as the line starts to fold away.
    final pins = 1 - _unit(fold * 5);
    final width = layout.px(0.0085);
    final progress = frame.routeProgress;

    // The whole way, faintly: where the ride is going before it gets there.
    if (frame.ghost > 0 && progress < 1) {
      canvas.drawPath(_line(path.points, camera),
          _stroke(_fade(ink, 0.11 * frame.ghost), layout.px(0.0038)));
    }

    if (fold > 0) {
      final folded = _folded(shot, fold);
      final bar = layout.markBar;
      final thick = width + (bar.height - width) * fold;
      canvas.drawPath(folded, _stroke(_fade(lime, 0.09 * (1 - fold)), thick * 4.2));
      canvas.drawPath(folded, _stroke(_fade(lime, 0.16 * (1 - fold)), thick * 2.3));
      canvas.drawPath(folded, _stroke(lime, thick));
    } else if (progress > 0) {
      final drawn = _line(path.upTo(progress), camera);
      // Two wide soft passes under the line stand in for a glow: cheap to
      // draw on every frame, and the same on every phone.
      canvas.drawPath(drawn, _stroke(_fade(lime, 0.09), width * 4.2));
      canvas.drawPath(drawn, _stroke(_fade(lime, 0.16), width * 2.3));
      canvas.drawPath(drawn, _stroke(lime, width));
    }

    final head = shot.head;

    // The trail of light behind the head: three passes, each shorter and
    // wider than the last, so it is broad and bright at the head and thins
    // to nothing behind. Its length is in pixels, whatever the zoom.
    if (frame.head > 0 && progress > 0 && fold <= 0) {
      final reach = layout.px(0.26) / camera.scale / path.length;
      for (final (share, wide, strength) in const [
        (1.0, 1.0, 0.55),
        (0.55, 1.55, 0.70),
        (0.25, 2.10, 0.90),
      ]) {
        final tail = path.between(math.max(0.0, progress - reach * share), progress);
        if (tail.length < 2) continue;
        final from = camera.toScreen(tail.first);
        if ((from - head).distance <= 0.5) continue;
        canvas.drawPath(
          _line(tail, camera),
          _stroke(ink, width * wide)
            ..shader = ui.Gradient.linear(
              head,
              from,
              [_fade(ink, strength * frame.head), _fade(lime, 0)],
            ),
        );
      }
    }

    if (pins > 0) {
      // Stops: a ring spreads as the head goes by, and a small ring stays.
      for (var i = 0; i < path.stops.length && i < frame.stops.length; i++) {
        final shown = frame.stops[i];
        if (shown <= 0) continue;
        final at = camera.toScreen(path.stops[i].point);
        final r = layout.px(0.0095) * routeFilmPop(shown);
        final pulse = i < frame.stopPulses.length ? frame.stopPulses[i] : 1.0;
        if (pulse > 0 && pulse < 1) {
          final spread = routeFilmEaseOut(pulse);
          canvas.drawCircle(
            at,
            r + layout.px(0.055) * spread,
            _stroke(_fade(lime, 0.60 * (1 - spread) * pins), layout.px(0.0036)),
          );
        }
        canvas.drawCircle(at, r, Paint()..color = _fade(ground, pins));
        canvas.drawCircle(
            at, r, _stroke(_fade(ink, shown * pins), layout.px(0.0034)));
      }

      final start = camera.toScreen(path.start);
      final end = camera.toScreen(path.end);

      // The start dot drops in, and a soft ring spreads from where it lands.
      if (frame.startPin > 0) {
        final burst = frame.startBurst;
        if (burst > 0 && burst < 1) {
          final spread = routeFilmEaseOut(burst);
          canvas.drawCircle(start, layout.px(0.10) * spread,
              _glow(start, layout.px(0.10) * spread, ink, 0.14 * (1 - spread) * pins));
          canvas.drawCircle(
            start,
            layout.px(0.0135) + layout.px(0.06) * spread,
            _stroke(_fade(ink, 0.45 * (1 - spread) * pins), layout.px(0.0034)),
          );
        }
        final drop = frame.startDrop;
        final at = start - Offset(0, layout.px(0.07) * drop);
        final seen = (1 - drop * drop) * pins;
        final r = layout.px(0.0135) * frame.startPin;
        canvas.drawCircle(
            at, r + layout.px(0.005), Paint()..color = _fade(ground, seen));
        canvas.drawCircle(at, r, Paint()..color = _fade(ink, seen));
      }

      // The end dot arrives with a burst: a flash, and two rings.
      if (frame.endPin > 0) {
        final r = layout.px(0.0155) * frame.endPin;
        final pulse = frame.endPulse;
        if (pulse > 0 && pulse < 1) {
          final flash = 1 - routeFilmEaseOut(pulse * 1.8);
          if (flash > 0) {
            canvas.drawCircle(end, layout.px(0.13),
                _glow(end, layout.px(0.13), lime, 0.38 * flash * pins));
          }
          final spread = routeFilmEaseOut(pulse);
          canvas.drawCircle(
            end,
            r + layout.px(0.085) * spread,
            _stroke(_fade(lime, 0.60 * (1 - spread) * pins), layout.px(0.004)),
          );
          final late = _unit(pulse * 1.35 - 0.35);
          if (late > 0) {
            final second = routeFilmEaseOut(late);
            canvas.drawCircle(
              end,
              r + layout.px(0.055) * second,
              _stroke(_fade(lime, 0.40 * (1 - second) * pins), layout.px(0.003)),
            );
          }
        }
        if (path.closes) {
          // Home again: the end is a lime ring round the start dot.
          canvas.drawCircle(start, r + layout.px(0.010),
              _stroke(_fade(lime, pins), layout.px(0.006)));
        } else {
          canvas.drawCircle(
              end, r + layout.px(0.006), Paint()..color = _fade(ground, pins));
          canvas.drawCircle(end, r, Paint()..color = _fade(lime, pins));
          canvas.drawCircle(end, r * 0.36, Paint()..color = _fade(ground, pins));
        }
      }
    }

    // The head: a wide soft glow, a tighter one, and a bright point, with
    // the faintest beat to it.
    if (frame.head > 0 && fold <= 0) {
      final beat = 1 + 0.05 * math.sin(frame.seconds * 7.0);
      final wide = layout.px(0.085) * beat;
      canvas.drawCircle(head, wide, _glow(head, wide, lime, 0.26 * frame.head));
      final tight = layout.px(0.04);
      canvas.drawCircle(head, tight, _glow(head, tight, lime, 0.55 * frame.head));
      canvas.drawCircle(head, layout.px(0.0115) * (0.5 + 0.5 * frame.head),
          Paint()..color = _fade(ink, frame.head));
    }

    if (frame.labels > 0) _labels(canvas, shot);
  }

  // ── Place names ───────────────────────────────────────────────────────────

  TextPainter _labelWords(RouteFilmLayout layout, String name, bool strong) =>
      cache._words(
        name,
        _style(layout.px(0.030), strong ? FontWeight.w700 : FontWeight.w600,
            RouteFilmPalette.ink,
            tracking: -0.005, height: 1.2),
        maxWidth: layout.px(0.40),
      );

  /// The names the film shows, in riding order: start, stops, end.
  List<({String name, Offset point, bool strong})> _named() {
    final path = script.path;
    final spec = script.spec;
    final start = spec.startName.trim();
    final end = spec.endName.trim();
    return [
      (name: start, point: path.start, strong: true),
      for (final s in path.stops) (name: s.name, point: s.point, strong: false),
      // A loop names its one place once.
      (name: path.closes || end == start ? '' : end, point: path.end, strong: true),
    ];
  }

  Rect _pill(RouteFilmLayout layout, Offset dot, Size words, _LabelPlace place) {
    final padH = layout.px(0.017);
    final padV = layout.px(0.009);
    // A name moved up or down a row tucks in close to its dot, so it still
    // reads as that dot's name.
    final gap = layout.px(place.shift == 0 ? 0.026 : 0.004);
    final width = words.width + padH * 2;
    final height = words.height + padV * 2;
    final left = place.onRight ? dot.dx + gap : dot.dx - gap - width;
    final top = dot.dy - height / 2 + place.shift * (height + layout.px(0.008));
    return Rect.fromLTWH(left, top, width, height);
  }

  /// Which side of its dot each name sits on, decided once from where the
  /// route rests so a name never jumps sides while the camera moves.
  ///
  /// Each name takes the place that covers the least of the line and none of
  /// the names before it: beside its dot if it can, a row up or down if not.
  List<_LabelPlace> _places(_Shot shot) {
    final layout = shot.layout;
    final key = '${layout.w.round()}x${layout.h.round()}';
    return cache._labels[key] ??= () {
      final path = script.path;
      final fit = shot.fit;
      const samples = 240;
      final line = [
        for (var i = 0; i <= samples; i++) fit.toScreen(path.pointAt(i / samples)),
      ];
      final reach = layout.px(0.012);
      final taken = <Rect>[];
      final out = <_LabelPlace>[];
      for (final item in _named()) {
        if (item.name.isEmpty) {
          out.add(const _LabelPlace(true, 0));
          continue;
        }
        final dot = fit.toScreen(item.point);
        final words = _labelWords(layout, item.name, item.strong).size;
        final rightFirst = dot.dx < layout.w * 0.56;
        var chosen = _LabelPlace(rightFirst, 0);
        var lowest = double.infinity;
        for (final shift in const [0.0, 1.0, -1.0]) {
          for (final onRight in [rightFirst, !rightFirst]) {
            final place = _LabelPlace(onRight, shift);
            final rect = _pill(layout, dot, words, place);
            final cover = rect.inflate(reach);
            var cost = shift.abs() * 6 + (onRight == rightFirst ? 0 : 1);
            for (final p in line) {
              if (cover.contains(p)) cost += 1;
            }
            if (rect.left < layout.w * 0.03 || rect.right > layout.w * 0.97) {
              cost += 500;
            }
            if (taken.any((t) => t.inflate(reach).overlaps(rect))) cost += 1000;
            if (cost < lowest) {
              lowest = cost;
              chosen = place;
            }
          }
        }
        taken.add(_pill(layout, dot, words, chosen));
        out.add(chosen);
      }
      return out;
    }();
  }

  void _labels(Canvas canvas, _Shot shot) {
    final layout = shot.layout;
    final frame = shot.frame;
    final named = _named();
    final places = _places(shot);
    final leaving = 1 - _unit(frame.collapse * 5);
    // Names keep clear of the words at the top and bottom: as the camera
    // carries one towards them it fades, and it is gone before it gets there.
    final ceiling = layout.header.bottom;
    final floor = layout.footer.top;
    final margin = layout.px(0.05);

    for (var i = 0; i < named.length; i++) {
      final item = named[i];
      if (item.name.isEmpty) continue;
      final double shown;
      if (i == 0) {
        shown = frame.startLabel;
      } else if (i == named.length - 1) {
        shown = frame.endLabel;
      } else {
        shown = i - 1 < frame.stops.length ? frame.stops[i - 1] : 0;
      }
      if (shown <= 0) continue;

      final dot = shot.camera.toScreen(item.point);
      // Off the frame while the camera is close: nothing to draw.
      if (dot.dx < -layout.w * 0.2 ||
          dot.dx > layout.w * 1.2 ||
          dot.dy < ceiling - layout.h * 0.05 ||
          dot.dy > floor + layout.h * 0.05) {
        continue;
      }
      final words = _labelWords(layout, item.name, item.strong);
      var rect = _pill(layout, dot, words.size, places[i]);
      // Keep the whole name on the frame when the dot is near an edge.
      final minLeft = layout.w * 0.03;
      final maxLeft = layout.w * 0.97 - rect.width;
      if (maxLeft > minLeft) {
        rect = rect.shift(Offset(rect.left.clamp(minLeft, maxLeft) - rect.left, 0));
      }
      final room =
          _unit(math.min(rect.top - ceiling, floor - rect.bottom) / margin);
      // And of the opening title: no name is written across it.
      final opacity = routeFilmEaseOut(shown * 1.5) *
          frame.labels *
          leaving *
          room *
          (1 - frame.titleCard);
      if (opacity <= 0.003) continue;

      // It springs out from its dot: small and close, then a touch past its
      // size and back.
      final spring = 0.70 + 0.30 * routeFilmPop(shown);
      final slide = (places[i].onRight ? -1 : 1) *
          layout.px(0.022) *
          (1 - routeFilmEaseOut(shown));
      canvas.save();
      canvas.translate(rect.center.dx + slide, rect.center.dy);
      canvas.scale(spring);
      canvas.translate(-rect.center.dx, -rect.center.dy);
      final shape = RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2));
      canvas.drawRRect(shape,
          Paint()..color = _fade(RouteFilmPalette.ground, 0.80 * opacity));
      canvas.drawRRect(
          shape,
          _stroke(_fade(RouteFilmPalette.ink, 0.16 * opacity),
              math.max(1, layout.px(0.0016))));
      _paintWords(
          canvas,
          words,
          Offset(rect.left + (rect.width - words.width) / 2,
              rect.top + (rect.height - words.height) / 2),
          opacity);
      canvas.restore();
    }
  }

  // ── Words ─────────────────────────────────────────────────────────────────

  void _paintWords(Canvas canvas, TextPainter words, Offset at, double opacity) {
    if (opacity <= 0.003) return;
    if (opacity >= 0.997) {
      words.paint(canvas, at);
      return;
    }
    canvas.saveLayer((at & words.size).inflate(4),
        Paint()..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0)));
    words.paint(canvas, at);
    canvas.restore();
  }

  /// The short lime bar that goes with the ride's name. It draws itself from
  /// the left as [grow] goes 0 to 1.
  void _dash(Canvas canvas, RouteFilmLayout layout, Offset at, double opacity,
      [double grow = 1]) {
    if (opacity <= 0.003 || grow <= 0) return;
    final height = layout.px(0.0085);
    final rect = Rect.fromLTWH(
        at.dx, at.dy, math.max(height, layout.px(0.058) * grow), height);
    canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)),
        Paint()..color = _fade(RouteFilmPalette.line, opacity));
  }

  static const double _titleTracking = -0.035;

  TextStyle _titleStyle(double size, [double tracking = _titleTracking]) =>
      _style(size, FontWeight.w800, RouteFilmPalette.ink,
          tracking: tracking, height: 1.06);

  /// The ride's name, as large as fits in three lines, and the lines it
  /// broke into.
  _TitleBlock _title(RouteFilmLayout layout) {
    final key = '${layout.w.round()}x${layout.h.round()}';
    return cache._titles[key] ??= () {
      final width = layout.safe.width;
      final text = script.spec.title;
      late TextPainter fitted;
      var size = 0.0;
      for (final share in const [0.094, 0.082, 0.071, 0.062]) {
        size = layout.px(share);
        fitted = cache._words(text, _titleStyle(size), maxWidth: width, maxLines: 3);
        if (!fitted.didExceedMaxLines) break;
      }
      final lines = <_TitleLine>[];
      // A title cut short with "…" has a last line that is not in the text,
      // so it is revealed whole instead of line by line.
      if (!fitted.didExceedMaxLines) {
        for (final m in fitted.computeLineMetrics()) {
          final top = m.baseline - m.ascent;
          final range = fitted.getLineBoundary(fitted.getPositionForOffset(
              Offset(m.left + m.width / 2, top + m.height / 2)));
          if (range.start < 0 || range.end > text.length) continue;
          final words = text.substring(range.start, range.end).trim();
          if (words.isEmpty) continue;
          lines.add(_TitleLine(words, top, m.height));
        }
      }
      if (lines.isEmpty) lines.add(_TitleLine(null, 0, fitted.height));
      return _TitleBlock(fitted, size, lines);
    }();
  }

  void _titleCard(Canvas canvas, RouteFilmLayout layout, RouteFilmFrame frame) {
    if (frame.titleCard <= 0.003) return;
    final left = layout.safe.left;
    final leaving = frame.dock;
    var y = layout.titleCardTop;

    _dash(canvas, layout, Offset(left, y - leaving * layout.px(0.05)),
        1 - leaving, routeFilmEaseOut(frame.titleReveal * 2.4));
    y += layout.px(0.040);

    // Each line slides up out of its own mask, the next a beat behind, with
    // its letters drawing together as it lands. They leave the same way,
    // upwards.
    final title = _title(layout);
    final count = title.lines.length;
    const beat = 0.16;
    final span = 1 - beat * (count - 1);
    for (var i = 0; i < count; i++) {
      final line = title.lines[i];
      final landed =
          routeFilmEaseOutQuart((frame.titleReveal - beat * i) / span);
      final gone = routeFilmEaseIn(leaving * 1.2 - 0.08 * i);
      if (landed <= 0 || gone >= 1) continue;
      final top = y + line.top;
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(0, top - line.height * 0.04, layout.w,
          top + line.height * 1.14));
      final words = line.words;
      if (words == null) {
        // The whole title as one block.
        title.fitted.paint(canvas,
            Offset(left, top + line.height * (0.3 * (1 - landed) - 1.2 * gone)));
      } else {
        final slide = line.height * 1.25 * ((1 - landed) - gone);
        if (landed >= 1) {
          cache._words(words, _titleStyle(title.size)).paint(
              canvas, Offset(left, top + slide));
        } else {
          final loose = _layOut(words,
              _titleStyle(title.size, _titleTracking + 0.055 * (1 - landed)));
          loose.paint(canvas, Offset(left, top + slide));
          loose.dispose();
        }
      }
      canvas.restore();
    }
    y += title.fitted.height + layout.px(0.026);

    final date = script.spec.dateLine;
    if (date != null && date.isNotEmpty) {
      final words = cache._words(
        date,
        _style(layout.px(0.038), FontWeight.w500, RouteFilmPalette.ink2),
        maxWidth: layout.safe.width,
      );
      final shown = frame.titleDate;
      _paintWords(
          canvas,
          words,
          Offset(left,
              y + (1 - shown) * layout.px(0.014) - leaving * layout.px(0.03)),
          shown);
    }
  }

  void _header(Canvas canvas, RouteFilmLayout layout, RouteFilmFrame frame) {
    final opacity = frame.header * frame.chrome;
    if (opacity <= 0.003) return;
    final band = layout.header;
    // It settles down into the corner as the large title lifts away.
    var y = band.top - (1 - frame.header) * layout.px(0.014);
    _dash(canvas, layout, Offset(band.left, y), opacity, frame.header);
    y += layout.px(0.030);

    late TextPainter title;
    for (final share in const [0.050, 0.043]) {
      title = cache._words(
        script.spec.title,
        _style(layout.px(share), FontWeight.w700, RouteFilmPalette.ink,
            tracking: -0.022, height: 1.12),
        maxWidth: band.width,
        maxLines: 2,
      );
      if (!title.didExceedMaxLines) break;
    }
    _paintWords(canvas, title, Offset(band.left, y), opacity);
    y += title.height + layout.px(0.008);

    final date = script.spec.dateLine;
    if (date != null && date.isNotEmpty) {
      final words = cache._words(
        date,
        _style(layout.px(0.030), FontWeight.w500, RouteFilmPalette.ink2),
        maxWidth: band.width,
      );
      _paintWords(canvas, words, Offset(band.left, y), opacity);
    }
  }

  void _footer(Canvas canvas, RouteFilmLayout layout, RouteFilmFrame frame) {
    final opacity = frame.footer * frame.chrome;
    if (opacity <= 0.003) return;
    final spec = script.spec;
    final band = layout.footer;
    final rise = (1 - frame.footer) * layout.px(0.02);
    final small = _style(layout.px(0.032), FontWeight.w500, RouteFilmPalette.ink2,
        tabular: true);

    final distance = spec.distanceKm;
    final minutes = spec.durationMinutes;
    final duration = spec.durationLine;

    // The bottom line: the two places while the route draws; then, once it
    // has arrived, the numbers, one after another.
    final places = spec.placesLine;
    final items = distance == null
        ? [if (spec.ridersLabel != null) spec.ridersLabel!]
        : spec.detailItems;
    final placesWords = places.isEmpty
        ? null
        : cache._words(places, small, maxWidth: band.width);
    final itemWords = [for (final item in items) cache._words(item, small)];
    final lineHeight = placesWords?.height ??
        (itemWords.isEmpty ? layout.px(0.038) : itemWords.first.height);
    final lineTop = band.bottom - lineHeight + rise;
    if (placesWords != null) {
      // Gone just before the first number arrives, so the two never cross.
      _paintWords(
          canvas,
          placesWords,
          Offset(band.left, lineTop),
          opacity *
              (items.isEmpty
                  ? 1
                  : 1 - routeFilmEaseOut((frame.statsClock + 0.25) / 0.22)));
    }

    /// The time on the road, counting up to itself while [RouteFilmFrame.timeRoll] runs.
    void time(String settled, TextStyle style, Offset at, double seen) {
      if (minutes == null || frame.timeRoll >= 1) {
        _paintWords(canvas, cache._words(settled, style, maxWidth: band.width),
            at, seen);
        return;
      }
      final rolling = _layOut(
          routeFilmDuration(
              Duration(minutes: math.max(1, (minutes * frame.timeRoll).round()))),
          style,
          maxWidth: band.width);
      _paintWords(canvas, rolling, at, seen);
      rolling.dispose();
    }

    if (itemWords.isNotEmpty && frame.statsClock > 0) {
      final dot = cache._words('·', small);
      final gap = layout.px(0.016);
      var total = 0.0;
      for (final words in itemWords) {
        total += words.width;
      }
      total += (itemWords.length - 1) * (dot.width + gap * 2);
      if (total > band.width) {
        // Too long to set piece by piece: the one line, cut to fit.
        _paintWords(
            canvas,
            cache._words(items.join(' · '), small, maxWidth: band.width),
            Offset(band.left, lineTop),
            opacity * frame.stats);
      } else {
        var x = band.left;
        for (var i = 0; i < itemWords.length; i++) {
          final shown = frame.statsItem(i);
          final seen = opacity * shown;
          final at = Offset(0, lineTop + (1 - shown) * layout.px(0.014));
          if (i > 0) {
            _paintWords(canvas, dot, at + Offset(x + gap, 0), seen);
            x += dot.width + gap * 2;
          }
          if (items[i] == duration) {
            time(items[i], small, at + Offset(x, 0), seen);
          } else {
            _paintWords(canvas, itemWords[i], at + Offset(x, 0), seen);
          }
          x += itemWords[i].width;
        }
      }
    }

    final bigStyle = _style(layout.px(0.098), FontWeight.w800, RouteFilmPalette.ink,
        tracking: -0.03, height: 1.0, tabular: true);
    final bigBottom = lineTop - layout.px(0.012);

    if (distance == null) {
      // No distance known: the time on the road takes its place.
      if (duration == null) return;
      final height = cache._words(duration, bigStyle, maxWidth: band.width).height;
      time(duration, bigStyle, Offset(band.left, bigBottom - height),
          opacity * frame.stats);
      return;
    }

    // The counter changes on most frames, so it is laid out fresh while it
    // runs and kept once it has stopped.
    final shown = indianNumber((distance * frame.counter).round());
    final running = frame.counter > 0 && frame.counter < 1;
    final number = running
        ? _layOut(shown, bigStyle, maxWidth: band.width)
        : cache._words(shown, bigStyle, maxWidth: band.width);
    final unit = cache._words(
      'km',
      _style(layout.px(0.044), FontWeight.w600, RouteFilmPalette.ink2),
    );
    final top = bigBottom - number.height;
    _paintWords(canvas, number, Offset(band.left, top), opacity);
    final baseline =
        top + number.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    _paintWords(
        canvas,
        unit,
        Offset(
            band.left + number.width + layout.px(0.014),
            baseline -
                unit.computeDistanceToActualBaseline(TextBaseline.alphabetic)),
        opacity);
    if (running) number.dispose();
  }

  void _ending(Canvas canvas, RouteFilmLayout layout, RouteFilmFrame frame) {
    if (frame.wordmark > 0) {
      // The name slides up out of a mask under the lime bar, its letters
      // drawing together as it lands.
      const tracking = -0.045;
      final landed = routeFilmEaseOutQuart(frame.wordmark);
      final size = layout.px(0.112);
      final settled = cache._words(
        routeFilmWordmark,
        _style(size, FontWeight.w800, RouteFilmPalette.ink,
            tracking: tracking, height: 1.0),
      );
      final words = landed >= 1
          ? settled
          : _layOut(
              routeFilmWordmark,
              _style(size, FontWeight.w800, RouteFilmPalette.ink,
                  tracking: tracking + 0.07 * (1 - landed), height: 1.0),
            );
      final centre = layout.wordmarkCentre;
      final top = centre.dy - settled.height / 2;
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(0, top - settled.height * 0.05, layout.w,
          top + settled.height * 1.16));
      words.paint(
          canvas,
          Offset(centre.dx - words.width / 2,
              top + settled.height * 1.25 * (1 - landed)));
      canvas.restore();
      if (!identical(words, settled)) words.dispose();
    }
    if (frame.brandLine > 0.003) {
      final words = cache._words(
        routeFilmBrandLine,
        _style(layout.px(0.032), FontWeight.w500, RouteFilmPalette.ink2),
      );
      final centre = layout.brandLineCentre +
          Offset(0, (1 - frame.brandLine) * layout.px(0.012));
      _paintWords(
          canvas,
          words,
          Offset(centre.dx - words.width / 2, centre.dy - words.height / 2),
          frame.brandLine);
    }
  }

  // ── Photos ────────────────────────────────────────────────────────────────

  void _photo(Canvas canvas, RouteFilmLayout layout, ui.Image image,
      RouteFilmPhotoState state) {
    final box = layout.photoBox;
    final opacity = state.opacity.clamp(0.0, 1.0);
    if (opacity <= 0.003 || image.width == 0 || image.height == 0) return;

    // A card lands tilted, the other way from the one before, and settles
    // straight; it rises a little as it comes and grows a touch as it goes.
    final unsettled = 1 - state.settle;
    final lean = (state.index.isEven ? -1 : 1) * 0.075 * unsettled;
    canvas.save();
    canvas.translate(
        box.center.dx, box.center.dy + unsettled * layout.h * 0.03);
    canvas.rotate(lean);
    canvas.scale(0.93 + 0.07 * state.settle + 0.02 * state.drift);
    final card = Rect.fromCenter(
        center: Offset.zero, width: box.width, height: box.height);
    final shape = RRect.fromRectAndRadius(card, Radius.circular(layout.px(0.036)));

    // The shadow is a stack of faint, ever larger cards rather than a blur:
    // a blur this size on every frame is the slowest thing in the film.
    final shadow = Paint()..color = Color.fromRGBO(0, 0, 0, 0.075 * opacity);
    for (var i = 6; i >= 1; i--) {
      canvas.drawRRect(
          shape.inflate(layout.px(0.007) * i).shift(Offset(0, layout.px(0.018))),
          shadow);
    }

    // The photo fills the card, and drifts: slowly out, and a little across
    // or down, so a still picture is never quite still.
    final iw = image.width.toDouble(), ih = image.height.toDouble();
    final cardRatio = card.width / card.height;
    var sw = iw, sh = ih;
    if (iw / ih > cardRatio) {
      sw = ih * cardRatio;
    } else {
      sh = iw / cardRatio;
    }
    final zoom = 1.14 - 0.10 * state.drift;
    final vw = sw / zoom, vh = sh / zoom;
    final travel = (state.drift * 2 - 1) * 0.8;
    final across = state.index.isEven;
    final cx = iw / 2 + (across ? (sw - vw) / 2 * travel : 0);
    final cy = ih / 2 + (across ? 0 : (sh - vh) / 2 * travel);
    final src = Rect.fromCenter(center: Offset(cx, cy), width: vw, height: vh);

    canvas.save();
    canvas.clipRRect(shape);
    canvas.drawImageRect(
      image,
      src,
      card,
      Paint()
        ..color = Color.fromRGBO(255, 255, 255, opacity)
        ..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
    canvas.drawRRect(
        shape,
        _stroke(_fade(RouteFilmPalette.ink, 0.16 * opacity),
            math.max(1, layout.px(0.0022))));
    canvas.restore();
  }
}
