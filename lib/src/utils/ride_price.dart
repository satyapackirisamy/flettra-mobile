/// What the per-person amount on a ride means.
///
/// The organiser picks one when posting the ride, and every place that shows
/// the amount says which it is: reading ₹21,000 as "roughly what you will
/// spend" when it is in fact a fee to hand over (or the other way round) is an
/// expensive misunderstanding.
library;

enum RidePriceType {
  /// The organiser's estimate of what the trip costs each rider. Everyone pays
  /// their own way; nothing goes to the organiser.
  budget,

  /// A package price each rider pays the organiser, who arranges the trip.
  cost;

  /// The value the API stores and accepts.
  String get apiValue => name;

  /// For menus and field labels.
  String get label => this == cost ? 'Cost' : 'Budget';

  /// The small word beside an amount, e.g. "₹3,000 budget".
  String get tag => this == cost ? 'cost' : 'budget';

  /// One line that tells an organiser which to pick.
  String get organiserHint => this == cost
      ? 'A package price. Riders pay you and you arrange the trip.'
      : 'A rough estimate. Everyone pays their own way.';

  /// One line that tells a rider what the amount on a ride means.
  String get riderExplanation => this == cost
      ? 'Package cost per person. You pay this to the organiser, who arranges the trip.'
      : 'Estimated budget per person. Nobody collects it: it is a guide to what the trip will cost you.';
}

/// Reads the price type off a ride as the API returns it.
///
/// Rides posted before the choice existed carry no `priceType`. For those the
/// old rule still applies: an agency or vendor account sells a package, and
/// everyone else is sharing an estimate.
RidePriceType ridePriceType(dynamic ride) {
  if (ride is! Map) return RidePriceType.budget;
  final stored = ride['priceType']?.toString().toLowerCase();
  if (stored == 'cost') return RidePriceType.cost;
  if (stored == 'budget') return RidePriceType.budget;

  final host = ride['driver'] ?? ride['creator'];
  if (host is Map) {
    final role = (host['role'] ?? '').toString().toLowerCase();
    if (role == 'vendor' || role == 'agency' || host['isAgency'] == true) {
      return RidePriceType.cost;
    }
  }
  return RidePriceType.budget;
}
