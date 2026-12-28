import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api_service.dart';
import '../services/api_weather.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../utils/route_weather_format.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/motion.dart';
import '../widgets/ride/ride_page_parts.dart';
import '../widgets/ride/route_weather_parts.dart';
import '../widgets/skeleton.dart';
import '../services/usage_data.dart';

/// Opens "Weather on your route" for a ride.
///
/// [initial] is the forecast the ride page already has, shown at once instead
/// of being asked for again. [loader] and [clock] are for tests.
Future<void> openRouteWeather(
  BuildContext context, {
  required String rideId,
  RouteWeather? initial,
  Future<RouteWeather> Function(String rideId)? loader,
  DateTime Function()? clock,
}) {
  return Navigator.of(context).push<void>(fadeThroughRoute(RouteWeatherScreen(
      rideId: rideId, initial: initial, loader: loader, clock: clock)));
}

/// The forecast at each place along a ride for the hour the group should
/// reach it.
///
/// Worked out by the server from the ride's planned route. This screen never
/// asks for, reads or sends the phone's location.
class RouteWeatherScreen extends StatefulWidget {
  const RouteWeatherScreen({
    super.key,
    required this.rideId,
    this.initial,
    this.loader,
    this.clock,
  });

  final String rideId;
  final RouteWeather? initial;

  /// Fetches the forecast. Tests pass their own; the app asks the server.
  @visibleForTesting
  final Future<RouteWeather> Function(String rideId)? loader;

  /// The time, for "Updated 5 min ago" and "tomorrow". Tests pass their own.
  @visibleForTesting
  final DateTime Function()? clock;

  @override
  State<RouteWeatherScreen> createState() => _RouteWeatherScreenState();
}

class _RouteWeatherScreenState extends State<RouteWeatherScreen> {
  RouteWeather? _weather;
  Object? _error;

  /// The rows opened to show their details, by position.
  final Set<int> _open = <int>{};

  /// Keeps "Updated 5 min ago" true while the screen stays open.
  Timer? _minute;

  DateTime get _now => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.routeWeather);
    _weather = widget.initial;
    // What the ride page handed over shows at once and is freshened quietly:
    // the page may have been open a while.
    _load(quiet: _weather != null);
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && _weather?.updatedAt != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _minute?.cancel();
    super.dispose();
  }

  /// [quiet] is for a refresh nobody asked for: it fails without a word.
  Future<void> _load({bool quiet = false}) async {
    final hadForecast = _weather != null;
    // Clearing the error brings the skeleton back while a retry runs.
    if (_error != null) setState(() => _error = null);
    try {
      final load = widget.loader ?? ApiService().getRideWeather;
      final weather = await load(widget.rideId);
      if (!mounted) return;
      final before = _weather;
      // A refresh nobody asked for never swaps a forecast for a blank page.
      if (quiet &&
          before != null &&
          before.hasForecast &&
          !weather.hasForecast) {
        return;
      }
      setState(() {
        // Open rows stay open unless the places themselves changed.
        if (before == null || !_samePlaces(before, weather)) _open.clear();
        _weather = weather;
      });
    } catch (e) {
      if (!mounted) return;
      // A forecast already on screen is worth more than an error page.
      if (!hadForecast) {
        setState(() => _error = e);
      } else if (!quiet) {
        showError(
            context,
            isServerUnreachable(e)
                ? "Couldn't refresh the weather. Check your connection."
                : "Couldn't refresh the weather. Try again in a moment.");
      }
    }
  }

  static bool _samePlaces(RouteWeather a, RouteWeather b) {
    if (a.points.length != b.points.length) return false;
    for (var i = 0; i < a.points.length; i++) {
      if (a.points[i].name != b.points[i].name) return false;
    }
    return true;
  }

  void _toggle(int index) {
    setState(() {
      if (!_open.remove(index)) _open.add(index);
    });
  }

  /// What the screen shows, given the [height] it has to fill.
  Widget _body(double height) {
    final weather = _weather;
    final Widget body;
    if (weather == null && _error != null) {
      body = _Notice.forError(
          key: const ValueKey('error'),
          error: _error!,
          onRetry: _load,
          height: height);
    } else if (weather == null) {
      body = const _WeatherSkeleton(key: ValueKey('loading'));
    } else {
      body = switch (weather.status) {
        RouteWeatherStatus.ok => _Forecast(
            key: const ValueKey('forecast'),
            weather: weather,
            now: _now,
            open: _open,
            onToggle: _toggle,
          ),
        RouteWeatherStatus.tooEarly => _Notice(
            key: const ValueKey('too-early'),
            icon: Icons.schedule_rounded,
            title: 'Too early for a forecast',
            message: forecastOpensText(weather.opensAt, now: _now),
            height: height,
          ),
        RouteWeatherStatus.finished => _Notice(
            key: const ValueKey('finished'),
            icon: Icons.flag_outlined,
            title: 'This ride is over',
            message: 'There is no forecast for a ride that has finished.',
            height: height,
          ),
        RouteWeatherStatus.unavailable => () {
            final words = weatherUnavailableText(weather.reason);
            return _Notice(
              key: const ValueKey('unavailable'),
              icon: Icons.cloud_off_outlined,
              title: words.title,
              message: words.message,
              height: height,
            );
          }(),
      };
    }

    return body;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        title: Text('Weather on your route',
            style: AppTypography.title.copyWith(color: c.ink)),
      ),
      body: RouteRefresh(
        onRefresh: _load,
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            // Every state can be pulled down, the empty ones included.
            physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics()),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: StateSwitcher(child: _body(box.maxHeight)),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── The forecast ────────────────────────────────────────────────────────────

