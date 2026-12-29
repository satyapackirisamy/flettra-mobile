import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/screens/group_live_map_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/services/offline_outbox.dart';
import 'package:flettra_mobile/src/services/offline_rides.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'live_fakes.dart';
import 'offline_rides_test.dart' show MemoryStorage;

class _Server implements HttpClientAdapter {
  _Server(this.ride);

  final Map<String, dynamic> ride;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    if (path == '/users/profile') return _json(200, _wrap({'id': 'me-1'}));
    if (path == '/rides/ride-1') return _json(200, _wrap(ride));
    return _json(404, {'message': 'not in this test: $path'});
  }

  Map<String, dynamic> _wrap(Object? data) =>
      {'success': true, 'data': data, 'timestamp': 'now'};

  ResponseBody _json(int status, Map<String, dynamic> body) =>
      ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}

void main() {
  late FakeLocation location;
  late List<FakeChannel> channels;
  late LiveRideSession session;

  setUp(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
            .accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    ApiService.wakeRetryPause = Duration.zero;
    GroupLiveMapScreen.showGoogleMap = false;
    location = FakeLocation();
    channels = [];
    OfflineRides.debugStorage = MemoryStorage();
    OfflineRides.probeEvery = null;
    OfflineRides.instance.debugReset();
    OfflineOutbox.instance.debugReset();
  });

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
    GroupLiveMapScreen.showGoogleMap = true;
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
    LiveRideSession.debugInstance = null;
    OfflineRides.debugStorage = null;
    OfflineRides.probeEvery = const Duration(seconds: 30);
    OfflineRides.instance.debugReset();
    OfflineOutbox.instance.debugReset();
  });

  // The live map's pulse never settles: pump a while instead.
  Future<void> pumpMap(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('with no signal, other riders show when they were last seen',
      (tester) async {
    try {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ride = fakeRide(status: 'ongoing', passengers: const [
        {'id': 'me-1', 'name': 'Me Rider'},
        {'id': 'u-2', 'name': 'Kabir N'},
      ]);
      session = fakeSession(
          location: location,
          channels: channels,
          rides: () => [ride],
          clock: () => tester.binding.clock.now());
      LiveRideSession.debugInstance = session;
      ApiService.debugAdapter = _Server(ride);
      await session.start();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: GroupLiveMapScreen(
          rideId: 'ride-1',
          ride: ride,
          currentUserId: 'me-1',
          session: session,
          signalClock: () => tester.binding.clock.now(),
        ),
      ));
      await pumpMap(tester);
      channels.last.receive('memberLocations', [
        {
          'userId': 'u-2',
          'name': 'Kabir N',
          'lat': 12.9,
          'lng': 77.6,
          'updatedAt': tester.binding.clock.now().toUtc().toIso8601String(),
        },
      ]);
      await pumpMap(tester);

      // Connected: nothing about when.
      expect(find.byKey(const ValueKey('live-seen-u-2')), findsNothing);
      expect(find.byKey(const Key('offline-banner')), findsNothing);

      // Twelve minutes on with nothing heard, and the server out of reach.
      await tester.pump(const Duration(minutes: 12));
      OfflineRides.instance.serving.value = OfflineReason.noSignal;
      await pumpMap(tester);

      expect(find.text('No signal. Showing your saved ride.'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('live-seen-u-2'))).data,
          '12 min ago');

      // Back in reach: the banner and the age both go.
      OfflineRides.instance.reached();
      await pumpMap(tester);
      expect(find.byKey(const Key('offline-banner')), findsNothing);
      expect(find.byKey(const ValueKey('live-seen-u-2')), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox());
      session.stop();
      await pumpMap(tester);
    }
  });
}
