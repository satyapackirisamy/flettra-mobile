import 'chat_time.dart';
import 'live_route.dart';
import 'polyline.dart';

/// Road hazard reports as the app reads them: what riders flagged on the
/// road, how far it is, and what the map says about it. No Flutter here, so
/// all of it is unit tested.

/// What a rider can flag. The words are the server's.
enum HazardKind {
  pothole('pothole', 'Bad stretch'),
  landslide('landslide', 'Landslide'),
  roadClosed('road_closed', 'Road closed'),
  waterlogging('waterlogging', 'Waterlogging'),
  accident('accident', 'Accident'),
  animals('animals', 'Animals on road'),
  other('other', 'Hazard');

  const HazardKind(this.wire, this.label);

  /// The kind as the server names it.
  final String wire;

  /// The kind in a sentence: "Landslide 3 km ahead".
  final String label;

  /// The kind as a choice in the report sheet.
  String get choice => this == HazardKind.other ? 'Something else' : label;

  /// Null for a kind this version of the app does not know.
  static HazardKind? parse(Object? raw) {
    final wire = '${raw ?? ''}';
    for (final k in values) {
      if (k.wire == wire) return k;
    }
    return null;
  }
}

/// A rider's answer on someone else's report.
enum HazardVote {
  confirm('confirm'),
  clear('clear');

  const HazardVote(this.wire);
  final String wire;

  static HazardVote? parse(Object? raw) {
    final wire = '${raw ?? ''}';
    for (final v in values) {
      if (v.wire == wire) return v;
    }
    return null;
  }
}

/// The longest note a report carries.
const int hazardNoteMax = 140;

/// A hazard this near the route counts as on it.
const double hazardOnRouteKm = 0.5;

/// A rider further than this from the route is not measured along it.
const double hazardRiderOffRouteKm = 2;

/// How far ahead a hazard earns the heads-up banner.
const double hazardHeadsUpKm = 5;

/// Where reports are taken: India, with its islands, and a little over the
/// border for rides that cross it. The server checks the same box.
bool hazardInIndia(double lat, double lng) =>
    lat >= 6 && lat <= 37.5 && lng >= 68 && lng <= 97.5;

/// One report, as `GET /rides/:id/hazards` and the `roadHazard` event give it.
class RoadHazard {
  const RoadHazard({
    required this.id,
    required this.kind,
    required this.lat,
    required this.lng,
    required this.reporterName,
    required this.createdAt,
    required this.expiresAt,
    this.note,
    this.mine = false,
    this.confirmations = 0,
    this.myVote,
  });

  final String id;
  final HazardKind kind;
  final String? note;
  final double lat;
  final double lng;

  /// The reporter's first name.
  final String reporterName;

  /// I reported it: I can remove it, and do not vote on it.
  final bool mine;
  final DateTime createdAt;
  final DateTime expiresAt;

  /// Riders other than the reporter who said it is still there.
  final int confirmations;
  final HazardVote? myVote;

