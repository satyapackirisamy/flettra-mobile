/// A rider's vehicles ("Garage"): the model, how a card words it, and what the
/// add/edit screen checks and sends. Pure Dart so it can be tested on its own.
library;

/// Exactly two kinds, by the owner's decision.
enum VehicleType {
  bike,
  car;

  /// What the server stores.
  String get wire => name;

  String get label => switch (this) {
        VehicleType.bike => 'Bike',
        VehicleType.car => 'Car',
      };

  /// Anything other than "car" reads as a bike, the app's usual case.
  static VehicleType parse(Object? raw) =>
      '$raw'.trim().toLowerCase() == 'car' ? VehicleType.car : VehicleType.bike;
}

/// Limits the server enforces, mirrored so the form can stop early.
abstract final class VehicleLimits {
  static const int make = 40;
  static const int model = 60;
  static const int nickname = 30;
  static const int engine = 20;
  static const int firstYear = 1950;
  static const int maxVehicles = 10;

  /// The newest model year accepted: next year.
  static int lastYear([DateTime? now]) => (now ?? DateTime.now()).year + 1;
}

class Vehicle {
  const Vehicle({
    required this.id,
    required this.type,
    required this.make,
    required this.model,
    this.nickname,
    this.year,
    this.engine,
    this.photoUrl,
    this.isMain = false,
    this.createdAt,
  });

  final String id;
  final VehicleType type;
  final String make;
  final String model;
  final String? nickname;
  final int? year;
  final String? engine;
  final String? photoUrl;
  final bool isMain;
  final DateTime? createdAt;

  /// Null when [json] is not a vehicle the app can show: no id, or neither a
  /// make nor a model. Every optional field tolerates being missing or of
  /// the wrong type.
  static Vehicle? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    if (id == null || '$id'.isEmpty) return null;
    final make = _text(json['make']) ?? '';
    final model = _text(json['model']) ?? '';
    if (make.isEmpty && model.isEmpty) return null;
    final rawYear = json['year'];
    return Vehicle(
      id: '$id',
      type: VehicleType.parse(json['type']),
      make: make,
      model: model,
      nickname: _text(json['nickname']),
      year: rawYear is num
          ? rawYear.toInt()
          : (rawYear is String ? int.tryParse(rawYear.trim()) : null),
      engine: _text(json['engine']),
      photoUrl: _text(json['photoUrl']),
      isMain: json['isMain'] == true,
      createdAt: DateTime.tryParse('${json['createdAt'] ?? ''}'),
    );
  }

  /// A list from the server, skipping anything unreadable. Accepts a bare
  /// list or one inside `{data: [...]}`.
  static List<Vehicle> listFromJson(Object? json) {
    final raw = json is List
        ? json
        : (json is Map && json['data'] is List
            ? json['data'] as List
            : const []);
    return [
      for (final item in raw)
        if (fromJson(item) case final Vehicle v) v,
    ];
  }
}

/// The main vehicle the ride payload carries beside each rider.
class MainVehicle {
  const MainVehicle(
      {required this.type,
      required this.make,
      required this.model,
      this.nickname});

  final VehicleType type;
  final String make;
  final String model;
  final String? nickname;

  /// The words under a rider's name: the model, or the make when the model
  /// is missing.
  String get line => model.isNotEmpty ? model : make;

  /// Null when absent, which is what an older server sends.
  static MainVehicle? fromJson(Object? json) {
    if (json is! Map) return null;
    final make = _text(json['make']) ?? '';
    final model = _text(json['model']) ?? '';
    if (make.isEmpty && model.isEmpty) return null;
    return MainVehicle(
      type: VehicleType.parse(json['type']),
      make: make,
      model: model,
      nickname: _text(json['nickname']),
    );
  }
}

// ─── Card words ──────────────────────────────────────────────────────────────

String _makeModel(Vehicle v) => '${v.make} ${v.model}'.trim();

/// The card's first line: the nickname when it has one, else "make model".
String vehicleTitle(Vehicle v) => v.nickname ?? _makeModel(v);

/// The card's second line: "make model", only under a nickname.
String? vehicleSubtitle(Vehicle v) => v.nickname == null ? null : _makeModel(v);

/// The card's third line: "2024 · 452 cc", with whichever exist.
String? vehicleDetails(Vehicle v) {
  final parts = [
    if (v.year != null) '${v.year}',
    if (v.engine != null) v.engine!,
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

// ─── Form ────────────────────────────────────────────────────────────────────

String? checkVehicleMake(String input) =>
    input.trim().isEmpty ? 'Enter the make' : null;

String? checkVehicleModel(String input) =>
    input.trim().isEmpty ? 'Enter the model' : null;

/// Empty is fine: the year is optional.
String? checkVehicleYear(String input, {DateTime? now}) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final last = VehicleLimits.lastYear(now);
  final year = int.tryParse(text);
  if (year == null || year < VehicleLimits.firstYear || year > last) {
    return 'Enter a year between ${VehicleLimits.firstYear} and $last';
  }
  return null;
}

/// The body for `POST` (when [update] is false) or `PATCH` (when true).
///
/// A new vehicle leaves out empty optional fields. An edit sends every field,
/// with null for an optional one that was emptied, so clearing it sticks.
/// `isMain` is only ever sent as true: the server keeps exactly one main
/// vehicle and makes the first one main on its own.
Map<String, dynamic> vehiclePayload({
  required VehicleType type,
  required String make,
  required String model,
  String nickname = '',
  String year = '',
  String engine = '',
  String? photoUrl,
  bool isMain = false,
  bool update = false,
}) {
  String? opt(String s) => s.trim().isEmpty ? null : s.trim();
  final optional = <String, Object?>{
    'nickname': opt(nickname),
    'year': int.tryParse(year.trim()),
    'engine': opt(engine),
    'photoUrl':
        (photoUrl == null || photoUrl.trim().isEmpty) ? null : photoUrl.trim(),
  };
  return {
    'type': type.wire,
    'make': make.trim(),
    'model': model.trim(),
    for (final e in optional.entries)
      if (update || e.value != null) e.key: e.value,
    if (isMain) 'isMain': true,
  };
}

String? _text(Object? raw) {
  if (raw is! String) return null;
  final t = raw.trim();
  return t.isEmpty ? null : t;
}
