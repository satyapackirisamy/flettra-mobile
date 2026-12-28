import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/api_recap.dart';
import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../utils/recap_format.dart';
import '../utils/recap_share.dart';
import '../utils/share_sheet.dart';
import '../widgets/avatar.dart';
import '../widgets/motion.dart';
import '../widgets/network_image_widget.dart';
import '../widgets/recap/recap_route.dart';
import 'photo_viewer_screen.dart';
import 'route_film_screen.dart';
import '../services/usage_data.dart';

/// Opens the recap of a finished ride.
///
/// [onRateHost], when given, shows a "Rate the host" button that calls it.
/// [shareToken], when known, puts the ride's public link in the shared text.
Future<void> openRideRecap(
  BuildContext context, {
  required String rideId,
  VoidCallback? onRateHost,
  String? shareToken,
}) {
  return Navigator.of(context).push<void>(slideUpRoute(RideRecapScreen(
    rideId: rideId,
    onRateHost: onRateHost,
    shareToken: shareToken,
  )));
}

/// What a ride came to: where it went, how far, who rode, what the chat saw.
class RideRecapScreen extends StatefulWidget {
  const RideRecapScreen({
    super.key,
    required this.rideId,
    this.onRateHost,
    this.shareToken,
    this.loader,
  });

  final String rideId;
  final VoidCallback? onRateHost;
  final String? shareToken;

  /// Fetches the recap. Tests pass their own; the app asks the server.
  @visibleForTesting
  final Future<RideRecap> Function(String rideId)? loader;

  @override
  State<RideRecapScreen> createState() => _RideRecapScreenState();
}

