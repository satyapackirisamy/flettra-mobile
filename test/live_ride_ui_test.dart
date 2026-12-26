import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/screens/group_live_map_screen.dart';
import 'package:flettra_mobile/src/screens/ride_details_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/live/live_float_window.dart';
import 'package:flettra_mobile/src/widgets/live/live_map_view.dart';
import 'package:flettra_mobile/src/widgets/ride/ride_action_buttons.dart';
import 'package:flettra_mobile/src/widgets/motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;
import 'package:shared_preferences/shared_preferences.dart';

import 'live_fakes.dart';

/// Answers what the ride page and the ride chat ask for.
class _Server implements HttpClientAdapter {
  _Server(this.ride);

  Map<String, dynamic> ride;
  final List<String> posts = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    if (options.method == 'POST') posts.add(path);
    if (path == '/users/profile') return _ok({'id': 'me-1', 'name': 'Me Rider'});
    if (path == '/rides/ride-1/chat/read') {
      ride = {...ride, 'unreadChatCount': 0};
      return _ok({'unreadChatCount': 0});
    }
    if (path == '/rides/ride-1') return _ok(ride);
    if (path == '/rides/my-request/ride-1') return _ok(null);
    if (path == '/chat/ride/ride-1') return _ok(<dynamic>[]);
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

