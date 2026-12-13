import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart' show IconData, Icons;

import 'api_places.dart';
import 'api_service.dart';

// ── POI category descriptor ────────────────────────────────────────────────────

class PoiCategory {
  final String key;
  final String label;
  final String emoji;

  /// What the live map draws for this kind of place: in its chip, its
  /// result rows and its pins.
  final IconData icon;

  /// The kind's own colour, a fill that always carries [onColorValue]. Each
  /// one gives white at least 3:1, as a small icon on a pin needs.
  final int colorValue;

  /// What goes on top of [colorValue]: white, in both themes, since the
  /// category colours are the same in both.
  static const int onColorValue = 0xFFFFFFFF;

  /// What the list calls them when there are none: "No fuel stations
  /// within 10 km".
  final String plural;

  /// The row's second line when the server gives no kind or address.
  final String fallbackKind;

  const PoiCategory({
    required this.key,
    required this.label,
    required this.emoji,
    required this.icon,
    required this.colorValue,
    required this.plural,
    required this.fallbackKind,
  });
}

// ── Single POI result ─────────────────────────────────────────────────────────

class PoiResult {
  /// `g:<placeId>` from Google, `osm:<type>/<id>` from OpenStreetMap.
  final String id;
  final String name;
  final double lat;
  final double lng;
  final String category;

  /// A short address, when the server has one.
  final String? address;

  /// What the place is ("Fuel station"), when the server says.
  final String? kind;

  /// Open at the time of the search; null when unknown.
  final bool? openNow;

  /// Straight-line km from the search origin, or km along the way for a
  /// place ahead on the route.
  double? distanceKm;

  /// 0–1: how far along the way from the search origin to the destination.
  double? routeProgress;

  PoiResult({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    required this.category,
    this.address,
    this.kind,
    this.openNow,
    this.distanceKm,
    this.routeProgress,
  });

  /// One place from `GET /places/nearby`; null without a usable position.
  static PoiResult? fromJson(Object? raw, String category) {
    if (raw is! Map) return null;
    final lat = poiCoord(raw['lat']);
    final lng = poiCoord(raw['lng']);
    if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) return null;
    final id = '${raw['id'] ?? ''}'.trim();
    String? text(Object? v) {
      final s = v?.toString().trim();
      return s == null || s.isEmpty ? null : s;
    }

    final cat = NearbyPoiService.categories[category];
    return PoiResult(
      id: id.isEmpty ? '$lat,$lng' : id,
      name: text(raw['name']) ?? cat?.label ?? 'Place',
      lat: lat,
      lng: lng,
      category: category,
      address: text(raw['address']),
      kind: text(raw['kind']),
      openNow: raw['openNow'] is bool ? raw['openNow'] as bool : null,
    );
  }

  /// The row's second line: what it is and where, as far as known.
  String get subtitle {
    final parts = [if (kind != null) kind!, if (address != null) address!];
    if (parts.isNotEmpty) return parts.join(' · ');
    return NearbyPoiService.categories[category]?.fallbackKind ?? '';
  }
}

/// A coordinate from the server: a number, or a string from older data.
double? poiCoord(Object? raw) {
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw.trim());
  return null;
}

/// Where the search answer came from. [none]: no source could answer, which
/// is not the same as nothing being there.
enum PoiSource { google, osm, none }

/// One search: what was found, from where, and how far it looked.
class PoiSearch {
  const PoiSearch({
    required this.source,
    required this.places,
    required this.radiusM,
    this.nextOnRoute,
  });

  /// The search could not be made: the server, the network or every source
  /// behind the server failed.
  const PoiSearch.unavailable(this.radiusM)
      : source = PoiSource.none,
        places = const [],
        nextOnRoute = null;

  final PoiSource source;
  final List<PoiResult> places;
  final int radiusM;

  /// For fuel with a destination: the nearest one ahead, also in [places].
  final PoiResult? nextOnRoute;

  bool get unavailable => source == PoiSource.none;
}

// ── Service ───────────────────────────────────────────────────────────────────

/// Nearby places for the live map's chips, through Flettra's own server
/// (`GET /places/nearby`). Nothing here talks to a map provider directly.
class NearbyPoiService {
  /// How far a plain search looks.
  static const int nearbyRadiusM = 10000;

  /// How far the fuel search looks when it picks the next one ahead.
  static const int aheadRadiusM = 30000;

  static const Map<String, PoiCategory> categories = {
    'fuel': PoiCategory(
      key: 'fuel',
      label: 'Fuel',
      emoji: '⛽',
      icon: Icons.local_gas_station_rounded,
      // Darkened from 0xFFFF6B2C (2.8:1) so white reads on it.
      colorValue: 0xFFF06024,
      plural: 'fuel stations',
      fallbackKind: 'Fuel station',
    ),
    'stay': PoiCategory(
      key: 'stay',
      label: 'Stay',
      emoji: '🏨',
      icon: Icons.hotel_rounded,
      colorValue: 0xFF3B82F6,
      plural: 'places to stay',
      fallbackKind: 'Accommodation',
    ),
    'mechanic': PoiCategory(
      key: 'mechanic',
      label: 'Mechanic',
      emoji: '🔧',
      icon: Icons.build_rounded,
      colorValue: 0xFFEF4444,
      plural: 'mechanics',
      fallbackKind: 'Repair shop',
    ),
    'bike': PoiCategory(
      key: 'bike',
      label: 'Bike Shop',
      emoji: '🏍️',
      icon: Icons.two_wheeler_rounded,
      colorValue: 0xFF8B5CF6,
      plural: 'bike shops',
      fallbackKind: 'Motorcycle shop',
    ),
    'food': PoiCategory(
      key: 'food',
      label: 'Food',
      emoji: '🍽️',
      icon: Icons.restaurant_rounded,
      // Darkened from 0xFF10B981 (2.5:1) so white reads on it.
      colorValue: 0xFF0EA574,
      plural: 'places to eat',
      fallbackKind: 'Restaurant',
    ),
    'medical': PoiCategory(
      key: 'medical',
      label: 'Medical',
      emoji: '🏥',
      icon: Icons.local_hospital_rounded,
      colorValue: 0xFFEC4899,
      plural: 'hospitals or pharmacies',
      fallbackKind: 'Medical',
    ),
  };

