import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/route_film.dart';
import '../motion.dart';
import '../network_image_widget.dart';

/// A photo in the film, decoded and ready to draw.
class RouteFilmPhoto {
  RouteFilmPhoto(this.image, {this.url});

  final ui.Image image;

  /// The ride chat photo it came from, when it did.
  final String? url;

  /// Tells the tiles apart while they are dragged about.
  final Key key = UniqueKey();
}

const double _tile = 64;

/// Room beside and above a tile in the film for its remove badge.
const double _badgeRoom = 10;

/// The row of photos under the preview: the ones in the film, which can be
/// dragged into order or taken out; photos from the ride chat, which a tap
/// adds; and a dashed tile that opens the phone's photo picker.
///
/// Nothing is in the film until the rider puts it there.
class RouteFilmPhotoRow extends StatelessWidget {
  const RouteFilmPhotoRow({
    super.key,
    required this.photos,
    required this.suggestions,
    required this.loadingUrl,
    required this.onAddFromGallery,
    required this.onAddSuggestion,
    required this.onRemove,
    required this.onReorder,
  });

  final List<RouteFilmPhoto> photos;

  /// Ride chat photos not in the film yet.
  final List<String> suggestions;

  /// The suggestion being fetched now, if any.
  final String? loadingUrl;

  final VoidCallback onAddFromGallery;
  final void Function(String url) onAddSuggestion;
  final void Function(RouteFilmPhoto photo) onRemove;
  final void Function(int from, int to) onReorder;

  @override
  Widget build(BuildContext context) {
    final full = photos.length >= routeFilmMaxPhotos;
    return SizedBox(
      height: _tile + _badgeRoom,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        clipBehavior: Clip.none,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (photos.isNotEmpty)
              SizedBox(
                height: _tile + _badgeRoom,
                child: ReorderableListView.builder(
                  scrollDirection: Axis.horizontal,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  clipBehavior: Clip.none,
                  buildDefaultDragHandles: false,
                  itemCount: photos.length,
                  onReorder: (from, to) {
                    Haptic.selection();
                    onReorder(from, to);
                  },
                  proxyDecorator: (child, _, __) =>
                      Material(type: MaterialType.transparency, child: child),
                  itemBuilder: (context, i) => ReorderableDelayedDragStartListener(
                    key: photos[i].key,
                    index: i,
                    child: _PickedTile(
                      photo: photos[i],
                      number: i + 1,
                      count: photos.length,
                      onRemove: () => onRemove(photos[i]),
                    ),
                  ),
                ),
              ),
            if (!full)
              for (var i = 0; i < suggestions.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: _SuggestionTile(
                    url: suggestions[i],
                    number: i + 1,
                    loading: loadingUrl == suggestions[i],
                    onTap: loadingUrl == null
                        ? () => onAddSuggestion(suggestions[i])
                        : null,
                  ),
                ),
            if (!full) _AddTile(onTap: onAddFromGallery),
          ],
        ),
      ),
    );
  }
}

/// A photo that is in the film.
class _PickedTile extends StatelessWidget {
  const _PickedTile({
    required this.photo,
    required this.number,
    required this.count,
    required this.onRemove,
  });

  final RouteFilmPhoto photo;
  final int number;
  final int count;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SizedBox(
      width: _tile + _badgeRoom,
      height: _tile + _badgeRoom,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            bottom: 0,
            child: Semantics(
              image: true,
              label: 'Photo $number of $count in the film. '
                  'Hold and drag to move it.',
              child: ClipRRect(
                borderRadius: AppRadius.cardR,
                child: SizedBox(
                  width: _tile,
                  height: _tile,
                  child: RawImage(image: photo.image, fit: BoxFit.cover),
                ),
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            child: Semantics(
              button: true,
              label: 'Remove photo $number',
              excludeSemantics: true,
              child: Pressable(
                onTap: onRemove,
                borderRadius: AppRadius.pillR,
                child: SizedBox(
                  width: 36,
                  height: 36,
                  child: Center(
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: c.photoChip,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.surface, width: 2),
                      ),
                      child:
                          Icon(Icons.close_rounded, size: 13, color: c.onPhotoChip),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A ride chat photo, offered. Dimmed until a tap puts it in the film.
class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({
    required this.url,
    required this.number,
    required this.loading,
    required this.onTap,
  });

  final String url;
  final int number;
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: 'Add ride photo $number to the film',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        borderRadius: AppRadius.cardR,
        child: ClipRRect(
          borderRadius: AppRadius.cardR,
          child: SizedBox(
            width: _tile,
            height: _tile,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: c.surfaceSunken),
                Opacity(
                  opacity: 0.55,
                  child: SafeNetworkImage(url: url, width: _tile, height: _tile),
                ),
                Center(
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration:
                        BoxDecoration(color: c.surface, shape: BoxShape.circle),
                    child: loading
                        ? Padding(
                            padding: const EdgeInsets.all(6),
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: c.ink),
                          )
                        : Icon(Icons.add_rounded, size: 18, color: c.ink),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The dashed tile that opens the phone's photo picker.
class _AddTile extends StatelessWidget {
  const _AddTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'Add photos',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        borderRadius: AppRadius.cardR,
        child: CustomPaint(
          painter: _DashedBorder(color: c.ink3, radius: AppRadius.card),
          child: SizedBox(
            width: _tile,
            height: _tile,
            child: Icon(Icons.add_rounded, size: 26, color: c.ink2),
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 1.5;
    final shape = RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(stroke / 2), Radius.circular(radius));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    const dash = 5.0, gap = 4.0;
    for (final metric in (Path()..addRRect(shape)).computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += dash + gap) {
        canvas.drawPath(metric.extractPath(at, at + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      old.color != color || old.radius != radius;
}
