import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/services/api_hazards.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/utils/road_hazard.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'live_fakes.dart';

/// Answers the hazard routes as the server does, each answer inside
/// `{success, data}`, and keeps what was asked.
class _Server implements HttpClientAdapter {
  final List<String> calls = [];
  final List<Object?> bodies = [];
  final Map<String, Object? Function()> answers = {};
  final Map<String, (int, String)> failures = {};

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final call = '${options.method} ${options.uri.path}';
    calls.add(options.uri.hasQuery ? '$call?${options.uri.query}' : call);
    if (options.method == 'POST') bodies.add(options.data);
    final failure = failures[call];
    if (failure != null) {
      return _json(failure.$1, {'success': false, 'message': failure.$2});
    }
    final answer = answers[call];
    if (answer == null) return _json(404, {'message': 'not in this test: $call'});
    return _json(200, {'success': true, 'data': answer(), 'timestamp': 'now'});
  }

  ResponseBody _json(int status, Map<String, dynamic> body) =>
      ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;
  final landslide = fakeHazard(id: 'hz-1', note: 'One lane open', confirmations: 2);

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.wakeRetryPause = Duration.zero;
    server = _Server();
    ApiService.debugAdapter = server;
  });

  tearDown(() {
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
  });

  test("reads a ride's hazards", () async {
    server.answers['GET /rides/ride-1/hazards'] = () => [
          hazardJson(landslide),
          {'id': 'x', 'kind': 'from_a_newer_server'},
        ];
    final list = await ApiService().rideHazards('ride-1');
    expect(list, [landslide]);
    expect(server.calls, ['GET /rides/ride-1/hazards']);
  });

  test('reads the hazards near a point', () async {
    server.answers['GET /road-hazards/near'] = () => [hazardJson(landslide)];
    final list = await ApiService().hazardsNear(12.3, 76.6, radiusKm: 10);
    expect(list, [landslide]);
    expect(server.calls.single, 'GET /road-hazards/near?lat=12.3&lng=76.6&radiusKm=10.0');
  });

  test('reports with the kind, the place, the note and the ride', () async {
    server.answers['POST /road-hazards'] =
        () => {'hazard': hazardJson(landslide), 'merged': false};
    final out = await ApiService().reportHazard(
      kind: HazardKind.roadClosed,
      lat: 12.4244,
      lng: 75.7382,
      note: '  Bridge work  ',
      rideId: 'ride-1',
    );
    expect(out.hazard, landslide);
    expect(out.merged, isFalse);
    expect(server.bodies.single, {
      'kind': 'road_closed',
      'lat': 12.4244,
      'lng': 75.7382,
      'note': 'Bridge work',
      'rideId': 'ride-1',
    });
  });

  test('sends no note and no ride when there is none', () async {
    server.answers['POST /road-hazards'] =
        () => {'hazard': hazardJson(landslide), 'merged': true};
    final out = await ApiService()
        .reportHazard(kind: HazardKind.animals, lat: 12.3, lng: 76.6, note: '   ');
    expect(out.merged, isTrue);
    expect(server.bodies.single, {'kind': 'animals', 'lat': 12.3, 'lng': 76.6});
  });

  test('"Still there" answers with the report as it stands', () async {
    final after = landslide.withVote(HazardVote.confirm);
    server.answers['POST /road-hazards/hz-1/confirm'] = () => hazardJson(after);
    expect(await ApiService().confirmHazard('hz-1'), after);
    expect(server.calls, ['POST /road-hazards/hz-1/confirm']);
  });

  test('"Cleared" answers with the report, or with nothing once it is gone', () async {
    final after = landslide.withVote(HazardVote.clear);
    server.answers['POST /road-hazards/hz-1/clear'] =
        () => {'cleared': false, 'hazard': hazardJson(after)};
    expect(await ApiService().clearHazard('hz-1'), after);

    server.answers['POST /road-hazards/hz-1/clear'] =
        () => {'cleared': true, 'hazard': null};
    expect(await ApiService().clearHazard('hz-1'), isNull);
  });

  test('removes my own report', () async {
    server.answers['DELETE /road-hazards/hz-1'] = () => {'removed': true};
    await ApiService().removeHazard('hz-1');
    expect(server.calls, ['DELETE /road-hazards/hz-1']);
  });

  test("passes on the server's refusal, with its words", () async {
    server.failures['POST /road-hazards'] =
        (429, "You've reported 6 hazards in the last hour. Try again a little later.");
    await expectLater(
      ApiService().reportHazard(kind: HazardKind.pothole, lat: 12.3, lng: 76.6),
      throwsA(isA<DioException>()
          .having((e) => e.response?.statusCode, 'status', 429)
          .having((e) => (e.response?.data as Map)['message'], 'message',
              contains('6 hazards'))),
    );
    server.failures['POST /road-hazards/hz-1/confirm'] =
        (410, 'This report is no longer on the map');
    await expectLater(
      ApiService().confirmHazard('hz-1'),
      throwsA(isA<DioException>()
          .having((e) => e.response?.statusCode, 'status', 410)),
    );
  });

  test('an answer with no report in it is a failure, not a blank report', () async {
    server.answers['POST /road-hazards'] = () => {'merged': false};
    await expectLater(
      ApiService().reportHazard(kind: HazardKind.pothole, lat: 12.3, lng: 76.6),
      throwsA(isA<FormatException>()),
    );
    server.answers['POST /road-hazards/hz-1/confirm'] = () => {'ok': true};
    await expectLater(
        ApiService().confirmHazard('hz-1'), throwsA(isA<FormatException>()));
  });

  test('the calls a map makes go to the same routes', () async {
    server.answers['GET /rides/ride-1/hazards'] = () => [hazardJson(landslide)];
    server.answers['POST /road-hazards'] =
        () => {'hazard': hazardJson(landslide), 'merged': false};
    server.answers['POST /road-hazards/hz-1/confirm'] = () => hazardJson(landslide);
    server.answers['POST /road-hazards/hz-1/clear'] = () => {'cleared': true};
    server.answers['DELETE /road-hazards/hz-1'] = () => {'removed': true};
    final api = HazardApi.real;
    await api.along('ride-1');
    await api.report(kind: HazardKind.landslide, lat: 12.3, lng: 76.6, rideId: 'ride-1');
    await api.confirm('hz-1');
    expect(await api.clear('hz-1'), isNull);
    await api.remove('hz-1');
    expect(server.calls, [
      'GET /rides/ride-1/hazards',
      'POST /road-hazards',
      'POST /road-hazards/hz-1/confirm',
      'POST /road-hazards/hz-1/clear',
      'DELETE /road-hazards/hz-1',
    ]);
  });
}
