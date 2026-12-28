import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/app_version.dart';
import 'api_service.dart';

/// What the app knows about updates right now.
@immutable
class AppUpdateState {
  const AppUpdateState({
    this.need = UpdateNeed.none,
    this.installed,
    this.latest,
    this.note,
    this.snoozed = false,
  });

  final UpdateNeed need;

  /// This install's version, "1.0.22".
  final String? installed;

  /// The newest version in this phone's store.
  final String? latest;

  /// One line about the newest version.
  final String? note;

  /// "Not now" was tapped for this version in the last few days.
  final bool snoozed;

  /// Whether Home shows the "Update available" card.
  bool get showCard => need == UpdateNeed.available && !snoozed;

  /// Whether the screen that cannot be skipped covers the app.
  bool get mustUpdate => need == UpdateNeed.required;

  @override
  bool operator ==(Object other) =>
      other is AppUpdateState &&
      other.need == need &&
      other.installed == installed &&
      other.latest == latest &&
      other.note == note &&
      other.snoozed == snoozed;

  @override
  int get hashCode => Object.hash(need, installed, latest, note, snoozed);
}

/// Asks the server which version is the newest in this phone's store, and
/// tells the rest of the app through [state].
///
/// It asks as the app opens and when the app comes back after a while. A
/// check that fails changes nothing and says nothing: the prompt is a
/// courtesy, and a rider with no signal must never be blocked by it. The last
/// answer is kept on the phone, so a version that must be updated is stopped
/// at once on the next launch instead of after the network answers.
class AppUpdate {
  AppUpdate({
    Future<Object?> Function(String platform)? fetch,
    Future<String> Function()? installedVersion,
    Future<bool> Function(Uri uri)? open,
    DateTime Function()? clock,
    String? Function()? store,
  })  : _store = store ?? (() => platform),
        _fetch = fetch ?? _fetchFromServer,
        _installedVersion = installedVersion ?? _readInstalledVersion,
        _open = open ?? _openExternally,
        _clock = clock ?? DateTime.now;

  static final AppUpdate instance = AppUpdate();

  final String? Function() _store;
  final Future<Object?> Function(String platform) _fetch;
  final Future<String> Function() _installedVersion;
  final Future<bool> Function(Uri uri) _open;
  final DateTime Function() _clock;

  final ValueNotifier<AppUpdateState> state =
      ValueNotifier<AppUpdateState>(const AppUpdateState());

  static const String _answerKey = 'flettra.app_update.answer';
  static const String _dismissedVersionKey = 'flettra.app_update.dismissed';
  static const String _dismissedAtKey = 'flettra.app_update.dismissed_at';

  /// Coming back to the app asks again only after this long.
  static const Duration recheckAfter = Duration(minutes: 30);

  DateTime? _lastCheck;
  bool _readKept = false;
  bool _checking = false;

  /// "android" or "ios"; null anywhere else, where there is no store to
  /// send anyone to.
  static String? get platform {
    if (kIsWeb) return null;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      _ => null,
    };
  }

  /// Reads the kept answer, then asks the server. Never throws.
  ///
  /// With [force] false it does nothing if it asked in the last
  /// [recheckAfter]: that is the call for "the app came back".
  Future<void> check({bool force = true}) async {
    final store = _store();
    if (store == null || _checking) return;
    final now = _clock();
    // A rider held at "Time to update" is asked about every time they come
    // back, so lifting the rule on the server lets them in at once.
    if (!force &&
        !state.value.mustUpdate &&
        _lastCheck != null &&
        now.difference(_lastCheck!).abs() < recheckAfter) {
      return;
    }
    _checking = true;
    try {
      final installed = await _installedVersion();
      if (!_readKept) {
        _readKept = true;
        await _apply(installed, await _keptAnswer());
      }
      final answer = await _fetch(store);
      // Only an answer counts as having asked: after a failed try, coming
      // back to the app asks again.
      _lastCheck = now;
      await _keep(answer);
      await _apply(installed, StoreVersion.fromJson(answer));
    } catch (_) {
      // No signal, a server that is starting up, a version that cannot be
      // read: keep whatever is already shown.
    } finally {
      _checking = false;
    }
  }

  /// "Not now" and the card's close button.
  Future<void> notNow() async {
    final current = state.value;
    final latest = current.latest;
    if (latest == null) return;
    state.value = AppUpdateState(
      need: current.need,
      installed: current.installed,
      latest: latest,
      note: current.note,
      snoozed: true,
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_dismissedVersionKey, latest);
      await prefs.setInt(_dismissedAtKey, _clock().millisecondsSinceEpoch);
    } catch (_) {
      // The card stays closed for this run of the app at least.
    }
  }

  /// Opens Flettra's page in this phone's store. False when it could not.
  Future<bool> openStore() async {
    final url = switch (_store()) {
      'android' => playStoreUrl,
      'ios' => appStoreUrl,
      _ => null,
    };
    if (url == null) return false;
    try {
      return await _open(Uri.parse(url));
    } catch (_) {
      return false;
    }
  }

  Future<void> _apply(String installed, StoreVersion store) async {
    final need = updateNeed(installed, store);
    var snoozed = false;
    if (need == UpdateNeed.available) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final at = prefs.getInt(_dismissedAtKey);
        snoozed = updateCardSnoozed(
          latest: store.latest!,
          dismissedVersion: prefs.getString(_dismissedVersionKey),
          dismissedAt:
              at == null ? null : DateTime.fromMillisecondsSinceEpoch(at),
          now: _clock(),
        );
      } catch (_) {
        // Cannot tell whether it was waved off: show it.
      }
    }
    state.value = AppUpdateState(
      need: need,
      installed: installed,
      latest: need == UpdateNeed.none ? null : store.latest,
      note: need == UpdateNeed.none ? null : store.note,
      snoozed: snoozed,
    );
  }

  Future<StoreVersion> _keptAnswer() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final kept = prefs.getString(_answerKey);
      if (kept == null) return const StoreVersion();
      return StoreVersion.fromJson(jsonDecode(kept));
    } catch (_) {
      return const StoreVersion();
    }
  }

  Future<void> _keep(Object? answer) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_answerKey, jsonEncode(answer));
    } catch (_) {
      // Only the head start on the next launch is lost.
    }
  }

  static Future<Object?> _fetchFromServer(String platform) async {
    final res = await ApiService()
        .client
        .get('/app/version', queryParameters: {'platform': platform});
    return res.data;
  }

  static Future<String> _readInstalledVersion() async =>
      (await PackageInfo.fromPlatform()).version;

  // Never canLaunchUrl: that needs query entries in the platform manifests.
  static Future<bool> _openExternally(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);
}
