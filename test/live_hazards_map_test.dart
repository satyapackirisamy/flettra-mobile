import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/screens/group_live_map_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/road_hazard.dart';
import 'package:flettra_mobile/src/widgets/live/hazard_card.dart';
import 'package:flettra_mobile/src/widgets/live/live_banners.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'live_fakes.dart';

/// A straight road north from Mysore: a kilometre is 1/111.2 of a degree.
const _start = (lat: 12.30, lng: 76.60);
({double lat, double lng}) _at(double km) => (lat: _start.lat + km / 111.2, lng: _start.lng);
final _route = fakePolyline([_at(0), _at(50), _at(100)]);

/// Answers what the map asks for about the ride itself.
class _Server implements HttpClientAdapter {
  _Server(this.ride);

  Map<String, dynamic> ride;
  final List<String> calls = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    calls.add('${options.method} $path');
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
  late FakeHazards hazards;
  late LiveRideSession session;
  late _Server server;

  Map<String, dynamic> ride({String status = 'ongoing', List<Map<String, dynamic>>? riders}) =>
      fakeRide(
        status: status,
        passengers: riders ??
            const [
              {'id': 'me-1', 'name': 'Me Rider'},
            ],
        extra: {'routePolyline': _route},
      );

  RoadHazard hazard(String id, double km,
          {bool mine = false,
          HazardKind kind = HazardKind.landslide,
          String? note,
          int confirmations = 0}) =>
      fakeHazard(
          id: id,
          lat: _at(km).lat,
          lng: _at(km).lng,
          mine: mine,
          kind: kind,
          note: note,
          confirmations: confirmations);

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
    hazards = FakeHazards();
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
  /// stops before it ends, so no heartbeat outlives it.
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

