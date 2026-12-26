import 'rider_stats.dart' show formatCount;

/// The ride passport as the server sends it, and the words built from it.
///
/// Nothing here draws anything or touches the network, so every rule on the
/// passport page can be checked without pumping a widget. A stamp comes from a
/// ride completed on Flettra whose plan reaches the place; none of this reads
/// where the phone is.

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

// ─── The catalogue ───────────────────────────────────────────────────────────

/// The part of India a place is in, for the filter chips.
enum PassportZone {
  north('North'),
  south('South'),
  west('West'),
  east('East'),
  northeast('Northeast'),
  central('Central');

  const PassportZone(this.label);

  final String label;

  static PassportZone? parse(Object? raw) {
    final name = '${raw ?? ''}'.trim().toLowerCase();
    for (final zone in values) {
      if (zone.name == name) return zone;
    }
    return null;
  }
}

/// The kind a milestone stamp is listed under.
const String milestoneKind = 'milestone';

/// A place a rider can collect.
class PlaceStamp {
  const PlaceStamp({
    required this.key,
    required this.name,
    required this.region,
    required this.zone,
    required this.kind,
    required this.crosses,
    required this.elevationM,
    required this.elevationNote,
    required this.blurb,
    required this.permit,
  });

  final String key;
  final String name;

  /// The state or union territory: "Ladakh".
  final String region;
  final PassportZone? zone;

  /// "pass", "hill_station", "coast" and so on.
  final String kind;

  /// True when riding across it is enough; false when the ride has to end
  /// there or stop there.
  final bool crosses;
  final int? elevationM;
  final String? elevationNote;
  final String blurb;

  /// A permit is needed to ride here.
  final bool permit;

  static PlaceStamp? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    final name = _text(raw['name']);
    if (key.isEmpty || name.isEmpty) return null;
    final note = _text(raw['elevationNote']);
    return PlaceStamp(
      key: key,
      name: name,
      region: _text(raw['region']),
      zone: PassportZone.parse(raw['zone']),
      kind: _text(raw['kind']),
      crosses: _text(raw['earn']) == 'cross',
      elevationM: _int(raw['elevationM']),
      elevationNote: note.isEmpty ? null : note,
      blurb: _text(raw['blurb']),
      permit: raw['permit'] == true,
    );
  }
}

/// A stamp for something done rather than somewhere reached.
class MilestoneStamp {
  const MilestoneStamp({
    required this.key,
    required this.name,
    required this.blurb,
  });

  final String key;
  final String name;

  /// What earns it: "5,000 km of completed rides".
  final String blurb;

  static MilestoneStamp? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    final name = _text(raw['name']);
    if (key.isEmpty || name.isEmpty) return null;
    return MilestoneStamp(key: key, name: name, blurb: _text(raw['blurb']));
  }
}

/// Every stamp there is. The server sends it once and again only when it
/// changes, so the app keeps the last copy by its [version].
class PassportCatalog {
  PassportCatalog({
    required this.version,
    required this.places,
    required this.milestones,
  })  : _places = {for (final p in places) p.key: p},
        _milestones = {for (final m in milestones) m.key: m};

  final String version;
  final List<PlaceStamp> places;
  final List<MilestoneStamp> milestones;

  final Map<String, PlaceStamp> _places;
  final Map<String, MilestoneStamp> _milestones;

  PlaceStamp? place(String key) => _places[key];
  MilestoneStamp? milestone(String key) => _milestones[key];

  int get total => places.length + milestones.length;

  /// Null when [raw] is not a catalogue with at least one stamp in it.
  static PassportCatalog? fromJson(String version, Object? raw) {
    if (raw is! Map || version.trim().isEmpty) return null;
    final places = _list(raw['places'])
        .map(PlaceStamp.fromJson)
        .whereType<PlaceStamp>()
        .toList();
    final milestones = _list(raw['milestones'])
        .map(MilestoneStamp.fromJson)
        .whereType<MilestoneStamp>()
        .toList();
    if (places.isEmpty && milestones.isEmpty) return null;
    return PassportCatalog(
        version: version.trim(), places: places, milestones: milestones);
  }
}

// ─── The rider's own passport ────────────────────────────────────────────────

/// A stamp the rider holds.
class EarnedStamp {
  const EarnedStamp({
    required this.key,
    required this.earnedAt,
    this.rideId,
    this.rideTitle,
    this.verified = false,
  });

  final String key;

  /// When the ride that earned it ended, in the phone's time.
  final DateTime earnedAt;

  /// The ride it came from; null once that ride is gone.
  final String? rideId;
  final String? rideTitle;

