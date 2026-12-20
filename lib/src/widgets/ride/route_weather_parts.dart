import 'package:flutter/material.dart';

import '../../services/api_weather.dart';
import '../../theme/flettra_colors.dart';

/// The pictures and colours of "Weather on your route", shared by the screen
/// and the ride page's weather row so the two can never disagree.

/// The icon for a sky. A clear night gets a moon, not a sun.
IconData weatherConditionIcon(String? condition, {bool? isDay}) =>
    switch (condition) {
      'clear' =>
        isDay == false ? Icons.nightlight_outlined : Icons.wb_sunny_outlined,
      'partly_cloudy' => Icons.wb_cloudy_outlined,
      'cloudy' => Icons.cloud_outlined,
      'fog' => Icons.foggy,
      'drizzle' || 'rain' => Icons.water_drop_outlined,
      'heavy_rain' => Icons.water_drop_rounded,
      'thunderstorm' => Icons.thunderstorm_outlined,
      'snow' => Icons.ac_unit_rounded,
      'hail' => Icons.grain_rounded,
      null => Icons.cloud_off_outlined,
      _ => Icons.cloud_outlined,
    };

/// The icon for what a headline is about: an alert, or a calm kind.
IconData weatherHeadlineIcon(String kind) => switch (kind) {
      'thunderstorm' => Icons.thunderstorm_outlined,
      'hail' => Icons.grain_rounded,
      'snow' => Icons.ac_unit_rounded,
      'heavy_rain' => Icons.water_drop_rounded,
      'rain' || 'light_rain' || 'rain_chance' => Icons.water_drop_outlined,
      'fog' || 'visibility' => Icons.foggy,
      'wind' => Icons.air_rounded,
      'heat' => Icons.thermostat_rounded,
      'clear' => Icons.wb_sunny_outlined,
      'dry' || 'mostly_dry' => Icons.cloud_outlined,
      _ => Icons.cloud_outlined,
    };

/// The icon for a place: its sky, unless what it is flagged for is something
/// the sky does not show (wind, heat).
IconData weatherPointIcon(RouteWeatherPoint point) => switch (point.alert) {
      'wind' => Icons.air_rounded,
      'heat' => Icons.thermostat_rounded,
      _ => weatherConditionIcon(point.condition, isDay: point.isDay),
    };

/// A wash and the colour that reads on it, for one severity.
///
/// Neutral for an ordinary hour, amber for one to watch, red for a warning.
/// [calm] is the green of good news, used only by a calm headline.
({Color wash, Color ink}) weatherTone(FlettraColors c, WeatherSeverity severity,
    {bool calm = false}) {
  return switch (severity) {
    WeatherSeverity.warn => (wash: c.badWash, ink: c.bad),
    WeatherSeverity.watch => (wash: c.warnWash, ink: c.warn),
    WeatherSeverity.none =>
      calm ? (wash: c.okWash, ink: c.ok) : (wash: c.surfaceSunken, ink: c.ink2),
  };
}

/// A weather icon in a round tinted well.
class WeatherIconWell extends StatelessWidget {
  const WeatherIconWell({
    super.key,
    required this.icon,
    required this.severity,
    this.calm = false,
    this.size = 36,
  });

  final IconData icon;
  final WeatherSeverity severity;
  final bool calm;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tone = weatherTone(context.c, severity, calm: calm);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: tone.wash, shape: BoxShape.circle),
      // The words beside it say the same thing.
      child: ExcludeSemantics(
        child: Icon(icon, size: size * 0.55, color: tone.ink),
      ),
    );
  }
}
