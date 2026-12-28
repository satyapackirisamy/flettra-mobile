import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/usage_data.dart';

/// Backs the Appearance setting on the profile screen.
///
/// Defaults to [ThemeMode.system] — the app should follow the phone unless the
/// person says otherwise, which is what every native app does.
class ThemeController extends ValueNotifier<ThemeMode> {
  ThemeController() : super(defaultMode);

  static const _key = 'appearance_mode';

  /// Flettra opens in Daylight.
  ///
  /// It was dark-first until December 2026, on the reasoning that lime only
  /// works on near-black. The Home redesign changed the premise: on a light
  /// ground the lime is used as a fill ([FlettraColors.highlight]) rather than
  /// as text, and the owner chose the bright look as the one people should
  /// meet first.
  ///
  /// Dark (Nightshift) remains a real, complete theme under Appearance, and
  /// anyone who already picked a mode keeps it — this only decides what a
  /// person with no stored preference sees.
  static const ThemeMode defaultMode = ThemeMode.light;

  /// Reads the stored preference. Safe to call before `runApp`; a failure here
  /// falls back to the default rather than blocking launch.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      value = _decode(prefs.getString(_key));
    } catch (_) {
      value = defaultMode;
    }
  }

  Future<void> set(ThemeMode mode) async {
    if (mode == value) return;
    value = mode;
    UsageData.instance
        .count(UsageEvent.themeChanged, {UsageDetail.theme: _encode(mode)});
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, _encode(mode));
    } catch (_) {
      // Preference is cosmetic — losing it is not worth surfacing an error.
    }
  }

  static String label(ThemeMode mode) => switch (mode) {
        ThemeMode.system => 'System',
        ThemeMode.light => 'Light',
        ThemeMode.dark => 'Dark',
      };

  static ThemeMode _decode(String? raw) => switch (raw) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        // No stored preference yet — a first launch gets Daylight.
        _ => defaultMode,
      };

  static String _encode(ThemeMode mode) => switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };
}

/// Single instance, read by [FlettraApp] and written by the Appearance setting.
final themeController = ThemeController();
