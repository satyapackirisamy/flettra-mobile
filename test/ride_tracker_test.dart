import 'dart:async';

import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/services/ride_tracker.dart';
import 'package:flettra_mobile/src/services/ride_tracker_channel.dart';
import 'package:flettra_mobile/src/utils/ride_tracker_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'live_fakes.dart';
import 'ride_tracker_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeLocation location;
  late List<FakeChannel> channels;
  late List<Map<String, dynamic>> myRides;
  late DateTime now;
  late LiveRideSession session;
  late FakeRideTrackerPlatform platform;
  late RideTracker tracker;

  Map<String, dynamic> ride({String status = 'ongoing'}) => fakeRide(
        status: status,
        extra: const {
          'originLat': 12.0,
          'originLng': 77.0,
          'destinationLat': 13.0,
          'destinationLng': 77.0,
        },
      );

  setUp(() {
    location = FakeLocation();
    channels = [];
    myRides = [ride()];
    now = DateTime(2026, 12, 11, 10);
    session = fakeSession(
        location: location,
        channels: channels,
        rides: () => myRides,
        clock: () => now);
    platform = FakeRideTrackerPlatform();
    tracker = RideTracker(
      session: session,
      platform: platform,
      clock: () => now,
      observeLifecycle: false,
    );
  });

  tearDown(() {
    tracker.stop();
    session.stop();
  });

  /// Time passes, timers included.
  Future<void> advance(WidgetTester tester, Duration d) async {
    now = now.add(d);
    await tester.pump(d);
  }

  /// A fix [km] north of the origin.
  Future<void> fixAt(WidgetTester tester, double km) async {
    location.fixes.add((lat: 12.0 + km / 111.195, lng: 77.0));
    await tester.pump();
  }

  /// Everything stopped, so no timer is left running at the end of a test.
  Future<void> finish(WidgetTester tester) async {
    tracker.stop();
    session.stop();
    await tester.pump(const Duration(seconds: 2));
  }

  Future<void> startBoth(WidgetTester tester) async {
    await session.start();
    await tester.pump();
    await tracker.start();
    await tester.pump();
  }

  testWidgets('an unsupported phone gets nothing', (tester) async {
    platform.supported = false;
    await startBoth(tester);
    await fixAt(tester, 10);
    await advance(tester, const Duration(minutes: 2));
    expect(platform.calls, ['isSupported']);
    await finish(tester);
  });

  testWidgets('the real channel is a no-op off iOS', (tester) async {
    final real = MethodChannelRideTracker(enabled: false);
    expect(await real.isSupported(), isFalse);
    expect(await real.start('r', _state()), isFalse);
    expect(await real.update(_state()), isFalse);
    await real.end();
  });

  testWidgets('a leftover tracker is cleared at start when no ride is on',
      (tester) async {
    myRides = [];
    await startBoth(tester);
    expect(platform.calls, ['isSupported', 'end']);
    await finish(tester);
  });

  testWidgets('no clearing when a ride is already on', (tester) async {
    await startBoth(tester);
    expect(platform.ends, 0);
    await finish(tester);
  });

  testWidgets('starts in front once the ride, sharing and my position are there',
      (tester) async {
    await startBoth(tester);
    // No position yet: nothing to show.
    expect(platform.starts, isEmpty);
    await fixAt(tester, 10);
    expect(platform.starts, hasLength(1));
    final (id, state) = platform.starts.single;
    expect(id, 'ride-1');
    expect(state.title, 'Wayanad ride');
    expect(state.target, 'to Wayanad');
    expect(state.distance, '101 km');
    expect(tracker.rideId, 'ride-1');
    await finish(tester);
  });

  testWidgets('away before it could start: starts on return', (tester) async {
    await startBoth(tester);
    tracker.didChangeAppLifecycleState(AppLifecycleState.paused);
    await fixAt(tester, 10);
    expect(platform.starts, isEmpty);
    tracker.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(platform.starts, hasLength(1));
    await finish(tester);
  });

  testWidgets('a refused start is not asked again until the next return',
      (tester) async {
    platform.startResult = false;
    await startBoth(tester);
    await fixAt(tester, 10);
    await advance(tester, const Duration(seconds: 3));
    await fixAt(tester, 12);
    expect(platform.starts, hasLength(1));
    platform.startResult = true;
    tracker.didChangeAppLifecycleState(AppLifecycleState.paused);
    tracker.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(platform.starts, hasLength(2));
    expect(tracker.rideId, 'ride-1');
    await finish(tester);
  });

  testWidgets('changes go out at most every 5 s, the newest kept',
      (tester) async {
    await startBoth(tester);
    await fixAt(tester, 10);
    expect(platform.starts, hasLength(1));

    await advance(tester, const Duration(seconds: 1));
    await fixAt(tester, 11);
    await advance(tester, const Duration(seconds: 1));
    await fixAt(tester, 12);
    expect(platform.updates, isEmpty);

    await advance(tester, const Duration(seconds: 3));
    expect(platform.updates, hasLength(1));
    expect(platform.updates.single.distance, '99 km');

    // Long enough since the last: straight out.
    await advance(tester, const Duration(seconds: 6));
    await fixAt(tester, 20);
    expect(platform.updates, hasLength(2));
    expect(platform.updates.last.distance, '91 km');
    await finish(tester);
  });

  testWidgets('the same content is not sent again', (tester) async {
    await startBoth(tester);
    await fixAt(tester, 10);
    await advance(tester, const Duration(seconds: 6));
    // A few metres on: the same words.
    await fixAt(tester, 10.02);
    await advance(tester, const Duration(seconds: 6));
    expect(platform.updates, isEmpty);
    await finish(tester);
  });

  testWidgets('refreshed every 60 s even when nothing changed', (tester) async {
    await startBoth(tester);
    await fixAt(tester, 10);
    await advance(tester, const Duration(seconds: 59));
    expect(platform.updates, isEmpty);
    await advance(tester, const Duration(seconds: 1));
    expect(platform.updates, hasLength(1));
    expect(platform.updates.single, platform.starts.single.$2);
    await advance(tester, const Duration(seconds: 60));
    expect(platform.updates, hasLength(2));
    await finish(tester);
  });

  testWidgets('ends when the ride ends', (tester) async {
    await startBoth(tester);
    await fixAt(tester, 10);
    myRides = [ride(status: 'completed')];
    channels.single.receive('rideStatus', {'rideId': 'ride-1', 'status': 'completed'});
    await tester.pump();
    expect(platform.calls.last, 'end');
    expect(platform.ends, 1);
    expect(tracker.rideId, isNull);
    // And nothing more goes out.
    await advance(tester, const Duration(minutes: 2));
    expect(platform.updates, isEmpty);
    await finish(tester);
  });

  testWidgets('ends when the ride is paused', (tester) async {
    await startBoth(tester);
    await fixAt(tester, 10);
    myRides = [ride(status: 'paused')];
    channels.single.receive('rideStatus', {'rideId': 'ride-1', 'status': 'paused'});
    await tester.pump();
    expect(platform.ends, 1);
    await finish(tester);
  });

  testWidgets('ends when the rider switches sharing off', (tester) async {
    await startBoth(tester);
    await fixAt(tester, 10);
    await session.setSharing(false);
    await tester.pump();
    expect(platform.ends, 1);
    expect(tracker.rideId, isNull);
    await finish(tester);
  });

  testWidgets('ends when location stops working', (tester) async {
    await startBoth(tester);
    await fixAt(tester, 10);
    location.fixes.addError(Exception('denied'));
    await tester.pump();
    expect(session.sharing, LiveSharing.noPermission);
    expect(platform.ends, 1);
    await finish(tester);
  });

  testWidgets('ends on stop (sign-out)', (tester) async {
    await startBoth(tester);
    await fixAt(tester, 10);
    tracker.stop();
    await tester.pump();
    expect(platform.ends, 1);
    // Timers went with it.
    await advance(tester, const Duration(minutes: 2));
    expect(platform.updates, isEmpty);
    await finish(tester);
  });

  testWidgets('a tracker started over 7 hours ago is replaced on return',
      (tester) async {
    await startBoth(tester);
    await fixAt(tester, 10);
    tracker.didChangeAppLifecycleState(AppLifecycleState.paused);
    session.didChangeAppLifecycleState(AppLifecycleState.paused);
    await advance(tester, const Duration(hours: 6));
    session.didChangeAppLifecycleState(AppLifecycleState.resumed);
    tracker.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    // Under seven hours: kept.
    expect(platform.ends, 0);
    expect(platform.starts, hasLength(1));

    tracker.didChangeAppLifecycleState(AppLifecycleState.paused);
    await advance(tester, const Duration(hours: 1, minutes: 1));
    tracker.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(platform.ends, 1);
    expect(platform.starts, hasLength(2));
    final i = platform.calls.lastIndexOf('end');
    expect(platform.calls.sublist(i, i + 2), ['end', 'start:ride-1']);
    await finish(tester);
  });

  testWidgets('a tap on the lock screen asks for the ride\'s map',
      (tester) async {
    final opened = <String>[];
    final sub = tracker.openRide.listen(opened.add);
    await startBoth(tester);
    await fixAt(tester, 10);
    platform.taps.add('ride-1');
    await tester.pump();
    expect(opened, ['ride-1']);
    unawaited(sub.cancel());
    await finish(tester);
  });

  testWidgets('a tap that launched the app waits for its ride', (tester) async {
    final opened = <String>[];
    final sub = tracker.openRide.listen(opened.add);
    myRides = [];
    await startBoth(tester);
    platform.taps.add('ride-1');
    await tester.pump();
    expect(opened, isEmpty);
    myRides = [ride()];
    await session.refresh();
    await tester.pump();
    expect(opened, ['ride-1']);
    unawaited(sub.cancel());
    await finish(tester);
  });

  group('MethodChannelRideTracker', () {
    const channel = MethodChannel('test/ride_tracker');
    final log = <MethodCall>[];

    setUp(() {
      log.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        log.add(call);
        return call.method == 'end' ? null : true;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('sends the agreed methods and arguments', () async {
      final real = MethodChannelRideTracker(channel: channel, enabled: true);
      expect(await real.isSupported(), isTrue);
      expect(await real.start('ride-1', _state()), isTrue);
      expect(await real.update(_state()), isTrue);
      await real.end(immediate: true);
      expect(log.map((c) => c.method), ['isSupported', 'start', 'update', 'end']);
      expect(log[1].arguments, {'rideId': 'ride-1', 'state': _state().toMap()});
      expect(log[2].arguments, {'state': _state().toMap()});
      expect(log[3].arguments, {'immediate': true});
    });

    test('a failing or missing native side answers false', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'nope');
      });
      final real = MethodChannelRideTracker(channel: channel, enabled: true);
      expect(await real.start('ride-1', _state()), isFalse);
      await real.end();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      expect(await real.update(_state()), isFalse);
    });

    test('hears "opened" from the native side', () async {
      final real = MethodChannelRideTracker(channel: channel, enabled: true);
      final got = <String>[];
      final sub = real.opened.listen(got.add);
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
            const MethodCall('opened', {'rideId': 'ride-9'})),
        (_) {},
      );
      await pumpEventQueue();
      expect(got, ['ride-9']);
      unawaited(sub.cancel());
    });
  });
}

RideTrackerState _state() => const RideTrackerState(
      title: 'Wayanad ride',
      riders: '3 riders on the road',
      distance: '62 km',
      target: 'to Mysuru',
      time: '1 h 10 min',
      progress: 0.4,
      warning: null,
    );
