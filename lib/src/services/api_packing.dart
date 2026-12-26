import '../utils/packing_list.dart';
import 'api_service.dart';

export '../utils/packing_list.dart';

/// A ride's shared packing list. Every call answers the whole list as it
/// stands afterwards. Only the ride's host and accepted riders may call them.
extension PackingApi on ApiService {
  /// `GET /rides/:rideId/packing`. The first open makes the starter list.
  Future<PackingList> ridePacking(String rideId) async {
    final res = await client.get('/rides/$rideId/packing');
    return PackingList.fromJson(res.data);
  }

  /// `POST /rides/:rideId/packing`.
  Future<PackingList> addPackingItem(
      String rideId, String label, PackingScope scope) async {
    final res = await client.post('/rides/$rideId/packing',
        data: {'label': label, 'scope': scope.wire});
    return PackingList.fromJson(res.data);
  }

  /// `DELETE /rides/:rideId/packing/:itemId`.
  Future<PackingList> removePackingItem(String rideId, String itemId) async {
    final res = await client.delete('/rides/$rideId/packing/$itemId');
    return PackingList.fromJson(res.data);
  }

  /// `POST /rides/:rideId/packing/:itemId/claim`: "I'll bring it".
  Future<PackingList> claimPackingItem(String rideId, String itemId) async {
    final res = await client.post('/rides/$rideId/packing/$itemId/claim');
    return PackingList.fromJson(res.data);
  }

  /// `DELETE /rides/:rideId/packing/:itemId/claim`.
  Future<PackingList> releasePackingItem(String rideId, String itemId) async {
    final res = await client.delete('/rides/$rideId/packing/$itemId/claim');
    return PackingList.fromJson(res.data);
  }

  /// `PUT /rides/:rideId/packing/:itemId/check`: my own tick.
  Future<PackingList> checkPackingItem(
      String rideId, String itemId, bool checked) async {
    final res = await client
        .put('/rides/$rideId/packing/$itemId/check', data: {'checked': checked});
    return PackingList.fromJson(res.data);
  }
}

/// The packing calls for one ride, so a test can stand in for the server.
class PackingSource {
  const PackingSource({
    required this.load,
    required this.add,
    required this.remove,
    required this.claim,
    required this.release,
    required this.check,
  });

  factory PackingSource.api(String rideId, [ApiService? api]) {
    final service = api ?? ApiService();
    return PackingSource(
      load: () => service.ridePacking(rideId),
      add: (label, scope) => service.addPackingItem(rideId, label, scope),
      remove: (itemId) => service.removePackingItem(rideId, itemId),
      claim: (itemId) => service.claimPackingItem(rideId, itemId),
      release: (itemId) => service.releasePackingItem(rideId, itemId),
      check: (itemId, checked) =>
          service.checkPackingItem(rideId, itemId, checked),
    );
  }

  final Future<PackingList> Function() load;
  final Future<PackingList> Function(String label, PackingScope scope) add;
  final Future<PackingList> Function(String itemId) remove;
  final Future<PackingList> Function(String itemId) claim;
  final Future<PackingList> Function(String itemId) release;
  final Future<PackingList> Function(String itemId, bool checked) check;
}
