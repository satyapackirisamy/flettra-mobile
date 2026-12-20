/// Paper reminders in the Garage: insurance, the pollution certificate and the
/// next service for each vehicle, and the rider's own driving licence.
///
/// The model, how each paper reads on its row (the line under its name and the
/// chip beside it), and what the add/edit sheet checks and sends. Pure Dart so
/// it can be tested on its own.
///
/// A date here is a calendar date with no time: always a `DateTime.utc(y, m,
/// d)`, so two dates compare and subtract without a time zone getting in.
library;

/// The papers the app keeps a date for.
enum PaperKind {
  insurance,
  puc,
  service,
  licence;

  /// What the server calls it.
  String get wire => name;

  /// The row's title.
  String get label => switch (this) {
        PaperKind.insurance => 'Insurance',
        PaperKind.puc => 'Pollution certificate',
        PaperKind.service => 'Next service',
        PaperKind.licence => 'Driving licence',
      };

  /// The licence is the rider's; the rest belong to a vehicle.
  bool get forVehicle => this != PaperKind.licence;

  /// Null for a kind this app does not know, so a newer server's paper is
  /// skipped rather than shown wrongly.
  static PaperKind? parse(Object? raw) {
    final text = '$raw'.trim().toLowerCase();
    for (final kind in PaperKind.values) {
      if (kind.wire == text) return kind;
    }
    return null;
  }

  /// The kinds a vehicle has, in the order its card lists them.
  static const List<PaperKind> vehicleKinds = [
    PaperKind.insurance,
    PaperKind.puc,
    PaperKind.service,
  ];
}

/// Limits the server enforces, mirrored so the sheet can stop early.
abstract final class PaperLimits {
  /// The highest odometer or service reading, in km.
  static const int maxKm = 2000000;

  /// A paper that ran out longer ago than this is not worth tracking.
  static const int pastYears = 5;

  /// How far ahead each paper can sensibly run.
  static int aheadYears(PaperKind kind) => switch (kind) {
        PaperKind.insurance => 6,
        PaperKind.puc => 2,
        PaperKind.service => 3,
        PaperKind.licence => 25,
      };

  /// The earliest date the sheet offers.
  static DateTime firstDate(DateTime today) => _addYears(today, -pastYears);

  /// The latest date the sheet offers for [kind].
  static DateTime lastDate(PaperKind kind, DateTime today) =>
      _addYears(today, aheadYears(kind));

  /// A paper is "due soon" from this many days before it runs out.
  static const int soonDays = 30;

  /// A service is "due soon" from this many km before its reading.
  static const int soonKm = 500;
}

/// 29 Feb lands on 28 Feb in a short year.
DateTime _addYears(DateTime date, int years) {
  final moved = DateTime.utc(date.year + years, date.month, date.day);
  return moved.month == date.month
      ? moved
      : DateTime.utc(date.year + years, date.month + 1, 0);
}

// ─── Dates ───────────────────────────────────────────────────────────────────

/// Today's date in India at [now], whatever zone the phone is set to. The
/// server counts its reminders by the same calendar.
DateTime indiaToday(DateTime now) {
  final ist = now.toUtc().add(const Duration(hours: 5, minutes: 30));
  return DateTime.utc(ist.year, ist.month, ist.day);
}

/// A date picked in the calendar (local midnight), or any other, as a plain
/// calendar date.
DateTime dateOnly(DateTime picked) =>
    DateTime.utc(picked.year, picked.month, picked.day);

final RegExp _dateKey = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// "2027-03-14" as a date, or null when it is not a real one. A full
/// timestamp is refused: a paper's date has no time, and reading one would
/// move it by a day in some zones.
DateTime? parseDateKey(Object? raw) {
  if (raw is! String) return null;
  final match = _dateKey.firstMatch(raw.trim());
  if (match == null) return null;
  final y = int.parse(match.group(1)!);
  final m = int.parse(match.group(2)!);
  final d = int.parse(match.group(3)!);
  final date = DateTime.utc(y, m, d);
  return (date.year == y && date.month == m && date.day == d) ? date : null;
}

/// "2027-03-14", what the server takes.
String dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

const List<String> _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "14 Mar 2027".
String paperDateLabel(DateTime date) =>
    '${date.day} ${_months[date.month - 1]} ${date.year}';

/// Whole days from [from] to [to]; negative when [to] is earlier.
int daysBetween(DateTime from, DateTime to) =>
    dateOnly(to).difference(dateOnly(from)).inDays;

