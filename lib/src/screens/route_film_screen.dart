import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/api_recap.dart';
import '../services/api_service.dart';
import '../services/route_film_encoder.dart';
import '../services/route_film_exporter.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/recap_share.dart';
import '../utils/route_film.dart';
import '../utils/route_film_share.dart';
import '../utils/share_sheet.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/film/route_film_export_sheet.dart';
import '../widgets/film/route_film_painter.dart';
import '../widgets/film/route_film_photo_row.dart';
import '../widgets/motion.dart';

/// Opens the film maker for a finished ride.
Future<void> openRouteFilm(
  BuildContext context, {
  required RideRecap recap,
  String? shareToken,
}) {
  return Navigator.of(context).push<void>(
      slideUpRoute(RouteFilmScreen(recap: recap, shareToken: shareToken)));
}

/// Opens the film maker on a made-up ride. For looking at the film without a
/// finished ride to hand; only reachable from debug builds.
Future<void> openSampleRouteFilm(BuildContext context) {
  return Navigator.of(context)
      .push<void>(slideUpRoute(const RouteFilmScreen.sample()));
}

/// Fetches a ride as `GET /rides/:id` gives it, or null.
typedef RouteFilmRideLoad = Future<Map<dynamic, dynamic>?> Function(
    String rideId);

/// Lets the rider pick up to [limit] photos; answers them decoded.
typedef RouteFilmPhotoPick = Future<List<ui.Image>> Function(int limit);

Future<Map<dynamic, dynamic>?> _loadRide(String rideId) async {
  final res = await ApiService().getRideDetails(rideId);
  final data = res.data;
  return data is Map ? data : null;
}

/// Decodes a picked photo, no larger than the film can use.
Future<ui.Image?> decodeRouteFilmPhoto(Uint8List bytes,
    {int longestSide = 1600}) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final longest = math.max(descriptor.width, descriptor.height);
    final scale = longest > longestSide ? longestSide / longest : 1.0;
    final codec = await descriptor.instantiateCodec(
      targetWidth: math.max(1, (descriptor.width * scale).round()),
      targetHeight: math.max(1, (descriptor.height * scale).round()),
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
    }
  } catch (_) {
    return null;
  }
}

/// Opens the phone's own photo picker. It runs outside the app and hands
/// back only what was picked, so it needs no photo permission.
Future<List<ui.Image>> _pickFromGallery(int limit) async {
  final picker = ImagePicker();
  final List<XFile> files;
  if (limit <= 1) {
    final one = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 88,
      requestFullMetadata: false,
    );
    files = [if (one != null) one];
  } else {
    files = await picker.pickMultiImage(
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 88,
      limit: limit,
      requestFullMetadata: false,
    );
  }
  final images = <ui.Image>[];
  for (final file in files.take(limit)) {
    final image = await decodeRouteFilmPhoto(await file.readAsBytes());
    if (image != null) images.add(image);
  }
  return images;
}

/// Where a ride's route becomes a short film to share.
///
/// The preview is the film itself, drawn live by the painter the video is
/// made with, so it plays at once and nothing is encoded until the rider
/// taps "Share film".
class RouteFilmScreen extends StatefulWidget {
  const RouteFilmScreen({
    super.key,
    required RideRecap this.recap,
    this.shareToken,
    this.rideLoader,
    this.exporter,
    this.share,
    this.pickPhotos,
    this.loadPhoto,
    this.shareRecap,
  }) : spec = null;

  /// A film of a made-up ride.
  const RouteFilmScreen.sample({
    super.key,
    this.spec,
    this.exporter,
    this.share,
    this.pickPhotos,
  })  : recap = null,
        shareToken = null,
        rideLoader = null,
        loadPhoto = null,
        shareRecap = null;

  /// The finished ride; null for the sample.
  final RideRecap? recap;

  /// The sample's spec; null uses [routeFilmSampleSpec].
  final RouteFilmSpec? spec;

  final String? shareToken;

  // The rest are seams for tests; the defaults are the server, the phone's
  // encoder, share sheet and photo picker, and the recap's own share.
  final RouteFilmRideLoad? rideLoader;
  final RouteFilmExporter? exporter;
  final RouteFilmShare? share;
  final RouteFilmPhotoPick? pickPhotos;
  final Future<ui.Image?> Function(String url)? loadPhoto;
  final Future<void> Function(BuildContext context, Rect? origin)? shareRecap;