  group('Chat tile count', () {
    Future<void> tile(WidgetTester tester, int n) => tester.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                child: RideActionButtons(
                  unreadChat: n,
                  onChat: () {},
                  onExpenses: () {},
                  onRiders: () {},
                ),
              ),
            ),
          ),
        ));

    testWidgets('shows the count with a label, 99+ above 99, nothing at 0',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await tile(tester, 3);
      expect(find.text('3'), findsOneWidget);
      expect(find.bySemanticsLabel('Chat, 3 new messages'), findsOneWidget);

      await tile(tester, 1);
      expect(find.bySemanticsLabel('Chat, 1 new message'), findsOneWidget);

      await tile(tester, 140);
      expect(find.text('99+'), findsOneWidget);

      await tile(tester, 0);
      expect(find.byKey(const Key('ride-action-badge')), findsNothing);
      expect(find.bySemanticsLabel('Chat'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('opening the ride chat marks it read and clears the count',
        (tester) async {
      phone(tester);
      final server = _Server(fakeRide(
          status: 'scheduled', extra: {'unreadChatCount': 3, 'departureDate': '2026-12-20'}));
      ApiService.debugAdapter = server;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const RideDetailsScreen(rideId: 'ride-1'),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ride-action-badge')), findsOneWidget);
      expect(find.text('3'), findsOneWidget);

      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();
      expect(server.posts, contains('/rides/ride-1/chat/read'));

      Navigator.of(tester.element(find.text('No messages yet'))).pop();
      await tester.pumpAndSettle();
      // The page's read marker goes out as the chat closes; let it land.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('ride-action-badge')), findsNothing);
      // Marked read again on the way out, for what came while it was open.
      expect(server.posts.where((p) => p == '/rides/ride-1/chat/read').length,
          greaterThanOrEqualTo(2));
    });
  });

  group('floating live map', () {
    testWidgets('floats over other screens and steps aside on the ride page',
        (tester) async {
      phone(tester);
      final location = FakeLocation(now: LiveLocationAccess.denied);
      final channels = <FakeChannel>[];
      final session = fakeSession(
          location: location, channels: channels, rides: () => [fakeRide()]);
      LiveRideSession.debugInstance = session;
      ApiService.debugAdapter = _Server(fakeRide());
      // A stand-in map, so the window's map part can be seen.
      LiveMapView.builder = (_, data) => ColoredBox(
          key: Key('fake-map-${data.compact ? 'small' : 'card'}'),
          color: Colors.grey);

      final opened = <String>[];
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: LiveFloatHost(
          onOpen: (_, ride) => opened.add('${ride['id']}'),
          child: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.push(context,
                      fadeThroughRoute(const RideDetailsScreen(rideId: 'ride-1'))),
                  child: const Text('open ride'),
                ),
              ),
            ),
          ),
        ),
      ));
      await session.start();
      await tester.pumpAndSettle();

      final window = find.byKey(const Key('live-float-window'));
      expect(window, findsOneWidget);
      expect(find.byKey(const Key('fake-map-small')), findsOneWidget);

      // Tapping it opens the full map for the ride.
      await tester.tap(find.text('Wayanad ride'));
      expect(opened, ['ride-1']);

      // On the ride's own page it goes away; the page has its own map.
      await tester.tap(find.text('open ride'));
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      expect(find.byKey(const Key('fake-map-card')), findsOneWidget);
      expect(find.byKey(const Key('fake-map-small')), findsNothing);

      // Back again, it returns.
      Navigator.of(tester.element(find.byType(RideDetailsScreen))).pop();
      await tester.pumpAndSettle();
      expect(window, findsOneWidget);

      // Closing hides it without stopping the ride's session.
      await tester.tap(find.bySemanticsLabel('Hide map window'));
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      expect(session.active, isTrue);

      // Typing: it steps aside until the keyboard goes.
      session.restoreFloat('ride-1');
      await tester.pumpAndSettle();
      expect(window, findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(window, findsOneWidget);

      // It never asked for location.
      expect(location.requests, 0);
      session.stop();
      await tester.pumpAndSettle();
    });

    group('after the rider closes it', () {
      // The page, the full map and the window, with the home screen under.
      Future<LiveRideSession> app(WidgetTester tester) async {
        phone(tester);
        GroupLiveMapScreen.showGoogleMap = false;
        addTearDown(() => GroupLiveMapScreen.showGoogleMap = true);
        final session = fakeSession(
            location: FakeLocation(now: LiveLocationAccess.denied),
            channels: [],
            rides: () => [fakeRide()]);
        LiveRideSession.debugInstance = session;
        ApiService.debugAdapter = _Server(fakeRide());
        LiveMapView.builder = (_, data) => const ColoredBox(color: Colors.grey);
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          home: LiveFloatHost(
            onOpen: (navigator, ride) => navigator.push(slideUpRoute(
                GroupLiveMapScreen(rideId: '${ride['id']}', ride: ride, session: session))),
            child: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => Navigator.push(
                        context,
                        fadeThroughRoute(
                            RideDetailsScreen(rideId: 'ride-1', preview: fakeRide()))),
                    child: const Text('open ride'),
                  ),
                ),
              ),
            ),
          ),
        ));
        await session.start();
        await tester.pumpAndSettle();
        return session;
      }

      final window = find.byKey(const Key('live-float-window'));

      // The full map's pulse never settles: pump a while instead.
      Future<void> settle(WidgetTester tester) async {
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> close(WidgetTester tester) async {
        expect(window, findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Hide map window'));
        await settle(tester);
        expect(window, findsNothing);
      }

      Future<void> pop(WidgetTester tester, Finder on) async {
        Navigator.of(tester.element(on)).pop();
        await settle(tester);
      }

      testWidgets('stays away while browsing, back after the ride and its map',
          (tester) async {
        final session = await app(tester);
        for (var round = 0; round < 2; round++) {
          await close(tester);
          // Browsing on, another ride's map included: it stays closed.
          session.restoreFloat('ride-2');
          await settle(tester);
          expect(window, findsNothing);

          await tester.tap(find.text('open ride'));
          await settle(tester);
          await tester.tap(find.byKey(const Key('live-mini-map')));
          await settle(tester);
          expect(find.byType(GroupLiveMapScreen), findsOneWidget);
          expect(window, findsNothing);
          await pop(tester, find.byType(GroupLiveMapScreen));
          expect(window, findsNothing);
          await pop(tester, find.byType(RideDetailsScreen));
          expect(window, findsOneWidget, reason: 'round $round');
        }
        session.stop();
        await settle(tester);
      });

      testWidgets('back after the map, on a ride page already open',
          (tester) async {
        final session = await app(tester);
        await tester.tap(find.text('open ride'));
        await settle(tester);
        // Another page over the ride's: the window shows there and is closed.
        Navigator.of(tester.element(find.byType(RideDetailsScreen))).push(
            fadeThroughRoute(const Scaffold(body: Text('rider profile'))));
        await settle(tester);
        await close(tester);
        await pop(tester, find.text('rider profile'));

        await tester.tap(find.byKey(const Key('live-mini-map')));
        await settle(tester);
        await pop(tester, find.byType(GroupLiveMapScreen));
        await pop(tester, find.byType(RideDetailsScreen));
        expect(window, findsOneWidget);
        session.stop();
        await settle(tester);
      });

      testWidgets('back after the full map opened from the window itself',
          (tester) async {
        final session = await app(tester);
        await close(tester);
        // Shown again some other way (the ride page), then opened.
        session.restoreFloat('ride-1');
        await settle(tester);
        await tester.tap(find.text('Wayanad ride'));
        await settle(tester);
        expect(find.byType(GroupLiveMapScreen), findsOneWidget);
        expect(window, findsNothing);
        await pop(tester, find.byType(GroupLiveMapScreen));
        expect(window, findsOneWidget);
        session.stop();
        await settle(tester);
      });

      testWidgets('back after the full map, closed while the map was open',
          (tester) async {
        final session = await app(tester);
        await tester.tap(find.text('Wayanad ride'));
        await settle(tester);
        // Closed from elsewhere while the map is up (a push opened it, say).
        session.dismissFloat();
        await pop(tester, find.byType(GroupLiveMapScreen));
        expect(window, findsOneWidget);
        session.stop();
        await settle(tester);
      });
    });

    testWidgets('stays off over a dialog', (tester) async {
      phone(tester);
      final session = fakeSession(
          location: FakeLocation(now: LiveLocationAccess.denied),
          channels: [],
          rides: () => [fakeRide()]);
      LiveRideSession.debugInstance = session;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: LiveFloatHost(
          onOpen: (_, __) {},
          child: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => const AlertDialog(content: Text('hello'))),
                  child: const Text('dialog'),
                ),
              ),
            ),
          ),
        ),
      ));
      await session.start();
      await tester.pumpAndSettle();
      final window = find.byKey(const Key('live-float-window'));
      expect(window, findsOneWidget);

      await tester.tap(find.text('dialog'));
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      session.stop();
      await tester.pumpAndSettle();
    });
  });

  group('floating window bounds', () {
    test('never an empty range, however little room there is', () {
      for (final mq in [
        const MediaQueryData(size: Size(390, 844), viewPadding: EdgeInsets.only(top: 47, bottom: 34)),
        // Landscape with the keyboard up: almost no height left.
        const MediaQueryData(
            size: Size(844, 390),
            viewPadding: EdgeInsets.only(left: 47, right: 47, bottom: 21),
            viewInsets: EdgeInsets.only(bottom: 300)),
        const MediaQueryData(size: Size(100, 100)),
      ]) {
        final b = floatWindowBounds(mq);
        expect(b.maxLeft, greaterThanOrEqualTo(b.minLeft));
        expect(b.maxTop, greaterThanOrEqualTo(b.minTop));
        expect(() => 1000.0.clamp(b.minTop, b.maxTop), returnsNormally);
      }
    });

    test('keeps clear of the notch at the sides', () {
      final b = floatWindowBounds(const MediaQueryData(
          size: Size(844, 390),
          viewPadding: EdgeInsets.only(left: 47, right: 47)));
      expect(b.minLeft, 47);
      expect(b.maxLeft, 844 - 47 - LiveFloatWindow.width);
    });
  });

  group('the card on the ride page', () {
    testWidgets('a member of a moving ride gets the small map and the count',
        (tester) async {
      phone(tester);
      final location = FakeLocation(now: LiveLocationAccess.denied);
      final session = fakeSession(
          location: location, channels: [], rides: () => [fakeRide()]);
      LiveRideSession.debugInstance = session;
      ApiService.debugAdapter = _Server(fakeRide());
      LiveMapView.builder = (_, data) =>
          ColoredBox(key: Key('fake-map-${data.markers.length}'), color: Colors.grey);
      await session.start();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const RideDetailsScreen(rideId: 'ride-1'),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Open live map'), findsNothing);
      expect(find.text('0 of 2 sharing'), findsOneWidget);
      expect(find.text('Turn on location to share yours'), findsOneWidget);
      // Shown, never asked for until tapped.
      expect(location.requests, 0);
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      expect(location.requests, 1);

      session.debugReceive('rideSos', {
        'rideId': 'ride-1',
        'userId': 'host-1',
        'name': 'Vikram S',
        'lat': null,
        'lng': null,
        'at': DateTime.now().toUtc().toIso8601String(),
      });
      await tester.pumpAndSettle();
      expect(find.text('SOS from Vikram'), findsOneWidget);
      expect(find.text('Show on map'), findsOneWidget);

      // My own SOS says so, with nothing to find on the map.
      session.debugReceive('rideSos', {
        'rideId': 'ride-1',
        'userId': 'me-1',
        'name': 'Me Rider',
        'lat': null,
        'lng': null,
        'at': DateTime.now().toUtc().toIso8601String(),
      });
      await tester.pumpAndSettle();
      expect(find.text('You sent an SOS'), findsOneWidget);
      expect(find.text('Show on map'), findsNothing);
      session.stop();
      await tester.pumpAndSettle();
    });

    testWidgets('a paused ride keeps the button', (tester) async {
      phone(tester);
      ApiService.debugAdapter = _Server(fakeRide(status: 'paused'));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const RideDetailsScreen(rideId: 'ride-1'),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Open live map'), findsOneWidget);
      // No "n of m sharing" count; the card says why instead.
      expect(find.textContaining(RegExp(r'\d+ of \d+ sharing')), findsNothing);
      expect(find.byKey(const Key('live-paused-line')), findsOneWidget);
    });
  });

  // The live map's pulse never settles: pump a while instead.
  Future<void> pumpMap(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  group('status changes', () {
    testWidgets('the ride page reloads when the session hears a new status',
        (tester) async {
      phone(tester);
      final session = fakeSession(
          location: FakeLocation(now: LiveLocationAccess.denied),
          channels: [],
          rides: () => [fakeRide()]);
      LiveRideSession.debugInstance = session;
      final server = _Server(fakeRide());
      ApiService.debugAdapter = server;
      LiveMapView.builder = (_, data) => const ColoredBox(color: Colors.grey);
      await session.start();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const RideDetailsScreen(rideId: 'ride-1'),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('live-paused-line')), findsNothing);

      // The host pauses: the server says so, and so does the room.
      server.ride = fakeRide(status: 'paused');
      session.noteStatus('ride-1', 'paused');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('live-paused-line')), findsOneWidget);
      expect(find.text('Paused'), findsWidgets);
      session.stop();
      await tester.pumpAndSettle();
    });

    testWidgets('the full map turns read-only on pause and live on resume',
        (tester) async {
      phone(tester);
      GroupLiveMapScreen.showGoogleMap = false;
      addTearDown(() => GroupLiveMapScreen.showGoogleMap = true);
      final location = FakeLocation();
      var rides = [fakeRide()];
      final session = fakeSession(
          location: location, channels: [], rides: () => rides);
      LiveRideSession.debugInstance = session;
      final server = _Server(fakeRide());
      ApiService.debugAdapter = server;
      await session.start();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: GroupLiveMapScreen(
            rideId: 'ride-1', ride: fakeRide(), currentUserId: 'me-1', session: session),
      ));
      await pumpMap(tester);
      expect(find.byKey(const Key('live-sos-button')), findsOneWidget);
      expect(find.text('Share my location'), findsOneWidget);
      expect(location.listening, isTrue);

      server.ride = fakeRide(status: 'paused');
      rides = [fakeRide(status: 'paused')];
      session.noteStatus('ride-1', 'paused');
      await pumpMap(tester);
      expect(find.byKey(const Key('live-sos-button')), findsNothing);
      expect(find.text('Share my location'), findsNothing);
      expect(find.byKey(const Key('live-read-only')), findsOneWidget);
      expect(location.listening, isFalse);

      server.ride = fakeRide();
      rides = [fakeRide()];
      session.noteStatus('ride-1', 'ongoing');
      await pumpMap(tester);
      expect(find.byKey(const Key('live-sos-button')), findsOneWidget);
      expect(find.byKey(const Key('live-read-only')), findsNothing);
      expect(location.listening, isTrue);

      await tester.pumpWidget(const SizedBox());
      session.stop();
      await pumpMap(tester);
    });

    testWidgets('a stale ongoing ride handed to the map opens read-only',
        (tester) async {
      phone(tester);
      GroupLiveMapScreen.showGoogleMap = false;
      addTearDown(() => GroupLiveMapScreen.showGoogleMap = true);
      final location = FakeLocation();
      final session = fakeSession(
          location: location, channels: [], rides: () => [fakeRide(status: 'paused')]);
      LiveRideSession.debugInstance = session;
      ApiService.debugAdapter = _Server(fakeRide(status: 'paused'));
      await session.start();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        // The ride page's old copy still says ongoing.
        home: GroupLiveMapScreen(
            rideId: 'ride-1', ride: fakeRide(), currentUserId: 'me-1', session: session),
      ));
      await pumpMap(tester);
      expect(find.byKey(const Key('live-sos-button')), findsNothing);
      expect(find.byKey(const Key('live-read-only')), findsOneWidget);
      expect(location.watches, 0);
      await tester.pumpWidget(const SizedBox());
      session.stop();
      await pumpMap(tester);
    });
  });

  testWidgets('the floating window stays off a task slid up, and comes back',
      (tester) async {
    phone(tester);
    final session = fakeSession(
        location: FakeLocation(now: LiveLocationAccess.denied),
        channels: [],
        rides: () => [fakeRide()]);
    LiveRideSession.debugInstance = session;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: LiveFloatHost(
        onOpen: (_, __) {},
        child: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.push(
                    context,
                    slideUpRoute(const Scaffold(
                        body: Align(
                            alignment: Alignment.bottomCenter,
                            child: Text('Save vehicle'))))),
                child: const Text('add vehicle'),
              ),
            ),
          ),
        ),
      ),
    ));
    await session.start();
    await tester.pumpAndSettle();
    final window = find.byKey(const Key('live-float-window'));
    expect(window, findsOneWidget);

    await tester.tap(find.text('add vehicle'));
    await tester.pumpAndSettle();
    expect(window, findsNothing);

    Navigator.of(tester.element(find.text('Save vehicle'))).pop();
    await tester.pumpAndSettle();
    expect(window, findsOneWidget);
    session.stop();
    await tester.pumpAndSettle();
  });

  test("the window's first camera already takes in the route", () {
    final route = [(lat: 12.0, lng: 77.0), (lat: 12.5, lng: 77.6), (lat: 13.0, lng: 78.0)];
    final cam = liveCameraFor(route, const Size(132, 112))!;
    expect(cam.target.latitude, closeTo(12.5, 0.02));
    expect(cam.target.longitude, closeTo(77.5, 0.001));
    // Whole route in view: a regional zoom, far from the country-wide 4-5.
    expect(cam.zoom, inInclusiveRange(5.5, 8));
    expect(cam.target, isNot(const LatLng(20.5937, 78.9629)));
    expect(liveCameraFor(const [], const Size(132, 112)), isNull);
  });
}