  /// Null for anything that is not a whole report: no id, a kind this
  /// version does not know, no position, or no times.
  static RoadHazard? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}';
    final kind = HazardKind.parse(raw['kind']);
    final lat = _num(raw['lat']);
    final lng = _num(raw['lng']);
    final createdAt = DateTime.tryParse('${raw['createdAt'] ?? ''}');
    final expiresAt = DateTime.tryParse('${raw['expiresAt'] ?? ''}');
    if (id.isEmpty ||
        kind == null ||
        lat == null ||
        lng == null ||
        lat.abs() > 90 ||
        lng.abs() > 180 ||
        createdAt == null ||
        expiresAt == null) {
      return null;
    }
    final note = '${raw['note'] ?? ''}'.trim();
    final name = '${raw['reporterName'] ?? ''}'.trim();
    final n = raw['confirmations'];
    return RoadHazard(
      id: id,
      kind: kind,
      note: note.isEmpty ? null : note,
      lat: lat,
      lng: lng,
      reporterName: name.isEmpty ? 'A rider' : name,
      mine: raw['mine'] == true,
      createdAt: createdAt,
      expiresAt: expiresAt,
      confirmations: n is num && n > 0 ? n.toInt() : 0,
      myVote: HazardVote.parse(raw['myVote']),
    );
  }

  /// Every whole report in [raw]; anything else in the list is left out.
  static List<RoadHazard> listFromJson(Object? raw) => [
        if (raw is List)
          for (final e in raw)
            if (fromJson(e) case final h?) h,
      ];

  /// Still on the map at [now]: reports run out on their own.
  bool activeAt(DateTime now) => expiresAt.isAfter(now);

  /// Drawn in red, as a road that cannot be ridden.
  bool get closesRoad => kind == HazardKind.roadClosed;

  /// "Landslide, one lane open", or the kind alone without a note.
  String get title {
    final n = note;
    if (n == null || n.isEmpty) return kind.label;
    return '${kind.label}, ${_lowerFirst(n)}';
  }

  /// The report as it reads the moment I tap [vote], before the server
  /// answers: my answer set, and the count moved by my own part in it.
  RoadHazard withVote(HazardVote vote) {
    if (mine || myVote == vote) return this;
    var n = confirmations;
    if (vote == HazardVote.confirm) n++;
    if (myVote == HazardVote.confirm) n--;
    return RoadHazard(
      id: id,
      kind: kind,
      note: note,
      lat: lat,
      lng: lng,
      reporterName: reporterName,
      mine: mine,
      createdAt: createdAt,
      expiresAt: expiresAt,
      confirmations: n < 0 ? 0 : n,
      myVote: vote,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RoadHazard &&
      other.id == id &&
      other.kind == kind &&
      other.note == note &&
      other.lat == lat &&
      other.lng == lng &&
      other.reporterName == reporterName &&
      other.mine == mine &&
      other.createdAt.isAtSameMomentAs(createdAt) &&
      other.expiresAt.isAtSameMomentAs(expiresAt) &&
      other.confirmations == confirmations &&
      other.myVote == myVote;

  @override
  int get hashCode => Object.hash(id, kind, note, lat, lng, reporterName, mine,
      createdAt.microsecondsSinceEpoch, expiresAt.microsecondsSinceEpoch,
      confirmations, myVote);

  @override
  String toString() => 'RoadHazard($id, ${kind.wire}, $lat, $lng)';
}

double? _num(Object? raw) {
  if (raw is num) return raw.toDouble();
  return double.tryParse('${raw ?? ''}');
}

/// A sentence's first letter in lower case, unless the word is written in
/// capitals ("NH 275 blocked" stays as it is).
String _lowerFirst(String s) {
  if (s.length < 2) return s.toLowerCase();
  final second = s[1];
  final shouting = second == second.toUpperCase() && second != second.toLowerCase();
  return shouting ? s : s[0].toLowerCase() + s.substring(1);
}

/// Where a hazard is from where I am.
enum HazardSide { ahead, behind, here, away }

/// How far a hazard is, and on which side of me.
typedef HazardPlace = ({HazardSide side, double km});

/// Where [hazard] is from [me]: ahead or behind along [line] when both are on
/// the route, else how far away in a straight line. Null without a position:
/// never a guess.
HazardPlace? hazardPlace(RoadHazard hazard, RoutePoint? me, RouteLine? line) {
  if (me == null) return null;
  if (line != null) {
    final mine = line.locate(me.lat, me.lng);
    final theirs = line.locate(hazard.lat, hazard.lng);
    if (mine.offKm <= hazardRiderOffRouteKm && theirs.offKm <= hazardOnRouteKm) {
      final gap = theirs.alongKm - mine.alongKm;
      if (gap.abs() < 0.05) return (side: HazardSide.here, km: 0);
      return gap > 0
          ? (side: HazardSide.ahead, km: gap)
          : (side: HazardSide.behind, km: -gap);
    }
  }
  final km = kmBetweenPoints(me.lat, me.lng, hazard.lat, hazard.lng);
  if (km < 0.05) return (side: HazardSide.here, km: 0);
  return (side: HazardSide.away, km: km);
}

/// "12 km ahead", "800 m behind", "5 km away", "Right here".
String hazardPlaceText(HazardPlace place) => switch (place.side) {
      HazardSide.ahead => '${formatKm(place.km)} ahead',
      HazardSide.behind => '${formatKm(place.km)} behind',
      HazardSide.away => '${formatKm(place.km)} away',
      HazardSide.here => 'Right here',
    };

/// "20 min ago", "2 h ago", "just now", "yesterday", then the day or date.
String hazardAge(DateTime createdAt, DateTime now) {
  final text = notificationTime(createdAt, now: now);
  return switch (text) {
    'Just now' => 'just now',
    'Yesterday' => 'yesterday',
    _ => text,
  };
}

/// The card's second line: "12 km ahead · Vikram, 20 min ago". Without a
/// position it is who and when alone.
String hazardByline(RoadHazard hazard,
    {required RoutePoint? me, required RouteLine? line, required DateTime now}) {
  final place = hazardPlace(hazard, me, line);
  final who = hazard.mine ? 'You' : hazard.reporterName;
  return [
    if (place != null) hazardPlaceText(place),
    '$who, ${hazardAge(hazard.createdAt, now)}',
  ].join(' · ');
}

/// The card's quiet line: who else has seen it.
String hazardConfirmLine(RoadHazard hazard) {
  if (!hazard.mine && hazard.myVote == HazardVote.clear) {
    return 'You marked it cleared. It goes once more riders agree.';
  }
  final n = hazard.confirmations;
  if (n <= 0) {
    return hazard.mine ? 'No one has confirmed it yet' : 'Be the first to confirm';
  }
  return n == 1 ? '1 rider confirmed it' : '$n riders confirmed it';
}

/// "2 hazards reported on this route".
String hazardCountLine(int n) =>
    n == 1 ? '1 hazard reported on this route' : '$n hazards reported on this route';

/// A hazard coming up, and how far.
typedef HazardAhead = ({RoadHazard hazard, double km});

/// The nearest hazard ahead of [me] on [line], within [withinKm]. Left out:
/// my own reports, the ones I marked cleared, the ones in [dismissed], and
/// anything that has run out. Null without a route or a position, or when I
/// am off the route: "ahead" cannot be known then.
HazardAhead? nearestHazardAhead(
  Iterable<RoadHazard> hazards, {
  required RoutePoint? me,
  required RouteLine? line,
  required DateTime now,
  Set<String> dismissed = const {},
  double withinKm = hazardHeadsUpKm,
}) {
  if (me == null || line == null) return null;
  final mine = line.locate(me.lat, me.lng);
  if (mine.offKm > hazardRiderOffRouteKm) return null;
  HazardAhead? best;
  for (final h in hazards) {
    if (h.mine || h.myVote == HazardVote.clear) continue;
    if (dismissed.contains(h.id) || !h.activeAt(now)) continue;
    final at = line.locate(h.lat, h.lng);
    if (at.offKm > hazardOnRouteKm) continue;
    final km = at.alongKm - mine.alongKm;
    // The last 50 m is "here": the rider can see it.
    if (km < 0.05 || km > withinKm) continue;
    if (best == null || km < best.km) best = (hazard: h, km: km);
  }
  return best;
}

/// The banner's words: "Landslide 3 km ahead".
String hazardHeadsUp(HazardAhead ahead) =>
    '${ahead.hazard.kind.label} ${formatKm(ahead.km)} ahead';

/// The ones of [hazards] that lie on [line] and are still up at [now], for
/// the route page. Without a line there is nothing to measure against, and
/// all that are still up are kept.
List<RoadHazard> hazardsAlong(
        Iterable<RoadHazard> hazards, RouteLine? line, DateTime now) =>
    [
      for (final h in hazards)
        if (h.activeAt(now) &&
            (line == null || line.locate(h.lat, h.lng).offKm <= hazardOnRouteKm))
          h,
    ];
