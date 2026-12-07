/// What a destination page shows, read from the server's answer.
///
/// Free of widgets so the reading and the wording can be tested on their own.
library;

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _text(Object? value) => value is String ? value.trim() : '';

int? _whole(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse('${value ?? ''}');
}

List<Map> _rows(Object? value) =>
    value is List ? value.whereType<Map>().toList() : const [];

/// One thing worth the detour.
class PlaceHighlight {
  const PlaceHighlight({required this.title, required this.text, this.imageUrl = ''});

  final String title;
  final String text;
  final String imageUrl;
}

/// How far the place is from a city riders start in.
class PlaceRoute {
  const PlaceRoute({required this.from, required this.km, required this.time});

  final String from;
  final int km;
  final String time;

  /// "130 km · 4 h", or just the distance when no time was written.
  String get label => time.isEmpty ? '$km km' : '$km km · $time';
}

/// A line under "Good to know". [kind] only picks the icon.
class PlaceNote {
  const PlaceNote({required this.kind, required this.text});

  final String kind;
  final String text;
}

/// A ride that is going there and still open to join.
class PlaceRide {
  const PlaceRide({
    required this.id,
    required this.title,
    required this.day,
    required this.month,
    required this.detail,
  });

  final String id;
  final String title;

  /// "12" and "Dec", for the date block. Empty when the date could not be read.
  final String day;
  final String month;

  /// "Bike · 3 days · 2 seats left".
  final String detail;

  static PlaceRide? from(Map row) {
    final id = _text(row['id']);
    if (id.isEmpty) return null;

    final name = _text(row['name']);
    final origin = _text(row['origin']);
    final destination = _text(row['destination']);
    final date = DateTime.tryParse(_text(row['departureDate']));
    final days = _whole(row['duration']) ?? 0;
    final seats = _whole(row['seatsAvailable']) ?? 0;

    return PlaceRide(
      id: id,
      title: name.isNotEmpty ? name : '$origin to $destination',
      day: date == null ? '' : '${date.day}',
      month: date == null ? '' : _months[date.month - 1],
      detail: [
        _text(row['transportMode']) == 'car' ? 'Car' : 'Bike',
        if (days > 0) days == 1 ? '1 day' : '$days days',
        seats <= 0 ? 'Full' : (seats == 1 ? '1 seat left' : '$seats seats left'),
      ].join(' · '),
    );
  }
}

/// A photo a rider posted from there.
class PlacePhoto {
  const PlacePhoto({required this.postId, required this.imageUrl});

  final String postId;
  final String imageUrl;
}

class DestinationPageData {
  const DestinationPageData({
    required this.name,
    this.hasGuide = false,
    this.location = '',
    this.kind = '',
    this.tagline = '',
    this.description = '',
    this.imageUrl = '',
    this.bestFrom,
    this.bestTo,
    this.idealDays = '',
    this.roads = '',
    this.altitudeM,
    this.highlights = const [],
    this.routes = const [],
    this.notes = const [],
    this.rides = const [],
    this.ridesCount = 0,
    this.photos = const [],
    this.photosCount = 0,
  });

  final String name;

  /// False for a place nobody has written up: the page then shows only the
  /// rides going there and what riders posted.
  final bool hasGuide;
  final String location;
  final String kind;
  final String tagline;
  final String description;
  final String imageUrl;
  final int? bestFrom;
  final int? bestTo;
  final String idealDays;
  final String roads;
  final int? altitudeM;
  final List<PlaceHighlight> highlights;
  final List<PlaceRoute> routes;
  final List<PlaceNote> notes;
  final List<PlaceRide> rides;
  final int ridesCount;
  final List<PlacePhoto> photos;
  final int photosCount;

  /// "Kerala · Hill station".
  String get whereLine =>
      [location, kind].where((part) => part.isNotEmpty).join(' · ');

