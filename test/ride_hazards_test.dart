import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/services/api_hazards.dart';
import 'package:flettra_mobile/src/services/ride_hazards.dart';
import 'package:flettra_mobile/src/utils/live_route.dart';
import 'package:flettra_mobile/src/utils/road_hazard.dart';
import 'package:flutter_test/flutter_test.dart';

import 'live_fakes.dart';

DioException _refused(int status, [String? message]) => DioException(
      requestOptions: RequestOptions(path: '/road-hazards'),
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: RequestOptions(path: '/road-hazards'),
        statusCode: status,
        data: {'message': message},
      ),
    );

final _offline = DioException(
  requestOptions: RequestOptions(path: '/road-hazards'),
  type: DioExceptionType.connectionError,
);

Map<String, dynamic> _event(String action, RoadHazard h, {String rideId = 'ride-1'}) =>
    action == 'cleared'
        ? {'rideId': rideId, 'action': action, 'id': h.id}
        : {'rideId': rideId, 'action': action, 'hazard': hazardJson(h)};

void main() {
  late DateTime now;
  late FakeHazards server;
  late RideHazards store;
  late int told;

  RoadHazard hazard(String id,
          {bool mine = false,
          int confirmations = 0,
          HazardVote? myVote,
          double lat = 12.30,
          Duration left = const Duration(hours: 24),
          Duration age = const Duration(minutes: 20)}) =>
      fakeHazard(
          id: id,
          mine: mine,
          confirmations: confirmations,
          myVote: myVote,
          lat: lat,
          now: now,
          left: left,
          age: age);

  setUp(() {
    now = DateTime(2026, 12, 20, 9, 30);
    server = FakeHazards();
    store = RideHazards(rideId: 'ride-1', api: server.api, clock: () => now);
    told = 0;
    store.addListener(() => told++);
  });

  group('reading', () {
    test("takes the ride's hazards from the server, oldest first", () async {
      server.list = [
        hazard('new', age: const Duration(minutes: 5)),
        hazard('old', age: const Duration(hours: 3)),
      ];
      expect(store.loaded, isFalse);
      await store.refresh();
      expect(store.loaded, isTrue);
      expect([for (final h in store.active) h.id], ['old', 'new']);
      expect(told, 1);
    });

    test('a map opening or the app coming back reads again, but not twice in a few seconds',
        () async {
      await store.refresh();
      expect(server.reads, 1);
      // Someone else reported one meanwhile; the map opens a moment later.
      server.list = [hazard('theirs')];
      now = now.add(const Duration(seconds: 5));
      await store.refreshIfStale();
      expect(server.reads, 1);
      now = now.add(RideHazards.minGap);
      await store.refreshIfStale();
      expect(server.reads, 2);
      expect([for (final h in store.active) h.id], ['theirs']);
      // The same report once, however often it is read.
      now = now.add(RideHazards.minGap);
      await store.refreshIfStale();
      expect(server.reads, 3);
      expect(store.active, hasLength(1));
      // The first read of all always goes.
      final fresh = RideHazards(rideId: 'ride-1', api: server.api, clock: () => now);
      await fresh.refreshIfStale();
      expect(server.reads, 4);
    });

    test('calls made while one is on its way share it', () async {
      await Future.wait([store.refresh(), store.refresh(), store.refresh()]);
      expect(server.reads, 1);
      await store.refresh();
      expect(server.reads, 2);
    });

    test('a later read replaces what was there', () async {
      server.list = [hazard('a'), hazard('b')];
      await store.refresh();
      server.list = [hazard('b', confirmations: 4)];
      await store.refresh();
      expect([for (final h in store.active) h.id], ['b']);
      expect(store.byId('b')!.confirmations, 4);
      expect(store.byId('a'), isNull);
    });

    test('offline keeps what is known and never throws', () async {
      server.list = [hazard('a')];
      await store.refresh();
      server.failNext = _offline;
      await store.refresh();
      expect([for (final h in store.active) h.id], ['a']);
      expect(store.refused, isFalse);
    });

    test('not being on the ride ends the reading for good', () async {
      server.failNext = _refused(403, 'You are not a member of this ride');
      await store.refresh();
      expect(store.refused, isTrue);
      expect(store.active, isEmpty);
      await store.refresh();
      expect(server.reads, 1);
    });

    test('a report that ran out leaves on its own', () async {
      server.list = [hazard('short', left: const Duration(hours: 2)), hazard('long')];
      await store.refresh();
      expect(store.active, hasLength(2));
      now = now.add(const Duration(hours: 2, minutes: 1));
      expect([for (final h in store.active) h.id], ['long']);
      expect(store.byId('short'), isNull);
    });

    test('reads again when the room spoke while the list was on its way', () async {
      final gate = Completer<void>();
      var reads = 0;
      final slow = RideHazards(
        rideId: 'ride-1',
        clock: () => now,
        api: HazardApi(
          along: (_) async {
            reads++;
            if (reads == 1) {
              await gate.future;
              return [hazard('stale')]; // read before 'stale' was cleared
            }
            return <RoadHazard>[];
          },
          report: server.api.report,
          confirm: server.api.confirm,
          clear: server.api.clear,
          remove: server.api.remove,
        ),
      );
      slow.receive(_event('created', hazard('stale')));
      final reading = slow.refresh();
      slow.receive(_event('cleared', hazard('stale')));
      gate.complete();
      await reading;
      expect(reads, 2);
      expect(slow.active, isEmpty);
    });
  });

  group('from the live room', () {
    test('a new report appears, and a changed one is replaced', () {
      store.receive(_event('created', hazard('a')));
      expect([for (final h in store.active) h.id], ['a']);
      store.receive(_event('updated', hazard('a', confirmations: 2)));
      expect(store.byId('a')!.confirmations, 2);
      expect(told, 2);
    });

    test('a cleared one goes', () {
      store.receive(_event('created', hazard('a')));
      store.receive(_event('cleared', hazard('a')));
      expect(store.active, isEmpty);
      expect(told, 2);
    });

    test('the same event twice tells no one twice', () {
      store.receive(_event('created', hazard('a')));
      store.receive(_event('created', hazard('a')));
      store.receive(_event('cleared', hazard('a')));
      store.receive(_event('cleared', hazard('a')));
      expect(told, 2);
    });

    test("another ride's events, and anything malformed, are ignored", () {
      store.receive(_event('created', hazard('a'), rideId: 'ride-2'));
      store.receive('roadHazard');
      store.receive(null);
      store.receive({'rideId': 'ride-1', 'action': 'created'});
      store.receive({'rideId': 'ride-1', 'action': 'created', 'hazard': {'id': 'x'}});
      store.receive({'rideId': 'ride-1', 'action': 'exploded', 'id': 'a'});
      store.receive({'rideId': 'ride-1', 'action': 'cleared'});
      expect(store.active, isEmpty);
      expect(told, 0);
    });
  });

  group('reporting', () {
    test('sends the report from this ride and puts it on the map', () async {
      final out = await store.report(
          kind: HazardKind.landslide, lat: 12.31, lng: 76.61, note: 'One lane open');
      expect(out.merged, isFalse);
      expect(server.reports.single.rideId, 'ride-1');
      expect(server.reports.single.note, 'One lane open');
      expect(store.byId(out.hazard.id)!.mine, isTrue);
    });

    test('one already on the map comes back as that report, confirmed', () async {
      server.mergeNext = true;
      final out =
          await store.report(kind: HazardKind.landslide, lat: 12.31, lng: 76.61);
      expect(out.merged, isTrue);
      expect(store.byId(out.hazard.id)!.myVote, HazardVote.confirm);
    });

    test("passes on the server's refusal and adds nothing", () async {
      server.failNext = _refused(429, 'Try again a little later.');
      await expectLater(
          store.report(kind: HazardKind.landslide, lat: 12.31, lng: 76.61),
          throwsA(isA<DioException>()));
      expect(store.active, isEmpty);
    });
  });

  group('still there and cleared', () {
    setUp(() async {
      server.list = [hazard('a', confirmations: 1)];
      await store.refresh();
      told = 0;
    });

    test('the card changes at once, before the server answers', () async {
      final voting = store.vote('a', HazardVote.confirm);
      expect(store.byId('a')!.myVote, HazardVote.confirm);
      expect(store.byId('a')!.confirmations, 2);
      expect(store.busy('a'), isTrue);
      expect(told, 1);
      final out = await voting;
      expect(out.result, HazardResult.done);
      expect(store.busy('a'), isFalse);
      expect(server.confirms, ['a']);
    });

    test('goes back as it was when the server cannot be reached', () async {
      server.failNext = _offline;
      final out = await store.vote('a', HazardVote.clear);
      expect(out.result, HazardResult.failed);
      expect(out.message, "Couldn't save that. Check your connection and try again.");
      expect(store.byId('a')!.myVote, isNull);
      expect(store.byId('a')!.confirmations, 1);
    });

    test("says the server's reason when it has one", () async {
      server.failNext = _refused(400, 'Not this time');
      final out = await store.vote('a', HazardVote.confirm);
      expect(out.message, 'Not this time');
    });

    test('"Cleared" that tips it takes the report off the map', () async {
      server.clearTips = true;
      final out = await store.vote('a', HazardVote.clear);
      expect(out.result, HazardResult.cleared);
      expect(out.message, 'Cleared. Thanks for checking.');
      expect(store.byId('a'), isNull);
    });

    test('"Cleared" that does not tip it leaves it up, marked as mine', () async {
      final out = await store.vote('a', HazardVote.clear);
      expect(out.result, HazardResult.done);
      expect(store.byId('a')!.myVote, HazardVote.clear);
    });

    test('a report that was already gone is taken off, with a word', () async {
      server.failNext = _refused(410, 'This report is no longer on the map');
      final out = await store.vote('a', HazardVote.confirm);
      expect(out.result, HazardResult.gone);
      expect(out.message, 'This report is no longer on the map');
      expect(store.byId('a'), isNull);
      expect((await store.vote('a', HazardVote.confirm)).result, HazardResult.gone);
    });

    test('the same answer again asks the server nothing', () async {
      await store.vote('a', HazardVote.confirm);
      await store.vote('a', HazardVote.confirm);
      expect(server.confirms, ['a']);
    });

    test('a second tap waits for the first to be answered', () async {
      final first = store.vote('a', HazardVote.confirm);
      final second = await store.vote('a', HazardVote.clear);
      expect(second.result, HazardResult.failed);
      expect(second.message, isNull);
      await first;
      expect(server.clears, isEmpty);
      expect(store.byId('a')!.myVote, HazardVote.confirm);
    });

    test("the room's word does not undo a tap that is on its way", () async {
      final voting = store.vote('a', HazardVote.confirm);
      // The count others see, sent before the server had my answer.
      store.receive(_event('updated', hazard('a', confirmations: 1)));
      expect(store.byId('a')!.myVote, HazardVote.confirm);
      await voting;
      expect(store.byId('a')!.myVote, HazardVote.confirm);
    });

    test('my own report takes no answer from me', () async {
      server.list = [hazard('mine', mine: true)];
      await store.refresh();
      final out = await store.vote('mine', HazardVote.clear);
      expect(out.result, HazardResult.failed);
      expect(server.clears, isEmpty);
    });
  });

  group('remove report', () {
    setUp(() async {
      server.list = [hazard('mine', mine: true), hazard('theirs')];
      await store.refresh();
    });

    test('takes my report off at once and tells the server', () async {
      final removing = store.remove('mine');
      expect(store.byId('mine'), isNull);
      final out = await removing;
      expect(out.result, HazardResult.cleared);
      expect(out.message, 'Report removed');
      expect(server.removals, ['mine']);
    });

    test('puts it back when the server cannot be reached', () async {
      server.failNext = _offline;
      final out = await store.remove('mine');
      expect(out.result, HazardResult.failed);
      expect(out.message, "Couldn't remove it. Check your connection and try again.");
      expect(store.byId('mine'), isNotNull);
    });

    test("is not for someone else's report", () async {
      final out = await store.remove('theirs');
      expect(out.result, HazardResult.failed);
      expect(store.byId('theirs'), isNotNull);
      expect(server.removals, isEmpty);
    });
  });

  group('the heads-up', () {
    const start = (lat: 12.30, lng: 76.60);
    final road = RouteLine.of([start, (lat: 13.30, lng: 76.60)])!;
    double north(double km) => start.lat + km / 111.2;

    setUp(() async {
      server.list = [
        hazard('near', lat: north(22)),
        hazard('further', lat: north(24)),
      ];
      await store.refresh();
    });

    test('is the nearest hazard ahead', () {
      final ahead = store.ahead(me: (lat: north(20), lng: 76.60), line: road)!;
      expect(ahead.hazard.id, 'near');
      expect(hazardHeadsUp(ahead), 'Landslide 2 km ahead');
    });

    test('closed for one report stays closed for it, and the next one shows', () {
      store.dismiss('near');
      expect(store.dismissed('near'), isTrue);
      final ahead = store.ahead(me: (lat: north(20), lng: 76.60), line: road)!;
      expect(ahead.hazard.id, 'further');
      store.dismiss('further');
      expect(store.ahead(me: (lat: north(20), lng: 76.60), line: road), isNull);
    });

    test('is nothing without a position', () {
      expect(store.ahead(me: null, line: road), isNull);
    });
  });

  test('says nothing more once it is disposed', () async {
    final voting = () async {
      server.list = [hazard('a')];
      await store.refresh();
      return store.vote('a', HazardVote.confirm);
    }();
    await pumpEventQueue(times: 1);
    store.dispose();
    await voting;
    store.receive(_event('created', hazard('b')));
  });
}
