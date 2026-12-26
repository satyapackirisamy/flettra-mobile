import 'package:flettra_mobile/src/utils/polyline.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("Google's own example decodes to its three points", () {
    final points = decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
    expect(points.length, 3);
    expect(points[0].lat, closeTo(38.5, 1e-5));
    expect(points[0].lng, closeTo(-120.2, 1e-5));
    expect(points[1].lat, closeTo(40.7, 1e-5));
    expect(points[1].lng, closeTo(-120.95, 1e-5));
    expect(points[2].lat, closeTo(43.252, 1e-5));
    expect(points[2].lng, closeTo(-126.453, 1e-5));
  });

  test('nothing to read gives no points', () {
    expect(decodePolyline(null), isEmpty);
    expect(decodePolyline(''), isEmpty);
  });

  test('text cut short keeps the points before the cut', () {
    final points = decodePolyline('_p~iF~ps|U_ulLnnqC_mqN');
    expect(points.length, 2);
  });
}