  /// "Best Sep to Mar"; null when the season was not written.
  String? get seasonLabel {
    final from = bestFrom, to = bestTo;
    if (from == null || to == null) return null;
    if (from < 1 || from > 12 || to < 1 || to > 12) return null;
    if (from == to) return 'Best in ${_months[from - 1]}';
    return 'Best ${_months[from - 1]} to ${_months[to - 1]}';
  }

  /// The facts strip, only the ones that were written: label then value.
  List<(String, String)> get facts => [
        if (idealDays.isNotEmpty) ('Ideal trip', idealDays),
        if (roads.isNotEmpty) ('Roads', roads),
        if ((altitudeM ?? 0) > 0) ('Altitude', '${_grouped(altitudeM!)} m'),
      ];

  /// "3 rides going", for the button that jumps to them.
  String get ridesGoingLabel =>
      ridesCount == 1 ? '1 ride going' : '$ridesCount rides going';

  /// Reads the server's answer (wrapped or not). Null when it is not a page.
  ///
  /// [fallbackName] and [fallbackImage] are what the tile that was tapped
  /// already showed, used when the server has no write-up for the place.
  static DestinationPageData? from(
    Object? body, {
    String fallbackName = '',
    String fallbackImage = '',
  }) {
    var raw = body;
    if (raw is Map && raw['success'] != null && raw['data'] is Map) {
      raw = raw['data'];
    }
    if (raw is! Map) return null;

    final guide = raw['destination'];
    final d = guide is Map ? guide : const {};
    final name = _text(d['name']).isNotEmpty
        ? _text(d['name'])
        : (_text(raw['name']).isNotEmpty ? _text(raw['name']) : fallbackName);
    if (name.isEmpty) return null;

    final photos = _rows(raw['photos'])
        .map((row) => PlacePhoto(
              postId: _text(row['postId']),
              imageUrl: _text(row['imageUrl']),
            ))
        .where((photo) => photo.postId.isNotEmpty && photo.imageUrl.isNotEmpty)
        .toList();
    final rides =
        _rows(raw['rides']).map(PlaceRide.from).whereType<PlaceRide>().toList();
    final image = _text(d['imageUrl']);

    return DestinationPageData(
      name: name,
      hasGuide: guide is Map,
      location: _text(d['location']),
      kind: _text(d['kind']),
      tagline: _text(d['tagline']),
      description: _text(d['description']),
      imageUrl: image.isNotEmpty ? image : fallbackImage,
      bestFrom: _whole(d['bestFrom']),
      bestTo: _whole(d['bestTo']),
      idealDays: _text(d['idealDays']),
      roads: _text(d['roads']),
      altitudeM: _whole(d['altitudeM']),
      highlights: _rows(d['highlights'])
          .map((row) => PlaceHighlight(
                title: _text(row['title']),
                text: _text(row['text']),
                imageUrl: _text(row['imageUrl']),
              ))
          .where((row) => row.title.isNotEmpty)
          .toList(),
      routes: _rows(d['routes'])
          .map((row) => PlaceRoute(
                from: _text(row['from']),
                km: _whole(row['km']) ?? 0,
                time: _text(row['time']),
              ))
          .where((row) => row.from.isNotEmpty && row.km > 0)
          .toList(),
      notes: _rows(d['goodToKnow'])
          .map((row) =>
              PlaceNote(kind: _text(row['kind']), text: _text(row['text'])))
          .where((row) => row.text.isNotEmpty)
          .toList(),
      rides: rides,
      ridesCount: (_whole(raw['ridesCount']) ?? 0) < rides.length
          ? rides.length
          : _whole(raw['ridesCount'])!,
      photos: photos,
      photosCount: (_whole(raw['photosCount']) ?? 0) < photos.length
          ? photos.length
          : _whole(raw['photosCount'])!,
    );
  }
}

/// 1600 → "1,600".
String _grouped(int value) {
  final digits = '$value';
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}
