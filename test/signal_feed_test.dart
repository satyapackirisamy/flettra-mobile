import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/services/api_signals.dart';
import 'package:flettra_mobile/src/services/signal_feed.dart';
import 'package:flettra_mobile/src/utils/signal_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'signal_fakes.dart';

/// The feed runs on timers, so each test runs on the test clock: a pump of
/// three seconds is three seconds for the feed too.
void main() {
  late FakeSignals server;
  late List<RideSignal> fresh;
  final feeds = <RideSignalFeed>[];

  RideSignalFeed feedFor(WidgetTester tester,
      {({double lat, double lng})? Function()? position}) {
    DateTime now() => tester.binding.clock.now();
    server = FakeSignals(clock: now);
    fresh = [];
    final feed = RideSignalFeed(
      rideId: 'ride-1',
      api: server.api,
      clock: now,
      position: position,
      onFresh: fresh.add,
    );
    feeds.add(feed);
    return feed;
  }

  /// A feed test: its feeds are closed before it ends, so no timer of
  /// theirs outlives it.
  void feedTest(String description, Future<void> Function(WidgetTester) body) =>
      testWidgets(description, (tester) async {
        feeds.clear();
        try {
          await body(tester);
        } finally {
          for (final f in feeds) {
            // One still inside its "Undo" moment would send as it closes.
            f
              ..undo()
              ..dispose();
          }
          feeds.clear();
        }
      });

  group('sending', () {
    feedTest('a tap waits three seconds, then goes', (tester) async {
      final feed = feedFor(tester);
      feed.queue(SignalKind.fuelStop);
      expect(feed.out, SignalOut.waiting);
      expect(feed.outKind, SignalKind.fuelStop);

      await tester.pump(const Duration(milliseconds: 2900));
      expect(server.sent, isEmpty);

      await tester.pump(const Duration(milliseconds: 200));
      expect(server.sent.single.kind, SignalKind.fuelStop);
      expect(feed.out, SignalOut.sent);
      expect(feed.sent!.kind, SignalKind.fuelStop);
      expect(feed.lastMine!.id, feed.sent!.id);
    });

    feedTest('Undo inside the three seconds sends nothing, ever', (tester) async {
      final feed = feedFor(tester);
      feed.queue(SignalKind.regroup);
      await tester.pump(const Duration(seconds: 2));
      feed.undo();
      expect(feed.out, SignalOut.idle);
      expect(feed.outKind, isNull);

      await tester.pump(const Duration(seconds: 30));
      expect(server.sent, isEmpty);
      expect(feed.lastMine, isNull);
    });

    feedTest('Undo after it has gone changes nothing', (tester) async {
      final feed = feedFor(tester);
      feed.queue(SignalKind.regroup);
      await tester.pump(const Duration(seconds: 4));
      feed.undo();
      expect(feed.out, SignalOut.sent);
      expect(server.sent, hasLength(1));
    });

    feedTest('a second tap while one is waiting is ignored', (tester) async {
      final feed = feedFor(tester);
      feed.queue(SignalKind.regroup);
      feed.queue(SignalKind.needHelp);
      await tester.pump(const Duration(seconds: 4));
      expect([for (final s in server.sent) s.kind], [SignalKind.regroup]);
    });

    feedTest('it carries where I am, when that is known', (tester) async {
      final feed = feedFor(tester, position: () => (lat: 10.0889, lng: 77.0595));
      feed.queue(SignalKind.fuelStop);
      await tester.pump(const Duration(seconds: 4));
      expect(server.sent.single.lat, 10.0889);
      expect(server.sent.single.lng, 77.0595);

      final blind = feedFor(tester, position: () => null);
      blind.queue(SignalKind.fuelStop);
      await tester.pump(const Duration(seconds: 4));
      expect(server.sent.single.lat, isNull);
    });

    feedTest('the next one is held until the server will take it',
        (tester) async {
      final feed = feedFor(tester);
      feed.queue(SignalKind.fuelStop);
      await tester.pump(const Duration(seconds: 3));
      expect(server.sent, hasLength(1));

      // Two seconds later: three seconds of Undo would land inside the
      // server's ten, so it waits the ten out.
      await tester.pump(const Duration(seconds: 2));
      feed.another();
      feed.queue(SignalKind.regroup);
      await tester.pump(const Duration(seconds: 7));
      expect(server.sent, hasLength(1));
      expect(feed.out, SignalOut.waiting);
      await tester.pump(const Duration(seconds: 2));
      expect([for (final s in server.sent) s.kind],
          [SignalKind.fuelStop, SignalKind.regroup]);
    });

    feedTest("the server's refusal is shown in its own words", (tester) async {
      final feed = feedFor(tester);
      final request = RequestOptions(path: '/rides/ride-1/signals');
      server.sendError = DioException(
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: 400,
          data: {'message': 'Signals work only while the ride is on the road'},
        ),
      );
      feed.queue(SignalKind.fuelStop);
      await tester.pump(const Duration(seconds: 4));
      expect(feed.out, SignalOut.failed);
      expect(feed.outError, 'Signals work only while the ride is on the road');
      expect(feed.sent, isNull);

      // Trying again works.
      feed.queue(SignalKind.fuelStop);
      await tester.pump(const Duration(seconds: 4));
      expect(feed.out, SignalOut.sent);
    });

    feedTest('offline, it says it was not sent', (tester) async {
      final feed = feedFor(tester);
      server.sendError = DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionError);
      feed.queue(SignalKind.fuelStop);
      await tester.pump(const Duration(seconds: 4));
      expect(feed.out, SignalOut.failed);
      expect(feed.outError, 'Not sent. Check your connection and try again.');
    });

    feedTest('closing the map inside the three seconds sends it: the rider tapped it',
        (tester) async {
      DateTime now() => tester.binding.clock.now();
      server = FakeSignals(clock: now);
      final feed = RideSignalFeed(rideId: 'ride-1', api: server.api, clock: now);
      feed.queue(SignalKind.needHelp);
      await tester.pump(const Duration(seconds: 1));
      feed.dispose();
      await tester.pump();
      expect(server.sent.single.kind, SignalKind.needHelp);
      // And only once.
      await tester.pump(const Duration(seconds: 10));
      expect(server.sent, hasLength(1));
    });

    feedTest('closing the map after Undo sends nothing', (tester) async {
      DateTime now() => tester.binding.clock.now();
      server = FakeSignals(clock: now);
      final feed = RideSignalFeed(rideId: 'ride-1', api: server.api, clock: now);
      feed.queue(SignalKind.needHelp);
      feed.undo();
      feed.dispose();
      await tester.pump(const Duration(seconds: 10));
      expect(server.sent, isEmpty);
    });
  });

  group('who has it', () {
    feedTest('each "Got it" from the live room is added, once', (tester) async {
      final feed = feedFor(tester);
      feed.queue(SignalKind.fuelStop);
      await tester.pump(const Duration(seconds: 4));
      final id = feed.sent!.id;
      expect(signalAckLine(feed.sent!), 'Waiting for 3 riders');

      feed.receiveAck(ackJson(id, 'u-2', 'Priya'));
      feed.receiveAck(ackJson(id, 'u-3', 'Karthik'));
      feed.receiveAck(ackJson(id, 'u-2', 'Priya'));
      expect(signalAckLine(feed.sent!), 'Priya, Karthik · 1 not yet');

      feed.receiveAck(ackJson(id, 'u-4', 'Meera'));
      expect(signalAckLine(feed.sent!), 'Priya, Karthik, Meera · everyone has it');
    });

    feedTest('an answer for a signal this map never saw is ignored',
        (tester) async {
      final feed = feedFor(tester);
      feed.receiveAck(ackJson('unknown', 'u-2', 'Priya'));
      feed.receiveAck('nonsense');
      expect(feed.lastMine, isNull);
    });

    feedTest('reading the list again brings answers missed while away',
        (tester) async {
      final feed = feedFor(tester);
      feed.queue(SignalKind.fuelStop);
      await tester.pump(const Duration(seconds: 4));
      final mine = feed.sent!;
      server.recent = [
        mine.copyWith(acks: [
          SignalAck(userId: 'u-2', name: 'Priya', at: tester.binding.clock.now()),
        ]),
      ];
      await feed.refresh();
      expect(signalAckLine(feed.sent!), 'Priya · 2 not yet');
    });
  });

  group('the banner', () {
    feedTest('shows a signal from someone else, and it is said once',
        (tester) async {
      final feed = feedFor(tester);
      expect(feed.banner, isNull);
      final s = fakeSignal(at: tester.binding.clock.now());
      feed.receive(signalJson(s));
      expect(feed.banner!.title, 'Arjun: Fuel stop');
      expect([for (final f in fresh) f.id], ['s-1']);

      // Heard of again: still one banner, not said again.
      feed.receive(signalJson(s));
      expect([for (final f in fresh) f.id], ['s-1']);
    });

    feedTest('a newer signal takes its place', (tester) async {
      final feed = feedFor(tester);
      feed.receive(signalJson(fakeSignal(at: tester.binding.clock.now())));
      await tester.pump(const Duration(seconds: 5));
      feed.receive(signalJson(fakeSignal(
          id: 's-2',
          kind: SignalKind.regroup,
          senderId: 'u-2',
          senderName: 'Priya',
          at: tester.binding.clock.now())));
      expect(feed.banner!.title, 'Priya: Regroup');
      expect([for (final f in fresh) f.id], ['s-1', 's-2']);
    });

    feedTest('goes after "Got it", and the server is told', (tester) async {
      final feed = feedFor(tester);
      feed.receive(signalJson(fakeSignal(at: tester.binding.clock.now())));
      var told = 0;
      feed.addListener(() => told++);
      final done = feed.gotIt('s-1');
      // At once, before the server answers.
      expect(feed.banner, isNull);
      expect(told, greaterThan(0));
      await done;
      expect(server.acked, ['s-1']);
      // Tapped twice: told once.
      await feed.gotIt('s-1');
      expect(server.acked, ['s-1']);
    });

    feedTest('after "Got it" on the newest, an older one does not come back',
        (tester) async {
      final feed = feedFor(tester);
      feed.receive(signalJson(fakeSignal(at: tester.binding.clock.now())));
      await tester.pump(const Duration(seconds: 5));
      feed.receive(signalJson(fakeSignal(id: 's-2', at: tester.binding.clock.now())));
      await feed.gotIt('s-2');
      expect(feed.banner, isNull);
      await tester.pump(const Duration(seconds: 30));
      expect(feed.banner, isNull);
    });

    feedTest('goes by itself after a minute, and tells the map', (tester) async {
      final feed = feedFor(tester);
      feed.receive(signalJson(fakeSignal(at: tester.binding.clock.now())));
      var told = 0;
      feed.addListener(() => told++);
      await tester.pump(const Duration(seconds: 59));
      expect(feed.banner, isNotNull);
      expect(told, 0);
      await tester.pump(const Duration(seconds: 2));
      expect(feed.banner, isNull);
      expect(told, 1);
    });

    feedTest('is not shown for my own signal, or one I answered elsewhere',
        (tester) async {
      final feed = feedFor(tester);
      feed.receive(signalJson(
          fakeSignal(id: 'mine', mine: true, at: tester.binding.clock.now())));
      feed.receive(signalJson(
          fakeSignal(id: 'done', acked: true, at: tester.binding.clock.now())));
      expect(feed.banner, isNull);
      expect(fresh, isEmpty);
      expect(feed.lastMine!.id, 'mine');
    });

    feedTest('goes when I answer it on my other phone', (tester) async {
      final feed = feedFor(tester);
      feed.receive(signalJson(fakeSignal(at: tester.binding.clock.now())));
      feed.receiveAck(ackJson('s-1', 'me-1', 'Me'));
      expect(feed.banner, isNull);
    });

    feedTest('a signal for another ride, or of an unknown kind, is ignored',
        (tester) async {
      final feed = feedFor(tester);
      feed.receive({...signalJson(fakeSignal()), 'rideId': 'ride-9'});
      feed.receive({...signalJson(fakeSignal()), 'kind': 'horn'});
      feed.receive(null);
      expect(feed.banner, isNull);
      expect(fresh, isEmpty);
    });
  });

  group('opening the map late', () {
    feedTest('a signal a few minutes old still gets a banner, but is not read aloud',
        (tester) async {
      final feed = feedFor(tester);
      final now = tester.binding.clock.now();
      server.recent = [fakeSignal(at: now.subtract(const Duration(minutes: 3)))];
      await feed.refresh();
      expect(server.reads, 1);
      expect(feed.banner!.id, 's-1');
      expect(fresh, isEmpty);
      // For a minute from now.
      await tester.pump(const Duration(seconds: 61));
      expect(feed.banner, isNull);
    });

    feedTest('one sent seconds ago is read aloud too', (tester) async {
      final feed = feedFor(tester);
      final now = tester.binding.clock.now();
      server.recent = [fakeSignal(at: now.subtract(const Duration(seconds: 20)))];
      await feed.refresh();
      expect([for (final f in fresh) f.id], ['s-1']);
    });

    feedTest('an old one gets no banner', (tester) async {
      final feed = feedFor(tester);
      final now = tester.binding.clock.now();
      server.recent = [fakeSignal(at: now.subtract(const Duration(minutes: 25)))];
      await feed.refresh();
      expect(feed.banner, isNull);
      expect(fresh, isEmpty);
    });

    feedTest('reading the list again does not bring a banner back',
        (tester) async {
      final feed = feedFor(tester);
      final now = tester.binding.clock.now();
      server.recent = [fakeSignal(at: now)];
      await feed.refresh();
      await tester.pump(const Duration(seconds: 61));
      expect(feed.banner, isNull);
      await feed.refresh();
      expect(feed.banner, isNull);
      expect(fresh, hasLength(1));
    });

    feedTest('my last signal is there for ten minutes', (tester) async {
      final feed = feedFor(tester);
      final now = tester.binding.clock.now();
      server.recent = [
        fakeSignal(id: 'old', mine: true, at: now.subtract(const Duration(minutes: 12))),
        fakeSignal(id: 'new', mine: true, at: now.subtract(const Duration(minutes: 2))),
      ];
      await feed.refresh();
      expect(feed.lastMine!.id, 'new');
      await tester.pump(const Duration(minutes: 9));
      expect(feed.lastMine, isNull);
    });

    feedTest('offline, it keeps what it has', (tester) async {
      DateTime now() => tester.binding.clock.now();
      final feed = RideSignalFeed(
        rideId: 'ride-1',
        clock: now,
        api: SignalApi(
          recent: (_) async => throw DioException(
              requestOptions: RequestOptions(path: '/x'),
              type: DioExceptionType.connectionError),
          send: (_, __, {lat, lng}) async => throw StateError('not here'),
          ack: (_, __) async => throw StateError('not here'),
        ),
      );
      feeds.add(feed);
      feed.receive(signalJson(fakeSignal(at: now())));
      await feed.refresh();
      expect(feed.banner, isNotNull);
    });
  });
}