  /// The rider's place on the live map, at the end of the ride, matched.
  final bool verified;

  static EarnedStamp? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    final at = DateTime.tryParse(_text(raw['earnedAt']));
    if (key.isEmpty || at == null) return null;
    final rideId = _text(raw['rideId']);
    final title = _text(raw['rideTitle']);
    return EarnedStamp(
      key: key,
      earnedAt: at.toLocal(),
      rideId: rideId.isEmpty ? null : rideId,
      rideTitle: title.isEmpty ? null : title,
      verified: raw['verified'] == true,
    );
  }
}

/// How far along a milestone is: 3,240 of 5,000 km.
class StampProgress {
  const StampProgress({
    required this.value,
    required this.target,
    required this.unit,
  });

  final int value;
  final int target;

  /// "km", "states" or "rides".
  final String unit;

  /// From 0 to 1, for the bar.
  double get fraction =>
      target <= 0 ? 0 : (value / target).clamp(0.0, 1.0).toDouble();

  static StampProgress? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final value = _int(raw['value']);
    final target = _int(raw['target']);
    if (value == null || target == null || target <= 0) return null;
    return StampProgress(
        value: value < 0 ? 0 : value, target: target, unit: _text(raw['unit']));
  }
}

class PassportTotals {
  const PassportTotals({
    this.stamps = 0,
    this.places = 0,
    this.placesTotal = 0,
    this.milestones = 0,
    this.milestonesTotal = 0,
    this.kmRidden = 0,
    this.rides = 0,
  });

  final int stamps;
  final int places;
  final int placesTotal;
  final int milestones;
  final int milestonesTotal;

  /// Planned distance of the rides that counted, hosted or joined.
  final int kmRidden;

  /// How many completed rides counted.
  final int rides;

  static PassportTotals fromJson(Object? raw) {
    if (raw is! Map) return const PassportTotals();
    return PassportTotals(
      stamps: _int(raw['stamps']) ?? 0,
      places: _int(raw['places']) ?? 0,
      placesTotal: _int(raw['placesTotal']) ?? 0,
      milestones: _int(raw['milestones']) ?? 0,
      milestonesTotal: _int(raw['milestonesTotal']) ?? 0,
      kmRidden: _int(raw['kmRidden']) ?? 0,
      rides: _int(raw['rides']) ?? 0,
    );
  }
}

class Passport {
  const Passport({
    required this.catalog,
    required this.totals,
    required this.earned,
    required this.progress,
  });

  final PassportCatalog catalog;
  final PassportTotals totals;

  /// Newest first.
  final List<EarnedStamp> earned;

  /// By milestone key, for the ones that count towards something.
  final Map<String, StampProgress> progress;

  /// Reads the answer of `GET /passport`.
  ///
  /// The server leaves the catalogue out when the app said it already holds
  /// that version; [cached] is that copy. Null when there is no catalogue to
  /// read the stamps against, which means asking again without a version.
  static Passport? fromJson(Object? raw, {PassportCatalog? cached}) {
    if (raw is! Map) return null;
    final version = _text(raw['catalogVersion']);
    final catalog = PassportCatalog.fromJson(version, raw['catalog']) ??
        (cached != null && cached.version == version ? cached : null);
    if (catalog == null) return null;

    final earned = _list(raw['earned'])
        .map(EarnedStamp.fromJson)
        .whereType<EarnedStamp>()
        .toList()
      ..sort((a, b) => b.earnedAt.compareTo(a.earnedAt));
    final progress = <String, StampProgress>{};
    final rawProgress = raw['progress'];
    if (rawProgress is Map) {
      rawProgress.forEach((key, value) {
        final parsed = StampProgress.fromJson(value);
        if (parsed != null) progress['$key'] = parsed;
      });
    }
    return Passport(
      catalog: catalog,
      totals: PassportTotals.fromJson(raw['totals']),
      earned: earned,
      progress: progress,
    );
  }
}

// ─── One stamp, earned or not ────────────────────────────────────────────────

/// A stamp as the page shows it: what it is, and whether the rider holds it.
class StampView {
  const StampView({
    required this.key,
    required this.name,
    required this.kind,
    this.region,
    this.zone,
    this.elevationM,
    this.elevationNote,
    this.blurb = '',
    this.permit = false,
    this.crosses = false,
    this.earned,
    this.progress,
  });

  final String key;
  final String name;

  /// A place kind, or [milestoneKind].
  final String kind;
  final String? region;
  final PassportZone? zone;
  final int? elevationM;
  final String? elevationNote;
  final String blurb;
  final bool permit;
  final bool crosses;

