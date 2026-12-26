import 'api_service.dart';
import '../utils/vehicle.dart';

export '../utils/vehicle.dart';

/// A rider's vehicles: `/users/me/vehicles` and `/users/:id/vehicles`.
extension VehiclesApi on ApiService {
  /// Yours, main first, then oldest first.
  Future<List<Vehicle>> getMyVehicles() async {
    final res = await client.get('/users/me/vehicles');
    return Vehicle.listFromJson(res.data);
  }

  /// Another rider's, under the same rules as viewing their profile.
  Future<List<Vehicle>> getRiderVehicles(String userId) async {
    final res = await client.get('/users/$userId/vehicles');
    return Vehicle.listFromJson(res.data);
  }

  /// [body] comes from [vehiclePayload].
  Future<Vehicle?> addVehicle(Map<String, dynamic> body) async {
    final res = await client.post('/users/me/vehicles', data: body);
    return Vehicle.fromJson(res.data);
  }

  /// [body] comes from [vehiclePayload] with `update: true`.
  Future<Vehicle?> updateVehicle(String id, Map<String, dynamic> body) async {
    final res = await client.patch('/users/me/vehicles/$id', data: body);
    return Vehicle.fromJson(res.data);
  }

  Future<void> deleteVehicle(String id) async {
    await client.delete('/users/me/vehicles/$id');
  }
}
