import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../services/route_film_exporter.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/route_film.dart';
import '../motion.dart';
import 'route_film_painter.dart';

/// Makes the film while the rider watches it come together, and answers the
/// finished film, or null when it was cancelled or given up on.
///
/// The sheet cannot be swiped away: leaving goes through Cancel, so a film is
/// never left half made.
Future<RouteFilmExport?> showRouteFilmExportSheet(
  BuildContext context, {
  required RouteFilmExporter exporter,
  required RouteFilmScript script,
  required List<ui.Image> photos,
  VoidCallback? onShareRecap,
}) {
  return showModalBottomSheet<RouteFilmExport>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    isScrollControlled: true,
    builder: (_) => RouteFilmExportSheet(
      exporter: exporter,
      script: script,
      photos: photos,
      onShareRecap: onShareRecap,
    ),
  );
}

enum _Stage { making, failed, unsupported, paused }

class RouteFilmExportSheet extends StatefulWidget {
  const RouteFilmExportSheet({
    super.key,
    required this.exporter,
    required this.script,
    required this.photos,
    this.onShareRecap,
  });

  final RouteFilmExporter exporter;
  final RouteFilmScript script;
  final List<ui.Image> photos;

  /// Shares the recap picture instead, for a phone that cannot make video.
  final VoidCallback? onShareRecap;

  @override
  State<RouteFilmExportSheet> createState() => _RouteFilmExportSheetState();
}

/// How long Cancel waits before it takes a tap. It comes up where "Share
/// film" was, so without this a quick double tap would start the film and
/// stop it again at once.
const Duration routeFilmCancelGrace = Duration(milliseconds: 600);

class _RouteFilmExportSheetState extends State<RouteFilmExportSheet>
    with WidgetsBindingObserver {
  _Stage _stage = _Stage.making;
  RouteFilmQuality _quality = RouteFilmQuality.full;
  RouteFilmProgress? _progress;
  RouteFilmCancelToken? _token;
  bool _closing = false;

  /// False for [routeFilmCancelGrace] after the sheet comes up.
  bool _cancelArmed = false;
  Timer? _armTimer;

  /// Where the small preview is: it follows the frame being made.
  final ValueNotifier<double> _position = ValueNotifier<double>(0);
  final RouteFilmPaintCache _cache = RouteFilmPaintCache();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _armTimer = Timer(routeFilmCancelGrace, () {
      if (mounted) setState(() => _cancelArmed = true);
    });
    _start(RouteFilmQuality.full);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _armTimer?.cancel();
    _token?.cancel();
    _position.dispose();
    _cache.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Behind another app the phone stops both the drawing and the encoder.
    // Stopping cleanly and saying so beats a film that silently never ends.
    if (state == AppLifecycleState.paused && _stage == _Stage.making) {
      _token?.cancel(RouteFilmStopReason.appPaused);
    }
  }

  Future<void> _start(RouteFilmQuality quality) async {
    final token = RouteFilmCancelToken();
    setState(() {
      _stage = _Stage.making;
      _quality = quality;
      _progress = null;
      _token = token;
    });
    _position.value = 0;
    try {
      final export = await widget.exporter.export(
        script: widget.script,
        photos: widget.photos,
        quality: quality,
        cancel: token,
        onProgress: (p) {
          if (!mounted || _token != token) return;
          _position.value = p.fraction;
          setState(() => _progress = p);
        },
      );
      if (!mounted || _token != token) return;
      unawaited(Haptic.success());
      Navigator.of(context).pop(export);
    } on RouteFilmStopped catch (stopped) {
      if (!mounted || _token != token) return;
      if (stopped.reason == RouteFilmStopReason.appPaused) {
        setState(() => _stage = _Stage.paused);
      } else if (!_closing) {
        _closing = true;
        Navigator.of(context).pop();
      }
    } on RouteFilmExportFailure catch (failure) {
      if (!mounted || _token != token) return;
      if (failure.unsupported && quality == RouteFilmQuality.full) {
        // The encoder turned the full size down; many take the smaller one.
        unawaited(_start(RouteFilmQuality.small));
        return;
      }
      unawaited(Haptic.warning());
      setState(() =>
          _stage = failure.unsupported ? _Stage.unsupported : _Stage.failed);
    } catch (_) {
      if (!mounted || _token != token) return;
      unawaited(Haptic.warning());
      setState(() => _stage = _Stage.failed);
    }
  }

  void _cancel() {
    if (_stage == _Stage.making) {
      _token?.cancel();
    } else if (!_closing) {
      _closing = true;
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = switch (_stage) {
      _Stage.making => _Making(
          key: const ValueKey('making'),
          script: widget.script,
          photos: widget.photos,
          position: _position,
          cache: _cache,
          progress: _progress,
          smaller: _quality == RouteFilmQuality.small ||
              _progress?.quality == RouteFilmQuality.small,
          onCancel: _cancelArmed ? _cancel : null,
        ),
      _Stage.failed => _Problem(
          key: const ValueKey('failed'),
          title: "Couldn't make the film",
          message: 'Something went wrong while making the video. '
              'Nothing was shared.',
          primaryLabel: 'Try again',
          onPrimary: () => _start(_quality),
          secondaryLabel: _quality == RouteFilmQuality.full
              ? 'Try a smaller size'
              : null,
          onSecondary: () => _start(RouteFilmQuality.small),
          onClose: _cancel,
        ),
      _Stage.unsupported => _Problem(
          key: const ValueKey('unsupported'),
          title: "This phone can't make the film",
          message: widget.onShareRecap == null
              ? "Its video encoder isn't able to make this film."
              : "Its video encoder isn't able to make this film. "
                  'You can share the recap picture instead.',
          primaryLabel:
              widget.onShareRecap == null ? null : 'Share recap picture',
          onPrimary: () {
            final share = widget.onShareRecap;
            _cancel();
            share?.call();
          },
          onClose: _cancel,
        ),
      _Stage.paused => _Problem(
          key: const ValueKey('paused'),
          title: 'The film stopped',
          message: 'Flettra has to stay open while the film is made. '
              'Nothing was shared.',
          primaryLabel: 'Try again',
          onPrimary: () => _start(_quality),
          onClose: _cancel,
        ),
    };

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, AppSpacing.md),
          // With large text the sheet can be taller than a small phone.
          child: SingleChildScrollView(
            child: AnimatedSize(
              duration: AppDuration.base,
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: StateSwitcher(child: body),
            ),
          ),
        ),
      ),
    );
  }
}