/// "18,240" and "1,18,240": km the way India groups digits.
String formatKm(int km) {
  final digits = km.abs().toString();
  if (digits.length <= 3) return km < 0 ? '-$digits' : digits;
  final head = digits.substring(0, digits.length - 3);
  final tail = digits.substring(digits.length - 3);
  final out = StringBuffer();
  for (var i = 0; i < head.length; i++) {
    if (i > 0 && (head.length - i) % 2 == 0) out.write(',');
    out.write(head[i]);
  }
  return '${km < 0 ? '-' : ''}$out,$tail';
}

// ─── Model ───────────────────────────────────────────────────────────────────

/// One paper: its kind, the date it runs out, and for a service the odometer
/// reading it falls due at. Nothing else is kept: no numbers, no photos.
class VehiclePaper {
  const VehiclePaper({required this.kind, this.expiresOn, this.dueKm});

  final PaperKind kind;

  /// The last day it is valid; for a service, the day it is due by.
  final DateTime? expiresOn;

  /// Service only.
  final int? dueKm;

  /// Null when [json] is not a paper the app can show: an unknown kind, or
  /// neither a date nor a reading.
  static VehiclePaper? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = PaperKind.parse(json['kind']);
    if (kind == null) return null;
    final expiresOn = parseDateKey(json['expiresOn']);
    final dueKm = kind == PaperKind.service ? _km(json['dueKm']) : null;
    if (expiresOn == null && dueKm == null) return null;
    return VehiclePaper(kind: kind, expiresOn: expiresOn, dueKm: dueKm);
  }

  @override
  bool operator ==(Object other) =>
      other is VehiclePaper &&
      other.kind == kind &&
      other.expiresOn == expiresOn &&
      other.dueKm == dueKm;

  @override
  int get hashCode => Object.hash(kind, expiresOn, dueKm);

  @override
  String toString() => 'VehiclePaper(${kind.wire}, '
      '${expiresOn == null ? null : dateKey(expiresOn!)}, $dueKm)';
}

/// One vehicle's papers and what its odometer last read.
class VehiclePapers {
  const VehiclePapers({this.odometerKm, this.papers = const []});

  final int? odometerKm;

  /// In the card's order: insurance, pollution certificate, service.
  final List<VehiclePaper> papers;

  static const VehiclePapers none = VehiclePapers();

  VehiclePaper? of(PaperKind kind) {
    for (final p in papers) {
      if (p.kind == kind) return p;
    }
    return null;
  }

  /// The kinds this vehicle has no paper for yet.
  List<PaperKind> get missing =>
      [for (final k in PaperKind.vehicleKinds) if (of(k) == null) k];

  /// With [paper] set, replacing the one of its kind.
  VehiclePapers withPaper(VehiclePaper paper) => VehiclePapers(
        odometerKm: odometerKm,
        papers: _sorted([
          for (final p in papers)
            if (p.kind != paper.kind) p,
          paper,
        ]),
      );

  VehiclePapers without(PaperKind kind) => VehiclePapers(
        odometerKm: odometerKm,
        papers: [
          for (final p in papers)
            if (p.kind != kind) p,
        ],
      );

  VehiclePapers withOdometer(int? km) =>
      VehiclePapers(odometerKm: km, papers: papers);

  static List<VehiclePaper> _sorted(List<VehiclePaper> list) => list
    ..sort((a, b) => PaperKind.vehicleKinds
        .indexOf(a.kind)
        .compareTo(PaperKind.vehicleKinds.indexOf(b.kind)));
}

/// Everything `GET /users/me/papers` answers: the rider's licence and each
/// vehicle's papers, by vehicle id.
class GaragePapers {
  const GaragePapers({this.licence, this.vehicles = const {}});

  final VehiclePaper? licence;
  final Map<String, VehiclePapers> vehicles;

  static const GaragePapers none = GaragePapers();

  /// A vehicle the server did not mention (added a moment ago) has none.
  VehiclePapers of(String vehicleId) =>
      vehicles[vehicleId] ?? VehiclePapers.none;

  /// Tolerant of anything missing or of the wrong type, and of the `{data:
  /// ...}` envelope.
  static GaragePapers fromJson(Object? json) {
    var body = json;
    if (body is Map && body['data'] is Map && !body.containsKey('vehicles')) {
      body = body['data'];
    }
    if (body is! Map) return none;
    final licence = VehiclePaper.fromJson(body['licence']);
    final vehicles = <String, VehiclePapers>{};
    final raw = body['vehicles'];
    if (raw is List) {
      for (final item in raw) {
        if (item is! Map) continue;
        final id = item['vehicleId'];
        if (id == null || '$id'.isEmpty) continue;
        final papers = item['papers'];
        vehicles['$id'] = VehiclePapers(
          odometerKm: _km(item['odometerKm'], zeroAllowed: true),
          papers: VehiclePapers._sorted([
            if (papers is List)
              for (final p in papers)
                if (VehiclePaper.fromJson(p) case final VehiclePaper paper)
                  if (paper.kind.forVehicle) paper,
          ]),
        );
      }
    }
    return GaragePapers(
      licence: licence?.kind == PaperKind.licence ? licence : null,
      vehicles: vehicles,
    );
  }

