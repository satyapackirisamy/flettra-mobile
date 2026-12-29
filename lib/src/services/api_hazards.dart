import '../utils/api_errors.dart';
import '../utils/road_hazard.dart';
import 'api_service.dart';
import 'offline_outbox.dart';
import 'offline_rides.dart';

/// What reporting a hazard came to: the report, and whether it was one
/// already on the map that this became a confirmation of.
typedef HazardReported = ({RoadHazard hazard, bool merged});

/// The road hazard calls.
extension HazardsApi on ApiService {
  /// `GET /rides/:id/hazards`. Active reports along the ride's route, for
  /// its host and riders.
  Future<List<RoadHazard>> rideHazards(String rideId) async {
    final res = await client.get('/rides/$rideId/hazards');
    return RoadHazard.listFromJson(res.data);
  }

  /// `GET /road-hazards/near`. Active reports around a point, nearest first.
  Future<List<RoadHazard>> hazardsNear(double lat, double lng,
      {double? radiusKm}) async {
    final res = await client.get('/road-hazards/near', queryParameters: {
      'lat': lat,
      'lng': lng,
      if (radiusKm != null) 'radiusKm': radiusKm,
    });
    return RoadHazard.listFromJson(res.data);
  }

  /// `POST /road-hazards`. One of the same kind within 150 m of a report
  /// already on the map comes back as that report, with `merged` true.
  Future<HazardReported> reportHazard({
    required HazardKind kind,
    required double lat,
    required double lng,
    String? note,
    String? rideId,
  }) async {
    final text = note?.trim() ?? '';
    final res = await client.post('/road-hazards', data: {
      'kind': kind.wire,
      'lat': lat,
      'lng': lng,
      if (text.isNotEmpty) 'note': text,
      if (rideId != null && rideId.isNotEmpty) 'rideId': rideId,
    });
    final data = res.data;
    final hazard = RoadHazard.fromJson(data is Map ? data['hazard'] : null);
    if (hazard == null) throw const FormatException('No report in the answer');
    return (hazard: hazard, merged: data is Map && data['merged'] == true);
  }

  /// `POST /road-hazards/:id/confirm`: "Still there".
  Future<RoadHazard> confirmHazard(String id) async {
    final res = await client.post('/road-hazards/$id/confirm');
    final hazard = RoadHazard.fromJson(res.data);
    if (hazard == null) throw const FormatException('No report in the answer');
    return hazard;
  }

  /// `POST /road-hazards/:id/clear`: "Cleared". Null once that took the
  /// report off the map.
  Future<RoadHazard?> clearHazard(String id) async {
    final res = await client.post('/road-hazards/$id/clear');
    final data = res.data;
    if (data is Map && data['cleared'] == true) return null;
    final hazard = RoadHazard.fromJson(data is Map ? data['hazard'] : null);
    if (hazard == null) throw const FormatException('No report in the answer');
    return hazard;
  }

  /// `DELETE /road-hazards/:id`. Only for my own report.
  Future<void> removeHazard(String id) async {
    await client.delete('/road-hazards/$id');
  }
}

/// Queues a hazard report for a ride saved for offline and answers the pin
/// the map shows meanwhile. Null when the ride is not saved.
Future<RoadHazard?> reportWhileOffline({
  required String rideId,
  required HazardKind kind,
  required double lat,
  required double lng,
  String? note,
  DateTime? now,
}) async {
  if (!await OfflineRides.instance.isKept(rideId)) return null;
  final at = now ?? DateTime.now();
  final text = note?.trim() ?? '';
  final id = await OfflineOutbox.instance.add(
    OutboxKind.hazard,
    rideId,
    {'kind': kind.wire, 'lat': lat, 'lng': lng, if (text.isNotEmpty) 'note': text},
    now: at,
  );
  return RoadHazard(
    id: '${OfflineOutbox.waitingPrefix}$id',
    kind: kind,
    lat: lat,
    lng: lng,
    note: text.isEmpty ? null : text,
    reporterName: 'You',
    mine: true,
    createdAt: at,
    expiresAt: at.add(const Duration(hours: 2)),
  );
}

/// The hazard calls a ride's map makes, so a test can stand in for them.
class HazardApi {
  const HazardApi({
    required this.along,
    required this.report,
    required this.confirm,
    required this.clear,
    required this.remove,
  });

  final Future<List<RoadHazard>> Function(String rideId) along;
  final Future<HazardReported> Function({
    required HazardKind kind,
    required double lat,
    required double lng,
    String? note,
    String? rideId,
  }) report;
  final Future<RoadHazard> Function(String id) confirm;

  /// Null once the report is off the map.
  final Future<RoadHazard?> Function(String id) clear;
  final Future<void> Function(String id) remove;

  static final HazardApi real = HazardApi(
    along: (rideId) => ApiService().rideHazards(rideId),
    report: ({required kind, required lat, required lng, note, rideId}) async {
      try {
        return await ApiService().reportHazard(
            kind: kind, lat: lat, lng: lng, note: note, rideId: rideId);
      } catch (e) {
        // No signal on a ride saved for offline: the report waits on the
        // phone, pinned where it was marked, and goes out later.
        if (!isServerUnreachable(e) || rideId == null) rethrow;
        final waiting = await reportWhileOffline(
            rideId: rideId, kind: kind, lat: lat, lng: lng, note: note);
        if (waiting == null) rethrow;
        return (hazard: waiting, merged: false);
      }
    },
    confirm: (id) => ApiService().confirmHazard(id),
    clear: (id) => ApiService().clearHazard(id),
    remove: (id) => ApiService().removeHazard(id),
  );
}
