import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/ride_filters.dart';

/// Where the rider is, for putting nearby rides first.
class RiderPlace {
  const RiderPlace({required this.city, this.lat, this.lng, required this.fromGps});

  /// "Chennai". Empty when the phone knows where it is but not what the
  /// place is called.
  final String city;
  final double? lat;
  final double? lng;

  /// True when this is where the phone is now. False when it is the home city
  /// from the rider's profile, used because location is switched off.
  final bool fromGps;

  bool get hasPoint => lat != null && lng != null;
}

/// Works out how far away each ride starts.
///
/// Rides are saved with the name of the place they start from and no map
/// point, so the phone looks each name up once and remembers the answer.
/// The rider's own place is the phone's location when the app is already
/// allowed to read it, and the home city on their profile when it is not.
/// This never asks for location itself: only [askForLocation] does, and that
/// is called from a button the rider presses.
class RideLocator {
  RideLocator._();
  static final RideLocator instance = RideLocator._();

  static const _storeKey = 'ride_place_points_v1';

  /// Looked-up places by folded name. A null value is a name the lookup could
  /// not place; it is not asked about again until the app restarts.
  final Map<String, ({double lat, double lng})?> _points = {};
  bool _storeRead = false;
  RiderPlace? _lastGps;

  Future<bool> get locationAllowed async {
    try {
      final permission = await Geolocator.checkPermission();
      return permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse;
    } catch (_) {
      return false;
    }
  }

  /// Asks the rider to allow location. Returns whether it is allowed now.
  /// When they have refused for good, the only way left is the phone's own
  /// settings, so that is opened instead.
  Future<bool> askForLocation() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.deniedForever) {
        await Geolocator.openAppSettings();
        return false;
      }
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      return permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse;
    } catch (_) {
      return false;
    }
  }

  /// The rider's place: the phone's location when allowed, else [homeCity].
  /// Null when there is neither.
  Future<RiderPlace?> place({String? homeCity}) async {
    final gps = await _gpsPlace();
    if (gps != null) return gps;

    final home = cityOf(homeCity ?? '');
    if (home.isEmpty) return null;
    final point = await _pointFor(homeCity!);
    return RiderPlace(city: home, lat: point?.lat, lng: point?.lng, fromGps: false);
  }

  Future<RiderPlace?> _gpsPlace() async {
    if (!await locationAllowed) return null;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      final position = await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: Duration(seconds: 8),
            ),
          );

      // The city's name changes far less often than the fix: keep it while
      // the phone has barely moved.
      final last = _lastGps;
      if (last != null &&
          last.city.isNotEmpty &&
          kmBetween(last.lat!, last.lng!, position.latitude, position.longitude) < 5) {
        return _lastGps = RiderPlace(
            city: last.city, lat: position.latitude, lng: position.longitude, fromGps: true);
      }

      final city = await _cityAt(position.latitude, position.longitude);
      return _lastGps = RiderPlace(
          city: city, lat: position.latitude, lng: position.longitude, fromGps: true);
    } catch (_) {
      return null;
    }
  }

  /// The name of the city at a point: the phone's own geocoder first, and
  /// the lookup the app has always used when the phone has none.
  Future<String> _cityAt(double lat, double lng) async {
    try {
      final marks = await geo.placemarkFromCoordinates(lat, lng).timeout(const Duration(seconds: 6));
      for (final mark in marks) {
        final name = (mark.locality ?? '').trim().isNotEmpty
            ? mark.locality!.trim()
            : (mark.subAdministrativeArea ?? '').trim();
        if (name.isNotEmpty) return name;
      }
    } catch (_) {}
    try {
      final res = await Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 6),
      )).get(
          'https://api.bigdatacloud.net/data/reverse-geocode-client'
          '?latitude=$lat&longitude=$lng&localityLanguage=en');
      return '${res.data['city'] ?? res.data['locality'] ?? ''}'.trim();
    } catch (_) {
      return '';
    }
  }

  /// Kilometres from [place] to where each ride starts, by ride id. A ride
  /// whose start could not be found on the map is left out. Empty when the
  /// rider's place has no map point.
  Future<Map<String, double>> distances(Iterable<Object?> rides, RiderPlace place) async {
    if (!place.hasPoint) return const {};
    final out = <String, double>{};
    var lookups = 0;
    for (final ride in rides) {
      if (ride is! Map || ride['id'] == null) continue;
      final origin = '${ride['origin'] ?? ''}'.trim();
      if (origin.isEmpty) continue;

      final known = _points.containsKey(foldText(origin));
      // A cap on new lookups per pass: the phone's geocoder slows down hard
      // when asked too much at once. The rest are picked up on the next load.
      if (!known && !await _storeHas(origin) && ++lookups > 25) continue;

      final point = await _pointFor(origin);
      if (point == null) continue;
      out[ride['id'].toString()] = kmBetween(place.lat!, place.lng!, point.lat, point.lng);
    }
    return out;
  }

  Future<bool> _storeHas(String name) async {
    await _readStore();
    return _points.containsKey(foldText(name));
  }

  Future<void> _readStore() async {
    if (_storeRead) return;
    _storeRead = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = jsonDecode(prefs.getString(_storeKey) ?? '{}');
      if (saved is! Map) return;
      saved.forEach((key, value) {
        if (value is List && value.length == 2) {
          final lat = (value[0] as num?)?.toDouble();
          final lng = (value[1] as num?)?.toDouble();
          if (lat != null && lng != null) _points['$key'] = (lat: lat, lng: lng);
        }
      });
    } catch (_) {}
  }

  Future<void> _writeStore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _storeKey,
        jsonEncode({
          for (final entry in _points.entries)
            if (entry.value != null) entry.key: [entry.value!.lat, entry.value!.lng],
        }),
      );
    } catch (_) {}
  }

  Future<({double lat, double lng})?> _pointFor(String name) async {
    await _readStore();
    final key = foldText(name);
    if (key.isEmpty) return null;
    if (_points.containsKey(key)) return _points[key];

    ({double lat, double lng})? point;
    try {
      // Every ride is in India; saying so stops "Salem" landing in Oregon.
      final asked = key.contains('india') ? name : '$name, India';
      final found = await geo.locationFromAddress(asked).timeout(const Duration(seconds: 6));
      if (found.isNotEmpty) point = (lat: found.first.latitude, lng: found.first.longitude);
    } catch (_) {}

    _points[key] = point;
    if (point != null) unawaited(_writeStore());
    return point;
  }
}
