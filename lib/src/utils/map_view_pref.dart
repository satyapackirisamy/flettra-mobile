import 'package:shared_preferences/shared_preferences.dart';

const String _key = 'live_map_satellite';

/// Whether the live map was last left on satellite. False when nothing was
/// saved, or the store cannot be read: the road map is the default, since it
/// is lighter on data where the signal is weak.
Future<bool> loadSatelliteView() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_key) ?? false;
  } catch (_) {
    return false;
  }
}

/// Remembers the view for the next time the map opens. A failed save only
/// costs the memory of the choice, so it is not surfaced.
Future<void> saveSatelliteView(bool satellite) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, satellite);
  } catch (_) {}
}
