import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flettra_mobile/src/utils/map_view_pref.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the road map is the view until satellite is chosen', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await loadSatelliteView(), isFalse);
  });

  test('the chosen view is there the next time', () async {
    SharedPreferences.setMockInitialValues({});
    await saveSatelliteView(true);
    expect(await loadSatelliteView(), isTrue);
    await saveSatelliteView(false);
    expect(await loadSatelliteView(), isFalse);
  });
}
