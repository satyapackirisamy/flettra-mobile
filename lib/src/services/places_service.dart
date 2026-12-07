import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../config.dart';
import '../constants/locations.dart';

/// One row of the city dropdown.
class PlacePrediction {
  /// The line under the name: "Chennai, Tamil Nadu".
  final String description;
  final String placeId;

  /// What goes into the field: "Chennai".
  final String mainText;

  /// The state, shown under the name in a dropdown: "Tamil Nadu". Empty when
  /// it would only repeat the name (Delhi, Goa) or is not known.
  final String secondary;

  const PlacePrediction({
    required this.description,
    required this.placeId,
    required this.mainText,
    this.secondary = '',
  });
}

/// The rows in the answer of `GET /places/cities`, with or without the
/// `{ success, data }` envelope. Anything malformed is skipped, not thrown.
List<PlacePrediction> parseCityRows(dynamic body) {
  final rows = body is Map && body['data'] is List
      ? body['data'] as List
      : (body is List ? body : const []);
  final out = <PlacePrediction>[];
  for (final row in rows) {
    if (row is! Map) continue;
    final name = '${row['name'] ?? ''}'.trim();
    if (name.isEmpty) continue;
    final label = '${row['label'] ?? ''}'.trim();
    final state = '${row['state'] ?? ''}'.trim();
    out.add(PlacePrediction(
      description: label.isEmpty ? name : label,
      placeId: '${row['id'] ?? name}',
      mainText: name,
      secondary: state == name ? '' : state,
    ));
  }
  return out;
}

/// Cities from the short list kept in the app, for when the server cannot be
/// reached: names that start with the text first, then names that contain it.
List<PlacePrediction> offlineCities(String input, {int limit = 8}) {
  final q = input.trim().toLowerCase();
  if (q.length < 2) return const [];
  final starts = <String>[];
  final contains = <String>[];
  for (final city in indianCities) {
    final lower = city.toLowerCase();
    if (lower.startsWith(q)) {
      starts.add(city);
    } else if (lower.contains(q)) {
      contains.add(city);
    }
  }
  return {...starts, ...contains}
      .take(limit)
      .map((city) =>
          PlacePrediction(description: city, placeId: city, mainText: city))
      .toList();
}

/// City search for every place a rider names a town: sign-up, a ride's From
/// and To, the profile, and a place on a post.
///
/// The app asks Flettra's own server, which keeps a list of Indian cities and
/// ride destinations. The phone used to call Google directly with the Maps
/// key; Google refused that key for this kind of request, so the dropdown
/// stayed empty everywhere.
class PlacesService {
  static Dio _dio = Dio(BaseOptions(
    baseUrl: apiUrl,
    connectTimeout: const Duration(seconds: 6),
    receiveTimeout: const Duration(seconds: 6),
  ));

  /// Lets a test answer in place of the server.
  @visibleForTesting
  static set client(Dio dio) => _dio = dio;

  static Future<List<PlacePrediction>> autocomplete(String input) async {
    final query = input.trim();
    if (query.length < 2) return [];
    try {
      final res = await _dio.get(
        '/places/cities',
        queryParameters: {'q': query, 'limit': 8},
      );
      return parseCityRows(res.data);
    } catch (_) {
      // A sleeping server or no signal still gives the big cities.
      return offlineCities(query);
    }
  }
}
