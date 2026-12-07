import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/utils/rider_stats.dart';

/// What the Stats tab says is decided here, away from any widget.
void main() {
  Map<String, dynamic> server({
    int points = 340,
    int? rank = 4,
    Map<String, dynamic>? above = const {
      'rank': 3,
      'name': 'Arun Raj',
      'compassPoints': 400,
    },
    int rides = 12,
    int hosted = 5,
    int distance = 2480,
    String rating = '4.8',
    int ratings = 12,
  }) =>
      {
        'totalRides': rides,
        'completedRides': 8,
        'ridesAsDriver': hosted,
        'ridesAsPassenger': rides - hosted,
        'totalDistanceKm': distance,
        'compassPoints': points,
        'rank': rank,
        'nextAbove': above,
        'averageRating': rating,
        'totalRatings': ratings,
        'topRoutes': [
          {'route': 'Chennai - Pondicherry', 'trips': 4},
          {'route': 'Chennai - Yelagiri', 'trips': 1},
        ],
      };

  test('reads the numbers the server sends', () {
    final stats = RiderStats.from(server());
    expect(stats.totalRides, 12);
    expect(stats.hosted, 5);
    expect(stats.joined, 7);
    expect(stats.distanceLabel, '2,480 km');
    expect(stats.ratingLabel, '4.8');
    expect(stats.ratingCaption, 'from 12 riders');
    expect(stats.rank, 4);
  });

  test('says how far the next rank is, by first name', () {
    final stats = RiderStats.from(server());
    expect(stats.standingLine, '60 points behind Arun at rank 3');
    expect(stats.progress, closeTo(0.85, 0.001));
  });

  test('level on points is said plainly, not as "0 points behind"', () {
    final stats = RiderStats.from(server(points: 400));
    expect(stats.standingLine, 'Level with Arun at rank 3');
    expect(stats.progress, 1);
  });

  test('one point is singular', () {
    final stats = RiderStats.from(server(points: 399));
    expect(stats.standingLine, '1 point behind Arun at rank 3');
  });

  test('the rider at the top is told so', () {
    final stats = RiderStats.from(server(rank: 1, above: null));
    expect(stats.standingLine, 'You lead the board');
    expect(stats.progress, 1);
  });

  test('a rider the server could not place gets no rank', () {
    final stats = RiderStats.from(server(rank: null, above: null));
    expect(stats.rank, isNull);
    expect(stats.standingLine, 'Host or join rides to earn points');
    expect(stats.progress, 0);
  });

  test('no ratings shows a dash, never 0.0', () {
    final stats = RiderStats.from(server(rating: '0.0', ratings: 0));
    expect(stats.ratingLabel, '–');
    expect(stats.ratingCaption, 'no ratings yet');
    expect(stats.badges.firstWhere((b) => b.id == 'top_rated').earned, isFalse);
  });

  test('badges follow the numbers', () {
    final all = RiderStats.from(server());
    expect(all.badgesEarned, 5);

    final fresh = RiderStats.from(
        server(rides: 0, hosted: 0, distance: 0, rating: '0.0', ratings: 0));
    expect(fresh.badgesEarned, 0);

    final joinedOnly = RiderStats.from(server(rides: 5, hosted: 0, distance: 0));
    final earned = joinedOnly.badges.where((b) => b.earned).map((b) => b.id);
    expect(earned, ['first_ride', 'road_warrior', 'top_rated']);
  });

  test('routes read as "A to B", and one trip is singular', () {
    final routes = RiderStats.from(server()).topRoutes;
    expect(routes.first.label, 'Chennai to Pondicherry');
    expect(routes.first.tripsLabel, '4 trips');
    expect(routes.last.tripsLabel, '1 trip');
  });

  test('large numbers are grouped the Indian way', () {
    expect(formatCount(124800), '1,24,800');
  });

  test('an empty or broken answer reads as zeros, not a crash', () {
    final stats = RiderStats.from(null);
    expect(stats.totalRides, 0);
    expect(stats.topRoutes, isEmpty);
    expect(stats.rank, isNull);

    final odd = RiderStats.from({'totalRides': '3', 'rank': 0, 'topRoutes': 'x'});
    expect(odd.totalRides, 3);
    expect(odd.rank, isNull);
    expect(odd.topRoutes, isEmpty);
  });
}