/// "About 12 seconds left", truthful to the frames timed so far.
String routeFilmTimeLeft(int? seconds) {
  if (seconds == null) return 'Working out how long it will take';
  if (seconds <= 1) return 'Nearly done';
  if (seconds < 60) return 'About $seconds seconds left';
  if (seconds == 60) return 'About a minute left';
  final minutes = (seconds / 60).ceil();
  return 'About $minutes minutes left';
}

class _Making extends StatelessWidget {
  const _Making({
    super.key,
    required this.script,
    required this.photos,
    required this.position,
    required this.cache,
    required this.progress,
    required this.smaller,
    required this.onCancel,
  });

  final RouteFilmScript script;
  final List<ui.Image> photos;
  final ValueNotifier<double> position;
  final RouteFilmPaintCache cache;
  final RouteFilmProgress? progress;
  final bool smaller;

  /// Null for a moment as the sheet comes up: the button shows, disabled.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final percent = progress?.percent ?? 0;
    final fraction = progress?.fraction ?? 0.0;
    final reduced = prefersReducedMotion(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // The film itself, a frame at a time as it is made.
            ExcludeSemantics(
              child: SizedBox(
                width: 64,
                child: AspectRatio(
                  aspectRatio: script.spec.aspect.ratio,
                  child: ClipRRect(
                    borderRadius: AppRadius.chipR,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: RouteFilmPainter(
                          script: script,
                          photos: photos,
                          position: position,
                          cache: cache,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              flex: 3,
              child: Semantics(
                liveRegion: true,
                label: 'Making your film, $percent percent. '
                    '${routeFilmTimeLeft(progress?.secondsLeft)}',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Making your film',
                        style: AppTypography.title.copyWith(color: c.ink)),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(routeFilmTimeLeft(progress?.secondsLeft),
                        style: AppTypography.callout.copyWith(color: c.ink2)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              flex: 2,
              child: ExcludeSemantics(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    '$percent%',
                    maxLines: 1,
                    style: AppTypography.display.copyWith(
                      color: c.ink,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: AppRadius.pillR,
            child: SizedBox(
              height: 8,
              child: ColoredBox(
                color: c.surfaceSunken,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: fraction),
                  duration: reduced ? Duration.zero : AppDuration.base,
                  curve: Curves.easeOut,
                  builder: (_, value, __) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: value.clamp(0.0, 1.0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.highlight,
                        borderRadius: AppRadius.pillR,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          smaller
              ? 'Making it a little smaller so it is ready sooner. '
                  'Keep Flettra open until it is done.'
              : 'Keep Flettra open until it is done.',
          style: AppTypography.footnote.copyWith(color: c.ink2),
        ),
        const SizedBox(height: AppSpacing.lg),
        OutlinedButton(
          onPressed: onCancel,
          style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(AppTouch.min)),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({
    super.key,
    required this.title,
    required this.message,
    required this.onClose,
    this.primaryLabel,
    this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });

  final String title;
  final String message;
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(Icons.movie_filter_outlined, size: 36, color: c.ink3),
        const SizedBox(height: AppSpacing.sm),
        Semantics(
          liveRegion: true,
          child: Text(title,
              textAlign: TextAlign.center,
              style: AppTypography.title.copyWith(color: c.ink)),
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(message,
            textAlign: TextAlign.center,
            style: AppTypography.body.copyWith(color: c.ink2)),
        const SizedBox(height: AppSpacing.lg),
        if (primaryLabel != null) ...[
          FilledButton(
            onPressed: onPrimary,
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(AppTouch.min)),
            child: Text(primaryLabel!),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        if (secondaryLabel != null) ...[
          OutlinedButton(
            onPressed: onSecondary,
            style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(AppTouch.min)),
            child: Text(secondaryLabel!),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        TextButton(
          onPressed: onClose,
          style: TextButton.styleFrom(
              minimumSize: const Size.fromHeight(AppTouch.min)),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