  @override
  State<RouteFilmScreen> createState() => _RouteFilmScreenState();
}

class _RouteFilmScreenState extends State<RouteFilmScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _film = AnimationController(vsync: this);
  late final RouteFilmExporter _exporter = widget.exporter ??
      RouteFilmExporter(encoder: MethodChannelRouteFilmEncoder());
  final GlobalKey _shareKey = GlobalKey();

  late RouteFilmSpec _base;
  RouteFilmAspect _aspect = RouteFilmAspect.story;
  RouteFilmLength _length = RouteFilmLength.short;
  final List<RouteFilmPhoto> _photos = [];

  /// The photos' pixels, in film order. A new list each time they change, so
  /// the painter knows to draw again.
  List<ui.Image> _images = const [];
  RouteFilmScript? _script;
  RouteFilmPaintCache _cache = RouteFilmPaintCache();

  bool _loadingRide = false;
  bool _picking = false;
  String? _loadingUrl;
  bool _busy = false;

  /// The film already made, and the settings it was made with.
  RouteFilmExport? _made;
  int _revision = 0;
  int _madeRevision = -1;

  bool _started = false;

  @override
  void initState() {
    super.initState();
    final recap = widget.recap;
    _base = recap == null
        ? (widget.spec ?? routeFilmSampleSpec())
        : routeFilmSpecOf(recap);
    _rebuild();
    if (recap != null) _fetchRide(recap);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Under reduced motion the film waits, resting on its best frame, until
    // the rider presses play.
    if (prefersReducedMotion(context)) {
      _film.value = _script?.timeline.posterT ?? 0;
    } else if (_script != null) {
      _film.repeat();
    }
  }

  @override
  void dispose() {
    _film.dispose();
    _cache.dispose();
    for (final photo in _photos) {
      photo.image.dispose();
    }
    // A film is tens of megabytes; none outlives the screen that made it.
    unawaited(_exporter.deleteAll());
    super.dispose();
  }

  /// The stops, the places' positions and the real times come with the ride
  /// itself. The film plays without them and gains them when they arrive.
  Future<void> _fetchRide(RideRecap recap) async {
    setState(() => _loadingRide = true);
    Map<dynamic, dynamic>? ride;
    try {
      ride = await (widget.rideLoader ?? _loadRide)(recap.rideId);
    } catch (_) {
      ride = null;
    }
    if (!mounted) return;
    setState(() {
      _loadingRide = false;
      if (ride != null) {
        _base = routeFilmSpecOf(recap, ride: ride);
        _rebuild(keepPlace: true);
      }
    });
  }

  /// Works the film out again after a change. Call inside `setState`, or
  /// before the first build.
  void _rebuild({bool keepPlace = false, double? seekTo}) {
    final hadScript = _script != null;
    final spec = _base.copyWith(
        photoCount: _photos.length, aspect: _aspect, length: _length);
    final script = RouteFilmScript.of(spec);
    _cache.dispose();
    _cache = RouteFilmPaintCache();
    _script = script;
    _images = [for (final p in _photos) p.image];
    _revision++;

    if (script == null) {
      _film.stop();
      return;
    }
    final wasPlaying = _film.isAnimating || (!hadScript && _started);
    final place = seekTo ?? (keepPlace ? _film.value : 0.0);
    _film.duration = Duration(seconds: spec.length.seconds);
    _film.value = place.clamp(0.0, 1.0);
    if (wasPlaying && !_reducedMotion) _film.repeat();
  }

  bool get _reducedMotion => _started && prefersReducedMotion(context);

  void _togglePlay() {
    setState(() {
      if (_film.isAnimating) {
        _film.stop();
      } else {
        if (_film.value >= 0.999) _film.value = 0;
        _film.repeat();
      }
    });
  }

  void _setAspect(RouteFilmAspect aspect) {
    if (aspect == _aspect) return;
    Haptic.selection();
    setState(() {
      _aspect = aspect;
      _rebuild(keepPlace: true);
    });
  }

  void _toggleLength() {
    Haptic.selection();
    setState(() {
      _length = _length == RouteFilmLength.short
          ? RouteFilmLength.long
          : RouteFilmLength.short;
      _rebuild();
    });
  }

  /// Just before the photos come in, so a photo just added is seen at once.
  double? get _photoSeek {
    final timeline = _script?.timeline;
    if (timeline == null) return null;
    return ((timeline.settleEnd - 0.4) / timeline.seconds).clamp(0.0, 1.0);
  }

  void _addImages(List<ui.Image> images, {String? url}) {
    final room = routeFilmMaxPhotos - _photos.length;
    for (var i = 0; i < images.length; i++) {
      if (i < room) {
        _photos.add(RouteFilmPhoto(images[i], url: url));
      } else {
        images[i].dispose();
      }
    }
    _rebuild();
    final seek = _photoSeek;
    if (seek != null) {
      _film.value = seek;
      if (!_reducedMotion) _film.repeat();
    }
  }

  Future<void> _addFromGallery() async {
    final room = routeFilmMaxPhotos - _photos.length;
    if (room <= 0 || _picking) return;
    _picking = true;
    try {
      final images = await (widget.pickPhotos ?? _pickFromGallery)(room);
      if (!mounted) {
        for (final image in images) {
          image.dispose();
        }
        return;
      }
      if (images.isNotEmpty) setState(() => _addImages(images));
    } catch (_) {
      if (mounted) {
        showError(context, "Couldn't open your photos. Try again.");
      }
    } finally {
      _picking = false;
    }
  }

  Future<void> _addSuggestion(String url) async {
    if (_loadingUrl != null || _photos.length >= routeFilmMaxPhotos) return;
    setState(() => _loadingUrl = url);
    ui.Image? image;
    try {
      image = await (widget.loadPhoto ?? loadRecapPhoto)(url);
    } catch (_) {
      image = null;
    }
    if (!mounted) {
      image?.dispose();
      return;
    }
    final loaded = image;
    setState(() {
      _loadingUrl = null;
      if (loaded != null) _addImages([loaded], url: url);
    });
    if (loaded == null) {
      showError(context, "That photo didn't load. Try another.");
    }
  }

  void _removePhoto(RouteFilmPhoto photo) {
    setState(() {
      _photos.remove(photo);
      _rebuild(keepPlace: true);
    });
    // The painter may still hold the old list for this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => photo.image.dispose());
  }

  void _reorder(int from, int to) {
    setState(() {
      final moved = _photos.removeAt(from);
      _photos.insert(to > from ? to - 1 : to, moved);
      _rebuild(seekTo: _photoSeek);
    });
  }

  /// Ride chat photos not in the film yet. Offered, never put in for the
  /// rider: they may show other people.
  List<String> get _suggestions {
    final recap = widget.recap;
    if (recap == null) return const [];
    final used = {for (final p in _photos) p.url};
    return recap.photos
        .map((p) => recapPhotoUrl(p.url))
        .whereType<String>()
        .where((url) => !used.contains(url))
        .take(6)
        .toList();
  }

  Rect? get _shareOrigin {
    final context = _shareKey.currentContext;
    return context == null ? null : shareOriginOf(context);
  }

  bool get _madeIsCurrent {
    final made = _made;
    return made != null &&
        _madeRevision == _revision &&
        File(made.path).existsSync();
  }

  Future<void> _shareFilm() async {
    final script = _script;
    if (script == null || _busy) return;
    final wasPlaying = _film.isAnimating;
    final make = !_madeIsCurrent;
    // The preview rests while the phone gives everything to the film.
    if (make) _film.stop();
    setState(() => _busy = true);
    try {
      if (make) {
        final made = await showRouteFilmExportSheet(
          context,
          exporter: _exporter,
          script: script,
          photos: _images,
          onShareRecap: _canShareRecap ? () => _shareRecap() : null,
        );
        if (!mounted) return;
        if (wasPlaying && !_reducedMotion) _film.repeat();
        if (made == null) return;
        setState(() {
          _made = made;
          _madeRevision = _revision;
        });
      }
      final path = _made!.path;
      try {
        await (widget.share ?? shareRouteFilm)(path, _shareOrigin);
      } catch (_) {
        if (mounted) {
          showError(context, "Couldn't open the share sheet. Try again.");
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _canShareRecap => widget.recap != null;

  Future<void> _shareRecap() async {
    final recap = widget.recap;
    if (recap == null) return;
    final custom = widget.shareRecap;
    if (custom != null) return custom(context, _shareOrigin);
    return shareRideRecap(context, recap,
        origin: _shareOrigin, shareToken: widget.shareToken);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final script = _script;

    final Widget body;
    if (script != null) {
      body = _editor(context, script);
    } else if (_loadingRide) {
      body = const Center(key: ValueKey('loading'), child: BikeLoader());
    } else {
      body = _NoRoute(
        key: const ValueKey('no-route'),
        shareKey: _shareKey,
        onShareRecap: _canShareRecap ? _shareRecap : null,
      );
    }

    return Scaffold(
      backgroundColor: c.surface,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xs, AppSpacing.xs, AppSpacing.xs, 0),
              child: Row(
                children: [
                  _CloseButton(onTap: () => Navigator.of(context).maybePop()),
                  Expanded(
                    child: Text('Route film',
                        textAlign: TextAlign.center,
                        style: AppTypography.heading.copyWith(color: c.ink)),
                  ),
                  const SizedBox(width: AppTouch.min),
                ],
              ),
            ),
            Expanded(child: StateSwitcher(child: body)),
          ],
        ),
      ),
    );
  }

  Widget _editor(BuildContext context, RouteFilmScript script) {
    final c = context.c;
    final spec = script.spec;
    final screen = MediaQuery.sizeOf(context);
    final previewHeight = (screen.height * 0.47).clamp(240.0, 540.0);

    return Column(
      key: const ValueKey('editor'),
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: SizedBox(
                  height: previewHeight,
                  child: Center(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: spec.aspect.ratio),
                      duration: prefersReducedMotion(context)
                          ? Duration.zero
                          : AppDuration.slow,
                      curve: Curves.easeOutCubic,
                      builder: (context, ratio, child) =>
                          AspectRatio(aspectRatio: ratio, child: child),
                      child: _Preview(
                        script: script,
                        images: _images,
                        film: _film,
                        cache: _cache,
                        onToggle: _togglePlay,
                      ),
                    ),
                  ),
                ),
              ),
              _Scrubber(
                film: _film,
                seconds: spec.length.seconds,
                onScrubStart: () => setState(_film.stop),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xs),
                child: Row(
                  children: [
                    Semantics(
                      header: true,
                      child: Text('Photos',
                          style: AppTypography.heading.copyWith(color: c.ink)),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        _photos.isEmpty
                            ? 'Up to $routeFilmMaxPhotos, after the route'
                            : '${_photos.length} of $routeFilmMaxPhotos',
                        textAlign: TextAlign.end,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.footnote.copyWith(color: c.ink2),
                      ),
                    ),
                  ],
                ),
              ),
              RouteFilmPhotoRow(
                photos: _photos,
                suggestions: _suggestions,
                loadingUrl: _loadingUrl,
                onAddFromGallery: _addFromGallery,
                onAddSuggestion: _addSuggestion,
                onRemove: _removePhoto,
                onReorder: _reorder,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.md),
                child: Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final aspect in RouteFilmAspect.values)
                      _Chip(
                        label: aspect.label,
                        selected: _aspect == aspect,
                        onTap: () => _setAspect(aspect),
                      ),
                    _Chip(
                      label: '${RouteFilmLength.long.seconds} sec',
                      semanticLabel:
                          '${RouteFilmLength.long.seconds} second film',
                      selected: _length == RouteFilmLength.long,
                      onTap: _toggleLength,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.md),
          child: FilledButton.icon(
            key: _shareKey,
            onPressed: _busy ? null : _shareFilm,
            style: FilledButton.styleFrom(
              backgroundColor: c.highlight,
              foregroundColor: c.onHighlight,
              disabledBackgroundColor: c.surfaceSunken,
              disabledForegroundColor: c.ink3,
              minimumSize: const Size.fromHeight(52),
            ),
            icon: const Icon(Icons.ios_share_rounded, size: 20),
            label: Text(_madeIsCurrent ? 'Share again' : 'Share film'),
          ),
        ),
      ],
    );
  }
}

