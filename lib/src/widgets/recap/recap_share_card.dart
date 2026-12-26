import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../services/api_recap.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/recap_format.dart';
import 'recap_route.dart';

/// The picture a rider shares when a ride ends.
///
/// Always on the Nightshift palette, whatever theme the app is in: a dark card
/// reads well in a WhatsApp chat and on a story, and the lime only works as a
/// fill on dark. It carries the route, the numbers and at most one photo the
/// rider picked. Never money, never anyone's name.
class RecapShareCard extends StatelessWidget {
  const RecapShareCard({super.key, required this.recap, this.photo});

  /// The logical size the picture is laid out at, a 9:16 story frame.
  static const Size size = Size(360, 640);

  final RideRecap recap;

  /// A photo already decoded, so nothing is still loading at capture time.
  final ui.Image? photo;

  static const FlettraColors _c = FlettraColors.dark;

  @override
  Widget build(BuildContext context) {
    const c = _c;
    final via = recapVia(recap);
    final dates = recapDateRange(recap.startDate, recap.endDate);
    final subtitle =
        [if (via != null) via, if (dates != null) dates].join(' · ');

    final route = RecapRouteView(
      polyline: recap.routePolyline,
      origin: recap.origin,
      destination: recap.destination,
      color: c.highlight,
      startFill: c.highlight,
      endFill: c.ink,
      labelColor: c.ink2,
      strokeWidth: 3.5,
      dotRadius: 5,
    );

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          recap.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.display.copyWith(color: c.ink),
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.callout.copyWith(color: c.ink2),
          ),
        ],
      ],
    );

    return MediaQuery(
      data: const MediaQueryData(size: size, textScaler: TextScaler.noScaling),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox.fromSize(
          size: size,
          child: ColoredBox(
            color: c.surface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (photo != null)
                  SizedBox(
                    height: 300,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        RawImage(image: photo, fit: BoxFit.cover),
                        const Positioned(
                          left: AppSpacing.md,
                          top: AppSpacing.md,
                          child: _CompleteChip(),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.lg,
                        AppSpacing.lg, AppSpacing.lg, AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (photo == null) ...[
                          const Align(
                            alignment: Alignment.centerLeft,
                            child: _CompleteChip(),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Expanded(child: route),
                          const SizedBox(height: AppSpacing.md),
                          text,
                        ] else ...[
                          text,
                          const SizedBox(height: AppSpacing.sm),
                          Expanded(child: route),
                        ],
                        const SizedBox(height: AppSpacing.sm),
                        _CardNumbers(recap: recap),
                        const SizedBox(height: AppSpacing.lg),
                        Row(
                          children: [
                            Text('flettra',
                                style:
                                    AppTypography.title.copyWith(color: c.ink)),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text('Ride with us · flettra.com',
                                  textAlign: TextAlign.right,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.footnote
                                      .copyWith(color: c.ink2)),
                            ),
                          ],
                        ),
                      ],
                    ),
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

class _CompleteChip extends StatelessWidget {
  const _CompleteChip();

  @override
  Widget build(BuildContext context) {
    const c = RecapShareCard._c;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xxs),
      decoration:
          BoxDecoration(color: c.highlight, borderRadius: AppRadius.pillR),
      child: Text('Ride complete',
          style: AppTypography.caption.copyWith(color: c.onHighlight)),
    );
  }
}

class _CardNumbers extends StatelessWidget {
  const _CardNumbers({required this.recap});

  final RideRecap recap;

  @override
  Widget build(BuildContext context) {
    const c = RecapShareCard._c;
    final km = recapKm(recap.distanceKm);
    final riders = recap.riders.length;
    final cells = <(String, String)>[
      if (km != null)
        ('$km km', recap.distanceIsEstimate ? 'planned' : 'distance'),
      (recapDays(recap.days), 'on the road'),
      if (riders > 0) ('$riders', riders == 1 ? 'rider' : 'riders'),
    ];
    return Container(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.rule)),
      ),
      child: Row(
        children: [
          for (final (value, label) in cells)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.title.copyWith(color: c.ink)),
                  Text(label,
                      style: AppTypography.footnote.copyWith(color: c.ink2)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Lays [card] out at [logicalSize] in a tree of its own, never on screen,
/// paints it and returns a PNG.
///
/// Anything the card shows must already be loaded: a frame is painted once.
Future<Uint8List> renderCardToPng(
  Widget card, {
  required ui.FlutterView view,
  Size logicalSize = RecapShareCard.size,
  double pixelRatio = 3,
}) async {
  final boundary = RenderRepaintBoundary();
  final renderView = RenderView(
    view: view,
    configuration: ViewConfiguration(
      logicalConstraints: BoxConstraints.tight(logicalSize),
      devicePixelRatio: 1,
    ),
    child: RenderPositionedBox(alignment: Alignment.center, child: boundary),
  );
  final pipeline = PipelineOwner()..rootNode = renderView;
  renderView.prepareInitialFrame();

  final buildOwner = BuildOwner(focusManager: FocusManager());
  final root = RenderObjectToWidgetAdapter<RenderBox>(
    container: boundary,
    child: card,
  ).attachToRenderTree(buildOwner);
  try {
    buildOwner
      ..buildScope(root)
      ..finalizeTree();
    pipeline
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();

    final image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('The picture came out empty');
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    // Unmount the tree so nothing it holds outlives the capture.
    RenderObjectToWidgetAdapter<RenderBox>(container: boundary)
        .attachToRenderTree(buildOwner, root);
    buildOwner.finalizeTree();
  }
}
