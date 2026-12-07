/// A rider's numbers as the server sends them, read once for the Stats tab.
///
/// Kept free of Flutter imports so the rules (which badges are earned, what
/// the line under the points says) can be tested on their own.
library;

import 'package:intl/intl.dart';

/// The rider one place above on the leaderboard.
class RiderAbove {
  const RiderAbove({required this.name, required this.rank, required this.points});

  final String name;
  final int rank;
  final int points;
}

/// A route the rider has hosted, and how often.
class TopRoute {
  const TopRoute({required this.label, required this.trips});

  /// "Chennai to Pondicherry".
  final String label;
  final int trips;

  String get tripsLabel => trips == 1 ? '1 trip' : '$trips trips';
}

/// Something a rider earns once. [hint] says how, for one not yet earned.
class RiderBadge {
  const RiderBadge({
    required this.id,
    required this.title,
    required this.hint,
    required this.earned,
  });

  final String id;
  final String title;
  final String hint;
  final bool earned;
}

class RiderStats {
  const RiderStats({
    required this.totalRides,
    required this.completedRides,
    required this.hosted,
    required this.joined,
    required this.distanceKm,
    required this.points,
    required this.rating,
    required this.totalRatings,
    required this.rank,
    required this.above,
    required this.topRoutes,
  });

  final int totalRides;
  final int completedRides;
  final int hosted;
  final int joined;

  /// Known only for rides the rider hosted.
  final int distanceKm;
  final int points;
  final double rating;
  final int totalRatings;

  /// Null when the server could not place the rider.
  final int? rank;
  final RiderAbove? above;
  final List<TopRoute> topRoutes;

  factory RiderStats.from(Object? raw) {
    final map = raw is Map ? raw : const {};
    final next = map['nextAbove'];
    final rank = _intOrNull(map['rank']);

    return RiderStats(
      totalRides: _int(map['totalRides']),
      completedRides: _int(map['completedRides']),
      hosted: _int(map['ridesAsDriver']),
      joined: _int(map['ridesAsPassenger']),
      distanceKm: _int(map['totalDistanceKm']),
      points: _int(map['compassPoints']),
      rating: double.tryParse('${map['averageRating'] ?? ''}') ?? 0,
      totalRatings: _int(map['totalRatings']),
      rank: rank != null && rank > 0 ? rank : null,
      above: next is Map
          ? RiderAbove(
              name: _firstName('${next['name'] ?? ''}'),
              rank: _int(next['rank']),
              points: _int(next['compassPoints']),
            )
          : null,
      topRoutes: [
        if (map['topRoutes'] is List)
          for (final route in map['topRoutes'] as List)
            if (route is Map && '${route['route'] ?? ''}'.trim().isNotEmpty)
              TopRoute(
                label: _routeLabel('${route['route']}'),
                trips: _int(route['trips']),
              ),
      ],
    );
  }

  /// "2,480 km", grouped the way Indian readers expect ("1,24,800 km").
  String get distanceLabel => '${formatCount(distanceKm)} km';

  String get pointsLabel => formatCount(points);

  /// "4.8", or a dash while nobody has rated the rider: "0.0" would read as
  /// the worst possible rating.
  String get ratingLabel =>
      totalRatings > 0 ? rating.toStringAsFixed(1) : '–';

  String get ratingCaption => switch (totalRatings) {
        0 => 'no ratings yet',
        1 => 'from 1 rider',
        _ => 'from $totalRatings riders',
      };

  String get completedCaption => '$completedRides completed';

  /// The line under the points: how far the next rank is.
  ///
  /// It says "behind", not "to pass": riders level on points are ordered by
  /// who joined first, so matching the points may or may not change places.
  String get standingLine {
    final next = above;
    if (rank == null) return 'Host or join rides to earn points';
    if (rank == 1 || next == null) return 'You lead the board';

    final gap = next.points - points;
    final who = next.name.isEmpty ? 'the rider' : next.name;
    if (gap <= 0) return 'Level with $who at rank ${next.rank}';
    final unit = gap == 1 ? 'point' : 'points';
    return '${formatCount(gap)} $unit behind $who at rank ${next.rank}';
  }

  /// How close the rider is to the one above, from 0 to 1.
  double get progress {
    final next = above;
    if (rank == null) return 0;
    if (rank == 1 || next == null) return 1;
    if (next.points <= 0) return 1;
    return (points / next.points).clamp(0.0, 1.0);
  }

  List<RiderBadge> get badges => [
        RiderBadge(
          id: 'first_ride',
          title: 'First ride',
          hint: 'Host or join a ride',
          earned: totalRides >= 1,
        ),
        RiderBadge(
          id: 'road_warrior',
          title: 'Road warrior',
          hint: 'Take part in 5 rides',
          earned: totalRides >= 5,
        ),
        RiderBadge(
          id: 'km_100',
          title: '100 km club',
          hint: 'Host 100 km of rides',
          earned: distanceKm >= 100,
        ),
        RiderBadge(
          id: 'top_rated',
          title: 'Top rated',
          hint: 'Reach a rating of 4.5',
          earned: totalRatings > 0 && rating >= 4.5,
        ),
        RiderBadge(
          id: 'host',
          title: 'Host',
          hint: 'Host a ride',
          earned: hosted >= 1,
        ),
      ];

  int get badgesEarned => badges.where((badge) => badge.earned).length;
}

String formatCount(int value) => NumberFormat.decimalPattern('en_IN').format(value);

int _int(Object? value) => _intOrNull(value) ?? 0;

int? _intOrNull(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value == null) return null;
  final parsed = num.tryParse(value.toString());
  return parsed?.round();
}

/// The server joins the two ends with " - ". Only the first one is replaced,
/// so a place that itself contains a dash keeps it.
String _routeLabel(String raw) {
  final text = raw.trim();
  final cut = text.indexOf(' - ');
  if (cut < 0) return text;
  return '${text.substring(0, cut).trim()} to ${text.substring(cut + 3).trim()}';
}

/// A full name is long for one line under the points; the first name is how
/// riders know each other anyway.
String _firstName(String name) {
  final text = name.trim();
  if (text.isEmpty) return '';
  return text.split(RegExp(r'\s+')).first;
}
