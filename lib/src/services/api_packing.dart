import '../utils/api_errors.dart';
import '../utils/packing_list.dart';
import 'api_service.dart';
import 'offline_outbox.dart';
import 'offline_rides.dart';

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
      check: (itemId, checked) async {
        try {
          return await service.checkPackingItem(rideId, itemId, checked);
        } catch (e) {
          // No signal on a ride saved for offline: the tick is kept on the
          // phone and goes out once the server can be reached.
          if (!isServerUnreachable(e)) rethrow;
          final list = await tickWhileOffline(rideId, itemId, checked);
          if (list == null) rethrow;
          return list;
        }
      },
    );
  }

  /// Ticks [itemId] on the phone's saved copy of the list and queues the
  /// tick for the server. Null when the ride is not saved for offline.
  static Future<PackingList?> tickWhileOffline(
      String rideId, String itemId, bool checked) async {
    final changed = await OfflineRides.instance
        .changeSaved('/rides/$rideId/packing', (data) {
      final items = data is Map ? data['items'] : null;
      if (items is! List) return;
      for (final item in items) {
        if (item is! Map || '${item['id']}' != itemId) continue;
        final was = item['checked'] == true;
        if (was == checked) return;
        final count = item['checkedCount'];
        item['checked'] = checked;
        if (count is num) {
          final next = count.toInt() + (checked ? 1 : -1);
          item['checkedCount'] = next < 0 ? 0 : next;
        }
        return;
      }
    });
    if (changed == null) return null;
    final PackingList list;
    try {
      list = PackingList.fromJson(changed);
    } catch (_) {
      return null;
    }
    await OfflineOutbox.instance.add(
      OutboxKind.packingTick,
      rideId,
      {'itemId': itemId, 'checked': checked},
      // The same item ticked again: only the last word goes out.
      replaces: (earlier) => earlier.data['itemId'] == itemId,
    );
    return list;
  }

  final Future<PackingList> Function() load;
  final Future<PackingList> Function(String label, PackingScope scope) add;
  final Future<PackingList> Function(String itemId) remove;
  final Future<PackingList> Function(String itemId) claim;
  final Future<PackingList> Function(String itemId) release;
  final Future<PackingList> Function(String itemId, bool checked) check;
}
