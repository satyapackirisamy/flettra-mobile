import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/rider_profile_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';

const _riderId = '11111111-1111-4111-8111-111111111111';
const _myId = '22222222-2222-4222-8222-222222222222';

/// Answers the handful of requests a rider's page makes, the way the server
/// does: each answer inside `{success, data}`.
class _FakeServer implements HttpClientAdapter {
  _FakeServer({
    required this.user,
    required this.stats,
    this.posts = const [],
    this.buddies = const [],
    this.requests = const [],
    this.sent = const [],
    this.sendStatus = 'pending',
    this.userStatus = 200,
    this.statsStatus = 200,
  });

  /// Null is what the server sends for an account that is gone.
  Map<String, dynamic>? user;
  Map<String, dynamic> stats;
  List<Map<String, dynamic>> posts;
  List<Map<String, dynamic>> buddies;
  List<Map<String, dynamic>> requests;

  /// Requests the viewer has sent and are still waiting.
  List<Map<String, dynamic>> sent;

  /// What sending a request answers: 'accepted' when they had asked first.
  String sendStatus;
  int userStatus;
  int statsStatus;

  final List<String> calls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    calls.add('${options.method} $path');

    if (path == '/users/profile') return _ok({'id': _myId, 'name': 'Me'});
    if (path == '/users/buddies') return _ok(buddies);
    if (path == '/users/buddies/requests') return _ok(requests);
    if (path == '/users/buddies/requests/sent') return _ok(sent);
    if (options.method == 'POST' && path == '/users/buddies/requests/$_riderId') {
      return _ok({'id': 'req-9', 'status': sendStatus});
    }
    if (path.startsWith('/users/buddies/requests/')) return _ok({'ok': true});
    if (path == '/users/$_riderId') {
      if (userStatus != 200) return _json(userStatus, {'message': 'nope'});
      return _ok(user);
    }
    if (path == '/analytics/rider/$_riderId') {
      if (statsStatus != 200) return _json(statsStatus, {'message': 'nope'});
      return _ok(stats);
    }
    if (path == '/timeline/user/$_riderId') {
      return _ok({'posts': posts, 'page': 1});
    }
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

Map<String, dynamic> _rider({
  String? bio = 'Weekend ghats, weekday chai.',
  bool verified = true,
}) =>
    {
      'id': _riderId,
      'name': 'Gowtham Raj',
      'firstName': 'Gowtham',
      'lastName': 'Raj',
      'profilePicture': null,
      'location': 'Coimbatore',
      'bio': bio,
      'isVerified': verified,
      'compassPoints': 340,
      'createdAt': '2026-08-14T08:00:00.000Z',
      'buddies': <dynamic>[],
    };

Map<String, dynamic> _ride(String id, String origin, String destination) => {
      'id': id,
      'name': null,
      'origin': origin,
      'destination': destination,
      'departureDate': '2026-12-12',
      'status': 'scheduled',
      'transportMode': 'bike',
      'coverImage': null,
    };

Map<String, dynamic> _stats({
  String rating = '4.8',
  int ratings = 12,
  int mutual = 4,
}) =>
    {
      'totalRides': 12,
      'completedRides': 8,
      'ridesAsDriver': 5,
      'ridesAsPassenger': 7,
      'totalDistanceKm': 2480,
      'compassPoints': 340,
      'rank': 4,
      'averageRating': rating,
      'totalRatings': ratings,
      'topRoutes': [
        {'route': 'Coimbatore - Ooty', 'trips': 3},
      ],
      'hostedRides': [_ride('r1', 'Coimbatore', 'Ooty')],
      'ridesTogether': [_ride('r2', 'Chennai', 'Munnar')],
      'ridesTogetherCount': 1,
      'mutualBuddies': mutual,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.wakeRetryPause = Duration.zero;
  });

  tearDown(() {
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
  });

  Future<void> show(WidgetTester tester, _FakeServer server) async {
    ApiService.debugAdapter = server;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const RiderProfileScreen(userId: _riderId, knownName: 'Gowtham'),
    ));
    await tester.pumpAndSettle();
  }

  Finder tab(String label) => find.widgetWithText(Tab, label);

  testWidgets('a buddy: who they are, what the server says, and a way to talk',
      (tester) async {
    final server = _FakeServer(
      user: _rider(),
      stats: _stats(),
      posts: [
        {
          'id': 'p1',
          'content': 'Ooty by the back road.',
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'likes': <dynamic>[],
          'commentsCount': 0,
          'author': {'id': _riderId, 'name': 'Gowtham Raj'},
        },
      ],
      buddies: [
        {'id': _riderId, 'name': 'Gowtham Raj'},
      ],
    );
    await show(tester, server);

    expect(find.text('Gowtham Raj'), findsWidgets);
    expect(find.text('Coimbatore · On Flettra since Aug 2026'), findsOneWidget);
    expect(find.text('Weekend ghats, weekday chai.'), findsOneWidget);
    expect(find.text('4 buddies in common'), findsOneWidget);
    expect(find.bySemanticsLabel('Verified rider'), findsOneWidget);

    // Buddies can message; nobody is asked to add someone they already have.
    expect(find.text('Message'), findsOneWidget);
    expect(find.text('Buddies'), findsOneWidget);
    expect(find.text('Add buddy'), findsNothing);

    // The header row is the server's numbers.
    expect(find.text('340'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('4.8'), findsOneWidget);

    expect(find.text('Ooty by the back road.'), findsOneWidget);
    expect(server.calls, contains('GET /analytics/rider/$_riderId'));
    expect(server.calls, contains('GET /timeline/user/$_riderId'));
    expect(server.calls.any((call) => call.startsWith('GET /rides')), isFalse,
        reason: 'the old page listed rides from an endpoint that ignored '
            'whose rides were asked for');

    await tester.tap(tab('Rides'));
    await tester.pumpAndSettle();
    expect(find.text('Coimbatore to Ooty'), findsOneWidget);
    expect(find.text('Bike · Upcoming'), findsOneWidget);

    await tester.tap(tab('Stats'));
    await tester.pumpAndSettle();
    expect(find.text('Rank 4'), findsOneWidget);
    expect(find.text('2,480 km'), findsOneWidget);
    expect(find.text('Rides together'), findsOneWidget);
    expect(find.text('Chennai to Munnar'), findsOneWidget);
    expect(find.text('Coimbatore to Ooty'), findsOneWidget,
        reason: 'the top route');
  });

  testWidgets('nothing is invented for a rider with no rating and no bio',
      (tester) async {
    final server = _FakeServer(
      user: _rider(bio: null, verified: false),
      stats: _stats(rating: '0', ratings: 0, mutual: 0),
    );
    await show(tester, server);

    expect(find.text('4.8'), findsNothing);
    expect(find.text('–'), findsOneWidget, reason: 'no ratings is a dash');
    expect(find.textContaining('Adventure seeker'), findsNothing);
    expect(find.textContaining('in common'), findsNothing);
    expect(find.bySemanticsLabel('Verified rider'), findsNothing);
    expect(find.text('Free'), findsNothing);
    expect(find.text('Plan'), findsNothing);
    expect(find.text('No posts yet'), findsOneWidget);

    // Not a buddy: chat is closed to them, so the one action is to ask.
    expect(find.text('Message'), findsNothing);
    expect(find.text('Add buddy'), findsOneWidget);

    await tester.tap(find.text('Add buddy'));
    await tester.pumpAndSettle();
    expect(server.calls, contains('POST /users/buddies/requests/$_riderId'));
    expect(find.text('Request sent'), findsOneWidget);
    expect(find.text('Add buddy'), findsNothing);

    await tester.tap(tab('Stats'));
    await tester.pumpAndSettle();
    expect(find.text('no ratings yet'), findsOneWidget);
    expect(
      find.text('You and Gowtham have not been on a ride together yet.'),
      findsNothing,
      reason: 'this rider has one ride with the viewer in the answer',
    );
  });

  testWidgets('a rider who asked first gets an Accept button', (tester) async {
    final server = _FakeServer(
      user: _rider(),
      stats: _stats(),
      requests: [
        {
          'id': 'req-1',
          'senderId': _riderId,
          'sender': {'id': _riderId, 'name': 'Gowtham Raj'},
        },
      ],
    );
    await show(tester, server);

    expect(find.text('Accept request'), findsOneWidget);
    await tester.tap(find.text('Accept request'));
    await tester.pumpAndSettle();

    expect(server.calls, contains('POST /users/buddies/requests/req-1/accept'));
    expect(find.text('Message'), findsOneWidget);
    expect(find.text('Buddies'), findsOneWidget);
  });

  testWidgets('a request already sent still shows on coming back',
      (tester) async {
    final server = _FakeServer(
      user: _rider(),
      stats: _stats(),
      sent: [
        {'id': 'req-2', 'receiverId': _riderId, 'createdAt': 'now'},
      ],
    );
    await show(tester, server);

    expect(find.text('Request sent'), findsOneWidget);
    expect(find.text('Add buddy'), findsNothing);
  });

  testWidgets('asking someone who already asked makes you buddies',
      (tester) async {
    final server = _FakeServer(
      user: _rider(),
      stats: _stats(),
      sendStatus: 'accepted',
    );
    await show(tester, server);

    await tester.tap(find.text('Add buddy'));
    await tester.pumpAndSettle();

    expect(find.text('Message'), findsOneWidget);
    expect(find.text('Request sent'), findsNothing);
  });

  testWidgets('an account that is gone says so, with a way back',
      (tester) async {
    await show(tester, _FakeServer(user: null, stats: _stats()));
    expect(find.text('This rider is no longer on Flettra'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.text('Message'), findsNothing);

    await show(
        tester, _FakeServer(user: _rider(), stats: _stats(), userStatus: 404));
    expect(find.text('This rider is no longer on Flettra'), findsOneWidget);
  });

  testWidgets('a failed load offers another try, and the try works',
      (tester) async {
    final server =
        _FakeServer(user: _rider(), stats: _stats(), userStatus: 500);
    await show(tester, server);

    expect(find.text("Couldn't load this profile"), findsOneWidget);
    expect(find.text('Gowtham Raj'), findsNothing);

    server.userStatus = 200;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text("Couldn't load this profile"), findsNothing);
    expect(find.text('Gowtham Raj'), findsWidgets);
  });

  testWidgets('numbers that fail to load leave dashes, not zeroes',
      (tester) async {
    final server =
        _FakeServer(user: _rider(), stats: _stats(), statsStatus: 500);
    await show(tester, server);

    // The profile itself still shows; points fall back to the profile's own.
    expect(find.text('Gowtham Raj'), findsWidgets);
    expect(find.text('340'), findsOneWidget);
    expect(find.text('–'), findsNWidgets(2), reason: 'rides and rating');

    await tester.tap(tab('Rides'));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't load rides"), findsOneWidget);

    server.statsStatus = 200;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Coimbatore to Ooty'), findsOneWidget);
  });

  testWidgets('links show under the bio; Garage is read only and copes with an older server',
      (tester) async {
    final server = _FakeServer(
      user: {..._rider(), 'instagram': 'gowtham.rides', 'youtube': 'GowthamRides'},
      stats: _stats(),
    );
    await show(tester, server);
    expect(find.text('@gowtham.rides'), findsOneWidget);
    expect(find.text('@GowthamRides'), findsOneWidget);

    await tester.tap(tab('Garage'));
    await tester.pumpAndSettle();
    // This fake answers 404 for the vehicles route, like a server without it.
    expect(server.calls, contains('GET /users/$_riderId/vehicles'));
    expect(find.text('No vehicles added yet.'), findsOneWidget);
    expect(find.text('Add a vehicle'), findsNothing);
    // Papers are private: another rider's Garage never shows or asks for any.
    expect(find.text('Papers'), findsNothing);
    expect(server.calls.where((c) => c.contains('papers')), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no links field means no pills', (tester) async {
    await show(tester, _FakeServer(user: _rider(), stats: _stats()));
    expect(find.textContaining('@'), findsNothing);
  });
}
