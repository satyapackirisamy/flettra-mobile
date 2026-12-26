import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// A small catalogue in the server's shape: one place of each kind the tests
/// care about, across all six zones, and the milestones that count progress.
const String catalogVersion = '2026-12-20.1';

Map<String, dynamic> _place(
  String key,
  String name,
  String region,
  String zone,
  String kind,
  String earn, {
  int? elevationM,
  String? elevationNote,
  bool permit = false,
  String blurb = 'A place riders plan a trip around.',
}) =>
    {
      'key': key,
      'name': name,
      'region': region,
      'zone': zone,
      'kind': kind,
      'earn': earn,
      'elevationM': elevationM,
      'elevationNote': elevationNote,
      'blurb': blurb,
      'permit': permit,
      'lat': 0,
      'lng': 0,
    };

Map<String, dynamic> catalogJson() => {
      'places': [
        _place('khardung_la', 'Khardung La', 'Ladakh', 'north', 'pass', 'cross',
            elevationM: 5359,
            elevationNote:
                'Signposted 5,602 m; surveys give about 5,359 m.',
            blurb: 'The pass above Leh on the road to Nubra.'),
        _place('pangong_tso', 'Pangong Tso', 'Ladakh', 'north', 'lake', 'cross',
            elevationM: 4225,
            elevationNote: 'Elevation is the lake surface.',
            permit: true),
        _place('madikeri', 'Madikeri, Coorg', 'Karnataka', 'south',
            'hill_station', 'arrive',
            elevationM: 1150, blurb: 'Coffee country in the Western Ghats.'),
        _place('gokarna', 'Gokarna', 'Karnataka', 'south', 'coast', 'arrive'),
        _place('jaisalmer', 'Jaisalmer', 'Rajasthan', 'west', 'desert',
            'arrive'),
        _place('konark', 'Konark', 'Odisha', 'east', 'heritage', 'arrive'),
        _place('tawang', 'Tawang', 'Arunachal Pradesh', 'northeast', 'valley',
            'arrive',
            elevationM: 3048, permit: true),
        _place('pachmarhi', 'Pachmarhi', 'Madhya Pradesh', 'central',
            'hill_station', 'arrive'),
      ],
      'milestones': [
        {'key': 'first_ride', 'name': 'First ride', 'blurb': 'Your first completed ride'},
        {'key': 'km_1000', 'name': '1,000 km', 'blurb': '1,000 km of completed rides'},
        {'key': 'km_5000', 'name': '5,000 km', 'blurb': '5,000 km of completed rides'},
        {
          'key': 'five_states',
          'name': 'Five states',
          'blurb': 'Place stamps from 5 states or union territories',
        },
        {'key': 'host_five', 'name': 'Ride leader', 'blurb': 'Hosted 5 completed rides'},
        {
          'key': 'monsoon_rider',
          'name': 'Monsoon rider',
          'blurb': 'Completed a ride in the monsoon',
        },
      ],
    };

Map<String, dynamic> earnedJson(
  String key,
  String earnedAt, {
  String? rideId = 'ride-1',
  String? rideTitle = 'Ride to Leh',
  bool verified = false,
}) =>
    {
      'key': key,
      'earnedAt': earnedAt,
      'rideId': rideId,
      'rideTitle': rideTitle,
      'verified': verified,
    };

/// The answer of `GET /passport`. The default rider holds four stamps, the
/// newest a pass.
Map<String, dynamic> passportJson({
  List<Map<String, dynamic>>? earned,
  int kmRidden = 3240,
  int rides = 6,
  bool withCatalog = true,
  String version = catalogVersion,
}) {
  final stamps = earned ??
      [
        earnedJson('khardung_la', '2026-12-14T06:30:00.000Z', verified: true),
        earnedJson('km_1000', '2026-11-02T06:30:00.000Z',
            rideId: 'ride-2', rideTitle: 'Bengaluru to Gokarna'),
        earnedJson('madikeri', '2026-10-05T06:30:00.000Z',
            rideId: null, rideTitle: null),
        earnedJson('first_ride', '2026-08-01T06:30:00.000Z',
            rideId: 'ride-3', rideTitle: 'Sunday breakfast ride'),
      ];
  final keys = {for (final stamp in stamps) stamp['key']};
  final catalog = catalogJson();
  final places = (catalog['places'] as List)
      .where((p) => keys.contains((p as Map)['key']))
      .length;
  return {
    'catalogVersion': version,
    'totals': {
      'stamps': stamps.length,
      'places': places,
      'placesTotal': (catalog['places'] as List).length,
      'milestones': stamps.length - places,
      'milestonesTotal': (catalog['milestones'] as List).length,
      'kmRidden': kmRidden,
      'rides': rides,
    },
    'earned': stamps,
    'progress': {
      'km_1000': {'value': kmRidden, 'target': 1000, 'unit': 'km'},
      'km_5000': {'value': kmRidden, 'target': 5000, 'unit': 'km'},
      'five_states': {'value': 2, 'target': 5, 'unit': 'states'},
      'host_five': {'value': 1, 'target': 5, 'unit': 'rides'},
    },
    'catalog': withCatalog ? catalog : null,
  };
}

/// Answers the passport routes the way the server does, each answer inside
/// `{success, data}`, and leaves the catalogue out when the app says it holds
/// the current one.
class PassportServer implements HttpClientAdapter {
  PassportServer({Map<String, dynamic>? passport})
      : passport = passport ?? passportJson();

  Map<String, dynamic> passport;

  /// The next this-many passport requests fail.
  int failures = 0;

  /// While set, passport requests wait for it.
  Completer<void>? hold;

  /// What `/users/:id/passport` answers; null is "Rider not found".
  Map<String, dynamic>? riderPassport;

  List<Map<String, dynamic>> notifications = [];
  Map<String, dynamic> profile = {'id': 'u1', 'firstName': 'Asha', 'lastName': 'Rao'};

  final List<String> calls = [];
  final List<String?> askedWithVersion = [];

  int get passportCalls => calls.where((c) => c == 'GET /passport').length;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    final method = options.method;
    calls.add('$method $path');

    if (method == 'GET' && path == '/passport') {
      final version = options.uri.queryParameters['catalogVersion'];
      askedWithVersion.add(version);
      final wait = hold;
      if (wait != null) await wait.future;
      if (failures > 0) {
        failures--;
        return _json(500, {'message': 'down'});
      }
      final body = Map<String, dynamic>.from(passport);
      if (version != null && version == body['catalogVersion']) {
        body['catalog'] = null;
      }
      return _ok(body);
    }
    if (method == 'GET' && RegExp(r'^/users/[^/]+/passport$').hasMatch(path)) {
      final theirs = riderPassport;
      if (theirs == null) return _json(404, {'message': 'Rider not found'});
      return _ok(theirs);
    }
    if (method == 'GET' && path == '/users/profile') return _ok(profile);
    if (method == 'GET' && path == '/notifications') return _ok(notifications);
    if (method == 'POST' && path.startsWith('/notifications/')) {
      return _ok({'ok': true});
    }
    return _json(404, {'message': 'no such route in this test: $path'});
  }

  ResponseBody _ok(Object? data) =>
      _json(200, {'success': true, 'data': data, 'timestamp': 'now'});

  ResponseBody _json(int status, Map<String, dynamic> body) =>
      ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}

/// The preference key the app keeps the seen stamps under for rider [userId].
String seenKey([String userId = 'u1']) => 'flettra.passport.seen.$userId';
