/// The day-by-day plan "Plan it for me" returns for a new ride, and what the
/// ride form takes from it.
///
/// Free of Flutter imports so the rules can be tested on their own.
library;

import 'rider_stats.dart' show formatCount;

/// The longest sentence the planner accepts; the server enforces the same.
const int maxPlanPromptLength = 300;

int _int(dynamic value, [int fallback = 0]) {
  if (value is num) return value.round();
  return int.tryParse('${value ?? ''}') ?? fallback;
}

String _text(dynamic value) => value is String ? value.trim() : '';

/// One line of a day: an optional hour and what to do.
class PlanNote {
  const PlanNote({required this.time, required this.text});

  /// "5:00 am", or empty.
  final String time;
  final String text;

  /// "5:00 am · Leave before the traffic", or just the text.
  String get line => time.isEmpty ? text : '$time · $text';
}

class PlanDay {
  const PlanDay({
    required this.day,
    required this.title,
    required this.distanceKm,
    required this.notes,
  });

  final int day;
  final String title;
  final int distanceKm;
  final List<PlanNote> notes;

  /// "Day 1 · Chennai to Dindigul".
  String get heading => 'Day $day · $title';

  /// "420 km", or empty for a day spent in one place.
  String get distanceLabel =>
      distanceKm > 0 ? '${formatCount(distanceKm)} km' : '';
}

class RidePlan {
  const RidePlan({
    required this.title,
    required this.about,
    required this.origin,
    required this.destination,
    required this.bike,
    required this.days,
    required this.riders,
    required this.distanceKm,
    required this.perHeadInr,
    required this.startDate,
    required this.dayPlans,
    required this.tips,
  });

  final String title;

  /// A few sentences on the trip as a whole, for the ride's "About the trip".
  /// Never the day-by-day plan: that is saved as the ride's itinerary.
  final String about;
  final String origin;
  final String destination;

  /// True for a motorbike ride, false for a car.
  final bool bike;
  final int days;
  final int riders;
  final int distanceKm;
  final int perHeadInr;

  /// The day the rider named, when they named one that is still ahead.
  final DateTime? startDate;
  final List<PlanDay> dayPlans;
  final List<String> tips;

  /// Reads the server's answer. Returns null when it holds no usable plan,
  /// so a broken answer is an error message and never a half-filled screen.
  static RidePlan? from(dynamic raw) {
    if (raw is! Map) return null;
    final origin = _text(raw['origin']);
    final destination = _text(raw['destination']);
    final days = <PlanDay>[];
    final rawDays = raw['dayPlans'];
    if (rawDays is List) {
      for (final item in rawDays) {
        if (item is! Map) continue;
        final notes = <PlanNote>[];
        final rawNotes = item['notes'];
        if (rawNotes is List) {
          for (final note in rawNotes) {
            if (note is! Map) continue;
            final text = _text(note['text']);
            if (text.isEmpty) continue;
            notes.add(PlanNote(time: _text(note['time']), text: text));
          }
        }
        final title = _text(item['title']);
        if (title.isEmpty && notes.isEmpty) continue;
        days.add(PlanDay(
          day: days.length + 1,
          title: title.isEmpty ? 'Day ${days.length + 1}' : title,
          distanceKm: _int(item['distanceKm']).clamp(0, 100000),
          notes: notes,
        ));
      }
    }
    if (origin.isEmpty || destination.isEmpty || days.isEmpty) return null;

    final rawTips = raw['tips'];
    final title = _text(raw['title']);
    final about = _text(raw['about']);
    final bike = _text(raw['transportMode']) != 'car';
    final distanceKm = _int(raw['distanceKm']).clamp(0, 1000000);
    return RidePlan(
      title: title.isEmpty ? '$origin to $destination' : title,
      // An older server sends no description; the form still needs one.
      about: about.isNotEmpty
          ? about
          : _plainAbout(origin, destination, bike, days.length, distanceKm),
      origin: origin,
      destination: destination,
      bike: bike,
      days: days.length,
      riders: _int(raw['riders'], 4).clamp(1, 20),
      distanceKm: distanceKm,
      perHeadInr: _int(raw['perHeadInr']).clamp(0, 10000000),
      startDate: DateTime.tryParse(_text(raw['startDate'])),
      dayPlans: days,
      tips: rawTips is List
          ? rawTips.map(_text).where((tip) => tip.isNotEmpty).toList()
          : const [],
    );
  }

  String get distanceLabel => '${formatCount(distanceKm)} km';
  String get daysLabel => '$days';

  /// "₹4,200", or a dash when the plan gave no figure.
  String get perHeadLabel =>
      perHeadInr > 0 ? '₹${formatCount(perHeadInr)}' : '–';

  /// Seats to offer: the group the rider named, less the host.
  int get seatsToOffer => (riders - 1).clamp(1, 19);

  /// The safety and packing notes, one a line, for the ride's "Rules".
  String get asRules => tips.join('\n');

  /// The plan in the shape the ride page's itinerary section reads.
  Map<String, dynamic> get asItinerary => {
        'origin': origin,
        'destination': destination,
        'transportMode': bike ? 'bike' : 'car',
        'duration': '$days ${days == 1 ? 'day' : 'days'}',
        'summary': '$title, $distanceLabel over $days '
            '${days == 1 ? 'day' : 'days'}.',
        'dailyPlan': [
          for (final day in dayPlans)
            {
              'day': day.day,
              'title': day.title,
              'activities': [
                for (final note in day.notes)
                  {'time': note.time, 'description': note.text},
              ],
            },
        ],
      };
}

/// What "About the trip" says when the plan came with no description.
String _plainAbout(
    String origin, String destination, bool bike, int days, int km) {
  final length = days == 1 ? 'A day' : '$days days';
  final by = bike ? 'on motorbikes' : 'by car';
  final far = km > 0 ? ', about ${formatCount(km)} km in all' : '';
  return '$length $by from $origin to $destination$far. '
      'The day-by-day plan is in the itinerary.';
}

/// How many plans are left today, in words: "3 plans left today".
String plansLeftLabel(int remaining) {
  if (remaining <= 0) return "You've used today's plans. More tomorrow.";
  return '$remaining ${remaining == 1 ? 'plan' : 'plans'} left today';
}

/// What to tell the rider when the planner fails, from the HTTP status and the
/// server's own message. The server already writes these for people, so its
/// words are used when it sent any.
String plannerErrorMessage(int? status, dynamic body) {
  final message = body is Map ? body['message'] : null;
  final text = message is List
      ? message.join(', ')
      : (message is String ? message.trim() : '');
  if (text.isNotEmpty && status != null && status >= 400 && status < 600) {
    // A validation list from the server reads like code; say it plainly.
    if (message is List || text.contains('prompt')) {
      return 'Say where you are riding from and to, and for how many days.';
    }
    return text;
  }
  if (status == null) return 'No connection. Check your signal and try again.';
  return "Couldn't make a plan just now. Try again in a moment.";
}