class _Forecast extends StatelessWidget {
  const _Forecast({
    super.key,
    required this.weather,
    required this.now,
    required this.open,
    required this.onToggle,
  });

  final RouteWeather weather;
  final DateTime now;
  final Set<int> open;
  final void Function(int index) onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final points = weather.points;
    final headline = weather.headline;
    final firstDay = points.first.arrivalAt;
    final updatedAt = weather.updatedAt;
    final credit = weather.attribution;

    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md,
          MediaQuery.paddingOf(context).bottom + AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (headline != null) _HeadlineBanner(headline: headline, now: now),
          if (weather.rainGear) ...[
            const SizedBox(height: AppSpacing.xs),
            const Align(
              alignment: Alignment.centerLeft,
              child: RideQuietChip(
                  label: 'Carry rain gear', icon: Icons.beach_access_outlined),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.xxs, AppSpacing.md, AppSpacing.xxs, AppSpacing.xs),
            child: Semantics(
              header: true,
              child: Text(forecastDayLabel(firstDay, now: now),
                  style: AppTypography.footnote.copyWith(color: c.ink2)),
            ),
          ),
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: c.surfaceRaised,
              borderRadius: AppRadius.cardR,
              border: Border.all(color: c.rule),
            ),
            child: Column(
              children: [
                for (var i = 0; i < points.length; i++) ...[
                  if (i > 0)
                    Divider(
                        height: 1,
                        thickness: 1,
                        indent: AppSpacing.sm + 36 + AppSpacing.sm,
                        color: c.ruleSoft),
                  _PointRow(
                    key: ValueKey('weather-row-$i'),
                    point: points[i],
                    firstDay: firstDay,
                    open: open.contains(i),
                    onTap: () => onToggle(i),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.xxs, AppSpacing.sm, AppSpacing.xxs, 0),
            child: Text(timesFootnote(points),
                style: AppTypography.footnote.copyWith(color: c.ink2)),
          ),
          if (credit != null || updatedAt != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xxs, AppSpacing.xxs, AppSpacing.xxs, 0),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (credit != null)
                    _Credit(text: credit, url: weather.attributionUrl),
                  if (credit != null && updatedAt != null)
                    Text(' · ',
                        style:
                            AppTypography.footnote.copyWith(color: c.ink3)),
                  if (updatedAt != null)
                    Text(updatedLabel(updatedAt, now: now),
                        style:
                            AppTypography.footnote.copyWith(color: c.ink3)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The line at the top, on a wash: amber for a watch, red for a warning,
/// green for good news.
class _HeadlineBanner extends StatelessWidget {
  const _HeadlineBanner({required this.headline, required this.now});

  final WeatherHeadline headline;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final calm = headline.severity == WeatherSeverity.none;
    final tone = weatherTone(c, headline.severity, calm: calm);
    final then = headlineThenText(headline, now: now);

    return Semantics(
      container: true,
      child: Container(
        key: const ValueKey('weather-headline'),
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        decoration:
            BoxDecoration(color: tone.wash, borderRadius: AppRadius.cardR),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(weatherHeadlineIcon(headline.kind),
                    size: 20, color: tone.ink),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(headlineText(headline, now: now),
                      style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                  if (then != null) ...[
                    const SizedBox(height: 2),
                    Text(then,
                        style: AppTypography.callout.copyWith(color: c.ink2)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One place: its sky, name, when the group should be there, and the
/// temperature. Tapping it opens the numbers behind the row, in place.
class _PointRow extends StatelessWidget {
  const _PointRow({
    super.key,
    required this.point,
    required this.firstDay,
    required this.open,
    required this.onTap,
  });

  final RouteWeatherPoint point;
  final DateTime firstDay;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final reduced = prefersReducedMotion(context);
    final details = pointDetails(point);
    final temperature = temperatureLabel(point.temperatureC);
    final Widget detailLines = !open
        ? const SizedBox(width: double.infinity)
        : Padding(
            padding: const EdgeInsets.only(
                left: 36 + AppSpacing.sm, top: AppSpacing.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in details)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(line,
                        style: AppTypography.callout.copyWith(color: c.ink2)),
                  ),
              ],
            ),
          );

    return Semantics(
      button: true,
      expanded: open,
      label: pointSemantics(point, firstDay: firstDay),
      hint: open ? 'Hides the details' : 'Shows rain chance, wind and visibility',
      child: Pressable(
        onTap: onTap,
        scale: 0.99,
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40),
                child: Row(
                  children: [
                    WeatherIconWell(
                        icon: weatherPointIcon(point),
                        severity: point.severity),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: ExcludeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(point.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.body.copyWith(
                                    color: c.ink,
                                    fontWeight: FontWeight.w500)),
                            const SizedBox(height: 2),
                            Text(pointSubtitle(point, firstDay: firstDay),
                                style: AppTypography.callout
                                    .copyWith(color: c.ink2)),
                          ],
                        ),
                      ),
                    ),
                    if (temperature.isNotEmpty) ...[
                      const SizedBox(width: AppSpacing.xs),
                      ExcludeSemantics(
                        child: Text(temperature,
                            style: AppTypography.heading
                                .copyWith(color: c.ink)),
                      ),
                    ],
                    const SizedBox(width: AppSpacing.xxs),
                    ExcludeSemantics(
                      child: AnimatedRotation(
                        turns: open ? 0.5 : 0,
                        duration: reduced ? Duration.zero : AppDuration.base,
                        curve: Curves.easeOut,
                        child: Icon(Icons.expand_more_rounded,
                            size: 20, color: c.ink3),
                      ),
                    ),
                  ],
                ),
              ),
              // AnimatedSize cannot run at zero duration (it re-dirties its
              // own layout), so with reduced motion the details just appear.
              if (reduced)
                detailLines
              else
                AnimatedSize(
                  duration: AppDuration.base,
                  curve: Curves.easeOut,
                  alignment: Alignment.topCenter,
                  child: detailLines,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The provider's credit, next to the data as its terms ask. A link when the
/// server sent an address.
class _Credit extends StatelessWidget {
  const _Credit({required this.text, this.url});

  final String text;
  final String? url;

  Future<void> _openLink() async {
    try {
      await launchUrl(Uri.parse(url!), mode: LaunchMode.inAppBrowserView);
    } catch (_) {
      // No browser: the credit is still shown.
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final label = Text(text,
        style: AppTypography.footnote.copyWith(
          color: c.ink3,
          decoration: url == null ? null : TextDecoration.underline,
          decorationColor: c.ink3,
        ));
    if (url == null) return label;
    return Semantics(
      link: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _openLink,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: label,
        ),
      ),
    );
  }
}

// ─── Everything that is not a forecast ───────────────────────────────────────

/// A quiet page for "not yet", "not any more", "not right now" and "could not
/// load": an icon, a title, a line, and a retry only where trying again helps.
class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    required this.height,
    this.onRetry,
  });

  /// Loading failed. Never the raw exception.
  factory _Notice.forError(
      {Key? key,
      required Object error,
      required VoidCallback onRetry,
      required double height}) {
    final status = error is DioException ? error.response?.statusCode : null;
    if (status == 404) {
      return _Notice(
        key: key,
        icon: Icons.route_rounded,
        title: 'Ride not found',
        message: 'This ride is no longer available.',
        height: height,
      );
    }
    if (status == 429) {
      return _Notice(
        key: key,
        icon: Icons.hourglass_empty_rounded,
        title: 'One moment',
        message: 'Too many weather checks. Try again in a minute.',
        height: height,
        onRetry: onRetry,
      );
    }
    return _Notice(
      key: key,
      icon: Icons.cloud_off_outlined,
      title: "Couldn't load the weather",
      message: isServerUnreachable(error)
          ? serverUnreachableMessage
          : 'Something went wrong on our side. Please try again.',
      height: height,
      onRetry: onRetry,
    );
  }

  final IconData icon;
  final String title;
  final String message;

  /// The room the screen has, so the notice sits in it rather than at the top.
  final double height;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ConstrainedBox(
      constraints: BoxConstraints(
          minHeight: height.isFinite ? height : 0, minWidth: double.infinity),
      // A little above the middle, where the eye lands.
      child: Align(
        alignment: const Alignment(0, -0.35),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(child: Icon(icon, size: 40, color: c.ink3)),
              const SizedBox(height: AppSpacing.md),
              Text(title,
                  textAlign: TextAlign.center,
                  style: AppTypography.title.copyWith(color: c.ink)),
              const SizedBox(height: AppSpacing.xs),
              Text(message,
                  textAlign: TextAlign.center,
                  style: AppTypography.body.copyWith(color: c.ink2)),
              if (onRetry != null) ...[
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
      ),
    );
  }
}

/// The forecast's shape while it loads: the banner, then five rows.
class _WeatherSkeleton extends StatelessWidget {
  const _WeatherSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      label: 'Loading the forecast',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xl),
        child: SkeletonGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SkeletonBox(height: 44, radius: AppRadius.card),
              const SizedBox(height: AppSpacing.md),
              const SkeletonLine(widthFactor: 0.2),
              const SizedBox(height: AppSpacing.xs),
              Container(
                decoration: BoxDecoration(
                  borderRadius: AppRadius.cardR,
                  border: Border.all(color: c.rule),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < 5; i++)
                      Padding(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        child: Row(
                          children: [
                            const SkeletonCircle(size: 36),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SkeletonLine(
                                      widthFactor: i.isEven ? 0.45 : 0.6,
                                      height: 14),
                                  const SizedBox(height: AppSpacing.xs),
                                  const SkeletonLine(widthFactor: 0.35),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            const SkeletonBox(width: 28, height: 16),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              const SkeletonLine(widthFactor: 0.8),
            ],
          ),
        ),
      ),
    );
  }
}
