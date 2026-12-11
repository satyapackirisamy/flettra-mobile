import 'api_service.dart';
import '../utils/user_display.dart';

/// A rider on a finished ride, as the recap lists them.
class RecapRider {
  const RecapRider({
    required this.id,
    this.firstName,
    this.lastName,
    this.profilePicture,
    this.isHost = false,
  });

  final String id;
  final String? firstName;
  final String? lastName;
  final String? profilePicture;
  final bool isHost;

  /// The user map the shared avatar widgets read.
  Map<String, dynamic> get asUser => {
        'id': id,
        'name': name,
        'profilePicture': profilePicture,
      };

  /// Full name, never a stored ciphertext, never empty.
  String get name => userName({'firstName': firstName, 'lastName': lastName},
      fallback: 'Rider');

  /// The first word of [name], for "Hosted by Vikram".
  String get shortName => name.split(RegExp(r'\s+')).first;

  static RecapRider? fromJson(Object? json) {
    if (json is! Map) return null;
    return RecapRider(
      id: _text(json['id']) ?? '',
      firstName: _text(json['firstName']),
      lastName: _text(json['lastName']),
      profilePicture: _text(json['profilePicture']),
      isHost: json['isHost'] == true,
    );
  }
}

/// A photo posted in the ride chat.
class RecapPhoto {
  const RecapPhoto({required this.url, this.senderId, this.createdAt});

  final String url;
  final String? senderId;
  final DateTime? createdAt;

  static RecapPhoto? fromJson(Object? json) {
    if (json is! Map) return null;
    final url = _text(json['url']);
    if (url == null) return null;
    return RecapPhoto(
      url: url,
      senderId: _text(json['senderId']),
      createdAt: _date(json['createdAt']),
    );
  }
}

/// What the ride cost. Only ever shown to the rider it belongs to.
class RecapSpend {
  const RecapSpend({required this.total, required this.myShare});

  final double total;
  final double myShare;

  static RecapSpend? fromJson(Object? json) {
    if (json is! Map) return null;
    final total = _number(json['total']);
    if (total == null) return null;
    return RecapSpend(total: total, myShare: _number(json['myShare']) ?? 0);
  }
}

/// `GET /rides/:id/recap` — a finished ride, summed up.
class RideRecap {
  const RideRecap({
    required this.rideId,
    this.name,
    this.origin = '',
    this.destination = '',
    this.routeVia,
    this.routePolyline,
    this.startDate,
    this.endDate,
    this.days = 1,
    this.distanceKm,
    this.distanceIsEstimate = false,
    this.riders = const [],
    this.photos = const [],
    this.photoCount = 0,
    this.spend,
  });

  final String rideId;
  final String? name;
  final String origin;
  final String destination;
  final String? routeVia;
  final String? routePolyline;
  final DateTime? startDate;
  final DateTime? endDate;

  /// Calendar days on the road, at least 1.
  final int days;

  /// Null when neither a recorded nor a planned distance is known.
  final double? distanceKm;

  /// True when [distanceKm] is the planned distance, not one that was ridden.
  final bool distanceIsEstimate;

  /// Host first.
  final List<RecapRider> riders;

  /// Newest first, at most 30.
  final List<RecapPhoto> photos;

  /// Every photo in the ride chat; may be more than [photos] holds.
  final int photoCount;

  /// Null when the ride logged no expenses.
  final RecapSpend? spend;

  /// The ride's name, or "Origin to Destination" when it has none.
  String get title {
    final n = name?.trim() ?? '';
    if (n.isNotEmpty) return n;
    final from = origin.trim();
    final to = destination.trim();
    if (from.isEmpty && to.isEmpty) return 'Your ride';
    if (from.isEmpty) return to;
    if (to.isEmpty) return from;
    return '$from to $to';
  }

  RecapRider? get host {
    for (final r in riders) {
      if (r.isHost) return r;
    }
    return null;
  }

  static RideRecap fromJson(Object? json, {String fallbackId = ''}) {
    if (json is! Map) return RideRecap(rideId: fallbackId);

    final riders = _list(json['riders'], RecapRider.fromJson);
    // Host first, whatever order the server sent; the rest keep theirs.
    final ordered = [
      ...riders.where((r) => r.isHost),
      ...riders.where((r) => !r.isHost),
    ];
    final photos = _list(json['photos'], RecapPhoto.fromJson);
    final count = _number(json['photoCount'])?.toInt() ?? 0;
    final days = _number(json['days'])?.toInt() ?? 1;

    return RideRecap(
      rideId: _text(json['rideId']) ?? _text(json['id']) ?? fallbackId,
      name: _text(json['name']),
      origin: _text(json['origin']) ?? '',
      destination: _text(json['destination']) ?? '',
      routeVia: _text(json['routeVia']),
      routePolyline: _text(json['routePolyline']),
      startDate: _date(json['startDate']),
      endDate: _date(json['endDate']),
      days: days < 1 ? 1 : days,
      distanceKm: _positive(_number(json['distanceKm'])),
      distanceIsEstimate: json['distanceIsEstimate'] == true,
      riders: ordered,
      photos: photos,
      photoCount: count < photos.length ? photos.length : count,
      spend: RecapSpend.fromJson(json['spend']),
    );
  }
}

/// `GET /rides/:id/recap`.
extension RecapApi on ApiService {
  Future<RideRecap> getRideRecap(String rideId) async {
    final res = await client.get('/rides/$rideId/recap');
    return RideRecap.fromJson(res.data, fallbackId: rideId);
  }
}

String? _text(Object? raw) {
  if (raw == null) return null;
  final v = raw.toString().trim();
  return v.isEmpty || v == 'null' ? null : v;
}

double? _number(Object? raw) {
  if (raw is num) return raw.isFinite ? raw.toDouble() : null;
  if (raw is String) {
    final v = double.tryParse(raw.trim());
    return v != null && v.isFinite ? v : null;
  }
  return null;
}

double? _positive(double? v) => v == null || v <= 0 ? null : v;

DateTime? _date(Object? raw) {
  final v = _text(raw);
  if (v == null) return null;
  final parsed = DateTime.tryParse(v);
  if (parsed == null) return null;
  return parsed.isUtc ? parsed.toLocal() : parsed;
}

List<T> _list<T>(Object? raw, T? Function(Object?) parse) {
  if (raw is! List) return const [];
  return raw.map(parse).whereType<T>().toList(growable: false);
}
