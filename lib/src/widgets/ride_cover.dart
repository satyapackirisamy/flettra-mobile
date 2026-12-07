import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme/flettra_colors.dart';
import 'network_image_widget.dart';

/// The stock photo the create-ride form used to save when the rider chose
/// nothing. A ride still carrying exactly this never had a picture picked for
/// it, so it is drawn with the placeholder like any other ride without one.
///
/// The "Road trip" theme is the same photograph; the form now saves it with a
/// marker on the end, so choosing it on purpose still shows it.
const String oldDefaultRideCover =
    'https://images.unsplash.com/photo-1469854523086-cc02fe5d8800?q=80&w=800&auto=format&fit=crop';

/// The ride's own cover picture as a full URL, or an empty string when it has
/// none and the placeholder should be drawn.
String rideCoverUrl(Object? ride) {
  if (ride is! Map) return '';
  final raw = '${ride['coverImage'] ?? ride['imageUrl'] ?? ''}'.trim();
  if (raw.isEmpty || raw == 'null' || raw == oldDefaultRideCover) return '';
  return ApiService.getFullImageUrl(raw);
}

/// A ride's cover: its picture when it has one, the drawn placeholder when it
/// does not or the picture fails to load.
class RideCover extends StatelessWidget {
  const RideCover({super.key, required this.ride, this.width, this.height, this.fit = BoxFit.cover});

  final Object? ride;
  final double? width;
  final double? height;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final url = rideCoverUrl(ride);
    final placeholder = SizedBox(width: width, height: height, child: const RideCoverPlaceholder());
    if (url.isEmpty) return placeholder;
    return SafeNetworkImage(url: url, width: width, height: height, fit: fit, errorWidget: placeholder);
  }
}

/// What a ride shows when nobody chose a picture for it: a sun over two hills
/// in the app's own greens. A drawing, never a photograph, so it cannot be
/// mistaken for a picture of the place.
///
/// It fills whatever box it is given and keeps its proportions, so the same
/// drawing serves a full-width card, a header and a small square thumbnail.
class RideCoverPlaceholder extends StatelessWidget {
  const RideCoverPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ExcludeSemantics(
      child: CustomPaint(
        painter: _PlaceholderPainter(
          sky: c.brandWash,
          sun: c.highlight,
          far: Color.alphaBlend(c.brand.withValues(alpha: 0.30), c.brandWash),
          near: Color.alphaBlend(c.brand.withValues(alpha: 0.58), c.brandWash),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _PlaceholderPainter extends CustomPainter {
  const _PlaceholderPainter({
    required this.sky,
    required this.sun,
    required this.far,
    required this.near,
  });

  final Color sky;
  final Color sun;
  final Color far;
  final Color near;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = sky);

    // Everything is placed by fractions of the box and sized by its shorter
    // side, so a wide card and a square thumbnail get the same picture.
    final unit = math.min(w, h);

    canvas.drawCircle(Offset(w * 0.27, h * 0.33), unit * 0.105, Paint()..color = sun);

    canvas.drawPath(_hill(size, peakX: 0.68, peakY: 0.30, leftX: 0.22, rightX: 1.16, round: unit * 0.10), Paint()..color = far);
    canvas.drawPath(_hill(size, peakX: 0.30, peakY: 0.52, leftX: -0.16, rightX: 0.74, round: unit * 0.08), Paint()..color = near);
  }

  /// A hill from the bottom edge up to a rounded peak and back down.
  Path _hill(
    Size size, {
    required double peakX,
    required double peakY,
    required double leftX,
    required double rightX,
    required double round,
  }) {
    final w = size.width;
    final h = size.height;
    final peak = Offset(w * peakX, h * peakY);
    final left = Offset(w * leftX, h);
    final right = Offset(w * rightX, h);

    // The points where each slope meets the rounded top.
    Offset toward(Offset from, Offset to, double distance) {
      final line = to - from;
      return from + line / line.distance * distance;
    }

    final rise = toward(peak, left, round);
    final fall = toward(peak, right, round);

    return Path()
      ..moveTo(left.dx, left.dy)
      ..lineTo(rise.dx, rise.dy)
      ..quadraticBezierTo(peak.dx, peak.dy, fall.dx, fall.dy)
      ..lineTo(right.dx, right.dy)
      ..close();
  }

  @override
  bool shouldRepaint(_PlaceholderPainter old) =>
      old.sky != sky || old.sun != sun || old.far != far || old.near != near;
}
