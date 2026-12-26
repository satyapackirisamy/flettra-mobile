import 'package:flutter/material.dart';

import '../../screens/route_weather_screen.dart';
import '../../services/api_service.dart';
import '../../services/api_weather.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/route_weather_format.dart';
import '../motion.dart';
import 'route_weather_parts.dart';

/// The ride page's way into "Weather on your route".
///
/// Takes no room until it has something to say. It asks for the forecast
/// after the page's first frame and never holds the page up; a failure, a
/// finished ride or no forecast leaves it hidden without a word. With a
/// forecast it is a row showing the headline that opens the screen; before
/// the forecast opens it is one quiet line.
///
/// Carries its own space above, so a hidden entry leaves no gap.
class RideWeatherEntry extends StatefulWidget {
  const RideWeatherEntry({
    super.key,
    required this.rideId,
    required this.ride,
    this.loader,
    this.clock,
  });

  final String rideId;

  /// The ride as the page has it. Only its status and timing are read, to
  /// know when to skip asking and when to ask again.
  final Map<String, dynamic> ride;

  /// Fetches the forecast. Tests pass their own; the app asks the server.
  @visibleForTesting
  final Future<RouteWeather> Function(String rideId)? loader;

  /// The time, for "tomorrow". Tests pass their own.
  @visibleForTesting
  final DateTime Function()? clock;

  /// What decides the forecast on the ride's side. A change means ask again.
  static String stampOf(Map<String, dynamic> ride) =>
      '${ride['status']}|${ride['departureDate']}|${ride['departureTime']}'
      '|${ride['updatedAt']}';

  /// A ride that is over has no forecast, so the server is not asked.
  static bool isOver(Map<String, dynamic> ride) {
    final status = '${ride['status'] ?? ''}'.toLowerCase();
    return status == 'completed' || status == 'cancelled';
  }

  @override
  State<RideWeatherEntry> createState() => _RideWeatherEntryState();
}

class _RideWeatherEntryState extends State<RideWeatherEntry> {
  RouteWeather? _weather;

  /// Counts requests, so a slow old answer never replaces a newer one.
  int _asked = 0;

  DateTime get _now => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    // After the first frame: the page paints before the weather is asked for.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(RideWeatherEntry old) {
    super.didUpdateWidget(old);
    if (old.rideId != widget.rideId ||
        RideWeatherEntry.stampOf(old.ride) !=
            RideWeatherEntry.stampOf(widget.ride)) {
      _load();
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    final asked = ++_asked;
    if (RideWeatherEntry.isOver(widget.ride)) {
      if (_weather != null) setState(() => _weather = null);
      return;
    }
    RouteWeather? weather;
    try {
      final load = widget.loader ?? ApiService().getRideWeather;
      weather = await load(widget.rideId);
    } catch (_) {
      // Weather is an extra on this page: any failure just leaves it hidden.
      weather = null;
    }
    if (!mounted || asked != _asked) return;
    setState(() => _weather = weather);
  }

  void _open() {
    openRouteWeather(context,
        rideId: widget.rideId,
        initial: _weather,
        loader: widget.loader,
        clock: widget.clock);
  }

  @override
  Widget build(BuildContext context) {
    final weather = _weather;
    final headline = weather?.headline;

    final Widget child;
    if (weather != null &&
        weather.status == RouteWeatherStatus.ok &&
        headline != null) {
      child = _HeadlineRow(
        key: const ValueKey('weather-entry'),
        headline: headline,
        rainGear: weather.rainGear,
        now: _now,
        onTap: _open,
      );
    } else if (weather != null &&
        weather.status == RouteWeatherStatus.tooEarly) {
      child = const _OpensSoonLine(key: ValueKey('weather-entry-early'));
    } else {
      child = const SizedBox(width: double.infinity);
    }

    if (prefersReducedMotion(context)) return child;
    // Grows into place instead of shoving the page down in one frame.
    return AnimatedSize(
      duration: AppDuration.base,
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: AppDuration.base,
        child: child,
      ),
    );
  }
}

/// The headline as a row that opens the screen. Quiet when the news is good;
/// on an amber or red wash when there is weather to watch.
class _HeadlineRow extends StatelessWidget {
  const _HeadlineRow({
    super.key,
    required this.headline,
    required this.rainGear,
    required this.now,
    required this.onTap,
  });

  final WeatherHeadline headline;
  final bool rainGear;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final calm = headline.severity == WeatherSeverity.none;
    final tone = weatherTone(c, headline.severity);
    final title = headlineText(headline, now: now);
    final subtitle = rainGear
        ? 'Weather on your route · carry rain gear'
        : 'Weather on your route';

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Semantics(
        button: true,
        label: '$title. $subtitle',
        child: Pressable(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: AppTouch.min),
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            decoration: BoxDecoration(
              color: tone.wash,
              borderRadius: AppRadius.cardR,
            ),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  Icon(weatherHeadlineIcon(headline.kind),
                      color: calm ? c.ink : tone.ink, size: 22),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: AppTypography.bodyStrong
                                .copyWith(color: c.ink)),
                        Text(subtitle,
                            style: AppTypography.footnote
                                .copyWith(color: c.ink2)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.ink3),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Before the forecast opens: one quiet line, nothing to tap.
class _OpensSoonLine extends StatelessWidget {
  const _OpensSoonLine({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(
          top: AppSpacing.sm, left: AppSpacing.xxs, right: AppSpacing.xxs),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Icon(Icons.wb_cloudy_outlined, size: 16, color: c.ink3),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(weatherOpensSoonText,
                style: AppTypography.footnote.copyWith(color: c.ink2)),
          ),
        ],
      ),
    );
  }
}
