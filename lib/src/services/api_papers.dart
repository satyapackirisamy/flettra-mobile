import 'api_service.dart';
import '../utils/vehicle_papers.dart';

export '../utils/vehicle_papers.dart';

/// The rider's own papers: `/users/me/papers` and, per vehicle,
/// `/users/me/vehicles/:id/papers/:kind` and `/users/me/vehicles/:id/odometer`.
/// There is no route for anyone else's: papers are private to their owner.
extension PapersApi on ApiService {
  Future<GaragePapers> getMyPapers() async {
    final res = await client.get(PaperPaths.mine);
    return GaragePapers.fromJson(res.data);
  }

  /// [body] comes from [paperPayload].
  Future<VehiclePaper?> setVehiclePaper(
      String vehicleId, PaperKind kind, Map<String, dynamic> body) async {
    final res = await client.put(PaperPaths.paper(vehicleId, kind), data: body);
    return VehiclePaper.fromJson(res.data);
  }

  Future<void> clearVehiclePaper(String vehicleId, PaperKind kind) async {
    await client.delete(PaperPaths.paper(vehicleId, kind));
  }

  /// [body] comes from [paperPayload] for [PaperKind.licence].
  Future<VehiclePaper?> setLicence(Map<String, dynamic> body) async {
    final res = await client.put(PaperPaths.licence, data: body);
    return VehiclePaper.fromJson(res.data);
  }

  Future<void> clearLicence() async {
    await client.delete(PaperPaths.licence);
  }

  /// Null clears the reading.
  Future<void> setOdometer(String vehicleId, int? km) async {
    await client
        .put(PaperPaths.odometer(vehicleId), data: {'odometerKm': km});
  }
}
