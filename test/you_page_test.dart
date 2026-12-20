import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/profile_screen.dart';
import 'package:flettra_mobile/src/screens/your_stats_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/garage/papers_section.dart';
import 'package:flettra_mobile/src/widgets/you_page_parts.dart';

const _myId = '22222222-2222-4222-8222-222222222222';

/// Answers the requests the You page makes, each inside `{success, data}` as
/// the server sends them.
class _FakeServer implements HttpClientAdapter {
  _FakeServer({required this.user, this.rides = const []});

  Map<String, dynamic> user;
  List<Map<String, dynamic>> rides;
  final List<String> calls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    calls.add('${options.method} $path');
    if (path == '/users/profile') return _ok(user);
    if (path == '/analytics/me') {
      return _ok({
        'totalRides': 12,
        'completedRides': 8,
        'totalDistanceKm': 4820,
        'compassPoints': 340,
      });
    }
    if (path == '/rides/my-rides') return _ok(rides);
    if (path == '/timeline/user/$_myId') return _ok({'posts': [], 'page': 1});
    if (path.startsWith('/users/buddies')) return _ok(<dynamic>[]);
    if (path == '/users/me/vehicles') return _ok(<dynamic>[]);
    if (path == '/users/me/papers') {
      return _ok({'licence': null, 'vehicles': <dynamic>[]});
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

Map<String, dynamic> _user({String? bio, String? location, String? createdAt}) => {
      'id': _myId,
      'firstName': 'Arjun',
      'lastName': 'Menon',
      'profilePicture': null,
      'bio': bio,
      'location': location,
      'createdAt': createdAt,
      'subscriptionPlan': 'basic',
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

  Future<void> show(WidgetTester tester, _FakeServer server,
      {Size size = const Size(390, 844)}) async {
    ApiService.debugAdapter = server;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const ProfileScreen(),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the real profile: city, start date, bio, level, numbers',
      (tester) async {
    final server = _FakeServer(
      user: _user(
        bio: 'Weekend rider. Western Ghats, mostly before sunrise.',
        location: 'Chennai, Tamil Nadu, India',
        createdAt: '2024-03-14T08:00:00.000Z',
      ),
    );
    await show(tester, server);

    expect(find.text('You'), findsOneWidget);
    expect(find.text('Arjun Menon'), findsOneWidget);
    expect(find.text('Chennai · Riding since Mar 2024'), findsOneWidget);
    expect(find.text('Road Ranger'), findsOneWidget);
    expect(find.text('Weekend rider. Western Ghats, mostly before sunrise.'),
        findsOneWidget);
    expect(find.text('Add a short bio'), findsNothing);
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.text('4,820'), findsOneWidget);
    expect(find.text('km ridden'), findsOneWidget);
    expect(find.text('340'), findsOneWidget);
    // "Rides" is both a figure's label and a tab.
    expect(find.text('Rides'), findsNWidgets(2));
    expect(find.text('Posts'), findsOneWidget);
    expect(find.text('Buddies'), findsOneWidget);

    // None of the old invented parts.
    expect(find.text('VIP'), findsNothing);
    expect(find.text('@arjunmenon'), findsNothing);
    expect(find.text('MEMBER LEVEL'), findsNothing);
    expect(find.text('STATS'), findsNothing);
  });

  testWidgets('hides what the profile does not have', (tester) async {
    await show(tester, _FakeServer(user: _user()));

    expect(find.text('Arjun Menon'), findsOneWidget);
    expect(find.text('Add a short bio'), findsOneWidget);
    expect(find.textContaining('Riding since'), findsNothing);
    expect(find.textContaining('Chennai'), findsNothing);
    expect(find.textContaining('Nomad by choice'), findsNothing);
    expect(find.text('VIP'), findsNothing);
  });

  testWidgets('only the start date when there is no city', (tester) async {
    await show(
        tester, _FakeServer(user: _user(createdAt: '2025-11-02T08:00:00Z')));
    expect(find.text('Riding since Nov 2025'), findsOneWidget);
  });

  testWidgets('the Rides tab lists rides with their status', (tester) async {
    final server = _FakeServer(user: _user(), rides: [
      {
        'id': 'r1',
        'name': 'Winter desert run',
        'origin': 'Chennai',
        'destination': 'Jaisalmer',
        'departureDate': '2030-12-10T03:00:00Z',
        'arrivalDate': '2030-12-18T12:00:00Z',
        'status': 'scheduled',
      },
      {
        'id': 'r2',
        'name': 'Chennai to Wayanad',
        'origin': 'Chennai',
        'destination': 'Wayanad',
        'status': 'completed',
      },
      {
        'id': 'r3',
        'name': 'Pulled ride',
        'status': 'scheduled',
        'adminStatus': 'rejected',
        'adminRejectionReason': 'Spam',
      },
    ]);
    await show(tester, server);
    await tester.tap(find.text('Rides').last);
    await tester.pumpAndSettle();

    expect(find.text('Winter desert run'), findsOneWidget);
    expect(find.text('Chennai to Jaisalmer · 10–18 Dec 2030'), findsOneWidget);
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('Removed by admin'), findsOneWidget);
  });