  /// Null while the stamp is still to earn.
  final EarnedStamp? earned;
  final StampProgress? progress;

  bool get isEarned => earned != null;
  bool get isMilestone => kind == milestoneKind;

  factory StampView.place(PlaceStamp place, {EarnedStamp? earned}) => StampView(
        key: place.key,
        name: place.name,
        kind: place.kind,
        region: place.region.isEmpty ? null : place.region,
        zone: place.zone,
        elevationM: place.elevationM,
        elevationNote: place.elevationNote,
        blurb: place.blurb,
        permit: place.permit,
        crosses: place.crosses,
        earned: earned,
      );

  factory StampView.milestone(
    MilestoneStamp milestone, {
    EarnedStamp? earned,
    StampProgress? progress,
  }) =>
      StampView(
        key: milestone.key,
        name: milestone.name,
        kind: milestoneKind,
        blurb: milestone.blurb,
        earned: earned,
        progress: earned == null ? progress : null,
      );
}

/// The stamps the rider holds, newest first. A key the catalogue no longer
/// lists is left out: there is nothing to draw for it.
List<StampView> earnedStamps(Passport passport) {
  final out = <StampView>[];
  for (final stamp in passport.earned) {
    final place = passport.catalog.place(stamp.key);
    if (place != null) {
      out.add(StampView.place(place, earned: stamp));
      continue;
    }
    final milestone = passport.catalog.milestone(stamp.key);
    if (milestone != null) {
      out.add(StampView.milestone(milestone, earned: stamp));
    }
  }
  return out;
}

/// The places still to ride, by name, in [zone] or everywhere.
List<StampView> placesToRide(Passport passport, {PassportZone? zone}) {
  final held = {for (final stamp in passport.earned) stamp.key};
  final out = [
    for (final place in passport.catalog.places)
      if (!held.contains(place.key) && (zone == null || place.zone == zone))
        StampView.place(place),
  ];
  out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return out;
}

/// How many places are still to ride in each zone that has any.
Map<PassportZone, int> placesToRideByZone(Passport passport) {
  final counts = <PassportZone, int>{};
  for (final stamp in placesToRide(passport)) {
    final zone = stamp.zone;
    if (zone != null) counts[zone] = (counts[zone] ?? 0) + 1;
  }
  return counts;
}

/// The milestones still to reach, in the catalogue's order, each with how
/// far along it is where that can be counted.
List<StampView> milestonesToReach(Passport passport) {
  final held = {for (final stamp in passport.earned) stamp.key};
  return [
    for (final milestone in passport.catalog.milestones)
      if (!held.contains(milestone.key))
        StampView.milestone(milestone,
            progress: passport.progress[milestone.key]),
  ];
}

/// The stamps earned since the passport was last opened.
///
/// [seen] is what the page had shown by then; null means it has never been
/// opened on this phone, and then every stamp is new to the rider.
Set<String> newStampKeys(Iterable<String> earned, Set<String>? seen) {
  final keys = earned.toSet();
  if (seen == null) return keys;
  return keys.difference(seen);
}

// ─── Words ───────────────────────────────────────────────────────────────────

/// "Dec 2026".
String stampMonth(DateTime at) => '${_months[at.month - 1]} ${at.year}';

/// "14 Dec 2026".
String stampDay(DateTime at) => '${at.day} ${stampMonth(at)}';

/// "5,359 m".
String elevationLabel(int metres) => '${formatCount(metres)} m';

/// "8,420 km".
String kmLabel(int km) => '${formatCount(km)} km';

/// "1 stamp", "12 stamps".
String stampCountLabel(int count) =>
    count == 1 ? '1 stamp' : '${formatCount(count)} stamps';

/// What the place is, in words: "Mountain pass".
String stampKindLabel(String kind) => switch (kind) {
      'pass' => 'Mountain pass',
      'ghat' => 'Ghat road',
      'hill_station' => 'Hill station',
      'valley' => 'Valley',
      'coast' => 'Coast',
      'heritage' => 'Heritage site',
      'desert' => 'Desert',
      'mountain' => 'Mountain',
      'island' => 'Island',
      'lake' => 'Lake',
      'landmark' => 'Landmark',
      milestoneKind => 'Milestone',
      _ => 'Place',
    };

/// "Ladakh · Mountain pass", or just what it is.
String stampWhereLine(StampView stamp) => [
      if ((stamp.region ?? '').isNotEmpty) stamp.region!,
      stampKindLabel(stamp.kind),
    ].join(' · ');

