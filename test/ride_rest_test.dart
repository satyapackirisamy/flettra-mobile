import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/screens/group_live_map_screen.dart';
import 'package:flettra_mobile/src/screens/notifications_screen.dart';
import 'package:flettra_mobile/src/screens/ride_details_screen.dart';
import 'package:flettra_mobile/src/services/api_live.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/push_routing.dart';
import 'package:flettra_mobile/src/utils/ride_rest.dart';
import 'package:flettra_mobile/src/utils/ride_status.dart';
import 'package:flettra_mobile/src/widgets/live/live_map_view.dart';
import 'package:flettra_mobile/src/widgets/live/live_ride_panel.dart';
import 'package:flettra_mobile/src/widgets/live/resting_card.dart';
import 'package:flettra_mobile/src/widgets/on_road_pill.dart';
import 'package:flettra_mobile/src/widgets/ride/ride_page_parts.dart';
import 'package:flettra_mobile/src/widgets/you_page_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'live_fakes.dart';

/// 12 Dec 2026, 18:40 India time.
final DateTime _restedAt = DateTime.utc(2026, 12, 12, 13, 10);

Map<String, dynamic> _rest({
  String? place = 'Madikeri',
  Map<String, dynamic>? next = const {'day': 2, 'title': 'Madikeri to Abbey Falls'},
  Map<String, dynamic>? note,
  DateTime? since,
}) =>
    {
      'since': (since ?? _restedAt).toIso8601String(),
      'place': place,
      'day': 1,
      'totalDays': 5,
      'nextDay': next,
      'note': note,
    };

Map<String, dynamic> _resting({Map<String, dynamic>? rest}) => fakeRide(
      status: 'paused',
      extra: {'pauseReason': 'day_end', 'rest': rest ?? _rest()},
    );

/// Answers the ride page, the rest's end and the notification list.
class _Server implements HttpClientAdapter {
  _Server(this.ride);

  Map<String, dynamic> ride;
  final List<String> posts = [];
  final List<Object?> restBodies = [];
  List<Map<String, dynamic>> notifications = const [];

