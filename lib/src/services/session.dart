import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'offline_outbox.dart';
import 'offline_rides.dart';
import 'usage_data.dart';

/// The signed-in session as it is stored on the device, and the one place that
/// is allowed to end it.
///
/// Before this existed the app treated "a token is stored" as "signed in". A
/// token the server no longer accepts — expired, revoked, or left behind by an
/// older install — still opened the main screens, where Home loaded (its rides
/// are public) and every other tab quietly failed, with no way to sign out.
class Session {
  Session._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static const String accessKey = 'jwt_token';
  static const String refreshKey = 'refresh_token';
  static const String userIdKey = 'user_id';

  static const String _installedKey = 'flettra.installed';

  /// Ticks each time the server refuses to renew the session. The app root
  /// listens and returns to sign-in, whichever screen happened to be showing.
  static final ValueNotifier<int> expired = ValueNotifier<int>(0);

  /// Forgets the stored session without announcing it. Used by sign-out, which
  /// does its own navigation.
  static Future<void> clear() async {
    await _storage.delete(key: accessKey);
    await _storage.delete(key: refreshKey);
    await _storage.delete(key: userIdKey);
    // Usage data stops with the session: nothing is counted signed out.
    UsageData.instance.signedOut();
    // Rides saved for offline belong to whoever was signed in.
    if (OfflineRides.active) {
      try {
        await OfflineRides.instance.clear();
        await OfflineOutbox.instance.clear();
      } catch (_) {
        // Never keep someone signed in because a folder would not empty.
      }
    }
  }

  /// Ends a session the server has refused, and tells the app.
  static Future<void> end() async {
    try {
      await clear();
    } finally {
      expired.value++;
    }
  }

  /// iOS keeps Keychain items when an app is deleted, so a reinstall used to
  /// start out "signed in" with whatever the previous install left behind.
  /// Preferences are removed with the app, so a missing marker means this is
  /// the first launch of this install: drop anything the Keychain still holds.
  ///
  /// The marker is written only after the Keychain was cleared, so a launch
  /// where storage is not readable yet leaves everything as it was and tries
  /// again next time. Other platforms remove secure storage with the app.
  static Future<void> clearIfFreshInstall() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_installedKey) == true) return;
      await clear();
      await prefs.setBool(_installedKey, true);
    } catch (_) {
      // Never block launch on this.
    }
  }
}
