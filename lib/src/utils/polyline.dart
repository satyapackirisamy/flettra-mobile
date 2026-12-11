/// A point on a route: latitude and longitude in degrees.
typedef RoutePoint = ({double lat, double lng});

/// The points of a route written in Google's encoded polyline form (precision
/// 5), which is how the server stores a ride's chosen route. Text that is cut
/// short or is not a polyline gives the points read so far, never an error.
List<RoutePoint> decodePolyline(String? encoded) {
  final points = <RoutePoint>[];
  if (encoded == null || encoded.isEmpty) return points;

  var index = 0;
  var lat = 0;
  var lng = 0;

  // One signed number, or null when the text ends part-way through it.
  int? next() {
    var result = 0;
    var shift = 0;
    while (true) {
      if (index >= encoded.length) return null;
      final byte = encoded.codeUnitAt(index++) - 63;
      if (byte < 0) return null;
      result |= (byte & 0x1f) << shift;
      shift += 5;
      if (byte < 0x20) break;
    }
    return (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
  }

  while (index < encoded.length) {
    final dLat = next();
    final dLng = next();
    if (dLat == null || dLng == null) break;
    lat += dLat;
    lng += dLng;
    final point = (lat: lat / 1e5, lng: lng / 1e5);
    if (point.lat.abs() > 90 || point.lng.abs() > 180) break;
    points.add(point);
  }
  return points;
}
