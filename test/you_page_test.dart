import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/profile_screen.dart';
import 'package:flettra_mobile/src/screens/your_stats_screen.dart';
import 'package:flettra_mobile/src/services/my_gender.dart';
import 'package:flettra_mobile/src/utils/rider_gender.dart';
import 'package:flettra_mobile/src/widgets/gender_question_sheet.dart';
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

  /// What each request that changes something was sent.
  final Map<String, Object?> bodies = {};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    calls.add('${options.method} $path');
    if (options.method != 'GET') {
      bodies['${options.method} $path'] = options.data;
      final data = options.data;
      if (path == '/users/profile' && data is Map) {
        user = {...user, ...data.cast<String, dynamic>()};
      }
    }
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
    forgetMyGender();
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

  group('Gender, in Edit profile', () {
    Future<void> openEdit(WidgetTester tester) async {
      await tester.tap(find.text('Edit profile'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('profile-gender-row')));
      await tester.pumpAndSettle();
    }

    Finder inRow(String text) => find.descendant(
        of: find.byKey(const Key('profile-gender-row')),
        matching: find.text(text));

    testWidgets('not set yet: the sheet saves it, and only it', (tester) async {
      final server = _FakeServer(user: {..._user(), 'gender': null});
      await show(tester, server);
      await openEdit(tester);
      expect(tester.takeException(), isNull);
      expect(inRow('Gender'), findsOneWidget);
      expect(inRow('Not set'), findsOneWidget);
      expect(
          find.text('Private. Used only for women-only and men-only rides.'),
          findsOneWidget);

      await tester.tap(find.byKey(const Key('profile-gender-row')));
      await tester.pumpAndSettle();
      expect(find.text('Which fits you?'), findsOneWidget);
      // The longer explanation belongs to the first ask, not to this one.
      expect(find.text('One question first'), findsNothing);
      expect(
          find.text('Never shown on your profile. Used only for these rides.'),
          findsOneWidget);
      await tester.tap(find.text("I'd rather not say"));
      await tester.pump();
      await tester.tap(find.byKey(const Key('gender-save')));
      await tester.pumpAndSettle();

      expect(server.bodies['PATCH /users/profile'], {'gender': 'undisclosed'});
      expect(find.byType(GenderQuestionSheet), findsNothing);
      expect(inRow('Rather not say'), findsOneWidget);
      expect(myGender.value.gender, RiderGender.undisclosed);
    });

    testWidgets('an answer already given shows, ticked in the sheet',
        (tester) async {
      await show(tester, _FakeServer(user: {..._user(), 'gender': 'female'}));
      // Never on the page itself.
      expect(find.text('Woman'), findsNothing);
      await openEdit(tester);
      expect(inRow('Woman'), findsOneWidget);
      await tester.tap(find.byKey(const Key('profile-gender-row')));
      await tester.pumpAndSettle();
      double tick(String option) => tester
          .widget<AnimatedOpacity>(find
              .ancestor(
                  of: find.descendant(
                      of: find.byKey(Key('gender-option-$option')),
                      matching: find.byIcon(Icons.check_rounded)),
                  matching: find.byType(AnimatedOpacity))
              .first)
          .opacity;
      expect(tick('female'), 1);
      expect(tick('male'), 0);
    });

    testWidgets('saving the rest of the profile does not send it',
        (tester) async {
      final server = _FakeServer(user: {..._user(), 'gender': 'male'});
      await show(tester, server);
      await openEdit(tester);
      await tester.ensureVisible(find.text('Save changes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      final sent = server.bodies['PATCH /users/profile'];
      expect(sent, isA<Map>());
      expect((sent as Map).containsKey('gender'), isFalse);
    });
  });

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