  GaragePapers withLicence(VehiclePaper? paper) =>
      GaragePapers(licence: paper, vehicles: vehicles);

  GaragePapers withVehicle(String vehicleId, VehiclePapers papers) =>
      GaragePapers(licence: licence, vehicles: {...vehicles, vehicleId: papers});
}

int? _km(Object? raw, {bool zeroAllowed = false}) {
  final value = raw is num
      ? (raw == raw.roundToDouble() ? raw.toInt() : null)
      : (raw is String ? int.tryParse(raw.trim()) : null);
  if (value == null || value < (zeroAllowed ? 0 : 1)) return null;
  return value > PaperLimits.maxKm ? null : value;
}

// ─── How a paper reads ───────────────────────────────────────────────────────

/// The colour family of a status chip: the app's ok, warn and bad washes, or
/// a plain neutral one.
enum PaperTone { ok, warn, bad, neutral }

/// What a paper's row says: the line under its name and the chip beside it.
class PaperStatus {
  const PaperStatus(this.tone, this.chip, this.line);

  final PaperTone tone;

  /// "Valid", "12 days left", "Renew", "760 km to go".
  final String chip;

  /// "Expires 1 Jan 2027", "At 19,000 km".
  final String line;

  /// Due soon or overdue: what the summary line counts.
  bool get needsAttention => tone == PaperTone.warn || tone == PaperTone.bad;

  @override
  bool operator ==(Object other) =>
      other is PaperStatus &&
      other.tone == tone &&
      other.chip == chip &&
      other.line == line;

  @override
  int get hashCode => Object.hash(tone, chip, line);

  @override
  String toString() => 'PaperStatus(${tone.name}, "$chip", "$line")';
}

/// The row for a paper that has not been added.
PaperStatus paperNotSet(PaperKind kind) => PaperStatus(
      PaperTone.neutral,
      'Not set',
      kind == PaperKind.service
          ? 'Add when it is due'
          : 'Add its expiry date',
    );

/// How [paper] stands on [today], given what the odometer reads (which only
/// a service uses).
///
/// A dated paper is valid while it has more than 30 days, due soon from 30
/// days down to its last day, and expired after it. A service counts down in
/// km, in days, or both, and shows whichever is nearer to due.
PaperStatus paperStatus(VehiclePaper paper,
    {required DateTime today, int? odometerKm}) {
  if (paper.kind == PaperKind.service) {
    return _serviceStatus(paper, today, odometerKm);
  }
  final date = paper.expiresOn;
  if (date == null) return paperNotSet(paper.kind);
  final days = daysBetween(today, date);
  final label = paperDateLabel(date);
  if (days < 0) return PaperStatus(PaperTone.bad, 'Renew', 'Expired $label');
  if (days <= PaperLimits.soonDays) {
    return PaperStatus(PaperTone.warn, _daysChip(days), 'Expires $label');
  }
  return PaperStatus(PaperTone.ok, 'Valid', 'Valid till $label');
}

String _daysChip(int days) => switch (days) {
      0 => 'Today',
      1 => 'Tomorrow',
      _ => '$days days left',
    };

PaperStatus _serviceStatus(VehiclePaper paper, DateTime today, int? odometer) {
  final dueKm = paper.dueKm;
  final date = paper.expiresOn;
  if (dueKm == null && date == null) return paperNotSet(PaperKind.service);

  final line = [
    if (dueKm != null) 'At ${formatKm(dueKm)} km',
    if (date != null) '${dueKm == null ? 'By' : 'or by'} ${paperDateLabel(date)}',
  ].join(' ');

  // Each way of counting gives a chip and how pressing it is: 3 overdue,
  // 2 due soon, 1 some way off, 0 cannot tell yet.
  (int, PaperTone, String)? byKm;
  if (dueKm != null) {
    if (odometer == null) {
      byKm = (0, PaperTone.neutral, 'Add odometer');
    } else {
      final left = dueKm - odometer;
      byKm = left <= 0
          ? (3, PaperTone.bad, 'Service due')
          : left <= PaperLimits.soonKm
              ? (2, PaperTone.warn, '${formatKm(left)} km to go')
              : (1, PaperTone.neutral, '${formatKm(left)} km to go');
    }
  }
  (int, PaperTone, String)? byDate;
  if (date != null) {
    final days = daysBetween(today, date);
    byDate = days < 0
        ? (3, PaperTone.bad, 'Service due')
        : days <= PaperLimits.soonDays
            ? (2, PaperTone.warn, _daysChip(days))
            : (1, PaperTone.neutral, '$days days to go');
  }

  // The more pressing of the two; km when they tie.
  final pick = (byKm == null || (byDate != null && byDate.$1 > byKm.$1))
      ? byDate!
      : byKm;
  return PaperStatus(pick.$2, pick.$3, line);
}

