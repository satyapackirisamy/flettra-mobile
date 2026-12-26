/// The plans Flettra offers, as data.
///
/// Copy and prices live here rather than in the plans screen so they can be
/// changed — or later replaced by what the server sends — without touching
/// layout. Free of Flutter imports so the arithmetic can be tested on its own.
///
/// Nothing here sells anything or enforces a limit. There are no purchases
/// yet; the screen that shows this is hidden behind `plansEnabled`.
library;

import '../utils/rider_stats.dart' show formatCount;

/// How a plan's tag is coloured. The screen maps each to theme tokens.
enum PlanTagTone { neutral, brand, route }

/// Whether prices are shown per month or for a year paid up front.
enum BillingPeriod { monthly, yearly }

class Plan {
  const Plan({
    required this.id,
    required this.name,
    required this.tag,
    required this.tagTone,
    required this.features,
    this.monthlyInr,
    this.yearlyInr,
    this.highlighted = false,
  });

  /// Stable id: `free`, `ride_pro`, `ride_premium`.
  final String id;
  final String name;

  /// The small label on the card, e.g. "For regular riders".
  final String tag;
  final PlanTagTone tagTone;

  /// One short line per thing the plan gives you.
  final List<String> features;

  /// Whole rupees per month when billed monthly. Null for the free plan.
  final int? monthlyInr;

  /// Whole rupees for a year billed up front. Null for the free plan.
  final int? yearlyInr;

  /// The one card drawn with a heavier border.
  final bool highlighted;

  bool get isFree => monthlyInr == null && yearlyInr == null;

  /// What a year works out to per month, rounded to the rupee. Derived so the
  /// figure can never disagree with [yearlyInr].
  int? get yearlyPerMonthInr =>
      yearlyInr == null ? null : (yearlyInr! / 12).round();

  /// The per-month figure for [period].
  int? perMonthInr(BillingPeriod period) =>
      period == BillingPeriod.monthly ? monthlyInr : yearlyPerMonthInr;

  /// Percentage saved by paying yearly, rounded down. Null for the free plan.
  int? get yearlySavingPercent {
    final m = monthlyInr, y = yearlyInr;
    if (m == null || y == null || m == 0) return null;
    return ((1 - y / (m * 12)) * 100).floor();
  }
}

/// `₹1,999`, with Indian digit grouping.
String formatInr(int rupees) => '₹${formatCount(rupees)}';

const Plan freePlan = Plan(
  id: 'free',
  name: 'Free',
  tag: 'Your plan',
  tagTone: PlanTagTone.neutral,
  features: [
    'Join rides, chat and live location',
    '2 open rides and 5 groups',
    '3 AI trip plans a month',
  ],
);

const Plan rideProPlan = Plan(
  id: 'ride_pro',
  name: 'Ride Pro',
  tag: 'For regular riders',
  tagTone: PlanTagTone.brand,
  monthlyInr: 149,
  yearlyInr: 999,
  highlighted: true,
  features: [
    '10 open rides and 20 groups',
    '3 AI trip plans a day',
    'Itineraries you can rewrite',
    'Satellite map and nearby places',
    'Trip expense report',
    '1 package ride a month',
  ],
);

const Plan ridePremiumPlan = Plan(
  id: 'ride_premium',
  name: 'Ride Premium',
  tag: 'For trip organisers',
  tagTone: PlanTagTone.route,
  monthlyInr: 299,
  yearlyInr: 1999,
  features: [
    'Everything in Ride Pro',
    'Unlimited rides, groups and package rides',
    '10 AI trip plans a day',
    'Featured in the ride list',
    'Verified organiser badge',
    'Priority support',
  ],
);

/// In the order the screen shows them.
const List<Plan> planCatalogue = [freePlan, rideProPlan, ridePremiumPlan];

/// The smallest yearly saving across the paid plans, so the "save n%" on the
/// switch is never an overstatement for any of them.
int? get yearlySavingPercent {
  final savings = planCatalogue
      .map((p) => p.yearlySavingPercent)
      .whereType<int>()
      .toList();
  if (savings.isEmpty) return null;
  return savings.reduce((a, b) => a < b ? a : b);
}
