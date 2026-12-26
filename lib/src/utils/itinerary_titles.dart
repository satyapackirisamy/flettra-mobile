/// A short title for every day of a ride's itinerary.
///
/// The server may send `dailyPlan[].title`. Itineraries generated before it
/// did, and any day it left blank, get one made up from what the day holds,
/// so a list of days never reads "Day 1, Day 2, Day 3".
library;

/// The days of a ride's itinerary as the API sends them, skipping anything
/// that is not a day. Empty when the ride has no itinerary.
List<Map<String, dynamic>> itineraryDays(Object? ride) {
  if (ride is! Map) return const [];
  final itinerary = ride['itinerary'];
  final plan = itinerary is Map ? itinerary['dailyPlan'] : null;
  if (plan is! List) return const [];
  return [
    for (final day in plan)
      if (day is Map) day.cast<String, dynamic>(),
  ];
}

/// The day's own number, or its place in the list when it has none.
int itineraryDayNumber(Map day, int index) {
  final raw = day['day'];
  if (raw is num) return raw.toInt();
  return int.tryParse('${raw ?? ''}'.trim()) ?? index + 1;
}

/// The activities of a day, as maps. Anything else is skipped.
List<Map<String, dynamic>> dayActivities(Map day) {
  final list = day['activities'];
  if (list is! List) return const [];
  return [
    for (final a in list)
      if (a is Map) a.cast<String, dynamic>(),
  ];
}

/// What an activity says, from whichever key the generator used.
String activityText(Object? activity) {
  if (activity is String) return activity.trim();
  if (activity is! Map) return '';
  for (final key in const ['description', 'name', 'activity']) {
    final value = activity[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  return '';
}

/// "2 activities", "1 activity".
String activityCountLabel(int n) => '$n ${n == 1 ? 'activity' : 'activities'}';

final RegExp _headingBack = RegExp(
  r'\b(back|return|returns|returning|home|homeward|homebound)\b',
  caseSensitive: false,
);

/// The title of one day.
///
/// In order: the day's own `title`; for the first day of a one-way ride
/// "Chennai to Jaisalmer" (the generator always spends day 1 on getting
/// there); for the last day when it talks about heading back, "Back to
/// Chennai"; otherwise the first activity, cut at a word near [maxLength].
/// Never empty: the last resort is "Day 3".
String itineraryDayTitle(
  Map day, {
  required int index,
  required int dayCount,
  String? origin,
  String? destination,
  int maxLength = 40,
}) {
  final own = day['title'];
  if (own is String && own.trim().isNotEmpty) return own.trim();

  final from = (origin ?? '').trim();
  final to = (destination ?? '').trim();
  final texts = [
    for (final a in dayActivities(day))
      if (activityText(a).isNotEmpty) activityText(a),
  ];

  if (index == 0 &&
      from.isNotEmpty &&
      to.isNotEmpty &&
      from.toLowerCase() != to.toLowerCase()) {
    return '$from to $to';
  }

  if (index > 0 &&
      index == dayCount - 1 &&
      from.isNotEmpty &&
      texts.any(_headingBack.hasMatch)) {
    return 'Back to $from';
  }

  if (texts.isNotEmpty) {
    final cut = trimAtWord(texts.first, maxLength);
    if (cut.isNotEmpty) return cut;
  }
  return 'Day ${itineraryDayNumber(day, index)}';
}

/// [text] cut to about [max] characters at a word boundary, with an ellipsis
/// when anything was dropped. Trailing punctuation goes with the cut.
String trimAtWord(String text, int max) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final bare = clean.replaceFirst(RegExp(r'[\s.,;:!\-–—]+$'), '');
  if (bare.length <= max) return bare;
  var cut = bare.substring(0, max);
  final space = cut.lastIndexOf(' ');
  // A single very long word is cut where it is rather than lost.
  if (space > max ~/ 2) cut = cut.substring(0, space);
  cut = cut.replaceFirst(RegExp(r'[\s.,;:!\-–—]+$'), '');
  return '$cut…';
}