  // ── Nearby search ──────────────────────────────────────────────────────────

  /// Places of [categoryKey] within [radiusM] of ([lat], [lng]), nearest
  /// first, as the server sorted them. A cancelled search throws; any other
  /// failure is [PoiSearch.unavailable].
  static Future<PoiSearch> searchNearby({
    required double lat,
    required double lng,
    required String categoryKey,
    int radiusM = nearbyRadiusM,
    CancelToken? cancelToken,
    ApiService? api,
  }) async {
    if (!categories.containsKey(categoryKey)) return PoiSearch.unavailable(radiusM);
    Map<String, dynamic> body;
    try {
      body = await (api ?? ApiService()).nearbyPlaces(
        lat: lat,
        lng: lng,
        category: categoryKey,
        radiusM: radiusM,
        cancelToken: cancelToken,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      return PoiSearch.unavailable(radiusM);
    } catch (_) {
      return PoiSearch.unavailable(radiusM);
    }

    final source = switch ('${body['source'] ?? ''}') {
      'google' => PoiSource.google,
      'osm' => PoiSource.osm,
      _ => PoiSource.none,
    };
    final raw = body['places'];
    if (source == PoiSource.none || raw is! List) {
      return PoiSearch.unavailable(radiusM);
    }
    final places = <PoiResult>[];
    for (final p in raw) {
      final poi = PoiResult.fromJson(p, categoryKey);
      if (poi == null) continue;
      poi.distanceKm = _haversineKm(lat, lng, poi.lat, poi.lng);
      places.add(poi);
    }
    return PoiSearch(source: source, places: places, radiusM: radiusM);
  }

  // ── Next on route ──────────────────────────────────────────────────────────

  /// Fuel (or anything) ahead on the way from ([currentLat], [currentLng])
  /// to the destination: one wider search round the current position, then
  /// only the places ahead and within [corridorKm] of the line, nearest along
  /// the way first. With none ahead, the plain nearest from the same answer.
  static Future<PoiSearch> searchOnRoute({
    required double currentLat,
    required double currentLng,
    required double destLat,
    required double destLng,
    required String categoryKey,
    double corridorKm = 30.0,
    int radiusM = aheadRadiusM,
    CancelToken? cancelToken,
    ApiService? api,
  }) async {
    final all = await searchNearby(
      lat: currentLat,
      lng: currentLng,
      categoryKey: categoryKey,
      radiusM: radiusM,
      cancelToken: cancelToken,
      api: api,
    );
    if (all.unavailable || all.places.isEmpty) return all;
    final ahead = pickAhead(all.places,
        currentLat: currentLat,
        currentLng: currentLng,
        destLat: destLat,
        destLng: destLng,
        corridorKm: corridorKm);
    if (ahead.isEmpty) return all;
    return PoiSearch(
      source: all.source,
      places: ahead,
      radiusM: radiusM,
      nextOnRoute: ahead.first,
    );
  }

  /// The places ahead on the way to the destination and within [corridorKm]
  /// of it, with their distance along the way, nearest first.
  static List<PoiResult> pickAhead(
    List<PoiResult> places, {
    required double currentLat,
    required double currentLng,
    required double destLat,
    required double destLng,
    double corridorKm = 30.0,
  }) {
    final totalKm = _haversineKm(currentLat, currentLng, destLat, destLng);
    final onRoute = <PoiResult>[];
    for (final poi in places) {
      final t = _project(currentLat, currentLng, destLat, destLng, poi.lat, poi.lng);
      if (t <= 0.01) continue; // behind or at the current position

      final projLat = currentLat + t * (destLat - currentLat);
      final projLng = currentLng + t * (destLng - currentLng);
      final perp = _haversineKm(poi.lat, poi.lng, projLat, projLng);
      if (perp > corridorKm) continue;

      poi.distanceKm = t * totalKm;
      poi.routeProgress = t;
      onRoute.add(poi);
    }
    onRoute.sort((a, b) => (a.distanceKm ?? 999).compareTo(b.distanceKm ?? 999));
    return onRoute.take(15).toList();
  }

  // ── Private helpers ────────────────────────────────────────────────────────

  /// Scalar projection of point P onto segment A→B.  Returns t ∈ (-∞, +∞).
  static double _project(
    double aLat, double aLng,
    double bLat, double bLng,
    double pLat, double pLng,
  ) {
    final abLat = bLat - aLat;
    final abLng = bLng - aLng;
    final ab2   = abLat * abLat + abLng * abLng;
    if (ab2 == 0) return 0;
    return ((pLat - aLat) * abLat + (pLng - aLng) * abLng) / ab2;
  }

  static double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const R = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLng = (lng2 - lng1) * math.pi / 180;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return R * 2 * math.asin(math.sqrt(a));
  }
}
