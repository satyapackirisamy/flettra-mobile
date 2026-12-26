import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/notifications_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/notification_groups.dart';
import 'package:flettra_mobile/src/widgets/avatar.dart';
import 'package:flettra_mobile/src/widgets/notification_row.dart';
import 'package:flettra_mobile/src/widgets/notification_tile_text.dart';
import 'package:flettra_mobile/src/widgets/ride_reminder_card.dart';

/// The notifications list and the calls its rows make, answered the way the
/// server answers: each inside `{success, data}`, a refusal with a `message`.
class _FakeServer implements HttpClientAdapter {
  _FakeServer(this.notifications);

  List<Map<String, dynamic>> notifications;
  final List<String> calls = [];
  final Map<String, Object?> bodies = {};

  /// Paths that answer with this status and message instead.
  final Map<String, (int, String)> refusals = {};
  bool listFails = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    final call = '${options.method} $path';
    calls.add(call);
    bodies[call] = options.data;

    final refusal = refusals[call];
    if (refusal != null) {
      return _json(refusal.$1, {'success': false, 'message': refusal.$2});
    }
    if (call == 'GET /notifications') {
      if (listFails) return _json(500, {'success': false, 'message': 'Internal server error'});
      return _ok(notifications);
    }
    if (path.startsWith('/notifications/') ||
        path.startsWith('/rides/requests/') ||
        path.startsWith('/groups/requests/') ||
        path.startsWith('/users/buddies/requests/')) {
      return _ok({'ok': true});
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

Map<String, dynamic> _row(
  String id,
  String type,
  String title,
  String message, {
  Object? relatedId,
  bool read = false,
  Duration ago = const Duration(minutes: 12),
  Map<String, dynamic>? actor,
  Map<String, dynamic>? request,
  Map<String, dynamic>? ride,
}) =>
    {
      'id': id,
      'title': title,
      'message': message,
      'type': type,
      'isRead': read,
      'relatedId': relatedId,
      'createdAt': DateTime.now().subtract(ago).toUtc().toIso8601String(),
      if (actor != null) 'actor': actor,
      if (request != null) 'request': request,
      if (ride != null) 'ride': ride,
    };

const _asha = {'id': 'u-asha', 'name': 'Asha Rao', 'profilePicture': null};

Map<String, dynamic> _joinRequest({String status = 'pending'}) => _row(
      'n-join',
      'ride_request',
      'New Ride Request',
      'Asha Rao wants to join your ride from Chennai to Kanthalloor',
      relatedId: 'ride-1',
      actor: _asha,
      request: {'kind': 'ride', 'id': 'req-1', 'status': status},
      ride: {'id': 'ride-1', 'name': 'Kanthalloor Ride', 'coverImage': null},
    );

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

  Future<_FakeServer> show(
    WidgetTester tester,
    List<Map<String, dynamic>> rows, {
    ThemeData? theme,
    Size size = const Size(390, 844),
    double textScale = 1,
    void Function(_FakeServer)? arrange,
  }) async {
    final server = _FakeServer(rows);
    arrange?.call(server);
    ApiService.debugAdapter = server;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const NotificationsScreen(),
    ));
    await tester.pumpAndSettle();
    return server;
  }

  Finder filter(NotificationFilter f) =>
      find.byKey(ValueKey('notification-filter-${f.name}'));

  /// Taps a filter, bringing it into view first: the row of filters scrolls
  /// sideways when the letters are wide.
  Future<void> choose(WidgetTester tester, NotificationFilter f) async {
    await tester.ensureVisible(filter(f));
    await tester.pumpAndSettle();
    await tester.tap(filter(f));
    await tester.pumpAndSettle();
  }

  group('sections and filters', () {
    final rows = [
      _row('n1', 'ride_started', 'Ooty run has started', 'Vikram is on the move.',
          relatedId: 'r1'),
      _row('n2', 'buddy_accepted', 'Buddy Request Accepted',
          'Ravi accepted your travel buddy request!',
          relatedId: 'u-ravi', read: true),
      _row('n3', 'system', 'Riding in the rain', 'Slow down on wet descents.',
          ago: const Duration(days: 1, hours: 2)),
      _row('n4', 'post_comment', 'Priya commented on your post', 'Lovely road',
          relatedId: 'p1', read: true, ago: const Duration(days: 3)),
      _row('n5', 'settlement', 'Meera paid you', 'Rs 400 for Coorg run',
          relatedId: 'r2', read: true, ago: const Duration(days: 30)),
    ];

    testWidgets('rows sit under Today, Yesterday, This week and Earlier',
        (tester) async {
      await show(tester, rows);

      for (final heading in ['Today', 'Yesterday', 'This week', 'Earlier']) {
        expect(find.text(heading), findsOneWidget);
      }
      // In the order they came.
      final ys = [
        'Today',
        'Ooty run has started',
        'Yesterday',
        'Riding in the rain',
        'This week',
        'Priya commented on your post',
        'Earlier',
        'Meera paid you',
      ].map((t) => tester.getTopLeft(find.text(t)).dy).toList();
      expect(ys, [...ys]..sort());
      expect(tester.takeException(), isNull);
    });

    testWidgets('Unread, Rides and Social each show their own rows',
        (tester) async {
      await show(tester, rows);

      await choose(tester, NotificationFilter.unread);
      expect(find.text('Ooty run has started'), findsOneWidget);
      expect(find.text('Riding in the rain'), findsOneWidget);
      expect(find.text('Meera paid you'), findsNothing);

      await choose(tester, NotificationFilter.rides);
      expect(find.text('Ooty run has started'), findsOneWidget);
      expect(find.text('Meera paid you'), findsOneWidget);
      expect(find.text('Priya commented on your post'), findsNothing);
      expect(find.text('Riding in the rain'), findsNothing);

      await choose(tester, NotificationFilter.social);
      expect(find.text('Buddy Request Accepted'), findsOneWidget);
      expect(find.text('Priya commented on your post'), findsOneWidget);
      expect(find.text('Ooty run has started'), findsNothing);

      await choose(tester, NotificationFilter.all);
      expect(find.byType(NotificationRow), findsNWidgets(5));
    });

    testWidgets('the Unread filter counts, and says so when nothing is unread',
        (tester) async {
      final server = await show(tester, rows);
      expect(
          find.descendant(
              of: filter(NotificationFilter.unread), matching: find.text('2')),
          findsOneWidget);
      expect(find.byKey(NotificationTileText.unreadDotKey), findsNWidgets(2));

      await tester.tap(find.text('Mark all as read'));
      await tester.pumpAndSettle();

      expect(server.calls, contains('POST /notifications/read-all'));
      expect(find.byKey(NotificationTileText.unreadDotKey), findsNothing);
      expect(find.text('Mark all as read'), findsNothing);
      expect(
          find.descendant(
              of: filter(NotificationFilter.unread), matching: find.text('2')),
          findsNothing);

      await choose(tester, NotificationFilter.unread);
      expect(find.text('Nothing unread'), findsOneWidget);
    });

    testWidgets('the dots come back when marking all as read fails',
        (tester) async {
      await show(tester, rows,
          arrange: (s) => s.refusals['POST /notifications/read-all'] =
              (500, 'Internal server error'));

      await tester.tap(find.text('Mark all as read'));
      await tester.pumpAndSettle();

      expect(find.byKey(NotificationTileText.unreadDotKey), findsNWidgets(2));
      expect(find.text('Mark all as read'), findsOneWidget);
    });

    testWidgets('a tapped row loses its dot without the list reloading',
        (tester) async {
      final server = await show(tester, [
        _row('n3', 'system', 'Riding in the rain', 'Slow down on wet descents.'),
      ]);
      await tester.tap(find.text('Riding in the rain'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();

      expect(server.calls, contains('POST /notifications/n3/read'));
      expect(server.calls.where((c) => c == 'GET /notifications'), hasLength(1));
      expect(find.byKey(NotificationTileText.unreadDotKey), findsNothing);
    });
  });

  group('who it is about', () {
    testWidgets('a row about a rider leads with their initials and a badge',
        (tester) async {
      await show(tester, [
        _joinRequest(),
        _row('n9', 'ride_started', 'Ooty run has started', 'On the move.',
            relatedId: 'r1'),
      ]);

      expect(find.byType(Avatar), findsOneWidget);
      expect(find.text('AR'), findsOneWidget);
      // The badge on the photo, and the tile of the row with no rider.
      expect(find.byIcon(Icons.front_hand_rounded), findsOneWidget);
      expect(find.byIcon(Icons.play_circle_rounded), findsOneWidget);
    });
  });

  group('answering a request from the row', () {
    testWidgets('Accept answers the ride request and the row says so',
        (tester) async {
      final server = await show(tester, [_joinRequest()]);
      expect(find.text('Accept'), findsOneWidget);
      expect(find.text('Decline'), findsOneWidget);

      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();

      expect(server.calls, contains('POST /rides/requests/req-1/respond'));
      expect(server.bodies['POST /rides/requests/req-1/respond'],
          {'status': 'accepted'});
      expect(find.text('Accepted'), findsOneWidget);
      expect(find.text('Accept'), findsNothing);
      expect(find.text('Decline'), findsNothing);
      // Answering it reads it.
      expect(server.calls, contains('POST /notifications/n-join/read'));
      expect(find.byKey(NotificationTileText.unreadDotKey), findsNothing);
      // And the rider is still on the notifications page.
      expect(find.byType(NotificationsScreen), findsOneWidget);
    });

    testWidgets('Decline answers it the other way', (tester) async {
      final server = await show(tester, [_joinRequest()]);

      await tester.tap(find.text('Decline'));
      await tester.pumpAndSettle();

      expect(server.bodies['POST /rides/requests/req-1/respond'],
          {'status': 'rejected'});
      expect(find.text('Declined'), findsOneWidget);
    });

    testWidgets('a circle request and a buddy request go to their own routes',
        (tester) async {
      final server = await show(tester, [
        _row('n-circle', 'ride_request', 'New Group Join Request',
            'Asha Rao wants to join Road Warriors',
            relatedId: 'g1',
            actor: _asha,
            request: {'kind': 'circle', 'id': 'greq-1', 'status': 'pending'}),
        _row('n-buddy', 'buddy_request', 'New Buddy Request',
            'Ravi wants to be your travel buddy!',
            relatedId: 'freq-1',
            actor: {'id': 'u-ravi', 'name': 'Ravi', 'profilePicture': null},
            request: {'kind': 'buddy', 'id': 'freq-1', 'status': 'pending'}),
      ]);

      await tester.tap(find.text('Accept').first);
      await tester.pumpAndSettle();
      expect(server.calls, contains('PUT /groups/requests/greq-1'));
      expect(server.bodies['PUT /groups/requests/greq-1'], {'status': 'accepted'});

      await tester.tap(find.text('Decline'));
      await tester.pumpAndSettle();
      expect(server.calls, contains('POST /users/buddies/requests/freq-1/reject'));
      expect(find.text('Accepted'), findsOneWidget);
      expect(find.text('Declined'), findsOneWidget);
    });

    testWidgets("the server's reason is shown and the buttons stay",
        (tester) async {
      final server = await show(tester, [_joinRequest()],
          arrange: (s) => s.refusals['POST /rides/requests/req-1/respond'] =
              (400, 'No seats left'));

      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();

      expect(find.text('No seats left'), findsOneWidget);
      expect(find.text('Accept'), findsOneWidget);
      expect(find.text('Accepted'), findsNothing);
      // The list is read again, in case someone else answered it.
      expect(server.calls.where((c) => c == 'GET /notifications'), hasLength(2));
    });

    testWidgets('a request already answered shows how, with no buttons',
        (tester) async {
      await show(tester, [_joinRequest(status: 'rejected')]);
      expect(find.text('Declined'), findsOneWidget);
      expect(find.text('Accept'), findsNothing);
    });

    testWidgets('a row from an older server has no buttons and still opens',
        (tester) async {
      await show(tester, [
        _row('n-old', 'buddy_request', 'New Buddy Request',
            'Ravi wants to be your travel buddy!',
            relatedId: 'freq-1'),
      ]);
      expect(find.text('Accept'), findsNothing);
      expect(find.byType(Avatar), findsNothing);
      expect(find.byIcon(Icons.person_add_rounded), findsOneWidget);
    });
  });

  group('the ride reminder at the top', () {
    Map<String, dynamic> reminder({Duration ago = const Duration(hours: 2), bool read = false}) => _row(
          'n-rem',
          'ride_rest_reminder',
          'Tomorrow: Kanthalloor Ride',
          'Big day ahead. You leave Hebbal at 5:30 am with Vikram. Fuel up, check your tyres and get some sleep.',
          relatedId: 'ride-1',
          ago: ago,
          read: read,
        );

    testWidgets('a fresh reminder is the card, once, with its start time',
        (tester) async {
      await show(tester, [
        reminder(),
        _row('n9', 'ride_started', 'Ooty run has started', 'On the move.',
            relatedId: 'r1'),
      ]);

      expect(find.byType(RideReminderCard), findsOneWidget);
      expect(find.text('RIDE REMINDER'), findsOneWidget);
      expect(find.text('Kanthalloor Ride'), findsOneWidget);
      expect(find.text('Tomorrow · 5:30 am'), findsOneWidget);
      // Not listed a second time underneath.
      expect(find.text('Tomorrow: Kanthalloor Ride'), findsNothing);
      expect(find.byType(NotificationRow), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an old reminder is an ordinary row', (tester) async {
      await show(tester, [reminder(ago: const Duration(days: 2))]);
      expect(find.byType(RideReminderCard), findsNothing);
      expect(find.text('Tomorrow: Kanthalloor Ride'), findsOneWidget);
    });

    testWidgets('under a filter it is back in the list', (tester) async {
      await show(tester, [reminder()]);
      await choose(tester, NotificationFilter.rides);
      expect(find.byType(RideReminderCard), findsNothing);
      expect(find.text('Tomorrow: Kanthalloor Ride'), findsOneWidget);
    });

    test('"Riding today?" is a rest-day question, not a reminder', () {
      expect(
          rideReminderOf({
            'type': 'ride_rest_reminder',
            'title': 'Riding today?',
            'message': 'Day 2: Madikeri to Abbey Falls.'
          }),
          isNull);
      expect(RideReminderCard.startTimeIn('Be at Hebbal by 5:30 am.'), '5:30 am');
      expect(RideReminderCard.startTimeIn('Fuel up and sleep.'), isNull);
    });
  });

  group('loading, failing and empty', () {
    testWidgets('a list that cannot load says so and loads on Try again',
        (tester) async {
      final server = await show(tester, [
        _row('n1', 'system', 'Riding in the rain', 'Slow down.'),
      ], arrange: (s) => s.listFails = true);

      expect(find.text("Couldn't load notifications"), findsOneWidget);
      expect(find.text('No notifications yet'), findsNothing);

      server.listFails = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Riding in the rain'), findsOneWidget);
    });

    testWidgets('an empty list says what will show up here', (tester) async {
      await show(tester, []);
      expect(find.text('No notifications yet'), findsOneWidget);
      // Nothing to filter yet.
      expect(filter(NotificationFilter.all), findsNothing);
    });
  });

  group('fits', () {
    final busy = [
      _row('n-rem', 'ride_rest_reminder', 'Today: The long way round to Kanthalloor and back',
          'Ride day. Be at the Hebbal flyover service road petrol bunk by 5:30 am. Vikram starts the ride from there.',
          relatedId: 'ride-1', ago: const Duration(hours: 1)),
      _joinRequest(),
      _row('n3', 'system', 'Riding in the rain',
          'Roads in the Western Ghats are slippery after the first showers, so keep your speed down on the descents.'),
      _row('n4', 'post_comment', 'Priya Venkataraman commented on your post',
          'That stretch after Marayoor is the best road I have ridden this year',
          relatedId: 'p1',
          actor: {'id': 'u-p', 'name': 'Priya Venkataraman', 'profilePicture': null}),
    ];

    for (final (name, size, scale) in [
      ('a small phone at the largest text size', const Size(320, 568), 1.3),
      ('a usual phone', const Size(390, 844), 1.0),
    ]) {
      testWidgets('nothing overflows on $name, light or dark', (tester) async {
        await show(tester, busy, size: size, textScale: scale);
        expect(tester.takeException(), isNull);

        await show(tester, busy,
            size: size, textScale: scale, theme: AppTheme.dark);
        expect(tester.takeException(), isNull);
        expect(find.text('Accept'), findsOneWidget);
      });
    }
  });

  group('sorting rows into filters', () {
    test('a circle request is social even though its type says ride', () {
      expect(
          notificationKind({
            'type': 'ride_request',
            'title': 'New Group Join Request',
            'message': 'Asha wants to join Road Warriors',
            'relatedId': 'g1',
          }),
          NotificationKind.social);
      expect(
          notificationKind({
            'type': 'ride_request',
            'title': 'New Ride Request',
            'message': 'Asha wants to join your ride from Chennai to Ooty',
            'relatedId': 'r1',
          }),
          NotificationKind.ride);
      expect(
          notificationKind({
            'type': 'ride_request',
            'title': 'Someone asked',
            'message': '',
            'relatedId': 'x',
            'request': {'kind': 'circle', 'id': 'q', 'status': 'pending'},
          }),
          NotificationKind.social);
    });

    test('messages from Flettra and paper reminders are neither', () {
      expect(notificationKind({'type': 'system', 'title': 'Hello', 'message': ''}),
          NotificationKind.other);
      expect(notificationKind({'type': 'paper_reminder', 'title': 'Insurance'}),
          NotificationKind.other);
      expect(
          notificationKind({
            'type': 'system',
            'title': 'Ride Request Rejected',
            'message': 'Sorry, your request to join the ride was declined.',
            'relatedId': 'r1',
          }),
          NotificationKind.other);
    });

    test('headings by day', () {
      final now = DateTime(2026, 12, 26, 9);
      expect(sectionTitle(DateTime(2026, 12, 26, 0, 5), now: now), 'Today');
      expect(sectionTitle(DateTime(2026, 12, 25, 23, 55), now: now), 'Yesterday');
      expect(sectionTitle(DateTime(2026, 12, 21), now: now), 'This week');
      expect(sectionTitle(DateTime(2026, 12, 19), now: now), 'Earlier');
      expect(sectionTitle(null, now: now), 'Earlier');
    });

    test('only the newest reminder can be the card', () {
      final now = DateTime(2026, 12, 26, 9);
      Map<String, dynamic> r(String title, DateTime at) => {
            'type': 'ride_rest_reminder',
            'title': title,
            'message': '',
            'createdAt': at.toIso8601String(),
          };
      expect(
          featuredReminder([
            r('Today: Ooty run', DateTime(2026, 12, 26, 8)),
            r('Tomorrow: Ooty run', DateTime(2026, 12, 25, 19)),
          ], now: now)
              ?.when,
          'Today');
      // The newest is stale: an older one never takes its place.
      expect(
          featuredReminder([
            r('Today: Ooty run', DateTime(2026, 12, 24, 8)),
            r('Tomorrow: Ooty run', DateTime(2026, 12, 23, 19)),
          ], now: now),
          isNull);
    });
  });
}