  /// What `rest/end` answers: a status and a body.
  int restStatus = 200;
  Map<String, dynamic> restBody = const {'started': true};
  Map<String, dynamic>? rideAfterRestEnd;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    if (options.method == 'POST') posts.add(path);
    if (path == '/rides/ride-1/rest/end') {
      restBodies.add(options.data);
      if (restStatus != 200) {
        return _json(restStatus, {'success': false, 'message': 'no'});
      }
      if (rideAfterRestEnd != null) ride = rideAfterRestEnd!;
      return _ok(restBody);
    }
    if (path == '/users/profile') return _ok({'id': 'me-1', 'name': 'Me Rider'});
    if (path == '/rides/ride-1') return _ok(ride);
    if (path == '/rides/my-request/ride-1') return _ok(null);
    if (path == '/chat/ride/ride-1') return _ok(<dynamic>[]);
    if (path == '/notifications') return _ok(notifications);
    if (options.method == 'POST' || options.method == 'PATCH' || options.method == 'PUT') {
      return _ok(null);
    }
    return _json(404, {'message': 'not in this test: $path'});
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

void main() {
  setUp(() {
    // Run as with the system's "reduce motion" on: the ride page's action
    // buttons loop for as long as they show, and hold still with it on, so
    // pumpAndSettle can settle.
    TestWidgetsFlutterBinding.instance.platformDispatcher
            .accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    ApiService.wakeRetryPause = Duration.zero;
  });

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
    LiveRideSession.debugInstance = null;
    LiveMapView.builder = LiveMapView.defaultBuilder;
  });

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  // ── The resting card ───────────────────────────────────────────────────

  group('resting card', () {
    Future<List<String>> card(
      WidgetTester tester, {
      Map<String, dynamic>? rest,
      DateTime? now,
      Future<RestEndResult> Function(String reason)? endRest,
      Future<void> Function()? onReload,
      void Function(int day)? onOpenPlan,
      VoidCallback? onMessage,
    }) async {
      phone(tester);
      final reasons = <String>[];
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: RestingCard(
              rest: RideRest.of(_resting(rest: rest ?? _rest()))!,
              clock: () => now ?? _restedAt.add(const Duration(hours: 2)),
              endRest: (reason) async {
                reasons.add(reason);
                if (endRest == null) return RestEndResult.started;
                return endRest(reason);
              },
              onReload: onReload ?? () async {},
              onOpenPlan: onOpenPlan ?? (_) {},
              onMessage: onMessage,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return reasons;
    }

    testWidgets('with a place and a next day, later in the evening',
        (tester) async {
      await card(tester);
      expect(find.text('Day 1 of 5 · done'), findsOneWidget);
      expect(find.text('Resting in Madikeri'), findsOneWidget);
      expect(
          find.text('Sharing is off. Day 2 starts by itself when the group moves.'),
          findsOneWidget);
      expect(find.text('Start day 2 now'), findsOneWidget);
      expect(find.text("Tomorrow's plan"), findsOneWidget);
      expect(find.byKey(const Key('resting-note')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('without a place it just says resting', (tester) async {
      await card(tester, rest: _rest(place: null));
      expect(find.text('Resting'), findsOneWidget);
      expect(find.textContaining('Resting in'), findsNothing);
    });

    testWidgets('in the first hour the button reads "Still riding"',
        (tester) async {
      final reasons = await card(tester,
          now: _restedAt.add(const Duration(minutes: 20)));
      expect(find.text('Still riding'), findsOneWidget);
      expect(find.text('Start day 2 now'), findsNothing);
      await tester.tap(find.text('Still riding'));
      await tester.pumpAndSettle();
      expect(reasons, ['still_riding']);
    });

    testWidgets('with no next day: no plan button and a short moon line',
        (tester) async {
      await card(tester, rest: _rest(next: null));
      expect(find.text('Sharing is off.'), findsOneWidget);
      expect(find.text("Tomorrow's plan"), findsNothing);
      expect(find.text('Still riding'), findsOneWidget);
    });

    testWidgets('names a straggler and opens the chat to message them',
        (tester) async {
      var messaged = 0;
      await card(
        tester,
        rest: _rest(note: {
          'name': 'Priya Raman',
          'kmBack': 40.2,
          // 6:10 pm in India.
          'lastSeenAt': '2026-12-12T12:40:00Z',
        }),
        onMessage: () => messaged++,
      );
      expect(find.text('Priya was last seen 40 km back at 6:10 pm.'),
          findsOneWidget);
      await tester.tap(find.text('Message Priya'));
      await tester.pumpAndSettle();
      expect(messaged, 1);
    });

    testWidgets("Tomorrow's plan opens the itinerary at the next day",
        (tester) async {
      int? opened;
      await card(tester, onOpenPlan: (d) => opened = d);
      await tester.tap(find.text("Tomorrow's plan"));
      await tester.pumpAndSettle();
      expect(opened, 2);
    });

    testWidgets('"Start day 2 now" ends the rest and reloads', (tester) async {
      var reloads = 0;
      final reasons = await card(tester, onReload: () async => reloads++);
      await tester.tap(find.text('Start day 2 now'));
      await tester.pumpAndSettle();
      expect(reasons, ['start_day']);
      expect(reloads, 1);
    });

    testWidgets('shows progress while the call runs', (tester) async {
      final done = Completer<RestEndResult>();
      await card(tester, endRest: (_) => done.future);
      await tester.tap(find.text('Start day 2 now'));
      await tester.pump();
      expect(find.byKey(const Key('resting-busy')), findsOneWidget);
      done.complete(RestEndResult.started);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('resting-busy')), findsNothing);
    });

    testWidgets('a 409 (someone else started it) just reloads', (tester) async {
      var reloads = 0;
      await card(tester,
          endRest: (_) async => RestEndResult.notResting,
          onReload: () async => reloads++);
      await tester.tap(find.text('Start day 2 now'));
      await tester.pumpAndSettle();
      expect(reloads, 1);
      expect(find.byKey(const Key('resting-error')), findsNothing);
    });

    testWidgets('a failure says so and leaves the card as it was',
        (tester) async {
      var reloads = 0;
      await card(tester,
          endRest: (_) async => throw Exception('offline'),
          onReload: () async => reloads++);
      await tester.tap(find.text('Start day 2 now'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('resting-error')), findsOneWidget);
      expect(find.text('Start day 2 now'), findsOneWidget);
      expect(find.text('Resting in Madikeri'), findsOneWidget);
      expect(reloads, 0);
    });
  });

  // ── The API call ───────────────────────────────────────────────────────

  group('rest/end', () {
    test('sends the reason and reads started, 409 and failures', () async {
      final server = _Server(_resting());
      ApiService.debugAdapter = server;
      final api = ApiService();

      expect(await api.endRest('ride-1', reason: 'start_day'), RestEndResult.started);
      server.restBody = const {'started': false};
      expect(await api.endRest('ride-1', reason: 'moved', lat: 12.4, lng: 75.7),
          RestEndResult.unchanged);
      expect(server.restBodies, [
        {'reason': 'start_day'},
        {'reason': 'moved', 'lat': 12.4, 'lng': 75.7},
      ]);

      server.restStatus = 409;
      expect(await api.endRest('ride-1', reason: 'still_riding'),
          RestEndResult.notResting);
      server.restStatus = 500;
      await expectLater(
          api.endRest('ride-1', reason: 'still_riding'), throwsA(isA<DioException>()));
    });
  });

  // ── Labels ─────────────────────────────────────────────────────────────

  group('status labels', () {
    final resting = _resting();
    final hostPaused = fakeRide(status: 'paused', extra: {'pauseReason': 'host'});
    final oldPaused = fakeRide(status: 'paused');
    final moving = fakeRide();

    test('resting is a paused ride with day_end only', () {
      expect(rideIsResting(resting), isTrue);
      expect(rideIsResting(hostPaused), isFalse);
      expect(rideIsResting(oldPaused), isFalse);
      expect(rideIsResting(moving), isFalse);
      expect(RideRest.of(hostPaused), isNull);
      expect(RideRest.of(oldPaused), isNull);
      // Still on the road for the filters and the "Ongoing" tab.
      expect(rideIsOnRoad(resting), isTrue);
    });

    test('lists and pills: Resting, Paused, On the road', () {
      expect(rideOnRoadLabel(resting), 'Resting');
      expect(rideOnRoadLabel(hostPaused), 'Paused');
      expect(rideOnRoadLabel(oldPaused), 'Paused');
      expect(rideOnRoadLabel(moving), 'On the road');
    });

    test('You › Rides', () {
      expect(youRideStatus(resting), YouRideStatus.resting);
      expect(youRideStatus(hostPaused), YouRideStatus.paused);
      expect(youRideStatus(moving), YouRideStatus.onRoad);
    });

    testWidgets('the pills read what they are given', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Column(children: [
            OnRoadPill(text: rideOnRoadLabel(resting)),
            OnRoadPill(text: rideOnRoadLabel(hostPaused)),
            const RideLiveChip(paused: true, resting: true),
            const RideLiveChip(paused: true),
            StatusChip(status: youRideStatus(resting)),
          ]),
        ),
      ));
      expect(find.text('Resting'), findsNWidgets(3));
      expect(find.text('Paused'), findsNWidgets(2));
      expect(find.bySemanticsLabel('Resting'), findsWidgets);
    });
  });

  // ── The ride page ──────────────────────────────────────────────────────

  group('ride page', () {
    LiveRideSession quietSession() {
      final s = fakeSession(
          location: FakeLocation(now: LiveLocationAccess.denied),
          channels: [],
          rides: () => const []);
      LiveRideSession.debugInstance = s;
      return s;
    }

    testWidgets('a resting ride shows the resting card and "Resting"',
        (tester) async {
      phone(tester);
      quietSession();
      ApiService.debugAdapter = _Server(_resting());
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const RideDetailsScreen(rideId: 'ride-1'),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('resting-card')), findsOneWidget);
      expect(find.text('Resting in Madikeri'), findsOneWidget);
      expect(find.text('Resting'), findsWidgets);
      expect(find.byKey(const Key('live-paused-line')), findsNothing);
      expect(find.byType(LiveRidePanel), findsNothing);
    });

    testWidgets('a host pause keeps the paused look and words',
        (tester) async {
      phone(tester);
      quietSession();
      ApiService.debugAdapter =
          _Server(fakeRide(status: 'paused', extra: {'pauseReason': 'host'}));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const RideDetailsScreen(rideId: 'ride-1'),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('resting-card')), findsNothing);
      expect(find.byKey(const Key('live-paused-line')), findsOneWidget);
      expect(
          find.text('Ride paused. Location sharing is off until the host resumes.'),
          findsOneWidget);
      expect(find.text('Paused'), findsWidgets);
      expect(find.text('Resting'), findsNothing);
    });

    testWidgets('the button ends the rest and the page goes live again',
        (tester) async {
      phone(tester);
      quietSession();
      LiveMapView.builder = (_, data) => const ColoredBox(color: Colors.grey);
      final server = _Server(_resting(rest: _rest(since: DateTime.utc(2026, 1, 1))))
        ..rideAfterRestEnd = fakeRide();
      ApiService.debugAdapter = server;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const RideDetailsScreen(rideId: 'ride-1'),
      ));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Start day 2 now'));
      await tester.tap(find.text('Start day 2 now'));
      await tester.pumpAndSettle();
      expect(server.restBodies, [
        {'reason': 'start_day'},
      ]);
      expect(find.byKey(const Key('resting-card')), findsNothing);
      expect(find.byType(LiveRidePanel), findsOneWidget);
    });

    testWidgets('rideStatus with day_end flips a live page to resting',
        (tester) async {
      phone(tester);
      final session = fakeSession(
          location: FakeLocation(now: LiveLocationAccess.denied),
          channels: [],
          rides: () => [fakeRide()]);
      LiveRideSession.debugInstance = session;
      LiveMapView.builder = (_, data) => const ColoredBox(color: Colors.grey);
      final server = _Server(fakeRide());
      ApiService.debugAdapter = server;
      await session.start();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const RideDetailsScreen(rideId: 'ride-1'),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('resting-card')), findsNothing);

      server.ride = _resting();
      session.noteStatus('ride-1', 'paused', pauseReason: 'day_end');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('resting-card')), findsOneWidget);

      server.ride = fakeRide();
      session.noteStatus('ride-1', 'ongoing');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('resting-card')), findsNothing);
      session.stop();
      await tester.pumpAndSettle();
    });
  });

  // ── Mid-day sleep ──────────────────────────────────────────────────────

  group('sleep while still', () {
    late FakeLocation location;
    late List<FakeChannel> channels;
    late DateTime now;
    late LiveRideSession session;

    setUp(() {
      location = FakeLocation();
      channels = [];
      now = DateTime.utc(2026, 12, 12, 5);
      session = fakeSession(
          location: location,
          channels: channels,
          rides: () => [fakeRide()],
          clock: () => now);
    });

    tearDown(() => session.stop());

    int sent() => channels.single.sentOf('updateMemberLocation').length;

    Future<void> fix(double lat, double lng) async {
      location.fixes.add((lat: lat, lng: lng));
      await pumpEventQueue();
    }

    test('sleeps after 20 minutes within 200 m and stops sending', () async {
      await session.start();
      await pumpEventQueue();
      await fix(12.0, 77.0);
      expect(session.sharing, LiveSharing.on);
      // Drifting about 100 m for 25 minutes.
      for (var m = 1; m <= 25; m++) {
        now = now.add(const Duration(minutes: 1));
        await fix(12.0 + (m.isEven ? 0.0009 : 0), 77.0);
      }
      expect(session.sharing, LiveSharing.asleep);
      final before = sent();
      now = now.add(const Duration(minutes: 1));
      await fix(12.0005, 77.0);
      expect(sent(), before);
      // The stream stays, to notice a move.
      expect(location.listening, isTrue);
    });

    test('wakes and sends at once on a move of more than 200 m', () async {
      await session.start();
      await pumpEventQueue();
      await fix(12.0, 77.0);
      now = now.add(const Duration(minutes: 21));
      await fix(12.0001, 77.0);
      expect(session.sharing, LiveSharing.asleep);
      final before = sent();
      now = now.add(const Duration(seconds: 1));
      await fix(12.003, 77.0); // About 330 m.
      expect(session.sharing, LiveSharing.on);
      expect(sent(), before + 1);
    });

    test('"Share now" wakes it by hand', () async {
      await session.start();
      await pumpEventQueue();
      await fix(12.0, 77.0);
      now = now.add(const Duration(minutes: 21));
      await fix(12.0001, 77.0);
      expect(session.sharing, LiveSharing.asleep);
      final before = sent();
      session.shareNow();
      expect(session.sharing, LiveSharing.on);
      expect(sent(), before + 1);
      // The still clock starts over.
      now = now.add(const Duration(minutes: 5));
      await fix(12.0001, 77.0);
      expect(session.sharing, LiveSharing.on);
    });

    test('never sleeps while creeping forward in traffic', () async {
      await session.start();
      await pumpEventQueue();
      // About 250 m a minute (15 km/h) for an hour.
      for (var m = 0; m <= 60; m++) {
        now = now.add(const Duration(minutes: 1));
        await fix(12.0 + m * 0.00225, 77.0);
        expect(session.sharing, LiveSharing.on, reason: 'minute $m');
      }
    });

    test('distance is injectable', () async {
      final s = fakeSession(
          location: location,
          channels: channels,
          rides: () => [fakeRide()],
          clock: () => now,
          metersBetween: (_, __) => 0);
      await s.start();
      await pumpEventQueue();
      // Far apart on the map, but "0 m" says still.
      location.fixes.add((lat: 10.0, lng: 70.0));
      await pumpEventQueue();
      now = now.add(const Duration(minutes: 21));
      location.fixes.add((lat: 20.0, lng: 80.0));
      await pumpEventQueue();
      expect(s.sharing, LiveSharing.asleep);
      s.stop();
    });

    testWidgets('the heartbeat notices a phone that sends no fixes',
        (tester) async {
      await session.start();
      await tester.pump();
      location.fixes.add((lat: 12.0, lng: 77.0));
      await tester.pump();
      now = now.add(const Duration(minutes: 21));
      await tester.pump(LiveRideSession.heartbeat);
      expect(session.sharing, LiveSharing.asleep);
      session.stop();
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('the card and the full map say so', (tester) async {
      phone(tester);
      GroupLiveMapScreen.showGoogleMap = false;
      addTearDown(() => GroupLiveMapScreen.showGoogleMap = true);
      LiveMapView.builder = (_, data) => const ColoredBox(color: Colors.grey);
      await session.start();
      await tester.pump();
      location.fixes.add((lat: 12.0, lng: 77.0));
      await tester.pump();
      now = now.add(const Duration(minutes: 21));
      location.fixes.add((lat: 12.0001, lng: 77.0));
      await tester.pump(const Duration(seconds: 2));
      expect(session.sharing, LiveSharing.asleep);

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ColoredBox(
            color: Colors.black,
            child: LiveRidePanel(
              rideId: 'ride-1',
              riders: 2,
              session: session,
              onOpenMap: () {},
              onShowRider: (_) {},
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(find.text("You've stopped. Sharing resumes when you move."),
          findsOneWidget);
      await tester.tap(find.text('Share now'));
      await tester.pump();
      expect(session.sharing, LiveSharing.on);
      expect(find.byKey(const Key('live-asleep-line')), findsNothing);

      // Asleep again, on the full map: "Stopped" under me.
      now = now.add(const Duration(minutes: 21));
      location.fixes.add((lat: 12.0001, lng: 77.0));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: GroupLiveMapScreen(
            rideId: 'ride-1', ride: fakeRide(), currentUserId: 'me-1', session: session),
      ));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(session.sharing, LiveSharing.asleep);
      expect(find.byKey(const Key('live-me-stopped')), findsOneWidget);
      session.stop();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  });

  // ── The morning "moved" check ──────────────────────────────────────────

  group('moving start', () {
    late FakeLocation location;
    late DateTime now;
    late int reads;
    late List<(String, String, LivePoint?)> calls;
    late RestEndResult answer;
    late List<Map<String, dynamic>> rides;
    late LiveRideSession session;

    setUp(() {
      location = FakeLocation();
      // 06:30 India time.
      now = DateTime.utc(2026, 12, 13, 1);
      reads = 0;
      calls = [];
      answer = RestEndResult.unchanged;
      rides = [_resting()];
      session = fakeSession(
        location: location,
        channels: [],
        rides: () => rides,
        clock: () => now,
        readPosition: () async {
          reads++;
          return (lat: 12.5, lng: 75.9);
        },
        endRest: (id, reason, at) async {
          calls.add((id, reason, at));
          // The server has started it: my rides say so from now on.
          if (answer == RestEndResult.started) rides = [fakeRide()];
          return answer;
        },
      );
    });

    tearDown(() => session.stop());

    test('reads one position on start and sends "moved"', () async {
      await session.start();
      await pumpEventQueue();
      expect(reads, 1);
      expect(calls, [('ride-1', 'moved', (lat: 12.5, lng: 75.9))]);
      expect(location.requests, 0);
      expect(location.watches, 0);
    });

    test('nothing before 03:00 India time', () async {
      now = DateTime.utc(2026, 12, 12, 21); // 02:30 India time.
      await session.start();
      await pumpEventQueue();
      expect(await session.wakeIfMoved(), isFalse);
      expect(reads, 0);
      expect(calls, isEmpty);
      now = DateTime.utc(2026, 12, 12, 21, 31); // 03:01.
      await session.wakeIfMoved();
      expect(reads, 1);
    });

    test('nothing without permission, and never asks', () async {
      location.now = LiveLocationAccess.denied;
      await session.start();
      await pumpEventQueue();
      expect(await session.wakeIfMoved(rideId: 'ride-1'), isFalse);
      expect(reads, 0);
      expect(location.requests, 0);
      expect(location.settingsOpened, 0);
    });

    test('not twice in 10 minutes', () async {
      await session.start();
      await pumpEventQueue();
      expect(reads, 1);
      now = now.add(const Duration(minutes: 9));
      await session.wakeIfMoved();
      await session.refresh();
      await pumpEventQueue();
      expect(reads, 1);
      now = now.add(const Duration(minutes: 2));
      await session.wakeIfMoved();
      expect(reads, 2);
    });

    test('a host pause is never checked', () async {
      rides = [fakeRide(status: 'paused', extra: {'pauseReason': 'host'})];
      await session.start();
      await pumpEventQueue();
      expect(await session.wakeIfMoved(), isFalse);
      expect(reads, 0);
    });

    test('started: the ride is moving again', () async {
      answer = RestEndResult.started;
      rides = [_resting()];
      await session.start();
      await pumpEventQueue();
      expect(session.statusOf('ride-1'), 'ongoing');
      // And the session runs for it again.
      expect(session.rideId, 'ride-1');
    });

    test('says true when the server started it, for a reload', () async {
      location.now = LiveLocationAccess.denied;
      await session.start();
      await pumpEventQueue();
      location.now = LiveLocationAccess.granted;
      answer = RestEndResult.started;
      expect(await session.wakeIfMoved(rideId: 'ride-1'), isTrue);
    });

    test('India time ignores the phone zone', () {
      expect(LiveRideSession.indiaTime(DateTime.utc(2026, 12, 12, 21, 30)).hour, 3);
      expect(LiveRideSession.indiaTime(DateTime.utc(2026, 12, 12, 21, 29)).hour, 2);
    });
  });

  // ── Notifications ──────────────────────────────────────────────────────

  group('notifications', () {
    test('the four push types open the ride', () {
      for (final t in restPushTypes) {
        expect(pushTargetFor({'type': t, 'relatedId': 'ride-1', 'rideId': 'ride-1'}),
            const PushTarget(PushDestination.ride, 'ride-1'));
      }
      expect(pushTargetFor({'type': 'ride_rest'}),
          const PushTarget(PushDestination.none));
    });

    testWidgets('rows for the four types and an unknown one; a tap opens the ride',
        (tester) async {
      phone(tester);
      LiveRideSession.debugInstance = fakeSession(
          location: FakeLocation(now: LiveLocationAccess.denied),
          channels: [],
          rides: () => const []);
      final server = _Server(_resting())
        ..notifications = [
          {'id': 'n1', 'type': 'ride_rest', 'relatedId': 'ride-1',
            'title': 'Stopped for the day in Madikeri', 'message': 'Nobody has moved for 30 minutes.'},
          {'id': 'n2', 'type': 'ride_day_start', 'relatedId': 'ride-1',
            'title': 'Day 2 has started', 'message': 'Vikram is on the move.'},
          {'id': 'n3', 'type': 'ride_rest_reminder', 'relatedId': 'ride-1',
            'title': 'Riding today?', 'message': 'Day 2: Madikeri to Abbey Falls.'},
          {'id': 'n4', 'type': 'ride_finish_prompt', 'relatedId': 'ride-1',
            'title': 'Finish the ride?', 'message': 'Everyone has reached Coorg.'},
          {'id': 'n5', 'type': 'ride_something_new', 'relatedId': 'x',
            'title': 'Something new', 'message': 'From a later server.'},
        ];
      ApiService.debugAdapter = server;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const NotificationsScreen(),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Stopped for the day in Madikeri'), findsOneWidget);
      expect(find.text('Day 2 has started'), findsOneWidget);
      expect(find.text('Riding today?'), findsOneWidget);
      expect(find.text('Finish the ride?'), findsOneWidget);
      expect(find.text('Something new'), findsOneWidget);
      expect(find.byIcon(Icons.bedtime_rounded), findsOneWidget);
      expect(find.byIcon(Icons.play_circle_rounded), findsOneWidget);
      expect(find.byIcon(Icons.flag_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Finish the ride?'));
      await tester.pumpAndSettle();
      expect(find.byType(RideDetailsScreen), findsOneWidget);
    });
  });
}
