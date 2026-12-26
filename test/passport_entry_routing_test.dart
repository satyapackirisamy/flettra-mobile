import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flettra_mobile/src/screens/notifications_screen.dart';
import 'package:flettra_mobile/src/screens/passport_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/notification_target.dart';
import 'package:flettra_mobile/src/utils/push_routing.dart';
import 'package:flettra_mobile/src/widgets/notification_detail_sheet.dart';
import 'package:flettra_mobile/src/widgets/passport/passport_entry.dart';
import 'package:flettra_mobile/src/widgets/passport/stamp_badge.dart';

import 'passport_fakes.dart';

const _allSeen = ['first_ride', 'khardung_la', 'km_1000', 'madikeri'];

/// The row the server writes when a ride earns stamps: no related id.
Map<String, dynamic> _notice({
  String title = 'New stamp: Khardung La',
  String message = 'From your ride to Leh. It is in your ride passport.',
  Object? relatedId,
}) =>
    {
      'id': 'n1',
      'title': title,
      'message': message,
      'type': 'passport_stamp',
      'isRead': false,
      'relatedId': relatedId,
      'createdAt': DateTime.now()
          .subtract(const Duration(minutes: 5))
          .toUtc()
          .toIso8601String(),
    };

Map<String, dynamic> _riderStamp(String key, String name, String kind, int day) => {
      'key': key,
      'name': name,
      'kind': kind,
      'region': kind == 'milestone' ? null : 'Ladakh',
      'elevationM': kind == 'pass' ? 5359 : null,
      'earnedAt': '2026-12-${day.toString().padLeft(2, '0')}T06:30:00.000Z',
      'verified': false,
    };