/// The line under a stamp in the grid: a pass shows how high it is, any
/// other earned stamp the month it came, and the rest "Not yet".
String stampQuietLine(StampView stamp) {
  final earned = stamp.earned;
  if (earned == null) return 'Not yet';
  final metres = stamp.elevationM;
  if (stamp.kind == 'pass' && metres != null) return elevationLabel(metres);
  return stampMonth(earned.earnedAt);
}

/// "3,240 of 5,000 km", "3 of 5 states", "2 of 5 rides hosted".
String progressLabel(StampProgress progress) {
  final value = progress.value > progress.target ? progress.target : progress.value;
  final count = '${formatCount(value)} of ${formatCount(progress.target)}';
  return switch (progress.unit) {
    'km' => '$count km',
    'states' => '$count states',
    'rides' => '$count rides hosted',
    _ => count,
  };
}

/// "Earned on 14 Dec 2026 · Ride to Leh".
String earnedLine(EarnedStamp earned) => [
      'Earned on ${stampDay(earned.earnedAt)}',
      if ((earned.rideTitle ?? '').isNotEmpty) earned.rideTitle!,
    ].join(' · ');

/// How a stamp that is still locked is earned.
String lockedLine(StampView stamp) {
  if (stamp.isMilestone) return 'Not earned yet';
  return stamp.crosses
      ? 'Complete a ride that crosses it to earn it'
      : 'Complete a ride that ends here to earn it';
}

/// Shown where the passport says what its stamps rest on.
const String passportSourceLine = 'From rides you completed on Flettra';

/// Shown on a stamp the live map confirmed.
const String stampVerifiedLine = 'Location confirmed during the ride';

/// Shown on a place that needs papers to reach.
const String stampPermitLine = 'Permit needed to ride here';

/// What a screen reader says for a stamp in the grid.
String stampSemantics(StampView stamp, {bool isNew = false}) {
  final earned = stamp.earned;
  if (earned == null) {
    final progress = stamp.progress;
    return [
      '${stamp.name}, not earned yet',
      if (progress != null) progressLabel(progress),
    ].join('. ');
  }
  return [
    '${stamp.name}, earned ${stampMonth(earned.earnedAt)}',
    if (isNew) 'New',
  ].join('. ');
}

// ─── Another rider's passport ────────────────────────────────────────────────

/// A stamp on someone else's passport: what it is and when, never the ride.
class RiderStamp {
  const RiderStamp({
    required this.key,
    required this.name,
    required this.kind,
    required this.earnedAt,
    this.region,
    this.elevationM,
  });

  final String key;
  final String name;
  final String kind;
  final DateTime earnedAt;
  final String? region;
  final int? elevationM;

  static RiderStamp? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    final name = _text(raw['name']);
    final at = DateTime.tryParse(_text(raw['earnedAt']));
    if (key.isEmpty || name.isEmpty || at == null) return null;
    final region = _text(raw['region']);
    return RiderStamp(
      key: key,
      name: name,
      kind: _text(raw['kind']),
      earnedAt: at.toLocal(),
      region: region.isEmpty ? null : region,
      elevationM: _int(raw['elevationM']),
    );
  }

  StampView get view => StampView(
        key: key,
        name: name,
        kind: kind,
        region: region,
        elevationM: elevationM,
        earned: EarnedStamp(key: key, earnedAt: earnedAt),
      );
}

class RiderPassport {
  const RiderPassport({required this.stamps, required this.earned});

  /// How many stamps the rider holds, which can be more than [earned] lists
  /// when this app is older than the catalogue.
  final int stamps;

  /// Newest first.
  final List<RiderStamp> earned;

  static RiderPassport fromJson(Object? raw) {
    if (raw is! Map) return const RiderPassport(stamps: 0, earned: []);
    final earned = _list(raw['earned'])
        .map(RiderStamp.fromJson)
        .whereType<RiderStamp>()
        .toList()
      ..sort((a, b) => b.earnedAt.compareTo(a.earnedAt));
    final totals = raw['totals'];
    final count = totals is Map ? _int(totals['stamps']) : null;
    return RiderPassport(
      stamps: count == null || count < earned.length ? earned.length : count,
      earned: earned,
    );
  }
}

// ─── Reading ─────────────────────────────────────────────────────────────────

String _text(Object? raw) => raw == null ? '' : '$raw'.trim();

int? _int(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.isFinite ? raw.round() : null;
  if (raw is String) return num.tryParse(raw.trim())?.round();
  return null;
}

List<Object?> _list(Object? raw) => raw is List ? raw : const [];
