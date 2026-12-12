import 'api_service.dart';

/// The live-ride calls: the ride chat's read marker and SOS.
extension LiveApi on ApiService {
  /// `POST /rides/:id/chat/read`. Marks the ride chat read up to now.
  Future<void> markRideChatRead(String rideId) async {
    await client.post('/rides/$rideId/chat/read');
  }

  /// `POST /rides/:id/sos`. Returns how many riders were told.
  ///
  /// The body carries only the position, and only when it is known.
  Future<int> sendSos(String rideId, {double? lat, double? lng}) async {
    final res = await client.post('/rides/$rideId/sos', data: {
      if (lat != null && lng != null) ...{'lat': lat, 'lng': lng},
    });
    final data = res.data;
    final sent = data is Map ? data['sentTo'] : null;
    return sent is num ? sent.toInt() : 0;
  }
}

/// `unreadChatCount` from `GET /rides/:id`; 0 when missing.
int unreadChatCountOf(Object? ride) {
  final raw = ride is Map ? ride['unreadChatCount'] : null;
  if (raw is num) return raw < 0 ? 0 : raw.toInt();
  return int.tryParse('${raw ?? ''}') ?? 0;
}