class _RideRecapScreenState extends State<RideRecapScreen> {
  RideRecap? _recap;
  Object? _error;
  bool _loading = true;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.rideRecap);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final load = widget.loader ?? ApiService().getRideRecap;
      final recap = await load(widget.rideId);
      if (!mounted) return;
      setState(() {
        _recap = recap;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _share(BuildContext anchor) async {
    final recap = _recap;
    if (recap == null || _sharing) return;
    setState(() => _sharing = true);
    try {
      await shareRideRecap(context, recap,
          origin: shareOriginOf(anchor), shareToken: widget.shareToken);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final recap = _recap;

    final Widget body;
    if (_loading && recap == null) {
      body = const Center(
        key: ValueKey('loading'),
        child: BikeLoader(),
      );
    } else if (recap == null) {
      body = _RecapProblem(
        key: const ValueKey('error'),
        error: _error,
        onRetry: _load,
      );
    } else {
      body = _RecapBody(
        key: const ValueKey('recap'),
        recap: recap,
        sharing: _sharing,
        onShare: _share,
        onRateHost: widget.onRateHost,
        shareToken: widget.shareToken,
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
                  _RoundButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  Expanded(
                    child: Text('Ride recap',
                        textAlign: TextAlign.center,
                        style: AppTypography.heading.copyWith(color: c.ink)),
                  ),
                  Builder(
                    builder: (anchor) => _RoundButton(
                      icon: Icons.ios_share_rounded,
                      tooltip: 'Share recap',
                      onTap: recap == null || _sharing
                          ? null
                          : () => _share(anchor),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: StateSwitcher(child: body)),
          ],
        ),
      ),
    );
  }
}

/// A 48 pt circular icon button on a sunken fill.
class _RoundButton extends StatelessWidget {
  const _RoundButton(
      {required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: onTap != null,
        label: tooltip,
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
                child:
                    Icon(icon, size: 20, color: onTap == null ? c.ink3 : c.ink),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Loading failed, or the server said no. Never the raw exception.
class _RecapProblem extends StatelessWidget {
  const _RecapProblem({super.key, required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final e = error;
    final status = e is DioException ? e.response?.statusCode : null;

    final String title;
    final String message;
    // Retry only where trying again can help: no answer, or a server fault.
    var canRetry = false;
    if (status == 400) {
      title = 'The recap is not ready yet';
      message = 'The recap is ready once the ride is complete.';
    } else if (status == 403) {
      title = 'This recap is for the riders';
      message = 'Only riders on this ride can see its recap.';
    } else if (status == 404) {
      title = 'Ride not found';
      message = 'This ride is no longer available.';
    } else if (e != null && isServerUnreachable(e)) {
      title = "Couldn't load the recap";
      message = serverUnreachableMessage;
      canRetry = true;
    } else {
      title = "Couldn't load the recap";
      message = 'Something went wrong on our side. Please try again.';
      canRetry = status == null || status >= 500;
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              status == 400
                  ? Icons.hourglass_empty_rounded
                  : Icons.route_rounded,
              size: 40,
              color: c.ink3,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(title,
                textAlign: TextAlign.center,
                style: AppTypography.title.copyWith(color: c.ink)),
            const SizedBox(height: AppSpacing.xs),
            Text(message,
                textAlign: TextAlign.center,
                style: AppTypography.body.copyWith(color: c.ink2)),
            if (canRetry) ...[
              const SizedBox(height: AppSpacing.xl),
              OutlinedButton(
                onPressed: onRetry,
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size(160, AppTouch.min)),
                child: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RecapBody extends StatelessWidget {
  const _RecapBody({
    super.key,
    required this.recap,
    required this.sharing,
    required this.onShare,
    required this.onRateHost,
    this.shareToken,
  });

  final RideRecap recap;
  final bool sharing;
  final void Function(BuildContext anchor) onShare;
  final VoidCallback? onRateHost;
  final String? shareToken;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dates = recapDateRange(recap.startDate, recap.endDate);
    final dateLine =
        [if (dates != null) dates, recapDays(recap.days)].join(' · ');
    final via = recapVia(recap);
    final host = recap.host;

    final sections = <Widget>[
      // Dates, title, via.
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(dateLine,
                style: AppTypography.footnote.copyWith(color: c.ink2)),
            const SizedBox(height: AppSpacing.xxs),
            Text(recap.title,
                style: AppTypography.display.copyWith(color: c.ink)),
            if (via != null) ...[
              const SizedBox(height: AppSpacing.xxs),
              Row(
                children: [
                  Icon(Icons.alt_route_rounded, size: 16, color: c.route),
                  const SizedBox(width: AppSpacing.xxs),
                  Expanded(
                    child: Text(via,
                        style: AppTypography.callout.copyWith(
                            color: c.route, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      // The route and the numbers.
      Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            borderRadius: AppRadius.panelR,
            border: Border.all(color: c.rule),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ColoredBox(
                color: c.surfaceSunken,
                child: SizedBox(
                  height: 140,
                  child: RecapRouteView(
                    polyline: recap.routePolyline,
                    origin: recap.origin,
                    destination: recap.destination,
                    color: c.route,
                    casing: c.surface,
                    startFill: c.ink,
                    endFill: c.surface,
                    endStroke: c.ink,
                    labelColor: c.ink2,
                  ),
                ),
              ),
              Divider(height: 1, thickness: 1, color: c.rule),
              _ScreenNumbers(recap: recap),
            ],
          ),
        ),
      ),
      if (recap.riders.isNotEmpty)
        _Section(
          title: 'Rode together',
          child: Row(
            children: [
              SizedBox(
                width: _stackWidth(recap.riders.length),
                child: AvatarStack(
                  people: [for (final r in recap.riders) r.asUser],
                  size: _avatar,
                  max: _maxAvatars,
                ),
              ),
              if (host != null) ...[
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text('Hosted by ${host.shortName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.footnote.copyWith(color: c.ink2)),
                ),
              ],
            ],
          ),
        ),
      if (recap.photos.isNotEmpty)
        _Section(title: 'From the ride chat', child: _PhotoGrid(recap: recap)),
      if (recap.spend != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
          child: _SpendRow(spend: recap.spend!),
        ),
      // The ride as a short video. In a debug build a long press opens the
      // film maker on a made-up ride instead.
      Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.lg, AppSpacing.md, 0),
        child: OutlinedButton.icon(
          onPressed: () =>
              openRouteFilm(context, recap: recap, shareToken: shareToken),
          onLongPress: kDebugMode ? () => openSampleRouteFilm(context) : null,
          style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(AppTouch.min)),
          icon: const Icon(Icons.movie_filter_outlined, size: 20),
          label: const Text('Make route film'),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.lg),
        child: Row(
          children: [
            Expanded(
              child: Builder(
                builder: (anchor) => FilledButton(
                  onPressed: sharing ? null : () => onShare(anchor),
                  child: const Text('Share recap'),
                ),
              ),
            ),
            if (onRateHost != null) ...[
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: OutlinedButton(
                  onPressed: onRateHost,
                  child: const Text('Rate the host'),
                ),
              ),
            ],
          ],
        ),
      ),
    ];

    return ListView.builder(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      itemCount: sections.length,
      itemBuilder: (context, i) =>
          FadeSlideIn(index: i.clamp(0, 6), child: sections[i]),
    );
  }
}

const double _avatar = 34;
const int _maxAvatars = 6;

/// How wide [AvatarStack] draws [count] people, its "+N" bubble included.
double _stackWidth(int count) {
  final shown = count > _maxAvatars ? _maxAvatars + 1 : count;
  if (shown == 0) return 0;
  return (shown - 1) * (_avatar - _avatar * 0.32) + _avatar;
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.lg, AppSpacing.md, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title,
                style: AppTypography.heading.copyWith(color: c.ink)),
          ),
          const SizedBox(height: AppSpacing.xs),
          child,
        ],
      ),
    );
  }
}