  Future<void> openMap(WidgetTester tester,
      {String status = 'ongoing',
      List<Map<String, dynamic>>? riders,
      bool riding = true,
      ({double lat, double lng})? me,
      DateTime Function()? clock}) async {
    // A little wider than a small phone: the test font is wider than the
    // app's, and the panel's own rows are not what is tested here.
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final r = ride(status: status, riders: riders);
    session = fakeSession(
        location: location,
        channels: channels,
        rides: () => riding ? [r] : const [],
        hazards: hazards,
        clock: clock);
    LiveRideSession.debugInstance = session;
    server = _Server(r);
    ApiService.debugAdapter = server;
    await session.start();
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: GroupLiveMapScreen(
          rideId: 'ride-1', ride: r, currentUserId: 'me-1', session: session),
    ));
    await pumpMap(tester);
    if (me != null) {
      location.fixes.add(me);
      await pumpMap(tester);
    }
  }

  final report = find.byKey(const Key('live-report-button'));
  final card = find.byType(HazardCard);

  group('the Report button', () {
    mapTest('is on the map of a ride I am riding: lime, with dark words',
        (tester) async {
      await openMap(tester);
      expect(report, findsOneWidget);
      expect(find.text('Report'), findsOneWidget);
      const c = FlettraColors.light;
      final fill = tester.widget<Container>(
          find.descendant(of: report, matching: find.byType(Container)).first);
      expect((fill.decoration! as BoxDecoration).color, c.highlight);
      expect(tester.widget<Text>(find.text('Report')).style!.color, c.onHighlight);
      // Above the panel, clear of the SOS button.
      final sos = tester.getRect(find.byKey(const Key('live-sos-button')));
      final button = tester.getRect(report);
      expect(button.top, greaterThan(sos.bottom));
      expect(button.height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    });

    mapTest('is there before the ride starts and while it is paused',
        (tester) async {
      await openMap(tester, status: 'paused');
      expect(find.byKey(const Key('live-read-only')), findsOneWidget);
      expect(report, findsOneWidget);
      // The read-only map reads the ride's hazards itself.
      expect(hazards.reads, 1);
    });

    mapTest('is not there for a ride that is over', (tester) async {
      await openMap(tester, status: 'completed');
      expect(report, findsNothing);
      expect(hazards.reads, 0);
    });

    mapTest('is not there for someone who is not on the ride', (tester) async {
      await openMap(tester, riding: false, riders: const [
        {'id': 'someone-else', 'name': 'Asha K'},
      ]);
      expect(report, findsNothing);
      expect(hazards.reads, 0);
    });
  });

  group('opening the map', () {
    mapTest("reads the ride's hazards again, so another rider's report shows without a relaunch",
        (tester) async {
      var now = DateTime(2026, 12, 20, 9, 30);
      await openMap(tester, clock: () => now);
      expect(hazards.reads, 1);
      expect(session.hazards!.active, isEmpty);

      // The map closes; the session rides on. Someone else reports one.
      await tester.pumpWidget(const SizedBox());
      await pumpMap(tester);
      hazards.list = [hazard('theirs', 30)];
      now = now.add(const Duration(minutes: 2));

      Future<void> reopen() async {
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          home: GroupLiveMapScreen(
              key: UniqueKey(),
              rideId: 'ride-1',
              ride: server.ride,
              currentUserId: 'me-1',
              session: session),
        ));
        await pumpMap(tester);
      }

      await reopen();
      expect(hazards.reads, 2);
      expect([for (final h in session.hazards!.active) h.id], ['theirs']);
      GroupLiveMapScreen.debugTapHazard('theirs');
      await pumpMap(tester);
      expect(card, findsOneWidget);

      // Straight back in: no second read so soon, and still the one report.
      await tester.pumpWidget(const SizedBox());
      await pumpMap(tester);
      await reopen();
      expect(hazards.reads, 2);
      expect(session.hazards!.active, hasLength(1));
    });
  });

  group('reporting', () {
    mapTest('from my shared position, without ever asking for location',
        (tester) async {
      await openMap(tester, me: _at(20));
      final asked = location.requests;
      await tester.tap(report);
      await pumpMap(tester);
      expect(find.text('Reporting at your position'), findsOneWidget);

      await tester.tap(find.byKey(const Key('hazard-kind-landslide')));
      await tester.enterText(find.byKey(const Key('hazard-note')), 'One lane open');
      await tester.pump();
      await tester.tap(find.byKey(const Key('hazard-submit')));
      await pumpMap(tester);

      final sent = hazards.reports.single;
      expect(sent.kind, HazardKind.landslide);
      expect(sent.note, 'One lane open');
      expect(sent.lat, _at(20).lat);
      expect(sent.lng, _at(20).lng);
      expect(sent.rideId, 'ride-1');
      expect(find.text('Reported. Riders on this road can see it now.'), findsOneWidget);
      expect(find.text('Report a hazard'), findsNothing);
      expect(session.hazards!.active.single.mine, isTrue);
      expect(location.requests, asked);
      expect(location.settingsOpened, 0);
    });

    mapTest('with location refused, it places the pin by hand and still never asks',
        (tester) async {
      location = FakeLocation(now: LiveLocationAccess.blocked);
      await openMap(tester);
      final asked = location.requests;
      await tester.tap(report);
      await pumpMap(tester);
      expect(find.text("Your position isn't known. Place the pin on the map."),
          findsOneWidget);
      await tester.tap(find.byKey(const Key('hazard-kind-road_closed')));
      await tester.pump();
      await tester.tap(find.text('Place pin on the map'));
      await pumpMap(tester);

      // The sheet is away; the map is for moving under the pin.
      expect(find.text('Report a hazard'), findsNothing);
      expect(find.text('Move the map to the spot'), findsOneWidget);
      expect(find.byKey(const Key('hazard-centre-pin')), findsOneWidget);
      expect(report, findsNothing);
      expect(find.text('Share my location'), findsNothing);

      await tester.tap(find.byKey(const Key('hazard-placing-use')));
      await pumpMap(tester);
      // Back in the sheet, as it was, with the spot.
      expect(find.text('Reporting at the spot you picked'), findsOneWidget);
      expect(find.byKey(const Key('hazard-centre-pin')), findsNothing);
      await tester.tap(find.byKey(const Key('hazard-submit')));
      await pumpMap(tester);

      final sent = hazards.reports.single;
      expect(sent.kind, HazardKind.roadClosed);
      // Where the map was looking: its middle.
      expect(sent.lat, closeTo(20.5937, 0.0001));
      expect(sent.lng, closeTo(78.9629, 0.0001));
      expect(location.requests, asked);
      expect(location.settingsOpened, 0);
      expect(location.watches, 0);
    });

    mapTest('"Back" from placing the pin returns to the sheet as it was',
        (tester) async {
      await openMap(tester, status: 'paused');
      await tester.tap(report);
      await pumpMap(tester);
      await tester.tap(find.byKey(const Key('hazard-kind-animals')));
      await tester.enterText(find.byKey(const Key('hazard-note')), 'Elephants');
      await tester.pump();
      await tester.tap(find.byKey(const Key('hazard-submit')));
      await pumpMap(tester);
      expect(find.text('Move the map to the spot'), findsOneWidget);

      await tester.tap(find.byKey(const Key('hazard-placing-back')));
      await pumpMap(tester);
      expect(find.text('Report a hazard'), findsOneWidget);
      expect(find.text('Elephants'), findsOneWidget);
      expect(find.text('9/140'), findsOneWidget);
      expect(find.text('Place pin on the map'), findsOneWidget);
      expect(hazards.reports, isEmpty);
    });

    mapTest('one already reported nearby is confirmed instead, and says so',
        (tester) async {
      await openMap(tester, me: _at(20));
      hazards.mergeNext = true;
      await tester.tap(report);
      await pumpMap(tester);
      await tester.tap(find.byKey(const Key('hazard-kind-pothole')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('hazard-submit')));
      await pumpMap(tester);
      expect(find.text('Already reported nearby. Your confirmation was added.'),
          findsOneWidget);
    });
  });

  group('a hazard ahead', () {
    mapTest('gets a heads-up for the nearest one only', (tester) async {
      hazards.list = [
        hazard('near', 23, note: 'One lane open'),
        hazard('further', 24),
        hazard('behind', 10),
      ];
      await openMap(tester, me: _at(20));
      expect(find.byType(LiveHazardBanner), findsOneWidget);
      expect(find.text('Landslide 3 km ahead'), findsOneWidget);
      expect(find.text('One lane open'), findsOneWidget);
    });

    mapTest('none without my position, and none for one more than 5 km on',
        (tester) async {
      hazards.list = [hazard('near', 23)];
      await openMap(tester);
      expect(find.byType(LiveHazardBanner), findsNothing);
      location.fixes.add(_at(10));
      await pumpMap(tester);
      expect(find.byType(LiveHazardBanner), findsNothing);
      location.fixes.add(_at(18.2));
      await pumpMap(tester);
      expect(find.text('Landslide 5 km ahead'), findsOneWidget);
    });

    mapTest('closing it keeps it away for that hazard, and the next one shows',
        (tester) async {
      hazards.list = [hazard('near', 23), hazard('further', 24, kind: HazardKind.roadClosed)];
      await openMap(tester, me: _at(20));
      await tester.tap(find.bySemanticsLabel('Dismiss'));
      await pumpMap(tester);
      expect(find.text('Landslide 3 km ahead'), findsNothing);
      expect(find.text('Road closed 4 km ahead'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Dismiss'));
      await pumpMap(tester);
      expect(find.byType(LiveHazardBanner), findsNothing);
    });

    mapTest('"Show" opens its card, which takes the banner\'s place',
        (tester) async {
      hazards.list = [hazard('near', 23, note: 'One lane open', confirmations: 3)];
      await openMap(tester, me: _at(20));
      await tester.tap(find.text('Show'));
      await pumpMap(tester);
      expect(card, findsOneWidget);
      expect(find.text('Landslide, one lane open'), findsOneWidget);
      expect(find.text('3 km ahead · Vikram, 20 min ago'), findsOneWidget);
      expect(find.text('3 riders confirmed it'), findsOneWidget);
      expect(find.byType(LiveHazardBanner), findsNothing);
      // The card sits on the panel, under the Report button.
      expect(tester.getRect(card).top, greaterThan(tester.getRect(report).bottom));
      expect(tester.takeException(), isNull);
    });

    mapTest('one reported while I ride arrives over the room', (tester) async {
      await openMap(tester, me: _at(20));
      expect(find.byType(LiveHazardBanner), findsNothing);
      channels.single.receive('roadHazard', {
        'rideId': 'ride-1',
        'action': 'created',
        'hazard': hazardJson(hazard('new', 22, kind: HazardKind.accident)),
      });
      await pumpMap(tester);
      expect(find.text('Accident 2 km ahead'), findsOneWidget);
    });
  });

  group("a hazard's card", () {
    mapTest('a tap on the marker opens it, and a second tap closes it',
        (tester) async {
      hazards.list = [hazard('a', 10)];
      await openMap(tester, me: _at(20));
      GroupLiveMapScreen.debugTapHazard('a');
      await pumpMap(tester);
      expect(card, findsOneWidget);
      expect(find.text('10 km behind · Vikram, 20 min ago'), findsOneWidget);
      expect(find.text('Be the first to confirm'), findsOneWidget);
      GroupLiveMapScreen.debugTapHazard('a');
      await pumpMap(tester);
      expect(card, findsNothing);
    });

    mapTest('"Still there" shows at once and is sent', (tester) async {
      hazards.list = [hazard('a', 30, confirmations: 1)];
      await openMap(tester, me: _at(20));
      GroupLiveMapScreen.debugTapHazard('a');
      await pumpMap(tester);
      await tester.tap(find.byKey(const Key('hazard-still-there')));
      await tester.pump();
      expect(find.text('2 riders confirmed it'), findsOneWidget);
      await pumpMap(tester);
      expect(hazards.confirms, ['a']);
      expect(tester.widget<HazardCard>(card).hazard.myVote, HazardVote.confirm);
    });

    mapTest('"Cleared" that takes it down closes the card with a word',
        (tester) async {
      hazards.list = [hazard('a', 30)];
      hazards.clearTips = true;
      await openMap(tester, me: _at(20));
      GroupLiveMapScreen.debugTapHazard('a');
      await pumpMap(tester);
      await tester.tap(find.byKey(const Key('hazard-cleared')));
      await pumpMap(tester);
      expect(hazards.clears, ['a']);
      expect(card, findsNothing);
      expect(find.text('Cleared. Thanks for checking.'), findsOneWidget);
    });

    mapTest('goes back as it was, with the reason, when it cannot be saved',
        (tester) async {
      hazards.list = [hazard('a', 30, confirmations: 1)];
      await openMap(tester, me: _at(20));
      GroupLiveMapScreen.debugTapHazard('a');
      await pumpMap(tester);
      hazards.failNext = DioException(
          requestOptions: RequestOptions(path: '/road-hazards/a/confirm'),
          type: DioExceptionType.connectionError);
      await tester.tap(find.byKey(const Key('hazard-still-there')));
      await pumpMap(tester);
      expect(find.text('1 rider confirmed it'), findsOneWidget);
      expect(tester.widget<HazardCard>(card).hazard.myVote, isNull);
      expect(find.text("Couldn't save that. Check your connection and try again."),
          findsOneWidget);
    });

    mapTest('closes when others clear the hazard', (tester) async {
      hazards.list = [hazard('a', 30)];
      await openMap(tester, me: _at(20));
      GroupLiveMapScreen.debugTapHazard('a');
      await pumpMap(tester);
      expect(card, findsOneWidget);
      channels.single
          .receive('roadHazard', {'rideId': 'ride-1', 'action': 'cleared', 'id': 'a'});
      await pumpMap(tester);
      expect(card, findsNothing);
    });

    mapTest('my own report can be removed, after a check', (tester) async {
      hazards.list = [hazard('mine', 30, mine: true)];
      await openMap(tester, me: _at(20));
      GroupLiveMapScreen.debugTapHazard('mine');
      await pumpMap(tester);
      expect(find.text('Still there'), findsNothing);
      expect(find.text('10 km ahead · You, 20 min ago'), findsOneWidget);

      await tester.tap(find.byKey(const Key('hazard-remove')));
      await pumpMap(tester);
      expect(find.text('Remove this report?'), findsOneWidget);
      // Styled as the app's other destructive checks: no filled lime button,
      // "Remove" in the danger colour, "Keep" quiet, both on one line.
      final keep = find.byKey(const Key('hazard-remove-keep'));
      final confirm = find.byKey(const Key('hazard-remove-confirm'));
      expect(find.byType(FilledButton), findsNothing);
      expect(tester.widget(keep), isA<TextButton>());
      expect(tester.widget(confirm), isA<TextButton>());
      const c = FlettraColors.light;
      expect(
          tester
              .widget<TextButton>(confirm)
              .style!
              .foregroundColor!
              .resolve(const <WidgetState>{}),
          c.bad);
      expect(tester.widget<TextButton>(keep).style, isNull);
      expect(tester.getCenter(keep).dy, tester.getCenter(confirm).dy);
      expect(tester.getCenter(keep).dx, lessThan(tester.getCenter(confirm).dx));
      await tester.tap(find.text('Keep'));
      await pumpMap(tester);
      expect(hazards.removals, isEmpty);
      expect(card, findsOneWidget);

      await tester.tap(find.byKey(const Key('hazard-remove')));
      await pumpMap(tester);
      await tester.tap(find.text('Remove'));
      await pumpMap(tester);
      expect(hazards.removals, ['mine']);
      expect(card, findsNothing);
      expect(find.text('Report removed'), findsOneWidget);
    });

    mapTest('on a paused ride it works from the map\'s own reading',
        (tester) async {
      hazards.list = [hazard('a', 30)];
      await openMap(tester, status: 'paused');
      expect(session.hazards, isNull);
      GroupLiveMapScreen.debugTapHazard('a');
      await pumpMap(tester);
      // No position on a paused ride: who and when, without a distance.
      expect(find.text('Vikram, 20 min ago'), findsOneWidget);
      await tester.tap(find.byKey(const Key('hazard-cleared')));
      await pumpMap(tester);
      expect(hazards.clears, ['a']);
      expect(find.text('You marked it cleared. It goes once more riders agree.'),
          findsOneWidget);
    });
  });
}