/// The film, playing. Tap it, or the round button, to pause and play.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.script,
    required this.images,
    required this.film,
    required this.cache,
    required this.onToggle,
  });

  final RouteFilmScript script;
  final List<ui.Image> images;
  final AnimationController film;
  final RouteFilmPaintCache cache;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final spec = script.spec;
    final playing = film.isAnimating;
    return Semantics(
      image: true,
      label: 'Route film preview. ${spec.title}. ${spec.statsLine}',
      child: ClipRRect(
        borderRadius: AppRadius.featureR,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: RouteFilmPainter(
                    script: script,
                    photos: images,
                    position: film,
                    cache: cache,
                  ),
                ),
              ),
            ),
            Positioned(
              right: AppSpacing.sm,
              bottom: AppSpacing.sm,
              child: Semantics(
                button: true,
                label: playing ? 'Pause' : 'Play',
                excludeSemantics: true,
                child: Pressable(
                  onTap: onToggle,
                  borderRadius: AppRadius.pillR,
                  // The button sits on the film, so it takes the film's own
                  // colours: light on the dark canvas in either app theme.
                  child: Container(
                    width: AppTouch.min,
                    height: AppTouch.min,
                    decoration: BoxDecoration(
                      color: RouteFilmPalette.ink,
                      shape: BoxShape.circle,
                    ),
                    child: AnimatedSwitcher(
                      duration: AppDuration.fast,
                      child: Icon(
                        playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        key: ValueKey(playing),
                        size: 26,
                        color: RouteFilmPalette.onLine,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _clock(double seconds) {
  final whole = seconds.floor();
  return '${whole ~/ 60}:${(whole % 60).toString().padLeft(2, '0')}';
}

/// Drag to any moment of the film.
class _Scrubber extends StatelessWidget {
  const _Scrubber({
    required this.film,
    required this.seconds,
    required this.onScrubStart,
  });

  final AnimationController film;
  final int seconds;
  final VoidCallback onScrubStart;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final time = AppTypography.footnote.copyWith(
      color: c.ink2,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: AnimatedBuilder(
        animation: film,
        builder: (context, _) => Row(
          children: [
            ExcludeSemantics(
                child: Text(_clock(film.value * seconds), style: time)),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  activeTrackColor: c.ink,
                  inactiveTrackColor: c.rule,
                  thumbColor: c.ink,
                  overlayColor: c.ink.withValues(alpha: 0.08),
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 7),
                ),
                child: Slider(
                  value: film.value.clamp(0.0, 1.0),
                  semanticFormatterCallback: (value) =>
                      '${(value * seconds).round()} of $seconds seconds',
                  onChangeStart: (_) => onScrubStart(),
                  onChanged: (value) => film.value = value,
                ),
              ),
            ),
            ExcludeSemantics(
                child: Text(_clock(seconds.toDouble()), style: time)),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.semanticLabel,
  });

  final String label;
  final String? semanticLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        haptic: false,
        borderRadius: AppRadius.pillR,
        child: SizedBox(
          height: AppTouch.min,
          child: Center(
            widthFactor: 1,
            child: AnimatedContainer(
              duration: AppDuration.base,
              curve: Curves.easeOut,
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              decoration: BoxDecoration(
                color: selected ? c.solid : c.surfaceSunken,
                borderRadius: AppRadius.pillR,
              ),
              // Sized to the label: an `alignment` here would stretch the
              // chip to the whole row.
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: AppTypography.bodyStrong
                      .copyWith(color: selected ? c.onSolid : c.ink),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Tooltip(
      message: 'Close',
      child: Semantics(
        button: true,
        label: 'Close',
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          borderRadius: AppRadius.pillR,
          child: SizedBox(
            width: AppTouch.min,
            height: AppTouch.min,
            child: Center(
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                    color: c.surfaceSunken, shape: BoxShape.circle),
                child: Icon(Icons.close_rounded, size: 20, color: c.ink),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The ride has nothing to draw: no stored route, and no two places with a
/// position.
class _NoRoute extends StatelessWidget {
  const _NoRoute({super.key, required this.shareKey, required this.onShareRecap});

  final GlobalKey shareKey;
  final VoidCallback? onShareRecap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.route_rounded, size: 40, color: c.ink3),
            const SizedBox(height: AppSpacing.md),
            Text('Not enough route for a film',
                textAlign: TextAlign.center,
                style: AppTypography.title.copyWith(color: c.ink)),
            const SizedBox(height: AppSpacing.xs),
            Text(
              onShareRecap == null
                  ? 'This ride has no saved route to draw.'
                  : 'This ride has no saved route to draw. '
                      'You can share the recap picture instead.',
              textAlign: TextAlign.center,
              style: AppTypography.body.copyWith(color: c.ink2),
            ),
            if (onShareRecap != null) ...[
              const SizedBox(height: AppSpacing.xl),
              FilledButton(
                key: shareKey,
                onPressed: onShareRecap,
                style: FilledButton.styleFrom(
                    minimumSize: const Size(200, AppTouch.min)),
                child: const Text('Share recap picture'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
