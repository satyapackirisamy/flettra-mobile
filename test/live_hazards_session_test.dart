import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/utils/road_hazard.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'live_fakes.dart';

/// A straight road north from Mysore: a kilometre is 1/111.2 of a degree.
const _start = (lat: 12.30, lng: 76.60);
({double lat, double lng}) _at(double km) => (lat: _start.lat + km / 111.2, lng: _start.lng);
final _route = fakePolyline([_at(0), _at(50), _at(100)]);

void main() {
  late DateTime now;
  late FakeLocation location;
  late List<FakeChannel> channels;
  late List<Map<String, dynamic>> myRides;
  late FakeHazards server;
  late LiveRideSession session;

  RoadHazard hazard(String id, double km,
          {bool mine = false, HazardKind kind = HazardKind.landslide}) =>
      fakeHazard(id: id, lat: _at(km).lat, lng: _at(km).lng, mine: mine, kind: kind, now: now);

  Map<String, dynamic> event(String action, RoadHazard h, {String rideId = 'ride-1'}) =>
      action == 'cleared'
          ? {'rideId': rideId, 'action': action, 'id': h.id}
          : {'rideId': rideId, 'action': action, 'hazard': hazardJson(h)};

  LiveRideSession build({bool keepsSharingInBackground = false}) => fakeSession(
        location: location,
        channels: channels,
        rides: () => myRides,
        clock: () => now,
        hazards: server,
        keepsSharingInBackground: keepsSharingInBackground,
      );

  setUp(() {
    now = DateTime(2026, 12, 20, 9, 30);
    location = FakeLocation();
    channels = [];
    myRides = [
      fakeRide(extra: {'routePolyline': _route}),
    ];
    server = FakeHazards();
    session = build();
  });

  tearDown(() => session.stop());

  Future<void> settle() => pumpEventQueue();

  group('the ride’s hazards', () {
    test('are read once when the ride comes up', () async {
      server.list = [hazard('a', 30)];
      expect(session.hazards, isNull);
      await session.start();
      await settle();
      expect(server.reads, 1);
      expect([for (final h in session.hazards!.active) h.id], ['a']);
    });

    test('arrive over the live room, and tell the screens', () async {
      await session.start();
      await settle();
      var told = 0;
      session.addListener(() => told++);

      channels.single.receive('roadHazard', event('created', hazard('a', 30)));
      expect([for (final h in session.hazards!.active) h.id], ['a']);
      expect(told, 1);

      channels.single.receive('roadHazard', event('cleared', hazard('a', 30)));
      expect(session.hazards!.active, isEmpty);
      expect(told, 2);

      // Another ride's hazard is not this ride's.
      channels.single
          .receive('roadHazard', event('created', hazard('b', 30), rideId: 'ride-2'));
      expect(session.hazards!.active, isEmpty);
      expect(told, 2);
    });

    test('are read again when the room reconnects, and on return to the app',
        () async {
      await session.start();
      await settle();
      expect(server.reads, 1);

      // The first connect read nothing extra; a reconnect does.
      channels.single.rejoin();
      await settle();
      expect(server.reads, 2);

      // Straight back is too soon to read again.
      session.didChangeAppLifecycleState(AppLifecycleState.paused);
      session.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await settle();
      expect(server.reads, 2);

      now = now.add(const Duration(minutes: 1));
      session.didChangeAppLifecycleState(AppLifecycleState.paused);
      session.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await settle();
      expect(server.reads, 3);
    });

    test('go when the ride stops, and belong to the next ride after that', () async {
      server.list = [hazard('a', 30)];
      await session.start();
      await settle();
      final first = session.hazards!;

      myRides = [fakeRide(status: 'paused', extra: {'routePolyline': _route})];
      session.noteStatus('ride-1', 'paused');
      await settle();
      expect(session.hazards, isNull);
      // The old store is done: a late event for it changes nothing.
      channels.first.receive('roadHazard', event('created', hazard('late', 31)));
      expect([for (final h in first.active) h.id], ['a']);

      myRides = [fakeRide(extra: {'routePolyline': _route})];
      session.noteStatus('ride-1', 'ongoing');
      await settle();
      expect(session.hazards, isNotNull);
      expect(identical(session.hazards, first), isFalse);
    });

    test('sign-out leaves none behind', () async {
      await session.start();
      await settle();
      session.stop();
      expect(session.hazards, isNull);
      expect(session.hazardAhead, isNull);
    });

    test('debugReceive puts an event in place as the room would', () async {
      await session.start();
      await settle();
      session.debugReceive('roadHazard', event('created', hazard('a', 30)));
      expect(session.hazards!.byId('a'), isNotNull);
    });
  });

  group('the nearest hazard ahead', () {
    setUp(() async {
      server.list = [hazard('near', 23), hazard('far', 60), hazard('mine', 22, mine: true)];
      await session.start();
      await settle();
    });

    test('is known once my position is', () async {
      expect(session.hazardAhead, isNull);
      location.fixes.add(_at(20));
      await settle();
      final ahead = session.hazardAhead!;
      expect(ahead.hazard.id, 'near');
      expect(hazardHeadsUp(ahead), 'Landslide 3 km ahead');
    });

    test('moves on as I ride past', () async {
      location.fixes.add(_at(24));
      await settle();
      expect(session.hazardAhead, isNull); // 'far' is 36 km on
      location.fixes.add(_at(56));
      await settle();
      expect(session.hazardAhead!.hazard.id, 'far');
    });

    test('goes when the report is cleared, or closed by me', () async {
      location.fixes.add(_at(20));
      await settle();
      session.hazards!.dismiss('near');
      expect(session.hazardAhead, isNull);
      channels.single.receive('roadHazard', event('created', hazard('new', 21)));
      expect(session.hazardAhead!.hazard.id, 'new');
      channels.single.receive('roadHazard', event('cleared', hazard('new', 21)));
      expect(session.hazardAhead, isNull);
    });
  });

  group('where a report made now is', () {
    test('nowhere until a position is read', () async {
      await session.start();
      await settle();
      expect(session.currentPosition(), isNull);
    });

    test('my last fix, for as long as the position stream stays open', () async {
      await session.start();
      await settle();
      location.fixes.add(_at(20));
      await settle();
      expect(session.currentPosition(), _at(20));
      // Stopped at the landslide for ten minutes: the stream is silent
      // because I have not moved, and the fix is still where I am.
      now = now.add(const Duration(minutes: 10));
      expect(session.currentPosition(), _at(20));
    });

    test('not a fix from before the app went away, once it is old', () async {
      await session.start();
      await settle();
      location.fixes.add(_at(20));
      await settle();
      session.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(location.listening, isFalse);
      now = now.add(const Duration(minutes: 1));
      expect(session.currentPosition(), _at(20));
      now = now.add(const Duration(minutes: 9));
      expect(session.currentPosition(), isNull);

      // Back in the app: the old fix is not trusted until a new one comes.
      session.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await settle();
      expect(session.currentPosition(), isNull);
      location.fixes.add(_at(27));
      await settle();
      expect(session.currentPosition(), _at(27));
    });

    test('nowhere with sharing switched off', () async {
      await session.start();
      await settle();
      location.fixes.add(_at(20));
      await settle();
      await session.setSharing(false);
      expect(session.currentPosition(), isNull);
    });
  });

  group('location is never asked for', () {
    test('by reading, hearing of, reporting or answering a hazard', () async {
      location = FakeLocation(now: LiveLocationAccess.denied);
      session = build();
      server.list = [hazard('a', 30)];
      await session.start();
      await settle();

      channels.single.receive('roadHazard', event('created', hazard('b', 31)));
      await session.hazards!.refresh();
      await session.hazards!
          .report(kind: HazardKind.pothole, lat: _at(10).lat, lng: _at(10).lng);
      await session.hazards!.vote('a', HazardVote.confirm);
      await session.hazards!.vote('b', HazardVote.clear);
      session.hazards!.dismiss('a');
      expect(session.currentPosition(), isNull);
      expect(session.hazardAhead, isNull);
      await settle();

      expect(location.requests, 0);
      expect(location.settingsOpened, 0);
      expect(location.watches, 0);
      expect(session.sharing, LiveSharing.noPermission);
    });
  });

  group('sharing in the background is as it was', () {
    test('the room stays only while my position still goes', () async {
      session = build(keepsSharingInBackground: true);
      await session.start();
      await settle();
      location.fixes.add(_at(20));
      await settle();
      channels.single.receive('roadHazard', event('created', hazard('a', 30)));

      session.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(session.sharingInBackground, isTrue);
      expect(channels.single.staysWhileAway, isTrue);
      expect(location.listening, isTrue);

      // Hazards go on arriving while the room is up.
      channels.single.receive('roadHazard', event('created', hazard('b', 31)));
      expect(session.hazards!.active, hasLength(2));

      // Sharing off: hazards are no reason to stay.
      await session.setSharing(false);
      expect(channels.single.staysWhileAway, isFalse);
      expect(location.listening, isFalse);
    });

    test('a phone that may not share in the background leaves, hazards or not',
        () async {
      await session.start();
      await settle();
      location.fixes.add(_at(20));
      await settle();
      channels.single.receive('roadHazard', event('created', hazard('a', 30)));
      session.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(session.sharingInBackground, isFalse);
      expect(channels.single.staysWhileAway, isFalse);
      expect(location.listening, isFalse);
    });
  });
}
