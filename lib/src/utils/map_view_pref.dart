import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How the app's maps are drawn.
///
/// [dark] is the look of the route film: near-black ground, quiet roads, the
/// route in lime. [light] is Google's own road map, for a screen in full sun.
/// [satellite] is imagery with road and place names over it, and is offered
/// on the live map only: the other maps draw [dark] in its place.
enum MapLook {
  dark,
  light,
  satellite;

  /// The look for a map that has no satellite view.
  MapLook get withoutSatellite => this == MapLook.satellite ? MapLook.dark : this;
}

const String _key = 'map_look';

/// What the live map saved before there were three looks.
const String _oldSatelliteKey = 'live_map_satellite';

/// The look every map draws now. [loadMapLook] fills it from the store;
/// [saveMapLook] changes it, and the maps that listen redraw at once.
final ValueNotifier<MapLook> mapLook = ValueNotifier(MapLook.dark);

Future<MapLook>? _loading;

/// Reads the saved look into [mapLook], once per run of the app. The dark map
/// is the look when nothing was saved or the store cannot be read. A rider
/// who had left the live map on satellite keeps satellite.
Future<MapLook> loadMapLook() => _loading ??= _read();

Future<MapLook> _read() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    final look = MapLook.values.where((l) => l.name == saved).firstOrNull ??
        ((prefs.getBool(_oldSatelliteKey) ?? false)
            ? MapLook.satellite
            : MapLook.dark);
    mapLook.value = look;
    return look;
  } catch (_) {
    return mapLook.value;
  }
}

/// Changes the look now and remembers it for the next time. A failed save
/// only costs the memory of the choice, so it is not surfaced.
Future<void> saveMapLook(MapLook look) async {
  _loading = Future.value(look);
  mapLook.value = look;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, look.name);
  } catch (_) {}
}

/// Forgets what was read, so a test can start from its own store.
@visibleForTesting
void debugResetMapLook() {
  _loading = null;
  mapLook.value = MapLook.dark;
}
