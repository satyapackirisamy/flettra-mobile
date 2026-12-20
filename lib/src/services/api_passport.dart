import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_service.dart';
import 'session.dart';
import '../utils/passport_models.dart';

export '../utils/passport_models.dart';

/// The ride passport's routes: `/passport` for the rider's own, with the
/// catalogue of every stamp, and `/users/:id/passport` for the stamps another
/// rider holds.
abstract final class PassportPaths {
  static const String mine = '/passport';
  static String rider(String userId) => '/users/$userId/passport';
}

extension PassportApi on ApiService {
  /// The rider's own passport.
  ///
  /// The catalogue is 80 places and changes rarely, so the app keeps the last
  /// copy and tells the server which one it holds; the server then leaves it
  /// out. When the kept copy turns out not to match, or cannot be read, the
  /// passport is asked for once more in full.
  Future<Passport> getMyPassport() async {
    final cached = await PassportCache.catalog();
    final first = await client.get(
      PassportPaths.mine,
      queryParameters:
          cached == null ? null : {'catalogVersion': cached.version},
    );
    var raw = first.data;
    var passport = Passport.fromJson(raw, cached: cached);
    if (passport == null && cached != null) {
      raw = (await client.get(PassportPaths.mine)).data;
      passport = Passport.fromJson(raw);
    }
    if (passport == null) {
      throw const FormatException('The passport came back unreadable');
    }
    if (raw is Map && raw['catalog'] is Map) {
      await PassportCache.saveCatalog(passport.catalog.version, raw['catalog']);
    }
    return passport;
  }

  /// The stamps another rider holds. Throws when there is no such rider, or
  /// one of the two has blocked the other.
  Future<RiderPassport> getRiderPassport(String userId) async {
    final res = await client.get(PassportPaths.rider(userId));
    return RiderPassport.fromJson(res.data);
  }
}

/// What the phone remembers about the passport between visits: the catalogue,
/// and which stamps the rider has already been shown.
///
/// Every read and write is best effort. Losing the catalogue costs one larger
/// download; losing the seen list shows the "New" marks once more.
abstract final class PassportCache {
  static const String _catalogKey = 'flettra.passport.catalog';
  static const String _seenPrefix = 'flettra.passport.seen.';

  static Future<PassportCatalog?> catalog() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(_catalogKey);
      if (text == null || text.isEmpty) return null;
      final saved = jsonDecode(text);
      if (saved is! Map) return null;
      return PassportCatalog.fromJson('${saved['version'] ?? ''}', saved['catalog']);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveCatalog(String version, Object? catalog) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _catalogKey, jsonEncode({'version': version, 'catalog': catalog}));
    } catch (_) {}
  }

  /// The seen list belongs to whoever is signed in, so a second account on
  /// the same phone starts with its own.
  static Future<String> _seenKey() async {
    String? id;
    try {
      id = await const FlutterSecureStorage().read(key: Session.userIdKey);
    } catch (_) {}
    return '$_seenPrefix${(id ?? '').isEmpty ? 'me' : id}';
  }

  /// The stamps the passport page had shown by its last visit. Null when it
  /// has never been opened on this phone.
  static Future<Set<String>?> seen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(await _seenKey())?.toSet();
    } catch (_) {
      return null;
    }
  }

  static Future<void> markSeen(Iterable<String> keys) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(await _seenKey(), keys.toSet().toList()..sort());
    } catch (_) {}
  }
}