/// "18,240 km on the clock", or null when the rider has not said.
String? odometerLine(int? km) =>
    km == null ? null : '${formatKm(km)} km on the clock';

/// The one line above the papers: how many need a look.
class PapersSummary {
  const PapersSummary(this.tone, this.text);

  final PaperTone tone;
  final String text;

  @override
  String toString() => 'PapersSummary(${tone.name}, "$text")';
}

/// Null when no paper has been added anywhere: the empty card does the
/// talking then. [vehicleIds] are the vehicles on screen; papers of a vehicle
/// that has since gone are not counted.
PapersSummary? papersSummary(GaragePapers papers,
    {required Iterable<String> vehicleIds, required DateTime today}) {
  var total = 0;
  var attention = 0;
  var overdue = false;
  void count(PaperStatus status) {
    total++;
    if (status.needsAttention) attention++;
    if (status.tone == PaperTone.bad) overdue = true;
  }

  for (final id in vehicleIds) {
    final v = papers.of(id);
    for (final p in v.papers) {
      count(paperStatus(p, today: today, odometerKm: v.odometerKm));
    }
  }
  final licence = papers.licence;
  if (licence != null) count(paperStatus(licence, today: today));

  if (total == 0) return null;
  if (attention == 0) {
    return const PapersSummary(PaperTone.ok, 'All in order');
  }
  return PapersSummary(
    overdue ? PaperTone.bad : PaperTone.warn,
    attention == 1
        ? '1 paper needs attention'
        : '$attention papers need attention',
  );
}

// ─── The sheet ───────────────────────────────────────────────────────────────

/// What is wrong with a typed reading, or null. Empty is fine: both readings
/// are optional on their own.
String? checkKm(String input, {bool zeroAllowed = false}) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final km = int.tryParse(text);
  if (km == null || km < (zeroAllowed ? 0 : 1) || km > PaperLimits.maxKm) {
    return 'Enter a reading up to ${formatKm(PaperLimits.maxKm)} km';
  }
  return null;
}

/// Whether the sheet has enough to save a paper of [kind].
bool paperReady(PaperKind kind, {DateTime? expiresOn, String dueKm = ''}) {
  if (kind != PaperKind.service) return expiresOn != null;
  if (checkKm(dueKm) != null) return false;
  return expiresOn != null || dueKm.trim().isNotEmpty;
}

/// The body for `PUT`. A service sends both of its values, with null for the
/// one left empty, so clearing it sticks; the others send only their date.
Map<String, dynamic> paperPayload(PaperKind kind,
    {DateTime? expiresOn, String dueKm = ''}) {
  final date = expiresOn == null ? null : dateKey(expiresOn);
  if (kind != PaperKind.service) return {'expiresOn': date};
  return {'expiresOn': date, 'dueKm': int.tryParse(dueKm.trim())};
}

/// The date the calendar opens on: the paper's own date when it has one,
/// else today, kept inside what the sheet offers.
DateTime initialPaperDate(PaperKind kind, DateTime today, [DateTime? current]) {
  final first = PaperLimits.firstDate(today);
  final last = PaperLimits.lastDate(kind, today);
  final start = current ?? today;
  if (start.isBefore(first)) return first;
  if (start.isAfter(last)) return last;
  return start;
}

// ─── Routes ──────────────────────────────────────────────────────────────────

/// The server's paths, in one place.
abstract final class PaperPaths {
  static const String mine = '/users/me/papers';
  static const String licence = '/users/me/papers/licence';

  static String paper(String vehicleId, PaperKind kind) =>
      '/users/me/vehicles/$vehicleId/papers/${kind.wire}';

  static String odometer(String vehicleId) =>
      '/users/me/vehicles/$vehicleId/odometer';
}
