import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/ride_details_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/live/ride_chat_page.dart';
import 'package:flettra_mobile/src/widgets/ride/ride_bar_kind.dart';

const _rideId = 'ride-1';
const _hostId = 'host-1';
const _meId = 'me-1';

/// Answers what the ride page asks for, each answer inside `{success, data}`.
class _FakeServer implements HttpClientAdapter {
  _FakeServer({
    required this.ride,
    this.myRequest,
    this.joinStatus = 200,
    this.joinMessage,
    this.signedOut = false,
    this.failRideLoads = 0,
  });

  Map<String, dynamic> ride;
  Map<String, dynamic>? myRequest;

  /// What POST /rides/:id/request answers.
  int joinStatus;
  String? joinMessage;

  /// The profile call is refused, as for someone who opened a share link
  /// without signing in.
  bool signedOut;

  /// How many reads of the ride fail before one goes through.
  int failRideLoads;
  int rideLoads = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    if (path == '/users/profile') {
      if (signedOut) return _json(401, {'message': 'Unauthorized'});
      return _ok({'id': _meId, 'name': 'Me'});
    }
    if (options.method == 'POST' && path == '/rides/$_rideId/request') {
      if (joinStatus != 200) {
        return _json(joinStatus, {'message': joinMessage});
      }
      myRequest = {'id': 'req-9', 'status': 'pending'};
      return _ok(myRequest);
    }
    if (path == '/rides/$_rideId') {
      rideLoads++;
      if (rideLoads <= failRideLoads) {
        return _json(500, {'message': 'Internal server error'});
      }
      return _ok(ride);
    }
    if (path == '/rides/$_rideId/requests') return _ok(<dynamic>[]);
    if (path == '/rides/my-request/$_rideId') return _ok(myRequest);
    return _json(404, {'message': 'no such route in this test: $path'});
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

Map<String, dynamic> _ride({
  String hostId = _hostId,
  String status = 'scheduled',
  int seats = 2,
  List<Map<String, dynamic>> passengers = const [],
  Map<String, dynamic> extra = const {},
}) =>
    {
      'id': _rideId,
      'name': 'Winter desert run',
      'origin': 'Chennai',
      'destination': 'Jaisalmer',
      'departureDate': '2026-12-10',
      'departureTime': '05:00',
      'duration': 9,
      'seatsAvailable': seats,
      'pricePerSeat': '25000.00',
      'priceType': 'budget',
      'description': 'Nine days across the Deccan to the Thar.',
      'rules': 'Ankle riding boots\nValid DL and insurance',
      'transportMode': 'bike',
      'visibility': 'anyone',
      'status': status,
      'coverImage': null,
      'driver': {'id': hostId, 'name': 'Vikram S', 'profilePicture': null},
      'passengers': passengers,
      ...extra,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Run as with the system's "reduce motion" on: the ride page's action
    // buttons loop for as long as they show, and hold still with it on, so
    // pumpAndSettle can settle.
    TestWidgetsFlutterBinding.instance.platformDispatcher
            .accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.wakeRetryPause = Duration.zero;
  });

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
  });

  Future<void> show(WidgetTester tester, _FakeServer server,
      {bool openChat = false}) async {
    ApiService.debugAdapter = server;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: RideDetailsScreen(rideId: _rideId, openChat: openChat),
    ));
    await tester.pumpAndSettle();
  }

  group('opened for its chat', () {
    final member = [
      {'id': _meId, 'name': 'Me Rider'},
    ];

    // The chat marks itself read as it closes: let that request finish.
    Future<void> leave(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }

    testWidgets('a member gets the chat once the ride loads', (tester) async {
      await show(tester, _FakeServer(ride: _ride(passengers: member)),
          openChat: true);
      expect(find.byType(RideChatPage), findsOneWidget);
      await leave(tester);
    });

    testWidgets('a failed first load is tried again, then the chat opens',
        (tester) async {
      final server = _FakeServer(ride: _ride(passengers: member), failRideLoads: 2);
      await show(tester, server, openChat: true);
      expect(find.byType(RideChatPage), findsNothing);
      expect(server.rideLoads, 1);

      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
      expect(server.rideLoads, 2);
      expect(find.byType(RideChatPage), findsNothing);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(server.rideLoads, 3);
      expect(find.byType(RideChatPage), findsOneWidget);
      await leave(tester);
    });

    testWidgets('the retries are bounded', (tester) async {
      final server = _FakeServer(ride: _ride(passengers: member), failRideLoads: 99);
      await show(tester, server, openChat: true);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
      expect(server.rideLoads, 3);
      expect(find.byType(RideChatPage), findsNothing);
    });

    testWidgets('someone not in the ride never gets its chat', (tester) async {
      final server = _FakeServer(ride: _ride());
      await show(tester, server, openChat: true);
      expect(find.byType(RideChatPage), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      // Loaded and not a member: nothing is tried again.
      expect(server.rideLoads, 1);
      expect(find.byType(RideChatPage), findsNothing);
    });

    testWidgets('a page not asked for its chat does not open it',
        (tester) async {
      final server = _FakeServer(ride: _ride(passengers: member), failRideLoads: 1);
      await show(tester, server);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(server.rideLoads, 1);
      expect(find.byType(RideChatPage), findsNothing);
    });
  });

  group('bottom bar', () {
    testWidgets('a stranger who can ask sees the price and Request to join',
        (tester) async {
      await show(tester, _FakeServer(ride: _ride()));
      expect(find.text('Request to join'), findsOneWidget);
      expect(find.text('2 seats left · Free to join'), findsOneWidget);
      expect(find.textContaining('₹25,000'), findsOneWidget);
      expect(find.text('Request sent'), findsNothing);
    });

    testWidgets('a pending request shows Request sent, from either source',
        (tester) async {
      await show(
          tester,
          _FakeServer(
              ride: _ride(),
              myRequest: {'id': 'req-1', 'status': 'pending'}));
      expect(find.text('Request sent'), findsOneWidget);
      expect(find.text('Request to join'), findsNothing);

      await show(tester,
          _FakeServer(ride: _ride(extra: {'myRequestStatus': 'pending'})));
      expect(find.text('Request sent'), findsOneWidget);
    });

    testWidgets('a declined request says so and offers no button',
        (tester) async {
      await show(
          tester,
          _FakeServer(
              ride: _ride(),
              myRequest: {'id': 'req-1', 'status': 'rejected'}));
      expect(find.text('The host declined your request.'), findsOneWidget);
      expect(find.text('Request sent'), findsNothing);
      expect(find.text('Request to join'), findsNothing);
    });

    testWidgets('no seats left: Ride is full', (tester) async {
      await show(tester, _FakeServer(ride: _ride(seats: 0)));
      expect(find.text('Ride is full'), findsOneWidget);
      expect(find.text('Full'), findsOneWidget);
      expect(find.text('Request to join'), findsNothing);
    });

    testWidgets('the host of a scheduled ride gets Start ride', (tester) async {
      await show(tester, _FakeServer(ride: _ride(hostId: _meId)));
      expect(find.text('Start ride'), findsOneWidget);
      expect(find.text('Request to join'), findsNothing);
      // Host and members get the ride's own tiles.
      expect(find.text('Chat'), findsOneWidget);
      expect(find.text('Expenses'), findsOneWidget);
      expect(find.text('Riders'), findsOneWidget);
    });

    testWidgets('a member of a scheduled ride gets no bar', (tester) async {
      await show(
          tester,
          _FakeServer(
              ride: _ride(passengers: [
            {'id': _meId, 'name': 'Me Rider'},
          ])));
      expect(find.text('Request to join'), findsNothing);
      expect(find.text('Start ride'), findsNothing);
      expect(find.text('Chat'), findsOneWidget);
    });
  });

  group('sending a request', () {
    testWidgets('a failed request shows only the error', (tester) async {
      await show(
          tester,
          _FakeServer(
              ride: _ride(),
              joinStatus: 400,
              joinMessage: 'This ride is no longer taking requests'));
      await tester.tap(find.text('Request to join'));
      await tester.pumpAndSettle();
      expect(find.text('This ride is no longer taking requests'), findsOneWidget);
      expect(find.text('Request sent'), findsNothing);
      expect(find.text('Request to join'), findsOneWidget);
    });

    testWidgets('a failure without a message gets the fallback',
        (tester) async {
      await show(tester, _FakeServer(ride: _ride(), joinStatus: 500));
      await tester.tap(find.text('Request to join'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't send the request. Try again."), findsOneWidget);
      expect(find.text('Request sent'), findsNothing);
    });

    testWidgets('a request that goes through shows the sheet and the bar',
        (tester) async {
      await show(tester, _FakeServer(ride: _ride()));
      await tester.tap(find.text('Request to join'));
      await tester.pumpAndSettle();
      // The sheet's heading and the bar's disabled pill.
      expect(find.text('Request sent'), findsNWidgets(2));
      expect(find.text('Request to join'), findsNothing);
    });
  });

  testWidgets('a signed-out viewer is never taken for a member',
      (tester) async {
    await show(
        tester,
        _FakeServer(
            signedOut: true,
            ride: _ride(passengers: [
              {'name': 'Rider with no id'},
            ])));
    expect(find.text('Request to join'), findsOneWidget);
    expect(find.text('Chat'), findsNothing);
    expect(find.text('Expenses'), findsNothing);
  });

  testWidgets('a blank name falls back to the destination', (tester) async {
    await show(tester, _FakeServer(ride: _ride(extra: {'name': '   '})));
    // The heading, and the route box.
    expect(find.text('Jaisalmer'), findsNWidgets(2));
    expect(find.text('Trip'), findsNothing);
  });

  testWidgets('repeated or missing day numbers do not clash', (tester) async {
    await show(
        tester,
        _FakeServer(
            ride: _ride(extra: {
          'itinerary': {
            'dailyPlan': [
              {'day': 1, 'activities': []},
              {'day': 1, 'activities': []},
              {'activities': []},
              {'activities': []},
            ],
          },
        })));
    expect(tester.takeException(), isNull);
    expect(find.text('1 more day'), findsOneWidget);
  });

  group('data the server may not send', () {
    testWidgets('route, meeting point and rides led hide without data',
        (tester) async {
      await show(tester, _FakeServer(ride: _ride()));
      expect(find.textContaining('Via '), findsNothing);
      expect(find.text('See route'), findsNothing);
      expect(find.textContaining('Meet at'), findsNothing);
      expect(find.textContaining('rides led'), findsNothing);
      expect(find.byIcon(Icons.verified_rounded), findsNothing);
      expect(find.textContaining(' km'), findsNothing);
      // The leave time alone still shows.
      expect(find.text('Leaving'), findsOneWidget);
      expect(find.text('5:00 AM'), findsOneWidget);
      // The old made-up numbers are gone.
      expect(find.textContaining('4.8'), findsNothing);
      expect(find.textContaining('trips'), findsNothing);
    });

    testWidgets('and show when it does', (tester) async {
      await show(
          tester,
          _FakeServer(
              ride: _ride(extra: {
            'routeVia': 'Hyderabad and Nagpur',
            'routePolyline': '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
            'estimatedDistanceKm': 2140,
            'meetingPoint': 'Maduravoyal toll',
            'driver': {
              'id': _hostId,
              'name': 'Vikram S',
              'isVerified': true,
              'ridesLed': 18,
            },
          })));
      expect(find.text('Via Hyderabad and Nagpur'), findsOneWidget);
      expect(find.text('See route'), findsOneWidget);
      expect(find.text('2,140 km'), findsOneWidget);
      expect(find.text('Meet at Maduravoyal toll'), findsOneWidget);
      expect(find.text('18 rides led'), findsOneWidget);
      expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
    });
  });

  testWidgets('itinerary rows show day titles, three at most', (tester) async {
    await show(
        tester,
        _FakeServer(
            ride: _ride(extra: {
          'itinerary': {
            'dailyPlan': [
              for (var d = 1; d <= 5; d++)
                {
                  'day': d,
                  if (d == 2) 'title': 'Hyderabad to Nagpur',
                  'activities': [
                    {'time': '06:00 AM', 'description': 'Ride out on day $d'},
                  ],
                },
            ],
          },
        })));
    expect(find.text('Chennai to Jaisalmer'), findsOneWidget);
    expect(find.text('Hyderabad to Nagpur'), findsOneWidget);
    expect(find.text('Ride out on day 3'), findsOneWidget);
    expect(find.text('Day 1 · 1 activity'), findsOneWidget);
    expect(find.text('Ride out on day 4'), findsNothing);
    expect(find.text('2 more days'), findsOneWidget);
  });

  testWidgets('on the road, a member sees the live card', (tester) async {
    final today = DateTime.now();
    String ymd(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    await show(
        tester,
        _FakeServer(
            ride: _ride(
          status: 'ongoing',
          passengers: [
            {'id': _meId, 'name': 'Me Rider'},
          ],
          extra: {
            'departureDate': ymd(today.subtract(const Duration(days: 1))),
            'routeVia': 'Hyderabad and Nagpur',
          },
        )));
    expect(find.text('Today · Day 2 of 9'), findsOneWidget);
    expect(find.text('Open live map'), findsOneWidget);
    expect(find.text('On the road'), findsOneWidget);
    expect(find.text('Chennai to Jaisalmer · via Hyderabad and Nagpur'),
        findsOneWidget);
    expect(find.text('Riding together'), findsOneWidget);
    expect(find.text('Vikram is the host'), findsOneWidget);
  });

  group('pinned top bar', () {
    double fill(WidgetTester tester) => tester
        .widget<AnimatedOpacity>(find.byKey(const Key('ride-top-bar-fill')))
        .opacity;

    testWidgets('clear over the cover, solid with the name once scrolled',
        (tester) async {
      await show(tester, _FakeServer(ride: _ride()));
      expect(fill(tester), 0);
      expect(find.byKey(const Key('ride-top-bar-title')), findsNothing);

      await tester.drag(
          find.byType(SingleChildScrollView), const Offset(0, -250));
      await tester.pumpAndSettle();
      expect(fill(tester), 1);
      expect(
          tester.widget<Text>(find.byKey(const Key('ride-top-bar-title'))).data,
          'Winter desert run');

      await tester.drag(
          find.byType(SingleChildScrollView), const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(fill(tester), 0);
    });

    testWidgets('the same on the road', (tester) async {
      await show(
          tester,
          _FakeServer(
              ride: _ride(status: 'ongoing', passengers: [
            {'id': _meId, 'name': 'Me Rider'},
          ])));
      // A short screen, so the short on-the-road page can scroll.
      tester.view.physicalSize = const Size(390, 420);
      await tester.pumpAndSettle();
      expect(fill(tester), 0);
      await tester.drag(
          find.byType(SingleChildScrollView), const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(fill(tester), 1);
      expect(find.byKey(const Key('ride-top-bar-title')), findsOneWidget);
    });
  });

  group('rideBarKind', () {
    test('strangers on a ride that started see it closed', () {
      expect(
          rideBarKind({'status': 'ongoing', 'seatsAvailable': 2},
              isHost: false, isMember: false),
          RideBarKind.closed);
    });

    test('the host: start, resume, nothing on the road', () {
      expect(rideBarKind({'status': 'scheduled'}, isHost: true, isMember: false),
          RideBarKind.start);
      expect(rideBarKind({'status': 'paused'}, isHost: true, isMember: false),
          RideBarKind.resume);
      expect(rideBarKind({'status': 'ongoing'}, isHost: true, isMember: false),
          RideBarKind.none);
    });

    test('a just-sent request without a status counts as pending', () {
      expect(rideRequestStatus({}, {'id': 'x'}), 'pending');
      expect(rideRequestStatus({'myRequestStatus': 'rejected'}, null),
          'rejected');
      expect(rideRequestStatus({}, null), isNull);
    });
  });
}
