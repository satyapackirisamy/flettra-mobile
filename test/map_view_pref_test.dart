import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flettra_mobile/src/utils/map_view_pref.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(debugResetMapLook);

  test('the dark map is the look until another is chosen', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await loadMapLook(), MapLook.dark);
    expect(mapLook.value, MapLook.dark);
  });

  test('the chosen look is there the next time', () async {
    SharedPreferences.setMockInitialValues({});
    await saveMapLook(MapLook.light);
    expect(mapLook.value, MapLook.light);
    debugResetMapLook();
    expect(await loadMapLook(), MapLook.light);
    expect(mapLook.value, MapLook.light);
  });

  test('a rider who had left the live map on satellite keeps satellite',
      () async {
    SharedPreferences.setMockInitialValues({'live_map_satellite': true});
    expect(await loadMapLook(), MapLook.satellite);
  });

  test('a look chosen since wins over the old satellite switch', () async {
    SharedPreferences.setMockInitialValues(
        {'live_map_satellite': true, 'map_look': 'light'});
    expect(await loadMapLook(), MapLook.light);
  });

  test('a saved name that is not a look falls back to the dark map', () async {
    SharedPreferences.setMockInitialValues({'map_look': 'sepia'});
    expect(await loadMapLook(), MapLook.dark);
  });

  test('maps without a satellite view draw the dark map in its place', () {
    expect(MapLook.satellite.withoutSatellite, MapLook.dark);
    expect(MapLook.light.withoutSatellite, MapLook.light);
    expect(MapLook.dark.withoutSatellite, MapLook.dark);
  });
}
