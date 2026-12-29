import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/services/api_hazards.dart';
import 'package:flettra_mobile/src/services/api_packing.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/offline_outbox.dart';
import 'package:flettra_mobile/src/services/offline_ride_saver.dart';
import 'package:flettra_mobile/src/services/offline_rides.dart';
import 'package:flettra_mobile/src/services/session.dart';
import 'package:flettra_mobile/src/utils/road_hazard.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The phone's folder, in memory.
class MemoryStorage implements OfflineStorage {
  final Map<String, String> files = {};

  @override
  Future<String?> read(String name) async => files[name];

  @override
  Future<void> write(String name, String text) async => files[name] = text;

  @override
  Future<void> delete(String name) async => files.remove(name);

  @override
  Future<List<String>> names() async => files.keys.toList();
}

/// Answers as the server does, or not at all while [down].
class _Server implements HttpClientAdapter {
  final List<String> calls = [];
  final Map<String, Object? Function()> answers = {};
  final Map<String, int> refusals = {};

  /// No connection at all.
  bool down = false;

  /// A connection, and a gateway error through it.
  bool gateway = false;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final call = '${options.method} ${options.uri.path}';
    calls.add(call);
    if (down) {
      throw DioException.connectionError(
          requestOptions: options, reason: 'no network');
    }
    if (gateway) return _json(503, {'message': 'starting'});
    final refusal = refusals[call];
    if (refusal != null) return _json(refusal, {'message': 'no'});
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

Map<String, dynamic> _ride(String id, {String status = 'upcoming'}) => {
      'id': id,
      'status': status,
      'origin': 'Bengaluru',
      'destination': 'Coorg',
      'departureDate': '2027-01-03',
    };

Map<String, dynamic> _packing() => {
      'rideId': 'ride-1',
      'riderCount': 3,
      'isHost': false,
      'maxItems': 60,
      'items': [
        {
          'id': 'item-1',
          'label': 'Helmet',
          'scope': 'everyone',
          'checked': false,
          'checkedCount': 1,
        },
      ],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryStorage storage;
  late _Server server;
  String? medical;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    storage = MemoryStorage();
    medical = null;
    OfflineRides.debugStorage = storage;
    OfflineRides.debugSecure = (
      read: () async => medical,
      write: (text) async => medical = text,
      delete: () async => medical = null,
    );
    OfflineRides.probeEvery = null;
    OfflineRides.instance.debugReset();
    OfflineOutbox.instance.debugReset();
    OfflineOutbox.debugSender = null;
    OfflineRideSaver.debugReset();
    ApiService.wakeRetryPause = Duration.zero;
    server = _Server();
    ApiService.debugAdapter = server;
  });

  tearDown(() {
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
    OfflineRides.debugStorage = null;
    OfflineRides.debugSecure = null;
    OfflineRides.probeEvery = const Duration(seconds: 30);
    OfflineOutbox.debugSender = null;
    OfflineRides.instance.debugReset();
    OfflineOutbox.instance.debugReset();
  });

  group('which requests are kept', () {
    test('a ride and its parts, and nothing else', () {
      expect(OfflineRides.rideKey('/rides/abc'),
          (rideId: 'abc', part: RidePart.ride));
      expect(OfflineRides.rideKey('/rides/abc/packing'),
          (rideId: 'abc', part: RidePart.packing));
      expect(OfflineRides.rideKey('/rides/abc/weather'),
          (rideId: 'abc', part: RidePart.weather));
      expect(OfflineRides.rideKey('/chat/ride/abc'),
          (rideId: 'abc', part: RidePart.chat));
      expect(OfflineRides.rideKey('/rides/my-rides'), isNull);
      expect(OfflineRides.rideKey('/rides/abc/medical-cards'), isNull);
      expect(OfflineRides.rideKey('/rides/abc/riders/u1/medical-card'), isNull);
      expect(OfflineRides.rideKey('/expenses/ride/abc'), isNull);
    });
  });

  group('the saved copy', () {
    test('only a kept ride is saved', () async {
      final rides = OfflineRides.instance;
      await rides.noteAnswer('/rides/ride-1/packing', _packing());
      expect(await rides.saved('/rides/ride-1/packing'), isNull);

      await rides.keep('ride-1', _ride('ride-1'));
      await rides.noteAnswer('/rides/ride-1/packing', _packing());
      await rides.noteAnswer('/rides/ride-2/packing', _packing());

      expect((await rides.saved('/rides/ride-1'))?.data['destination'], 'Coorg');
      expect(await rides.saved('/rides/ride-1/packing'), isNotNull);
      expect(await rides.saved('/rides/ride-2/packing'), isNull);
    });

    test('is still there after the app restarts', () async {
      await OfflineRides.instance.keep('ride-1', _ride('ride-1'));
      await OfflineRides.instance.noteAnswer('/rides/ride-1/packing', _packing());

      OfflineRides.instance.debugReset();

      expect(await OfflineRides.instance.isKept('ride-1'), isTrue);
      final saved = await OfflineRides.instance.saved('/rides/ride-1/packing');
      expect(saved?.data['items'], hasLength(1));
    });

    test('says what is saved and how big it is', () async {
      final rides = OfflineRides.instance;
      await rides.keep('ride-1', _ride('ride-1'));
      var summary = await rides.summary('ride-1');
      expect(summary?.complete, isFalse);

      await rides.noteAnswer('/rides/ride-1/packing', _packing());
      await rides.noteAnswer('/rides/ride-1/weather', {'status': 'ok'});
      await rides.noteAnswer('/users/me/medical-card', {'bloodGroup': 'O+'});
      summary = await rides.summary('ride-1');

      expect(summary?.complete, isTrue);
      expect(summary?.hasMedicalCard, isTrue);
      expect(summary!.bytes, greaterThan(100));
      expect(await rides.summary('ride-2'), isNull);
    });

    test('my medical card goes to the encrypted store, not a file', () async {
      await OfflineRides.instance.keep('ride-1', _ride('ride-1'));
      await OfflineRides.instance
          .noteAnswer('/users/me/medical-card', {'bloodGroup': 'O+'});

      expect(medical, contains('O+'));
      expect(storage.files.values.any((text) => text.contains('O+')), isFalse);
      final saved = await OfflineRides.instance.saved('/users/me/medical-card');
      expect(saved?.data['bloodGroup'], 'O+');
    });

    test('nothing personal is saved while no ride is kept', () async {
      await OfflineRides.instance.noteAnswer('/rides/my-rides', [_ride('r')]);
      await OfflineRides.instance
          .noteAnswer('/users/me/medical-card', {'bloodGroup': 'O+'});
      expect(storage.files, isEmpty);
      expect(medical, isNull);
    });

    test('forgetting a ride removes its file', () async {
      await OfflineRides.instance.keep('ride-1', _ride('ride-1'));
      expect(storage.files, hasLength(1));
      await OfflineRides.instance.forget('ride-1');
      expect(storage.files, isEmpty);
      expect(await OfflineRides.instance.saved('/rides/ride-1'), isNull);
    });

    test('a finished ride and the oldest over the limit are dropped', () async {
      final rides = OfflineRides.instance;
      final start = DateTime(2027, 1, 1);
      await rides.keep('done', _ride('done', status: 'completed'), now: start);
      for (var i = 0; i < OfflineRides.maxRides; i++) {
        await rides.keep('ride-$i', _ride('ride-$i'),
            now: start.add(Duration(minutes: i + 1)));
      }
      expect(await rides.isKept('done'), isFalse);
      expect(await rides.isKept('ride-0'), isTrue);

      await rides.keep('one-more', _ride('one-more'),
          now: start.add(const Duration(hours: 1)));
      expect(await rides.isKept('ride-0'), isFalse);
      expect(await rides.isKept('ride-1'), isTrue);
      expect(await rides.isKept('one-more'), isTrue);
    });

    test('signing out removes every saved ride and what waited', () async {
      await OfflineRides.instance.keep('ride-1', _ride('ride-1'));
      await OfflineRides.instance
          .noteAnswer('/users/me/medical-card', {'bloodGroup': 'O+'});
      await OfflineOutbox.instance
          .add(OutboxKind.chat, 'ride-1', {'content': 'hello'});

      await Session.clear();

      expect(storage.files, isEmpty);
      expect(medical, isNull);
      expect(await OfflineRides.instance.isKept('ride-1'), isFalse);
      expect(OfflineOutbox.instance.waiting.value, 0);
    });
  });

  group('through the server calls', () {
    test('a kept ride is answered from the phone with no signal', () async {
      server.answers['GET /rides/ride-1/packing'] = _packing;
      await OfflineRides.instance.keep('ride-1', _ride('ride-1'));
      final api = ApiService();

      final online = await api.ridePacking('ride-1');
      expect(online.items, hasLength(1));
      await pumpEventQueue();

      server.down = true;
      final offline = await api.client.get('/rides/ride-1/packing');

      expect(offline.data['items'], hasLength(1));
      expect(offline.extra[ApiService.savedAtKey], isA<DateTime>());
      expect(OfflineRides.instance.serving.value, OfflineReason.noSignal);
    });

    test('a server that does not answer is told apart from no signal', () async {
      server.answers['GET /rides/ride-1/packing'] = _packing;
      await OfflineRides.instance.keep('ride-1', _ride('ride-1'));
      await ApiService().ridePacking('ride-1');
      await pumpEventQueue();

      server.gateway = true;
      await ApiService().client.get('/rides/ride-1/packing');

      expect(OfflineRides.instance.serving.value, OfflineReason.unreachable);
    });

    test('the next answer from the server ends it', () async {
      server.answers['GET /rides/ride-1/packing'] = _packing;
      await OfflineRides.instance.keep('ride-1', _ride('ride-1'));
      await ApiService().ridePacking('ride-1');
      await pumpEventQueue();
      server.down = true;
      await ApiService().client.get('/rides/ride-1/packing');
      expect(OfflineRides.instance.serving.value, isNotNull);

      server.down = false;
      await ApiService().client.get('/rides/ride-1/packing');

      expect(OfflineRides.instance.serving.value, isNull);
    });

    test('the check for the server ends it and sends what waited', () async {
      server.answers['GET /rides/ride-1/packing'] = _packing;
      server.answers['GET /health'] = () => {'status': 'ok'};
      await OfflineRides.instance.keep('ride-1', _ride('ride-1'));
      await ApiService().ridePacking('ride-1');
      await pumpEventQueue();
      server.down = true;
      await ApiService().client.get('/rides/ride-1/packing');
      final sent = <String>[];
      OfflineOutbox.debugSender = (entry) async {
        sent.add('${entry.data['content']}');
        return OutboxSend.sent;
      };
      await OfflineOutbox.instance
          .add(OutboxKind.chat, 'ride-1', {'content': 'hello'});

      // Still down: nothing changes.
      await ApiService.askIfReachable();
      await pumpEventQueue();
      expect(OfflineRides.instance.serving.value, isNotNull);
      expect(sent, isEmpty);

      server.down = false;
      await ApiService.askIfReachable();
      await pumpEventQueue();
      expect(OfflineRides.instance.serving.value, isNull);
      expect(sent, ['hello']);
    });

    test('a ride that is not kept still fails with no signal', () async {
      server.down = true;
      await expectLater(
          ApiService().client.get('/rides/ride-9/packing'), throwsA(isA<DioException>()));
      expect(OfflineRides.instance.serving.value, isNull);
    });

    test('a refusal is never papered over with the saved copy', () async {
      server.answers['GET /rides/ride-1/packing'] = _packing;
      await OfflineRides.instance.keep('ride-1', _ride('ride-1'));
      await ApiService().ridePacking('ride-1');
      await pumpEventQueue();

      server.refusals['GET /rides/ride-1/packing'] = 403;
      await expectLater(
          ApiService().ridePacking('ride-1'), throwsA(isA<DioException>()));
    });

    test('Update now fetches every part and says whether it was fresh', () async {
      server.answers['GET /rides/ride-1'] = () => _ride('ride-1');
      server.answers['GET /rides/ride-1/packing'] = _packing;
      server.answers['GET /rides/ride-1/weather'] = () => {'status': 'ok'};
      server.answers['GET /rides/ride-1/hazards'] = () => [];
      server.answers['GET /chat/ride/ride-1'] = () => [];
      server.answers['GET /rides/my-rides'] = () => [_ride('ride-1')];
      server.answers['GET /users/me/medical-card'] = () => {'bloodGroup': 'O+'};
      await OfflineRides.instance.keep('ride-1', _ride('ride-1'));

      expect(await OfflineRideSaver.save('ride-1'), isTrue);
      await pumpEventQueue();

      final summary = await OfflineRides.instance.summary('ride-1');
      expect(summary?.complete, isTrue);
      expect(summary?.parts.keys, containsAll([RidePart.hazards, RidePart.chat]));
      expect(summary?.hasMedicalCard, isTrue);
      expect(await OfflineRides.instance.saved('/rides/my-rides'), isNotNull);

      // With no signal the phone's own copy answers, which is not an update.
      server.down = true;
      expect(await OfflineRideSaver.save('ride-1'), isFalse);
    });

    test('a ride far off is kept without fetching the rest', () async {
      final far = {..._ride('ride-1'), 'departureDate': '2027-03-01'};
      await OfflineRideSaver.opened('ride-1', far, now: DateTime(2027, 1, 1));
      await pumpEventQueue();
      expect(await OfflineRides.instance.isKept('ride-1'), isTrue);
      expect(server.calls, isEmpty);

      await OfflineRideSaver.opened('ride-1', _ride('ride-1', status: 'completed'));
      expect(await OfflineRides.instance.isKept('ride-1'), isFalse);
    });
  });

  group('what waits for a signal', () {
    test('goes out oldest first and reports what was sent', () async {
      final outbox = OfflineOutbox.instance;
      final sent = <String>[];
      OfflineOutbox.debugSender = (entry) async {
        sent.add('${entry.kind.name}:${entry.data.values.first}');
        return OutboxSend.sent;
      };
      await outbox.add(OutboxKind.chat, 'ride-1', {'content': 'one'});
      await outbox.add(OutboxKind.chat, 'ride-1', {'content': 'two'});
      await outbox.add(OutboxKind.hazard, 'ride-1', {'kind': 'pothole'});
      await outbox.add(OutboxKind.packingTick, 'ride-1', {'itemId': 'i', 'checked': true});
      expect(outbox.waiting.value, 4);

      final report = await outbox.flush();

      expect(sent, ['chat:one', 'chat:two', 'hazard:pothole', 'packingTick:i']);
      expect(report?.headline, 'Back online. 4 things sent.');
      expect(report?.lines,
          ['2 chat messages', '1 hazard report', '1 packing list tick']);
      expect(outbox.waiting.value, 0);
      expect(outbox.lastSent.value, same(report));
    });

    test('stops at the first that cannot go, and keeps the rest', () async {
      final outbox = OfflineOutbox.instance;
      var up = false;
      OfflineOutbox.debugSender =
          (entry) async => up ? OutboxSend.sent : OutboxSend.waiting;
      await outbox.add(OutboxKind.chat, 'ride-1', {'content': 'one'});
      await outbox.add(OutboxKind.chat, 'ride-1', {'content': 'two'});

      expect(await outbox.flush(), isNull);
      expect(outbox.waiting.value, 2);

      up = true;
      expect((await outbox.flush())?.total, 2);
    });

    test('drops what the server will not take, without calling it sent', () async {
      final outbox = OfflineOutbox.instance;
      OfflineOutbox.debugSender = (entry) async => OutboxSend.refused;
      await outbox.add(OutboxKind.chat, 'ride-1', {'content': 'one'});

      final report = await outbox.flush();

      expect(report?.total, 0);
      expect(report?.refused, 1);
      expect(outbox.waiting.value, 0);
      expect(outbox.lastSent.value, isNull);
    });

    test('is still waiting after the app restarts', () async {
      await OfflineOutbox.instance
          .add(OutboxKind.chat, 'ride-1', {'content': 'one'});
      OfflineOutbox.instance.debugReset();

      final waiting = await OfflineOutbox.instance.waitingFor('ride-1');
      expect(waiting.single.data['content'], 'one');
      expect(OfflineOutbox.instance.waiting.value, 1);
    });

    test('the same packing item ticked again sends only the last word', () async {
      final outbox = OfflineOutbox.instance;
      bool same(OutboxEntry e) => e.data['itemId'] == 'i';
      await outbox.add(OutboxKind.packingTick, 'ride-1',
          {'itemId': 'i', 'checked': true}, replaces: same);
      await outbox.add(OutboxKind.packingTick, 'ride-1',
          {'itemId': 'i', 'checked': false}, replaces: same);

      final waiting = await outbox.waitingFor('ride-1');
      expect(waiting.single.data['checked'], isFalse);
    });

    test('the next answer from the server sends what waited', () async {
      server.answers['GET /rides/ride-1/packing'] = _packing;
      server.answers['PUT /rides/ride-1/packing/item-1/check'] = _packing;
      await OfflineOutbox.instance.add(
          OutboxKind.packingTick, 'ride-1', {'itemId': 'item-1', 'checked': true});

      await ApiService().client.get('/rides/ride-1/packing');
      await pumpEventQueue();

      expect(server.calls, contains('PUT /rides/ride-1/packing/item-1/check'));
      expect(OfflineOutbox.instance.waiting.value, 0);
      expect(OfflineOutbox.instance.lastSent.value?.headline,
          'Back online. 1 thing sent.');
    });

    test('ride chat written with no signal is held only for a saved ride', () async {
      final outbox = OfflineOutbox.instance;
      final words = [
        {'content': 'Stopping for tea'}
      ];
      expect(await outbox.holdRideChat('ride-1', words), isFalse);
      expect(await outbox.holdRideChat(null, words), isFalse);

      await OfflineRides.instance.keep('ride-1', _ride('ride-1'));
      expect(await outbox.holdRideChat('ride-1', words), isTrue);
      expect((await outbox.waitingFor('ride-1')).single.data['content'],
          'Stopping for tea');
    });
  });

  group('a packing tick with no signal', () {
    test('changes the saved list and waits to be sent', () async {
      server.answers['GET /rides/ride-1/packing'] = _packing;
      await OfflineRides.instance.keep('ride-1', _ride('ride-1'));
      final source = PackingSource.api('ride-1');
      await source.load();
      await pumpEventQueue();

      server.down = true;
      final list = await source.check('item-1', true);

      expect(list.items.single.checked, isTrue);
      expect(list.items.single.checkedCount, 2);
      final waiting = await OfflineOutbox.instance.waitingFor('ride-1');
      expect(waiting.single.kind, OutboxKind.packingTick);
      expect(waiting.single.data, {'itemId': 'item-1', 'checked': true});
      // The list reads the same when opened again, still with no signal.
      expect((await source.load()).items.single.checked, isTrue);
    });

    test('fails as before on a ride that is not saved', () async {
      server.down = true;
      await expectLater(PackingSource.api('ride-9').check('item-1', true),
          throwsA(isA<DioException>()));
      expect(OfflineOutbox.instance.waiting.value, 0);
    });
  });

  group('a hazard report with no signal', () {
    test('is pinned where it was marked and waits to be sent', () async {
      await OfflineRides.instance.keep('ride-1', _ride('ride-1'));
      server.down = true;

      final out = await HazardApi.real.report(
          kind: HazardKind.values.first, lat: 12.5, lng: 75.7, rideId: 'ride-1');

      expect(out.hazard.id, startsWith(OfflineOutbox.waitingPrefix));
      expect(out.hazard.mine, isTrue);
      expect(out.hazard.lat, 12.5);
      final waiting = await OfflineOutbox.instance.waitingFor('ride-1');
      expect(waiting.single.kind, OutboxKind.hazard);
      expect(waiting.single.data['lat'], 12.5);
    });

    test('fails as before on a ride that is not saved', () async {
      server.down = true;
      await expectLater(
          HazardApi.real.report(
              kind: HazardKind.values.first, lat: 12.5, lng: 75.7, rideId: 'ride-9'),
          throwsA(isA<DioException>()));
    });
  });
}
