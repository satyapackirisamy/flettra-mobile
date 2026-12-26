import 'dart:async';

import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/services/rides_changed.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'live_fakes.dart';

void main() {
  late FakeLocation location;
  late List<FakeChannel> channels;
  late List<Map<String, dynamic>> myRides;
  late LiveRideSession session;

  setUp(() {
    location = FakeLocation();
    channels = [];
    myRides = [fakeRide()];
    session = fakeSession(location: location, channels: channels, rides: () => myRides);
  });

  tearDown(() => session.stop());

  Future<void> settle() => pumpEventQueue();

  group('a car trip', () {
    Map<String, dynamic> carRide({int cars = 2}) => fakeRide(
        extra: {'transportMode': 'car', 'carCount': cars, 'peopleCount': 4});

    test('joins the room for hazards and status, and never reads location',
        () async {
      myRides = [carRide()];
      await session.start();
      await settle();
      expect(session.rideId, 'ride-1');
      expect(session.sharesPositions, isFalse);
      expect(session.sharing, LiveSharing.notUsed);
      expect(channels.single.sentOf('joinRideLive'), ['ride-1']);
      expect(location.watches, 0);
      expect(location.listening, isFalse);
      expect(location.requests, 0);

      // Opening the full map asks for nothing either.
      session.hold(carRide());
      await session.askFromMap();
      await settle();
      expect(location.requests, 0);
      expect(location.watches, 0);
      expect(await session.turnOnLocation(), isFalse);
      await session.setSharing(true);
      await settle();
      expect(location.watches, 0);
      expect(channels.single.sentOf('updateMemberLocation'), isEmpty);
      expect(session.sharing, LiveSharing.notUsed);
    });

    test("shows nobody's position, even one an older app still sends",
        () async {
      myRides = [carRide()];
      await session.start();
      await settle();
      channels.single.receive('memberLocations', [
        {
          'userId': 'host-1',
          'lat': 12.9,
          'lng': 77.6,
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        },
      ]);
      await settle();
      expect(session.members, isEmpty);
    });

    test('a bike ride on the same phone shares as it always has', () async {
      myRides = [
        fakeRide(extra: {'transportMode': 'bike'}),
      ];
      await session.start();
      await settle();
      expect(session.sharesPositions, isTrue);
      expect(session.sharing, LiveSharing.on);
      expect(location.listening, isTrue);
    });
  });

  group('starting and stopping', () {
    test('runs for the ongoing ride I am on: joins its room and shares', () async {
      await session.start();
      await settle();
      expect(session.rideId, 'ride-1');
      expect(channels, hasLength(1));
      // The live room only: the chat room would silence chat pushes.
      expect(channels.single.sentOf('joinRideLive'), ['ride-1']);
      expect(channels.single.sentOf('joinRide'), isEmpty);
      expect(channels.single.sentOf('getMemberLocations'), ['ride-1']);
      expect(session.sharing, LiveSharing.on);
      expect(location.listening, isTrue);

      location.fixes.add((lat: 12.9, lng: 77.6));
      await settle();
      expect(channels.single.sentOf('updateMemberLocation'), [
        {'rideId': 'ride-1', 'lat': 12.9, 'lng': 77.6},
      ]);
      expect(session.myPosition, (lat: 12.9, lng: 77.6));
    });

    test('a ride I left never runs it, though it is still in my rides',
        () async {
      myRides = [
        {...fakeRide(), 'youLeft': true},
      ];
      await session.start();
      await settle();
      expect(session.rideId, isNull);
      expect(channels, isEmpty);
      expect(location.listening, isFalse);
    });

    test('leaving the ride I am sharing on stops it, GPS and room', () async {
      await session.start();
      await settle();
      expect(session.rideId, 'ride-1');

      // What the ride page does once the server has taken me off.
      session.considerRide(fakeRide(), member: false);
      await settle();
      expect(session.rideId, isNull);
      expect(location.listening, isFalse);

      // The list still has it, now marked as left: it stays off.
      myRides = [
        {...fakeRide(), 'youLeft': true},
      ];
      await session.refresh();
      await settle();
      expect(session.rideId, isNull);
      expect(location.listening, isFalse);
    });

    test('stays idle with no moving ride, and with a paused or scheduled one',
        () async {
      myRides = [
        fakeRide(id: 'a', status: 'paused'),
        fakeRide(id: 'b', status: 'scheduled'),
      ];
      await session.start();
      await settle();
      expect(session.active, isFalse);
      expect(channels, isEmpty);
      expect(location.watches, 0);
    });

    test('with several ongoing rides, the one started last', () async {
      myRides = [
        fakeRide(id: 'old', startedAt: '2026-12-10T04:00:00Z'),
        fakeRide(id: 'new', startedAt: '2026-12-11T06:00:00Z'),
        fakeRide(id: 'mid', startedAt: '2026-12-11T01:00:00Z'),
      ];
      await session.start();
      await settle();
      expect(session.rideId, 'new');
    });

    test('a ride page seeing the ride paused stops it, GPS and room', () async {
      await session.start();
      await settle();
      expect(location.listening, isTrue);

      session.considerRide(fakeRide(status: 'paused'), member: true);
      await settle();
      expect(session.active, isFalse);
      expect(channels.single.closed, isTrue);
      expect(location.listening, isFalse);
    });

    test('completed or cancelled rides stop it too', () async {
      for (final status in ['completed', 'cancelled']) {
        session.considerRide(fakeRide(), member: true);
        await session.start();
        await settle();
        expect(session.active, isTrue);
        session.considerRide(fakeRide(status: status), member: true);
        await settle();
        expect(session.active, isFalse, reason: status);
        session.stop();
      }
    });

    test('a ride page for a ride I am not on starts nothing', () async {
      myRides = [];
      await session.start();
      session.considerRide(fakeRide(id: 'x'), member: false);
      await settle();
      expect(session.active, isFalse);
    });

    test('sign-out stops everything', () async {
      await session.start();
      await settle();
      session.stop();
      await settle();
      expect(session.active, isFalse);
      expect(session.myId, isNull);
      expect(channels.single.closed, isTrue);
      expect(location.listening, isFalse);
    });

    test('in the background the GPS stops; back in front it comes back', () async {
      await session.start();
      await settle();
      expect(location.listening, isTrue);

      session.didChangeAppLifecycleState(AppLifecycleState.paused);
      await settle();
      expect(location.listening, isFalse);
      expect(session.foreground, isFalse);

      // The notification shade passing over is not leaving.
      session.didChangeAppLifecycleState(AppLifecycleState.inactive);
      expect(session.foreground, isFalse);

      session.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await settle();
      expect(location.listening, isTrue);
    });

    test('the full map holds an ongoing ride I am on until it closes', () async {
      myRides = [];
      await session.start();
      expect(session.hold(fakeRide(), myId: 'me-1'), isTrue);
      await settle();
      expect(session.rideId, 'ride-1');
      expect(location.listening, isTrue);
      session.release('ride-1');
      await settle();
      expect(session.active, isFalse);
      expect(location.listening, isFalse);
    });

    test('a status heard beats a stale ride handed to hold', () async {
      await session.start();
      await settle();
      myRides = [fakeRide(status: 'paused')];
      channels.single.receive('rideStatus', {'rideId': 'ride-1', 'status': 'paused'});
      await settle();
      expect(session.active, isFalse);
      // The ride page's old copy still says ongoing.
      expect(session.canHold(fakeRide(), myId: 'me-1'), isFalse);
      expect(session.hold(fakeRide(), myId: 'me-1'), isFalse);
      await settle();
      expect(session.active, isFalse);
      expect(location.listening, isFalse);

      // Resumed: the same stale-or-not copy may be held again.
      myRides = [fakeRide()];
      session.noteStatus('ride-1', 'ongoing');
      expect(session.hold(fakeRide(), myId: 'me-1'), isTrue);
    });

    test('the whole ride is read when my rides list leaves the route out',
        () async {
      final s = fakeSession(
        location: location,
        channels: channels,
        rides: () => myRides,
        loadRide: (id) async =>
            fakeRide(extra: {'routePolyline': '_p~iF~ps|U_ulLnnqC_mqNvxq`@'}),
      );
      await s.start();
      await settle();
      expect(s.route, isNotNull);
      expect(s.routePreview(), isNotEmpty);
      s.stop();
    });

    group('the route is kept when my rides list leaves it out', () {
      const poly = '_p~iF~ps|U_ulLnnqC_mqNvxq`@';
      late LiveRideSession s;
      var notified = 0;

      setUp(() async {
        notified = 0;
        s = fakeSession(
          location: location,
          channels: channels,
          rides: () => myRides,
          loadRide: (id) async =>
              id == 'ride-1' ? fakeRide(extra: {'routePolyline': poly}) : null,
        )..addListener(() => notified++);
        await s.start();
        await settle();
        expect(s.routePreview(), isNotEmpty);
      });

      tearDown(() => s.stop());

      void kept() {
        expect(s.rideId, 'ride-1');
        expect(s.route, isNotNull);
        expect(s.routePreview(), isNotEmpty);
        expect(s.ride?['routePolyline'], poly);
      }

      test('after a plain refresh', () async {
        await s.refresh();
        await settle();
        kept();
      });

      test('after a status heard', () async {
        s.noteStatus('ride-1', 'ongoing');
        await settle();
        kept();
      });

      test('after the full map holds it, the list is read, and it lets go',
          () async {
        expect(s.hold(fakeRide(extra: {'routePolyline': poly}), myId: 'me-1'),
            isTrue);
        await s.refresh();
        await settle();
        s.release('ride-1');
        await settle();
        kept();
        // And no notice on every sync after that.
        final before = notified;
        s.considerRide(s.ride!, member: true);
        await settle();
        expect(notified, before);
      });

      test('a different route still replaces it', () async {
        const other = '_ibE_seK_seK_seK';
        s.considerRide(fakeRide(extra: {'routePolyline': other}), member: true);
        await settle();
        expect(s.ride?['routePolyline'], other);
        expect(s.routePreview(), isNotEmpty);
      });

      test('another ride starts with no route', () async {
        myRides = [fakeRide(id: 'ride-2', startedAt: '2026-12-12T04:00:00Z')];
        await s.refresh();
        await settle();
        expect(s.rideId, 'ride-2');
        // The old ride's route is not carried over.
        expect(s.ride?['routePolyline'], isNull);
        expect(s.routePreview(), isEmpty);
      });
    });

    test('holding a paused or finished ride starts nothing', () async {
      myRides = [];
      await session.start();
      for (final status in ['paused', 'completed', 'cancelled']) {
        expect(session.hold(fakeRide(status: status), myId: 'me-1'), isFalse);
        await settle();
        expect(session.active, isFalse, reason: status);
      }
      expect(location.watches, 0);
      expect(channels, isEmpty);
    });

    test("an old SOS map for a finished ride leaves today's ride running",
        () async {
      await session.start();
      await settle();
      expect(session.rideId, 'ride-1');
      expect(session.hold(fakeRide(id: 'old', status: 'completed'), myId: 'me-1'),
          isFalse);
      session.release('old');
      await settle();
      expect(session.rideId, 'ride-1');
      expect(location.listening, isTrue);
      expect(channels.single.closed, isFalse);
    });

    test('a ride I am not on cannot be held', () async {
      myRides = [];
      await session.start();
      expect(
          session.hold(fakeRide(passengers: const [{'id': 'someone'}]),
              myId: 'me-1'),
          isFalse);
      await settle();
      expect(session.active, isFalse);
    });

    test('closing the map on top lets go of its ride only', () async {
      myRides = [];
      await session.start();
      session.hold(fakeRide(id: 'a'), myId: 'me-1');
      session.hold(fakeRide(id: 'b'), myId: 'me-1');
      await settle();
      expect(session.rideId, 'b');
      // Releasing a ride that is not held changes nothing.
      session.release('zzz');
      expect(session.rideId, 'b');
      session.release('b');
      await settle();
      expect(session.rideId, 'a');
    });

    test('the host pausing stops sharing at once, without a push', () async {
      await session.start();
      await settle();
      expect(location.listening, isTrue);
      myRides = [fakeRide(status: 'paused')];
      channels.single.receive('rideStatus', {'rideId': 'ride-1', 'status': 'paused'});
      expect(session.active, isFalse);
      expect(location.listening, isFalse);
      expect(channels.single.sentOf('leaveRideLive'), ['ride-1']);
      expect(channels.single.closed, isTrue);
    });

    test('work begun before sign-out never lands in the next account', () async {
      final idCall = Completer<String?>();
      final s = fakeSession(
        location: location,
        channels: channels,
        rides: () => myRides,
        loadMyId: () => idCall.future,
      );
      unawaited(s.start());
      await settle();
      s.stop();
      // The old account's answer arrives after sign-out.
      idCall.complete('old-account');
      await settle();
      expect(s.myId, isNull);
      expect(s.active, isFalse);
      expect(channels, isEmpty);

      // A late rides list from before is dropped too.
      final ridesCall = Completer<List<Map<String, dynamic>>>();
      final t = fakeSession(
        location: location,
        channels: channels,
        loadMyRides: () => ridesCall.future,
      );
      unawaited(t.start());
      await settle();
      t.stop();
      unawaited(t.start(myId: 'new-account'));
      ridesCall.complete([fakeRide()]);
      await settle();
      expect(t.myId, 'new-account');
      t.stop();
    });

    test('offline at the start: not "sharing", and tried again on refresh',
        () async {
      var online = false;
      final s = fakeSession(
          location: location,
          channels: channels,
          rides: () => myRides,
          online: () => online);
      await s.start();
      await settle();
      expect(s.rideId, 'ride-1');
      expect(s.sharing, LiveSharing.offline);
      online = true;
      await s.refresh();
      await settle();
      expect(channels, hasLength(1));
      expect(s.sharing, LiveSharing.on);
      s.stop();
    });
  });

  group('sending positions', () {
    test('at most every 5 s or 50 m, the first at once', () async {
      var now = DateTime(2026, 12, 11, 10);
      final s = fakeSession(
          location: location,
          channels: channels,
          rides: () => myRides,
          clock: () => now);
      await s.start();
      await settle();
      final ch = channels.single;
      Future<void> fix(int secs, double metresNorth) async {
        now = DateTime(2026, 12, 11, 10).add(Duration(seconds: secs));
        location.fixes.add((lat: 12.0 + metresNorth / 111200, lng: 77.0));
        await settle();
      }

      await fix(0, 0); // first: sent
      await fix(1, 10); // too soon, too close
      await fix(2, 30); // still within 50 m of the last sent
      await fix(3, 90); // 90 m on: sent
      await fix(4, 100); // too soon, too close
      await fix(9, 105); // 6 s since the last: sent
      expect(ch.sentOf('updateMemberLocation'), hasLength(3));
      // The newest fix is still known, sent or not.
      expect(s.myPosition!.lat, closeTo(12.0 + 105 / 111200, 1e-9));
      s.stop();
    });
  });

  group('sharing off is kept', () {
    test('across a restart of the app, and forgotten at sign-out', () async {
      final store = MemorySharingStore();
      final first = fakeSession(
          location: location, channels: channels, rides: () => myRides, store: store);
      await first.start();
      await settle();
      await first.setSharing(false);
      await settle();
      expect(store.saved, {'ride-1'});
      // The app is closed without signing out.
      first.dispose();

      final second = fakeSession(
          location: location, channels: channels, rides: () => myRides, store: store);
      final watchesBefore = location.watches;
      await second.start();
      await settle();
      expect(second.rideId, 'ride-1');
      expect(second.sharing, LiveSharing.off);
      expect(location.watches, watchesBefore);

      second.stop();
      await settle();
      expect(store.saved, isEmpty);
    });

    test('forgotten when the ride ends', () async {
      final store = MemorySharingStore()..saved = {'ride-1'};
      final s = fakeSession(
          location: location, channels: channels, rides: () => myRides, store: store);
      await s.start();
      await settle();
      expect(s.sharing, LiveSharing.off);
      myRides = [fakeRide(status: 'completed')];
      channels.single.receive('rideStatus', {'rideId': 'ride-1', 'status': 'completed'});
      await settle();
      expect(store.saved, isEmpty);
      s.stop();
    });
  });

  group('location permission', () {
    test('never asks on its own when permission is missing', () async {
      location.now = LiveLocationAccess.denied;
      await session.start();
      await settle();
      expect(session.active, isTrue);
      expect(session.sharing, LiveSharing.noPermission);
      expect(location.requests, 0);
      expect(location.settingsOpened, 0);
      expect(location.watches, 0);

      // Coming back to the app checks again, and still does not ask.
      session.didChangeAppLifecycleState(AppLifecycleState.paused);
      session.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await settle();
      expect(location.requests, 0);
      expect(location.watches, 0);
    });

    test('nor when location is off on the phone', () async {
      location.now = LiveLocationAccess.servicesOff;
      await session.start();
      await settle();
      expect(session.sharing, LiveSharing.servicesOff);
      expect(location.requests, 0);
      expect(location.settingsOpened, 0);
    });

    test('"Turn on location" asks, then shares', () async {
      location.now = LiveLocationAccess.denied;
      await session.start();
      await settle();
      final on = await session.turnOnLocation();
      expect(on, isTrue);
      expect(location.requests, 1);
      expect(session.sharing, LiveSharing.on);
      expect(location.listening, isTrue);
    });

    test('refused for good: the tap opens settings instead', () async {
      location.now = LiveLocationAccess.blocked;
      await session.start();
      await settle();
      await session.turnOnLocation();
      expect(location.requests, 0);
      expect(location.settingsOpened, 1);
      expect(location.watches, 0);
    });
  });

  group('the sharing switch', () {
    test('off stops sending and has the server forget me; on resumes', () async {
      await session.start();
      await settle();
      final ch = channels.single;

      await session.setSharing(false);
      expect(session.sharing, LiveSharing.off);
      expect(location.listening, isFalse);
      expect(ch.rejoins, 1);
      location.fixes.add((lat: 1, lng: 1));
      await settle();
      expect(ch.sentOf('updateMemberLocation'), isEmpty);

      // Off holds across a return to the app.
      session.didChangeAppLifecycleState(AppLifecycleState.paused);
      session.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await settle();
      expect(location.listening, isFalse);

      await session.setSharing(true);
      expect(session.sharing, LiveSharing.on);
      location.fixes.add((lat: 2, lng: 2));
      await settle();
      expect(ch.sentOf('updateMemberLocation'), hasLength(1));
    });
  });

  group('from the room', () {
    test('positions become members, with history; SOS is kept', () async {
      await session.start();
      await settle();
      final ch = channels.single;
      ch.receive('memberLocations', [
        {'userId': 'host-1', 'name': 'Vikram', 'lat': 12.0, 'lng': 77.0, 'updatedAt': DateTime.now().toUtc().toIso8601String()},
        {'userId': 'me-1', 'name': 'Me', 'lat': 12.1, 'lng': 77.0, 'updatedAt': DateTime.now().toUtc().toIso8601String()},
      ]);
      expect(session.sharingCount, 2);
      expect(session.riderCount, 2);
      expect(session.historyOf('host-1'), hasLength(1));

      ch.receive('rideSos', {
        'rideId': 'ride-1',
        'userId': 'host-1',
        'name': 'Vikram',
        'lat': 12.0,
        'lng': 77.0,
        'at': '2026-12-11T05:00:00Z',
      });
      expect(session.sos.single.name, 'Vikram');

      // Another ride's SOS is not this one's.
      ch.receive('rideSos', {'rideId': 'other', 'userId': 'x', 'name': 'X'});
      expect(session.sos, hasLength(1));
    });

  });

  group('in the background', () {
    test('where the phone may not share there (Android), it all stops as before',
        () async {
      expect(session.keepsSharingInBackground, isFalse);
      await session.start();
      await settle();
      final ch = channels.single;
      session.didChangeAppLifecycleState(AppLifecycleState.paused);
      await settle();
      expect(location.listening, isFalse);
      expect(session.sharingInBackground, isFalse);
      // The room leaves with the app.
      expect(ch.staysWhileAway, isFalse);
    });

    group('where the phone may share there (iOS)', () {
      late LiveRideSession s;
      late DateTime now;

      setUp(() {
        now = DateTime(2026, 12, 11, 10);
        s = fakeSession(
          location: location,
          channels: channels,
          rides: () => myRides,
          clock: () => now,
          keepsSharingInBackground: true,
        );
      });

      tearDown(() => s.stop());

      testWidgets('a ride in progress with sharing on keeps GPS, heartbeat and room',
          (tester) async {
        await s.start();
        await tester.pump();
        final ch = channels.single;
        location.fixes.add((lat: 12.0, lng: 77.0));
        await tester.pump();
        expect(ch.sentOf('updateMemberLocation'), hasLength(1));

        s.didChangeAppLifecycleState(AppLifecycleState.paused);
        await tester.pump();
        expect(s.foreground, isFalse);
        expect(s.sharingInBackground, isTrue);
        expect(location.listening, isTrue);
        expect(ch.staysWhileAway, isTrue);
        expect(ch.closed, isFalse);

        // Positions still go out.
        now = now.add(const Duration(seconds: 10));
        location.fixes.add((lat: 12.01, lng: 77.0));
        await tester.pump();
        expect(ch.sentOf('updateMemberLocation'), hasLength(2));

        // And the heartbeat still runs.
        now = now.add(LiveRideSession.heartbeat);
        await tester.pump(LiveRideSession.heartbeat);
        expect(ch.sentOf('updateMemberLocation'), hasLength(3));

        // Back in front: the same GPS stream carries on.
        final watches = location.watches;
        s.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await tester.pump();
        expect(s.sharingInBackground, isFalse);
        expect(location.watches, watches);
        expect(location.listening, isTrue);
        s.stop();
        await tester.pump(const Duration(seconds: 2));
      });

      test('sharing switched off before leaving: nothing runs in the background',
          () async {
        await s.start();
        await settle();
        await s.setSharing(false);
        s.didChangeAppLifecycleState(AppLifecycleState.paused);
        await settle();
        expect(location.listening, isFalse);
        expect(s.sharingInBackground, isFalse);
        expect(channels.single.staysWhileAway, isFalse);
      });

      test('switched off while away: GPS stops and the room leaves', () async {
        await s.start();
        await settle();
        final ch = channels.single;
        s.didChangeAppLifecycleState(AppLifecycleState.paused);
        await settle();
        expect(location.listening, isTrue);

        await s.setSharing(false);
        await settle();
        expect(location.listening, isFalse);
        expect(s.sharingInBackground, isFalse);
        expect(ch.staysWhileAway, isFalse);
        expect(ch.awayChecks, greaterThan(0));
      });

      test('the ride ending while away stops everything', () async {
        await s.start();
        await settle();
        final ch = channels.single;
        s.didChangeAppLifecycleState(AppLifecycleState.paused);
        await settle();
        expect(location.listening, isTrue);

        myRides = [fakeRide(status: 'completed')];
        ch.receive('rideStatus', {'rideId': 'ride-1', 'status': 'completed'});
        await settle();
        expect(s.active, isFalse);
        expect(location.listening, isFalse);
        expect(ch.closed, isTrue);
        expect(s.sharingInBackground, isFalse);
      });

      test('the ride paused for rest while away stops everything too', () async {
        await s.start();
        await settle();
        final ch = channels.single;
        s.didChangeAppLifecycleState(AppLifecycleState.paused);
        await settle();
        myRides = [fakeRide(status: 'paused')];
        ch.receive('rideStatus',
            {'rideId': 'ride-1', 'status': 'paused', 'pauseReason': 'day_end'});
        await settle();
        expect(location.listening, isFalse);
        expect(ch.closed, isTrue);
      });

      test('no ride in progress: nothing to keep', () async {
        myRides = [];
        await s.start();
        await settle();
        s.didChangeAppLifecycleState(AppLifecycleState.paused);
        await settle();
        expect(s.sharingInBackground, isFalse);
        expect(location.watches, 0);
        expect(channels, isEmpty);
      });

      test('location lost while away: GPS stops and the room leaves', () async {
        await s.start();
        await settle();
        final ch = channels.single;
        s.didChangeAppLifecycleState(AppLifecycleState.paused);
        await settle();
        location.fixes.addError(Exception('denied'));
        await settle();
        expect(location.listening, isFalse);
        expect(s.sharing, LiveSharing.noPermission);
        expect(ch.staysWhileAway, isFalse);
        expect(ch.awayChecks, greaterThan(0));
        // And it never asks from the background.
        expect(location.requests, 0);
      });

      test('never asks on its own, in front or away', () async {
        location.now = LiveLocationAccess.denied;
        await s.start();
        await settle();
        expect(s.sharing, LiveSharing.noPermission);
        s.didChangeAppLifecycleState(AppLifecycleState.paused);
        await settle();
        expect(s.sharingInBackground, isFalse);
        s.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await settle();
        expect(location.requests, 0);
        expect(location.settingsOpened, 0);
        expect(location.watches, 0);
      });

      test('keeps my own track for ten minutes', () async {
        await s.start();
        await settle();
        location.fixes.add((lat: 12.0, lng: 77.0));
        await settle();
        now = now.add(const Duration(minutes: 11));
        location.fixes.add((lat: 12.1, lng: 77.0));
        await settle();
        expect(s.myTrail, hasLength(1));
        expect(s.myTrail.single.lat, 12.1);
      });
    });
  });

  group('ride lists', () {
    test('a ride deleted elsewhere tells the lists once', () async {
      await session.start();
      await settle();
      final before = ridesChanged.value;
      // The server's list no longer has a deleted ride.
      myRides = [];
      channels.single.receive('rideStatus', {'rideId': 'ride-1', 'status': 'deleted'});
      await settle();
      expect(ridesChanged.value, before + 1);

      // The same status again is not news.
      session.noteStatus('ride-1', 'deleted');
      await settle();
      expect(ridesChanged.value, before + 1);
    });
  });
}