/// km, days, riders. A distance nobody knows is left out, not shown as 0.
class _ScreenNumbers extends StatelessWidget {
  const _ScreenNumbers({required this.recap});

  final RideRecap recap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final km = recapKm(recap.distanceKm);
    final riders = recap.riders.length;
    final cells = <(String, String)>[
      if (km != null) (km, recap.distanceIsEstimate ? 'km planned' : 'km'),
      ('${recap.days}', recap.days == 1 ? 'day' : 'days'),
      ('$riders', riders == 1 ? 'rider' : 'riders'),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: IntrinsicHeight(
        child: Row(
          children: [
            for (var i = 0; i < cells.length; i++) ...[
              if (i > 0)
                VerticalDivider(width: 1, thickness: 1, color: c.ruleSoft),
              Expanded(
                child: Semantics(
                  label: '${cells[i].$1} ${cells[i].$2}',
                  excludeSemantics: true,
                  child: Column(
                    children: [
                      Text(cells[i].$1,
                          style: AppTypography.title.copyWith(color: c.ink)),
                      Text(cells[i].$2,
                          style: AppTypography.caption.copyWith(color: c.ink2)),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Up to three chat photos: one large, two small, the last a "+N" when there
/// are more. Any tap opens the viewer on every photo the recap carries.
class _PhotoGrid extends StatelessWidget {
  const _PhotoGrid({required this.recap});

  final RideRecap recap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final urls = recap.photos
        .map((p) => recapPhotoUrl(p.url))
        .whereType<String>()
        .toList();
    if (urls.isEmpty) return const SizedBox.shrink();

    void open(int index) => Navigator.of(context).push(
        fadeThroughRoute(PhotoViewerScreen(urls: urls, initialIndex: index)));

    Widget photo(int i) => Pressable(
          onTap: () => open(i),
          borderRadius: AppRadius.cardR,
          child: Semantics(
            image: true,
            button: true,
            label: 'Photo ${i + 1} of ${urls.length}',
            child: ClipRRect(
              borderRadius: AppRadius.cardR,
              child: SafeNetworkImage(url: urls[i]),
            ),
          ),
        );

    // More photos than fit: the third tile counts the rest.
    final more =
        recap.photoCount > 3 && urls.length > 2 ? recap.photoCount - 2 : 0;

    Widget third() {
      if (more == 0) return photo(2);
      return Pressable(
        onTap: () => open(2),
        borderRadius: AppRadius.cardR,
        child: Semantics(
          button: true,
          label: '$more more photos',
          excludeSemantics: true,
          child: Container(
            decoration: BoxDecoration(
                color: c.surfaceSunken, borderRadius: AppRadius.cardR),
            alignment: Alignment.center,
            child: Text('+$more',
                style: AppTypography.bodyStrong.copyWith(color: c.ink)),
          ),
        ),
      );
    }

    const gap = AppSpacing.xs;
    final Widget grid;
    if (urls.length == 1) {
      grid = photo(0);
    } else if (urls.length == 2) {
      grid = Row(children: [
        Expanded(child: photo(0)),
        const SizedBox(width: gap),
        Expanded(child: photo(1)),
      ]);
    } else {
      grid = Row(children: [
        Expanded(flex: 2, child: photo(0)),
        const SizedBox(width: gap),
        Expanded(
          child: Column(children: [
            Expanded(child: photo(1)),
            const SizedBox(height: gap),
            Expanded(child: third()),
          ]),
        ),
      ]);
    }
    return SizedBox(height: 168, child: grid);
  }
}

class _SpendRow extends StatelessWidget {
  const _SpendRow({required this.spend});

  final RecapSpend spend;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: AppSpacing.card,
      decoration:
          BoxDecoration(color: c.surfaceSunken, borderRadius: AppRadius.cardR),
      child: Row(
        children: [
          Icon(Icons.receipt_long_outlined, size: 22, color: c.ink2),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Trip spend ${recapRupees(spend.total)}',
                    style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                Text(
                    'Your share ${recapRupees(spend.myShare)} · only you see this',
                    style: AppTypography.footnote.copyWith(color: c.ink2)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
