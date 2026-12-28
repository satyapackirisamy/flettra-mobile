import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/screens/group_live_map_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/services/signal_speech.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/signal_models.dart';
import 'package:flettra_mobile/src/widgets/live/signal_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'live_fakes.dart';
import 'signal_fakes.dart';

/// A straight road north from Mysore: a kilometre is 1/111.2 of a degree.
const _start = (lat: 12.30, lng: 76.60);
({double lat, double lng}) _at(double km) => (lat: _start.lat + km / 111.2, lng: _start.lng);
final _route = fakePolyline([_at(0), _at(50), _at(100)]);

/// Answers what the map asks for about the ride itself.
class _Server implements HttpClientAdapter {
  _Server(this.ride);

  Map<String, dynamic> ride;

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
  late FakeSignals signals;
  late Map<String, dynamic> ride;
  late FakeSpeaker speaker;
  late SignalSpeech speech;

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
    signals = FakeSignals();
    speaker = FakeSpeaker();
    speech = SignalSpeech(speaker: speaker, appInFront: () => true);
  });

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
    GroupLiveMapScreen.showGoogleMap = true;
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
    LiveRideSession.debugInstance = null;
  });

  // The live map's pulse never settles: pump a while instead.
  Future<void> pumpMap(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// A map test: whatever happens in it, the map closes and the session
  /// stops before it ends, so no timer outlives it.
  void mapTest(String description, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(description, (tester) async {
        try {
          await body(tester);
        } finally {
          await tester.pumpWidget(const SizedBox());
          session.stop();
          await pumpMap(tester);
        }
      });

  Future<void> openMap(
    WidgetTester tester, {
    String status = 'ongoing',
    List<Map<String, dynamic>>? riders,
    bool riding = true,
    ({double lat, double lng})? me,
    bool screenReader = false,
  }) async {
    // A little wider than a small phone: the test font is wider than the
    // app's, and the panel's own rows are not what is tested here.
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (screenReader) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(
              disableAnimations: true, accessibleNavigation: true);
    }
    signals.clock = () => tester.binding.clock.now();
    final r = ride = fakeRide(
      status: status,
      passengers: riders ??
          const [
            {'id': 'me-1', 'name': 'Me Rider'},
            {'id': 'u-2', 'name': 'Priya N'},
          ],
      extra: {'routePolyline': _route},
    );
    session = fakeSession(
        location: location,
        channels: channels,
        rides: () => riding ? [r] : const [],
        clock: () => tester.binding.clock.now());
    LiveRideSession.debugInstance = session;
    ApiService.debugAdapter = _Server(r);
    await session.start();
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: GroupLiveMapScreen(
        rideId: 'ride-1',
        ride: r,
        currentUserId: 'me-1',
        session: session,
        signalApi: signals.api,
        signalSpeech: speech,
        signalClock: () => tester.binding.clock.now(),
      ),
    ));
    await pumpMap(tester);
    if (me != null) {
      location.fixes.add(me);
      await pumpMap(tester);
    }
  }

  RideSignal incoming(WidgetTester tester,
          {String id = 's-1',
          SignalKind kind = SignalKind.fuelStop,
          String senderId = 'host-1',
          String senderName = 'Arjun',
          double? km}) =>
      fakeSignal(
        id: id,
        kind: kind,
        senderId: senderId,
        senderName: senderName,
        at: tester.binding.clock.now(),
        lat: km == null ? null : _at(km).lat,
        lng: km == null ? null : _at(km).lng,
      );

  final button = find.byKey(const Key('live-signal-button'));
  final banner = find.byType(SignalBanner);
  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data!;

  group('the Signal button', () {
    mapTest('is on the map of a ride I am riding, clear of Report and SOS',
        (tester) async {
      await openMap(tester);
      expect(button, findsOneWidget);
      expect(find.text('Signal'), findsOneWidget);
      final signal = tester.getRect(button);
      final report = tester.getRect(find.byKey(const Key('live-report-button')));
      final sos = tester.getRect(find.byKey(const Key('live-sos-button')));
      expect(signal.height, greaterThanOrEqualTo(48));
      expect(signal.overlaps(report), isFalse);
      expect(signal.overlaps(sos), isFalse);
      // The signals of the last half hour are read as the map opens.
      expect(signals.reads, 1);
      expect(tester.takeException(), isNull);
    });

    mapTest('is there while the ride is paused', (tester) async {
      await openMap(tester, status: 'paused');
      expect(button, findsOneWidget);
      expect(signals.reads, 1);
    });

    for (final status in const ['scheduled', 'completed', 'cancelled']) {
      mapTest('is not there for a ride that is $status', (tester) async {
        await openMap(tester, status: status);
        expect(button, findsNothing);
        expect(signals.reads, 0);
      });
    }

    mapTest('is not there for someone who is not on the ride', (tester) async {
      await openMap(tester, riding: false, riders: const [
        {'id': 'someone-else', 'name': 'Asha K'},
      ]);
      expect(button, findsNothing);
      expect(signals.reads, 0);
    });

    mapTest('opens "Signal the group", and a tap goes out with where I am',
        (tester) async {
      await openMap(tester, me: _at(10));
      await tester.tap(button);
      await pumpMap(tester);
      expect(find.text('Signal the group'), findsOneWidget);

      await tester.tap(find.byKey(const Key('signal-regroup')));
      await tester.pump();
      expect(find.text('Sent: Regroup'), findsOneWidget);
      expect(signals.sent, isEmpty);

      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(signals.sent.single.kind, SignalKind.regroup);
      expect(signals.sent.single.lat, closeTo(_at(10).lat, 1e-6));
      expect(signals.sent.single.lng, closeTo(_at(10).lng, 1e-6));
      // My own signal is not a banner on my own map, and is not read to me.
      expect(banner, findsNothing);
      expect(speaker.said, isEmpty);
      expect(tester.takeException(), isNull);
    });

    mapTest('Undo on the map sends nothing', (tester) async {
      await openMap(tester);
      await tester.tap(button);
      await pumpMap(tester);
      await tester.tap(find.byKey(const Key('signal-fuel_stop')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('signal-undo')));
      await tester.pump(const Duration(seconds: 15));
      expect(signals.sent, isEmpty);
    });
  });

  group('a signal from someone else', () {
    mapTest('shows over the map with where they are from me, and is read aloud once',
        (tester) async {
      await openMap(tester, me: _at(10));
      expect(banner, findsNothing);

      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignal', signalJson(incoming(tester, km: 12)));
      await pumpMap(tester);
      expect(banner, findsOneWidget);
      expect(text(tester, 'signal-banner-title'), 'Arjun: Fuel stop');
      expect(text(tester, 'signal-banner-detail'), '2 km ahead of you · Just now');
      expect(speaker.said, ['Arjun says fuel stop']);

      // The live room says it again (a second connection): still said once.
      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignal', signalJson(incoming(tester, km: 12)));
      await pumpMap(tester);
      expect(banner, findsOneWidget);
      expect(speaker.said, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    mapTest('says "behind you" for a rider behind me', (tester) async {
      await openMap(tester, me: _at(10));
      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignal', signalJson(incoming(tester, km: 8.5)));
      await pumpMap(tester);
      expect(text(tester, 'signal-banner-detail'), '1.5 km behind you · Just now');
    });

    mapTest('leaves the distance out, and "Show on map", when nobody knows where they are',
        (tester) async {
      await openMap(tester, me: _at(10));
      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignal', signalJson(incoming(tester)));
      await pumpMap(tester);
      expect(text(tester, 'signal-banner-detail'), 'Just now');
      expect(find.byKey(const Key('signal-show-on-map')), findsNothing);
      expect(find.byKey(const Key('signal-got-it')), findsOneWidget);
    });

    mapTest('leaves the distance out when my own position is not known',
        (tester) async {
      await openMap(tester);
      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignal', signalJson(incoming(tester, km: 12)));
      await pumpMap(tester);
      expect(text(tester, 'signal-banner-detail'), 'Just now');
      // They can still be shown: the signal says where it was sent from.
      expect(find.byKey(const Key('signal-show-on-map')), findsOneWidget);
    });

    mapTest('"Got it" puts the banner away and tells the server', (tester) async {
      await openMap(tester, me: _at(10));
      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignal', signalJson(incoming(tester, km: 12)));
      await pumpMap(tester);
      await tester.tap(find.byKey(const Key('signal-got-it')));
      await pumpMap(tester);
      expect(banner, findsNothing);
      expect(signals.acked, ['s-1']);
      expect(tester.takeException(), isNull);
    });

    mapTest('"Show on map" keeps the banner and breaks nothing', (tester) async {
      await openMap(tester, me: _at(10));
      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignal', signalJson(incoming(tester, km: 12)));
      await pumpMap(tester);
      await tester.tap(find.byKey(const Key('signal-show-on-map')));
      await pumpMap(tester);
      expect(banner, findsOneWidget);
      expect(signals.acked, isEmpty);
      expect(tester.takeException(), isNull);
    });

    mapTest('a newer one takes its place, and each is read once', (tester) async {
      await openMap(tester, me: _at(10));
      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignal', signalJson(incoming(tester, km: 12)));
      await pumpMap(tester);
      await tester.pump(const Duration(seconds: 5));
      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignal',
          signalJson(incoming(tester,
              id: 's-2',
              kind: SignalKind.regroup,
              senderId: 'u-2',
              senderName: 'Priya',
              km: 9.2)));
      await pumpMap(tester);
      expect(banner, findsOneWidget);
      expect(text(tester, 'signal-banner-title'), 'Priya: Regroup');
      expect(text(tester, 'signal-banner-detail'), '800 m behind you · Just now');
      expect(speaker.said, ['Arjun says fuel stop', 'Priya says regroup']);
    });

    mapTest('goes by itself after about a minute', (tester) async {
      await openMap(tester, me: _at(10));
      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignal', signalJson(incoming(tester, km: 12)));
      await pumpMap(tester);
      await tester.pump(const Duration(seconds: 50));
      expect(banner, findsOneWidget);
      await tester.pump(const Duration(seconds: 12));
      await pumpMap(tester);
      expect(banner, findsNothing);
      expect(signals.acked, isEmpty);
    });

    mapTest('sent just before the map opened, it is there as the map opens',
        (tester) async {
      signals.recent = [
        fakeSignal(
            at: tester.binding.clock.now(),
            kind: SignalKind.needHelp,
            lat: _at(4).lat,
            lng: _at(4).lng),
      ];
      await openMap(tester, me: _at(10));
      expect(banner, findsOneWidget);
      expect(text(tester, 'signal-banner-title'), 'Arjun: Need help');
      expect(text(tester, 'signal-banner-detail'), '6 km behind you · Just now');
      expect(speaker.said, ['Arjun needs help']);
    });

    mapTest('with "Read signals aloud" off, the banner shows and nothing is said',
        (tester) async {
      await speech.setReadAloud(false);
      await openMap(tester, me: _at(10));
      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignal', signalJson(incoming(tester, km: 12)));
      await pumpMap(tester);
      expect(banner, findsOneWidget);
      expect(speaker.said, isEmpty);
    });

    mapTest('with a screen reader on, the banner is announced and the voice stays quiet',
        (tester) async {
      final handle = tester.ensureSemantics();
      await openMap(tester, me: _at(10), screenReader: true);
      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignal', signalJson(incoming(tester, km: 12)));
      await pumpMap(tester);
      expect(banner, findsOneWidget);
      expect(speaker.said, isEmpty);
      final node = tester.getSemantics(find.bySemanticsLabel(
          'Arjun: Fuel stop. 2 km ahead of you. Just now'));
      expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
      handle.dispose();
    });
  });

  group('my own signal', () {
    mapTest('shows who has it as each "Got it" comes in from the live room',
        (tester) async {
      await openMap(tester, me: _at(10));
      await tester.tap(button);
      await pumpMap(tester);
      await tester.tap(find.byKey(const Key('signal-all_good')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(text(tester, 'signal-sent-line'), 'Waiting for 3 riders');

      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignalAck', ackJson('mine-1', 'u-2', 'Priya'));
      await tester.pump();
      expect(text(tester, 'signal-sent-line'), 'Priya · 2 not yet');
      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignalAck', ackJson('mine-1', 'host-1', 'Arjun'));
      await tester.pump();
      expect(text(tester, 'signal-sent-line'), 'Priya, Arjun · 1 not yet');
      expect(tester.takeException(), isNull);
    });
  });

  group('when the ride ends', () {
    mapTest('the button and any banner go', (tester) async {
      await openMap(tester, me: _at(10));
      GroupLiveMapScreen.debugReceiveSignal(
          'rideSignal', signalJson(incoming(tester, km: 12)));
      await pumpMap(tester);
      expect(banner, findsOneWidget);

      // The host finishes the ride: the live room says so, and my rides do.
      ride['status'] = 'completed';
      session.noteStatus('ride-1', 'completed');
      await pumpMap(tester);
      expect(button, findsNothing);
      expect(banner, findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
