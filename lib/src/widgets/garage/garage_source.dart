import 'package:flutter/widgets.dart';

import '../../services/api_service.dart';
import '../../services/api_vehicles.dart';
import '../chat_photo.dart';

/// Picks a photo and uploads it, answering its URL, or null when nothing was
/// picked.
typedef VehiclePhotoPicker = Future<String?> Function(BuildContext context);

/// Where a Garage reads and writes its vehicles. A test passes its own;
/// [GarageSource.mine] and [GarageSource.rider] use the server.
class GarageSource {
  const GarageSource({
    required this.list,
    this.add,
    this.update,
    this.remove,
    this.pickPhoto = pickVehiclePhoto,
  });

  /// The signed-in rider's own garage: can add, edit and remove.
  factory GarageSource.mine([ApiService? api]) {
    final service = api ?? ApiService();
    return GarageSource(
      list: service.getMyVehicles,
      add: service.addVehicle,
      update: service.updateVehicle,
      remove: service.deleteVehicle,
    );
  }

  /// Another rider's garage: read only.
  factory GarageSource.rider(String userId, [ApiService? api]) {
    final service = api ?? ApiService();
    return GarageSource(list: () => service.getRiderVehicles(userId));
  }

  final Future<List<Vehicle>> Function() list;
  final Future<Vehicle?> Function(Map<String, dynamic> body)? add;
  final Future<Vehicle?> Function(String id, Map<String, dynamic> body)? update;
  final Future<void> Function(String id)? remove;
  final VehiclePhotoPicker pickPhoto;

  /// Whether this garage belongs to the person looking at it.
  bool get editable => add != null && update != null && remove != null;
}

/// The app's usual photo path: the same picker chat uses, then the server's
/// upload, which strips location and other metadata before storing it.
Future<String?> pickVehiclePhoto(BuildContext context) async {
  final picked = await pickChatPhoto(context);
  if (picked == null) return null;
  return ApiService().uploadImage(picked.file);
}
