import 'package:dio/dio.dart';

import 'api_service.dart';

/// Places near a point, through Flettra's own server.
extension PlacesApi on ApiService {
  /// `GET /places/nearby`. The body of the answer: `{source, places}`.
  ///
  /// [category] is one of `fuel | stay | mechanic | bike | food | medical`;
  /// [radiusM] is 1000 to 50000 metres.
  Future<Map<String, dynamic>> nearbyPlaces({
    required double lat,
    required double lng,
    required String category,
    int radiusM = 10000,
    CancelToken? cancelToken,
  }) async {
    final res = await client.get(
      '/places/nearby',
      queryParameters: {
        'lat': lat,
        'lng': lng,
        'category': category,
        'radiusM': radiusM.clamp(1000, 50000),
      },
      cancelToken: cancelToken,
    );
    final data = res.data;
    return data is Map ? Map<String, dynamic>.from(data) : const {};
  }
}
