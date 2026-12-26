import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/screens/ride_details_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/live/live_map_view.dart';
import 'package:flettra_mobile/src/widgets/motion.dart';
import 'package:flettra_mobile/src/widgets/skeleton.dart' show RidePageSkeleton, SkeletonGroup;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'live_fakes.dart';

/// Answers what the ride page asks for.
class _Server implements HttpClientAdapter {
  _Server(this.ride);

  final Map<String, dynamic> ride;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    if (path == '/users/profile') return _ok({'id': 'me-1', 'name': 'Me Rider'});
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

/// The ride page grows out of a card with its header already final, and
/// builds its sections and map (a platform view) only once the growth is over.
void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    ApiService.wakeRetryPause = Duration.zero;
  });

  tearDown(() {
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
    LiveRideSession.debugInstance = null;
    LiveMapView.builder = LiveMapView.defaultBuilder;
  });

  testWidgets('header from the preview at once; sections and map after the grow',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final session = fakeSession(
        location: FakeLocation(now: LiveLocationAccess.denied),
        channels: [],
        rides: () => [fakeRide()]);
    LiveRideSession.debugInstance = session;
    ApiService.debugAdapter = _Server(fakeRide());
    var maps = 0;
    LiveMapView.builder = (_, data) {
      maps++;
      return const ColoredBox(key: Key('fake-map'), color: Colors.grey);
    };
    await session.start();

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Center(
          child: Builder(
            builder: (card) => TextButton(
              onPressed: () => Navigator.of(card).push(openCardRoute<void>(
                  RideDetailsScreen(rideId: 'ride-1', preview: fakeRide()),
                  from: card)),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    final title = find.text('Wayanad ride', skipOffstage: false);
    final cover = find.byWidgetPredicate(
        (w) => w is Hero && w.tag == 'ride-image-ride-1',
        skipOffstage: false);

    // The first frame of the push: the header is already the card's ride,
    // the live layout, at its final height. Only the sections below wait.
    await tester.pump();
    expect(title, findsOneWidget);
    expect(cover, findsOneWidget);
    final coverSize = tester.getSize(cover);
    final titleAt = tester.getTopLeft(title);
    expect(find.byType(SkeletonGroup, skipOffstage: false), findsOneWidget);
    expect(find.byKey(const ValueKey('sections'), skipOffstage: false),
        findsNothing);
    expect(find.byType(RidePageSkeleton, skipOffstage: false), findsNothing);

    // Part way through the growth, with the ride already loaded: still no
    // map, and the header has not moved.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    final route = ModalRoute.of(tester.element(find.byType(RideDetailsScreen)))!;
    expect(route.animation!.isCompleted, isFalse);
    expect(maps, 0);
    expect(find.byKey(const Key('fake-map')), findsNothing);
    expect(find.byKey(const ValueKey('sections')), findsNothing);

    // Done growing: the sections cross-fade in, the map last, and the
    // cover and title are where they were on the first frame.
    await tester.pump(const Duration(milliseconds: 300));
    expect(route.animation!.isCompleted, isTrue);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('sections')), findsOneWidget);
    expect(find.byKey(const Key('fake-map')), findsOneWidget);
    expect(maps, greaterThan(0));
    expect(tester.getSize(cover), coverSize);
    expect(tester.getTopLeft(title), titleAt);

    // Leave without waiting on the page's looping buttons.
    Navigator.of(tester.element(find.byType(RideDetailsScreen))).pop();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    session.stop();
  });
}
