import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../utils/polyline.dart';

/// Draws a route's shape fitted to its box: no map tiles, so it works offline,
/// inside the shared picture, and in tests.
///
/// Points are projected flat with longitude shrunk by the cosine of the middle
/// latitude, which keeps a ride's shape true at Indian latitudes. The aspect
/// ratio is kept; the shape sits in the middle of the box.
class RecapRoutePainter extends CustomPainter {
  const RecapRoutePainter({
    required this.points,
    required this.color,
    required this.startFill,
    required this.endFill,
    this.endStroke,
    this.casing,
    this.strokeWidth = 4,
    this.dotRadius = 6,
    this.padding = AppSpacing.lg,
  });

  final List<RoutePoint> points;

  /// The route line.
  final Color color;

  /// A wider line under [color], so the route lifts off its ground.
  final Color? casing;

  final Color startFill;
  final Color endFill;

  /// A ring around the end dot, when it needs one to stand out.
  final Color? endStroke;

  final double strokeWidth;
  final double dotRadius;
  final double padding;

  /// Where each point lands inside [size]. Exposed for tests.
  static List<Offset> fit(List<RoutePoint> points, Size size, double padding) {
    if (points.isEmpty || size.isEmpty) return const [];
    var minLat = double.infinity, maxLat = -double.infinity;
    var minLng = double.infinity, maxLng = -double.infinity;
    for (final p in points) {
      minLat = math.min(minLat, p.lat);
      maxLat = math.max(maxLat, p.lat);
      minLng = math.min(minLng, p.lng);
      maxLng = math.max(maxLng, p.lng);
    }
    final midLat = (minLat + maxLat) / 2 * math.pi / 180;
    final squeeze = math.cos(midLat).abs().clamp(0.05, 1.0);
    final dx = (maxLng - minLng) * squeeze;
    final dy = maxLat - minLat;

    final pad = math.min(padding, math.min(size.width, size.height) / 2 - 1);
    final w = math.max(size.width - pad * 2, 0.0);
    final h = math.max(size.height - pad * 2, 0.0);

    double scale;
    if (dx <= 0 && dy <= 0) {
      scale = 0;
    } else if (dx <= 0) {
      scale = h / dy;
    } else if (dy <= 0) {
      scale = w / dx;
    } else {
      scale = math.min(w / dx, h / dy);
    }
    final ox = (size.width - dx * scale) / 2;
    final oy = (size.height - dy * scale) / 2;

    return [
      for (final p in points)
        Offset(
          ox + (p.lng - minLng) * squeeze * scale,
          oy + (maxLat - p.lat) * scale,
        ),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final at = fit(points, size, padding);
    if (at.isEmpty) return;

    if (at.length > 1) {
      final path = Path()..moveTo(at.first.dx, at.first.dy);
      for (final o in at.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      Paint line(Color c, double width) => Paint()
        ..color = c
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      if (casing != null) {
        canvas.drawPath(path, line(casing!, strokeWidth + 5));
      }
      canvas.drawPath(path, line(color, strokeWidth));
    }

    canvas.drawCircle(at.first, dotRadius, Paint()..color = startFill);
    if (at.length > 1) {
      canvas.drawCircle(at.last, dotRadius, Paint()..color = endFill);
      if (endStroke != null) {
        canvas.drawCircle(
          at.last,
          dotRadius - 1.5,
          Paint()
            ..color = endStroke!
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
      }
    }
  }

  @override
  bool shouldRepaint(RecapRoutePainter old) =>
      !identical(old.points, points) ||
      old.color != color ||
      old.casing != casing ||
      old.startFill != startFill ||
      old.endFill != endFill ||
      old.endStroke != endStroke ||
      old.strokeWidth != strokeWidth;
}

/// A gentle arc from bottom left to top right, for a ride with no stored route.
final List<RoutePoint> _stand = [
  for (var i = 0; i <= 24; i++)
    () {
      final t = i / 24;
      // A quadratic curve bowed towards the bottom right.
      final lng = 2 * (1 - t) * t * 0.8 + t * t * 1.0;
      final lat = 2 * (1 - t) * t * 0.15 + t * t * 0.55;
      return (lat: lat, lng: lng);
    }(),
];

/// The route of a ride, decoded and drawn; or, without one, a line from the
/// origin to the destination with both names on it.
class RecapRouteView extends StatelessWidget {
  const RecapRouteView({
    super.key,
    required this.polyline,
    required this.origin,
    required this.destination,
    required this.color,
    required this.startFill,
    required this.endFill,
    required this.labelColor,
    this.endStroke,
    this.casing,
    this.strokeWidth = 4,
    this.dotRadius = 6,
  });

  final String? polyline;
  final String origin;
  final String destination;
  final Color color;
  final Color startFill;
  final Color endFill;
  final Color? endStroke;
  final Color? casing;

  /// Place names, when they are drawn.
  final Color labelColor;
  final double strokeWidth;
  final double dotRadius;

  @override
  Widget build(BuildContext context) {
    final decoded = decodePolyline(polyline);
    final hasRoute = decoded.length > 1;
    final painter = RecapRoutePainter(
      points: hasRoute ? decoded : _stand,
      color: color,
      casing: casing,
      startFill: startFill,
      endFill: endFill,
      endStroke: endStroke,
      strokeWidth: strokeWidth,
      dotRadius: dotRadius,
      padding: hasRoute ? AppSpacing.lg : AppSpacing.xxl,
    );
    final label = AppTypography.footnote.copyWith(color: labelColor);

    return Semantics(
      image: true,
      label: 'Route from $origin to $destination',
      child: LayoutBuilder(builder: (context, box) {
        Widget name(String text) => ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * 0.6),
              child: ExcludeSemantics(
                child: Text(text,
                    style: label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            );
        return Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: painter),
            if (!hasRoute && origin.trim().isNotEmpty)
              Positioned(
                left: AppSpacing.sm,
                bottom: AppSpacing.xxs,
                child: name(origin.trim()),
              ),
            if (!hasRoute && destination.trim().isNotEmpty)
              Positioned(
                right: AppSpacing.sm,
                top: AppSpacing.xxs,
                child: name(destination.trim()),
              ),
          ],
        );
      }),
    );
  }
}