Future<void> _pumpIn(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light,
    builder: (context, page) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: page!,
    ),
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    ),
  ));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late PassportServer server;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'user_id': 'u1'});
    SharedPreferences.setMockInitialValues({seenKey(): _allSeen});
    ApiService.wakeRetryPause = Duration.zero;
    server = PassportServer();
    ApiService.debugAdapter = server;
  });

  tearDown(() {
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
  });

  group('the passport card on the rider\'s own page', () {
    testWidgets('shows the count and the newest four stamps', (tester) async {
      await _pumpIn(tester, const PassportCard(firstName: 'Asha'));
      await tester.pumpAndSettle();

      expect(find.text('Ride passport'), findsOneWidget);
      expect(find.text('4 stamps'), findsOneWidget);
      for (final name in ['Khardung La', '1,000 km', 'Madikeri, Coorg', 'First ride']) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      expect(find.byType(StampBadge), findsNWidgets(4));
      expect(find.text('New'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('only the newest four of a longer passport', (tester) async {
      server.passport = passportJson(earned: [
        earnedJson('gokarna', '2026-12-19T06:30:00.000Z'),
        ...(passportJson()['earned'] as List).cast<Map<String, dynamic>>(),
      ]);
      await _pumpIn(tester, const PassportCard());
      await tester.pumpAndSettle();

      expect(find.text('5 stamps'), findsOneWidget);
      expect(find.byType(StampBadge), findsNWidgets(4));
      expect(find.text('Gokarna'), findsOneWidget);
      expect(find.text('First ride'), findsNothing);
      // One stamp the rider has not seen on the passport page yet.
      expect(find.text('New'), findsOneWidget);
    });

    testWidgets('with no stamps it says how to start', (tester) async {
      server.passport = passportJson(earned: [], kmRidden: 0, rides: 0);
      await _pumpIn(tester, const PassportCard());
      await tester.pumpAndSettle();

      expect(find.text('No stamps yet'), findsOneWidget);
      expect(find.text('Complete your first ride to start your passport'),
          findsOneWidget);
      expect(find.byType(StampBadge), findsNothing);
    });

    testWidgets('when it cannot load it is still a way in', (tester) async {
      server.failures = 5;
      await _pumpIn(tester, const PassportCard());
      await tester.pumpAndSettle();

      expect(find.text('Ride passport'), findsOneWidget);
      expect(find.text('See your stamps and the places still to ride'),
          findsOneWidget);
      expect(find.textContaining('stamps yet'), findsNothing);

      server.failures = 0;
      await tester.tap(find.text('Ride passport'));
      await tester.pumpAndSettle();
      expect(find.byType(PassportScreen), findsOneWidget);
      expect(find.text('Stamps'), findsOneWidget);
    });

    testWidgets('tapping it opens the passport, and coming back clears "New"',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      await _pumpIn(tester, const PassportCard(firstName: 'Asha'));
      await tester.pumpAndSettle();
      expect(find.text('New'), findsOneWidget);

      await tester.tap(find.text('Ride passport'));
      await tester.pumpAndSettle();
      final screen = tester.widget<PassportScreen>(find.byType(PassportScreen));
      expect(screen.firstName, 'Asha');
      expect(find.text('Earned'), findsOneWidget);

      final before = server.passportCalls;
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(PassportScreen), findsNothing);
      expect(server.passportCalls, greaterThan(before));
      expect(find.text('New'), findsNothing);
      expect(find.text('4 stamps'), findsOneWidget);
    });

    testWidgets('it is one button for a screen reader', (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpIn(tester, const PassportCard());
      await tester.pumpAndSettle();
      expect(
          tester.getSemantics(find.bySemanticsLabel('Ride passport, 4 stamps')),
          matchesSemantics(
            label: 'Ride passport, 4 stamps',
            hint: 'Opens your passport',
            isButton: true,
            hasTapAction: true,
          ));
      handle.dispose();
    });

    for (final scale in [0.85, 1.3, 2.0, 3.0]) {
      testWidgets('nothing overflows on a small phone at $scale',
          (tester) async {
        SharedPreferences.setMockInitialValues({});
        await _pumpIn(tester, const PassportCard(),
            size: const Size(320, 568), textScale: scale);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Ride passport'), findsOneWidget);
      });
    }
  });

  group('the passport row on another rider\'s profile', () {
    testWidgets('lists what they have earned, newest first, and counts the rest',
        (tester) async {
      server.riderPassport = {
        'totals': {'stamps': 7, 'places': 5, 'milestones': 2},
        'earned': [
          _riderStamp('first_ride', 'First ride', 'milestone', 1),
          _riderStamp('khardung_la', 'Khardung La', 'pass', 14),
          _riderStamp('gokarna', 'Gokarna', 'coast', 12),
          _riderStamp('madikeri', 'Madikeri, Coorg', 'hill_station', 10),
          _riderStamp('km_1000', '1,000 km', 'milestone', 8),
        ],
      };
      await _pumpIn(tester, const RiderPassportRow(userId: 'u2'));
      await tester.pumpAndSettle();

      expect(server.calls, ['GET /users/u2/passport']);
      expect(find.text('Ride passport'), findsOneWidget);
      expect(find.text('7 stamps'), findsOneWidget);
      for (final name in ['Khardung La', 'Gokarna', 'Madikeri, Coorg', '1,000 km']) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      expect(find.text('First ride'), findsNothing);
      expect(find.text('and 3 more'), findsOneWidget);
      final first = tester.getCenter(find.text('Khardung La'));
      final second = tester.getCenter(find.text('Gokarna'));
      expect(first.dx, lessThan(second.dx));

      // Read-only, and nothing that is not earned.
      expect(find.byIcon(Icons.lock_outline_rounded), findsNothing);
      expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
      expect(find.text('Not yet'), findsNothing);
      expect(find.textContaining('2026'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a rider with no stamps has no row at all', (tester) async {
      server.riderPassport = {
        'totals': {'stamps': 0, 'places': 0, 'milestones': 0},
        'earned': [],
      };
      await _pumpIn(tester, const RiderPassportRow(userId: 'u2'));
      await tester.pumpAndSettle();
      expect(find.text('Ride passport'), findsNothing);
      expect(tester.getSize(find.byType(RiderPassportRow)).height, 0);
    });

    testWidgets('a rider who cannot be seen has no row either', (tester) async {
      server.riderPassport = null;
      await _pumpIn(tester, const RiderPassportRow(userId: 'u9'));
      await tester.pumpAndSettle();
      expect(find.text('Ride passport'), findsNothing);
      expect(tester.getSize(find.byType(RiderPassportRow)).height, 0);
      expect(tester.takeException(), isNull);
    });

    for (final scale in [0.85, 2.0, 3.0]) {
      testWidgets('nothing overflows on a small phone at $scale',
          (tester) async {
        server.riderPassport = {
          'totals': {'stamps': 4, 'places': 3, 'milestones': 1},
          'earned': [
            _riderStamp('hunder', 'Hunder, Nubra Valley', 'valley', 14),
            _riderStamp('gokarna', 'Gokarna', 'coast', 12),
            _riderStamp('madikeri', 'Madikeri, Coorg', 'hill_station', 10),
            _riderStamp('km_1000', '1,000 km', 'milestone', 8),
          ],
        };
        await _pumpIn(tester, const RiderPassportRow(userId: 'u2'),
            size: const Size(320, 568), textScale: scale);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('4 stamps'), findsOneWidget);
        expect(find.textContaining('more'), findsNothing);
      });
    }
  });

  group('the notification list', () {
    const passport = NotificationTarget(NotificationDestination.passport);

    test('new stamps open the passport, with or without a related id', () {
      expect(notificationTarget(_notice()), passport);
      expect(notificationTarget(_notice(relatedId: '')), passport);
      expect(notificationTarget(_notice(relatedId: 'ride-1')), passport);
      expect(notificationTarget({'type': 'passport_stamp'}), passport);
    });

    test('a ride\'s or a place\'s name never sends it anywhere else', () {
      // "group", "circle" and "join" in a title are how circles are guessed.
      for (final title in [
        '2 new stamps from your ride to Group ride to Goa',
        'New stamp: Full Circle Point',
        '3 new stamps from your ride to Join us in Ladakh',
      ]) {
        expect(notificationTarget(_notice(title: title, relatedId: 'ride-1')),
            passport,
            reason: title);
      }
    });

    test('its button says where it goes, and it is not a message from Flettra',
        () {
      expect(passport.label, 'Open passport');
      expect(passport.id, isEmpty);
      expect(isFlettraBroadcast(_notice()), isFalse);
    });

    test('other rows with no related id still go nowhere', () {
      expect(notificationTarget({'type': 'passport', 'relatedId': null}), isNull);
      expect(notificationTarget({'type': 'passport_stamps', 'relatedId': null}),
          isNull);
      expect(notificationTarget({'type': 'ride_completed', 'relatedId': null}),
          isNull);
    });

    test('it has its own icon, whatever the ride is called', () {
      const c = FlettraColors.light;
      for (final title in [
        'New stamp: Khardung La',
        '2 new stamps from your ride to Group ride to Goa',
      ]) {
        final style = notificationIconStyle(c, _notice(title: title));
        expect(style.icon, Icons.approval_rounded);
        expect(style.iconColor, c.brand);
        expect(style.bgColor, c.brandWash);
        // Lime is never the ink.
        expect(style.iconColor, isNot(c.highlight));
      }
    });

    testWidgets('read in full, its button is "Open passport"', (tester) async {
      var opened = 0;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showNotificationDetailSheet(
                context,
                notification: _notice(),
                target: passport,
                onOpen: () => opened++,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('New stamp: Khardung La'), findsOneWidget);
      expect(find.text('From your ride to Leh. It is in your ride passport.'),
          findsOneWidget);
      await tester.tap(find.text('Open passport'));
      await tester.pumpAndSettle();
      expect(opened, 1);
    });
  });

  group('a push', () {
    const passport = PushTarget(PushDestination.passport);

    test('new stamps open the passport', () {
      // What NotificationsService.create sends: type, no related id, the row's id.
      expect(pushTargetFor({'type': 'passport_stamp', 'notificationId': 'n1'}),
          passport);
      expect(
          pushTargetFor(
              {'type': 'passport_stamp', 'relatedId': '', 'notificationId': 'n1'}),
          passport);
      expect(pushTargetFor({'type': ' passport_stamp '}), passport);
      expect(passport.id, isNull);
    });

    test('stray ids in the data never turn it into a chat or a ride', () {
      expect(pushTargetFor({'type': 'passport_stamp', 'rideId': 'r1'}), passport);
      expect(pushTargetFor({'type': 'passport_stamp', 'buddyId': 'u1'}), passport);
      expect(
          pushTargetFor(
              {'type': 'passport_stamp', 'groupId': 'g1', 'relatedId': 'r1'}),
          passport);
    });

    test('the type is spelled as the server spells it', () {
      expect(passportStampType, 'passport_stamp');
      // Anything else falls back to the notification list, as before.
      expect(pushTargetFor({'type': 'passport_stamps'}),
          const PushTarget(PushDestination.notifications));
      expect(pushTargetFor({'type': 'passport'}),
          const PushTarget(PushDestination.notifications));
    });
  });

  group('through the app', () {
    testWidgets('tapping the notification marks it read and opens the passport',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        seenKey(): ['first_ride', 'km_1000', 'madikeri'],
      });
      server.notifications = [_notice()];
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
          MaterialApp(theme: AppTheme.light, home: const NotificationsScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('New stamp: Khardung La'));
      await tester.pumpAndSettle();

      expect(find.byType(PassportScreen), findsOneWidget);
      expect(server.calls, contains('POST /notifications/n1/read'));
      expect(server.calls, contains('GET /passport'));
      // The real page, with the stamp the notification was about marked new.
      expect(find.text('Ride passport'), findsOneWidget);
      expect(find.text('Khardung La'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
      expect(find.text('Share passport'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
