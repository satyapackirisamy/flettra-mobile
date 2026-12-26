import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../services/nearby_poi_service.dart';

/// Place pins on the live map, by look: one bitmap however many places of a
/// kind a search finds.
final Map<String, Future<BitmapDescriptor>> _poiPinCache = {};

/// How many place pin bitmaps have been drawn and kept, for tests.
@visibleForTesting
int get poiPinCacheSize => _poiPinCache.length;

@visibleForTesting
void debugClearPoiPins() => _poiPinCache.clear();

/// A place pin for [cat]: a rounded square with a tail in the kind's colour,
/// its icon in white, a thin white edge. [highlight], the next one along
/// the route, is drawn a little larger with a white inner ring. Drawn at
/// [pixelRatio] so it is crisp, at the same on-screen size on every phone.
Future<BitmapDescriptor> poiPin(PoiCategory cat,
    {bool highlight = false, double pixelRatio = 2}) {
  final key = '${cat.key}|$highlight|$pixelRatio|${cat.colorValue}';
  return _poiPinCache.putIfAbsent(key, () async {
    final box = highlight ? 46.0 : 40.0; // the square's width
    final tail = highlight ? 7.0 : 6.0;
    final body = box - 4; // the square's height
    final w = box + 4; // room for the shadow
    // The tail's tip sits on the bottom edge: the marker's anchor.
    final h = body + tail + 2;
    final color = Color(cat.colorValue);
    const on = Color(PoiCategory.onColorValue);

    final recorder = ui.PictureRecorder();
    final canvas =
        Canvas(recorder, Rect.fromLTWH(0, 0, w * pixelRatio, h * pixelRatio));
    canvas.scale(pixelRatio);
    canvas.translate(2, 1);

    final rect = Rect.fromLTWH(0, 0, box, body);
    final radius = Radius.circular(highlight ? 12 : 10);
    // The square and its tail as one shape, so the white edge runs round both.
    final outline = Path.combine(
      PathOperation.union,
      Path()..addRRect(RRect.fromRectAndRadius(rect, radius)),
      Path()
        ..moveTo(box / 2 - 5, body - 1)
        ..lineTo(box / 2, body + tail)
        ..lineTo(box / 2 + 5, body - 1)
        ..close(),
    );

    // Shadow
    canvas.drawPath(
      outline.shift(const Offset(0, 2)),
      Paint()
        ..color = const Color(0x33000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawPath(outline, Paint()..color = color);
    canvas.drawPath(
      outline,
      Paint()
        ..color = on
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    if (highlight) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect.deflate(4), const Radius.circular(8)),
        Paint()
          ..color = on.withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    final icon = cat.icon;
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          color: on,
          fontSize: highlight ? 24 : 20,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, rect.center - Offset(tp.width / 2, tp.height / 2));

    final img = await recorder
        .endRecording()
        .toImage((w * pixelRatio).ceil(), (h * pixelRatio).ceil());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return BitmapDescriptor.bytes(data!.buffer.asUint8List(),
        imagePixelRatio: pixelRatio);
  });
}