  testWidgets('the Garage tab shows your own papers, as the Garage page does',
      (tester) async {
    final server = _FakeServer(user: _user());
    await show(tester, server);
    await tester.tap(find.text('Garage').last);
    await tester.pumpAndSettle();

    expect(server.calls, contains('GET /users/me/papers'));
    expect(find.byType(PapersSection), findsOneWidget);
    expect(find.text('Papers'), findsOneWidget);
  });

  testWidgets('the stats strip opens Your stats', (tester) async {
    await show(tester, _FakeServer(user: _user()));
    await tester.tap(find.text('km ridden'));
    await tester.pumpAndSettle();
    expect(find.byType(YourStatsScreen), findsOneWidget);
    expect(find.text('Your stats'), findsOneWidget);
  });

  testWidgets('pulling down reloads the page', (tester) async {
    final server = _FakeServer(user: _user());
    await show(tester, server);
    final before =
        server.calls.where((c) => c == 'GET /users/profile').length;
    await tester.fling(find.text('Edit profile'), const Offset(0, 400), 1200);
    await tester.pumpAndSettle();
    final after = server.calls.where((c) => c == 'GET /users/profile').length;
    expect(after, greaterThan(before));
    expect(find.text('Arjun Menon'), findsOneWidget);
  });

  testWidgets('fits a small phone at text scale 1.3 without overflow',
      (tester) async {
    ApiService.debugAdapter = _FakeServer(
      user: _user(
        bio: 'Weekend rider.',
        location: 'Thiruvananthapuram, Kerala',
        createdAt: '2024-03-14T08:00:00.000Z',
      ),
    );
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.3)),
        child: child!,
      ),
      home: const ProfileScreen(),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  group('settings sheet', () {
    Future<void> sheet(WidgetTester tester, {required bool plans}) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: YouSettingsSheet(
            plans: plans,
            version: Future.value('1.0.10'),
            onHelp: () {},
            onPlans: () {},
            onAccount: () {},
            onSignOut: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('the rows, in order, without Preferences or Trip History',
        (tester) async {
      await sheet(tester, plans: false);
      final titles = ['Help and support', 'Account', 'Sign out'];
      for (final t in titles) {
        expect(find.text(t), findsOneWidget);
      }
      expect(find.text(supportEmail), findsOneWidget);
      expect(supportEmail, 'admin@flettra.com');
      // Delete account is one step in, under Account.
      expect(find.text('Delete account'), findsNothing);
      expect(find.text('Flettra 1.0.10'), findsOneWidget);
      expect(find.text('Plans'), findsNothing);
      expect(find.text('Preferences'), findsNothing);
      expect(find.text('Trip History'), findsNothing);
      final ys = [for (final t in titles) tester.getCenter(find.text(t)).dy];
      expect(ys, [...ys]..sort());
    });

    testWidgets('Plans shows only when the flag is on', (tester) async {
      await sheet(tester, plans: true);
      expect(find.text('Plans'), findsOneWidget);
      expect(tester.getCenter(find.text('Plans')).dy,
          greaterThan(tester.getCenter(find.text('Help and support')).dy));
      expect(tester.getCenter(find.text('Plans')).dy,
          lessThan(tester.getCenter(find.text('Sign out')).dy));
    });
  });

  testWidgets('Account holds Delete account and asks before deleting',
      (tester) async {
    var asked = 0;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: AccountScreen(onDeleteAccount: (_) => asked++),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Removes your account and data for good'), findsOneWidget);
    await tester.tap(find.text('Delete account'));
    expect(asked, 1);
  });

  group('words', () {
    test('the line under the name uses only what is there', () {
      expect(youMetaLine(null), '');
      expect(youMetaLine({'location': 'Chennai, Tamil Nadu'}), 'Chennai');
      expect(
          youMetaLine({'createdAt': '2024-03-14T08:00:00Z'}),
          'Riding since Mar 2024');
    });

    test('level names', () {
      expect(memberLevelName('free'), 'Flettra Explorer');
      expect(memberLevelName('basic'), 'Road Ranger');
      expect(memberLevelName('premium'), 'Sage Elite');
      expect(memberLevelName('enterprise'), 'Legend Status');
    });

    test('ride status', () {
      expect(youRideStatus({'status': 'scheduled'}), YouRideStatus.upcoming);
      expect(youRideStatus({'status': 'ongoing'}), YouRideStatus.onRoad);
      expect(youRideStatus({'status': 'paused'}), YouRideStatus.paused);
      expect(youRideStatus({'status': 'paused', 'pauseReason': 'host'}),
          YouRideStatus.paused);
      expect(youRideStatus({'status': 'paused', 'pauseReason': 'day_end'}),
          YouRideStatus.resting);
      expect(youRideStatus({'status': 'completed'}), YouRideStatus.completed);
      expect(youRideStatus({'status': 'canceled'}), YouRideStatus.cancelled);
    });
  });
}
