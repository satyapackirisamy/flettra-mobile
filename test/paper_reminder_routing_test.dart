import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/garage_screen.dart';
import 'package:flettra_mobile/src/screens/notifications_screen.dart';
import 'package:flettra_mobile/src/services/api_papers.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/notification_target.dart';
import 'package:flettra_mobile/src/utils/push_routing.dart';
import 'package:flettra_mobile/src/widgets/garage/papers_section.dart';
import 'package:flettra_mobile/src/widgets/notification_detail_sheet.dart';

const _vehicle = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';

/// Answers the way the server does, each answer inside `{success, data}`:
/// the notifications list, the garage, and the papers routes.
class _FakeServer implements HttpClientAdapter {
  _FakeServer(this.notifications);

  final List<Map<String, dynamic>> notifications;
  final List<String> calls = [];
  final List<Object?> bodies = [];

  /// A paper that runs out a year from now, whatever day the test runs.
  static String farDate() {
    final d = DateTime.now().toUtc().add(const Duration(days: 365));
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    final method = options.method;
    calls.add('$method $path');
    if (method != 'GET' && method != 'DELETE') bodies.add(options.data);

    if (method == 'GET' && path == '/notifications') return _ok(notifications);
    if (method == 'POST' && path.startsWith('/notifications/')) {
      return _ok({'ok': true});
    }
    if (method == 'GET' && path == '/users/me/vehicles') {
      return _ok([
        {
          'id': _vehicle,
          'type': 'bike',
          'make': 'Royal Enfield',
          'model': 'Himalayan 450',
          'isMain': true,
        },
      ]);
    }
    if (method == 'GET' && path == '/users/me/papers') {
      return _ok({
        'licence': null,
        'vehicles': [
          {
            'vehicleId': _vehicle,
            'odometerKm': 18240,
            'papers': [
              {'kind': 'puc', 'expiresOn': farDate(), 'dueKm': null},
              {'kind': 'service', 'expiresOn': null, 'dueKm': 19000},
            ],
          },
        ],
      });
    }
    if (method == 'PUT' && path == '/users/me/vehicles/$_vehicle/papers/insurance') {
      return _ok({'kind': 'insurance', 'expiresOn': '2027-01-01', 'dueKm': null});
    }
    if (method == 'PUT' && path == '/users/me/papers/licence') {
      return _ok({'kind': 'licence', 'expiresOn': '2031-06-30', 'dueKm': null});
    }
    if (method == 'PUT' && path == '/users/me/vehicles/$_vehicle/odometer') {
      return _ok({'vehicleId': _vehicle, 'odometerKm': 18500});
    }
    if (method == 'DELETE' && path.startsWith('/users/me/')) {
      return _ok({'deleted': true});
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

/// The row the server writes for a reminder: no related id.
Map<String, dynamic> _reminder({bool read = false}) => {
      'id': 'n1',
      'title': 'Insurance for Himalayan 450 expires in 7 days',
      'message':
          'It is valid till 27 Dec 2026. Renew it before then to stay covered.',
      'type': 'paper_reminder',
      'isRead': read,
      'relatedId': null,
      'createdAt': DateTime.now()
          .subtract(const Duration(minutes: 12))
          .toUtc()
          .toIso8601String(),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the notification list', () {
    const garage = NotificationTarget(NotificationDestination.garage);

    test('a paper reminder opens the Garage, with or without a related id', () {
      expect(notificationTarget(_reminder()), garage);
      expect(notificationTarget({'type': 'paper_reminder', 'relatedId': ''}), garage);
      expect(notificationTarget({'type': 'paper_reminder', 'relatedId': 'v1'}), garage);
      expect(notificationTarget({'type': 'paper_reminder'}), garage);
    });

    test('a bike\'s name never sends it anywhere else', () {
      // "group", "circle" and "join" in a title are how circles are guessed.
      for (final name in ['Group Therapy', 'Full Circle', 'Joint Venture', 'Ride or die']) {
        expect(
            notificationTarget({
              'type': 'paper_reminder',
              'relatedId': 'v1',
              'title': 'Insurance for $name expires tomorrow',
            }),
            garage,
            reason: name);
      }
    });

    test('its button says where it goes, and it is not a message from Flettra', () {
      expect(garage.label, 'Open garage');
      expect(garage.id, isEmpty);
      expect(isFlettraBroadcast(_reminder()), isFalse);
      expect(notificationBody(_reminder()),
          'It is valid till 27 Dec 2026. Renew it before then to stay covered.');
    });

    test('other rows with no related id still go nowhere', () {
      expect(notificationTarget({'type': 'ride_cancelled', 'relatedId': null}), isNull);
      expect(notificationTarget({'type': 'system', 'relatedId': null}), isNull);
      expect(notificationTarget({'type': 'paper', 'relatedId': null}), isNull);
    });

    test('it has its own icon, in the warn tokens, whatever the bike is called', () {
      const c = FlettraColors.light;
      for (final title in ['Insurance for Himalayan 450 expires in 7 days', 'Insurance for Group Therapy expires today']) {
        final style = notificationIconStyle(c, {..._reminder(), 'title': title});
        expect(style.icon, Icons.event_note_rounded);
        expect(style.iconColor, c.warn);
        expect(style.bgColor, c.warnWash);
      }
    });
  });

  group('a push', () {
    const garage = PushTarget(PushDestination.garage);

    test('a paper reminder opens the Garage', () {
      // What NotificationsService.create sends: type, no related id, the row's id.
      expect(pushTargetFor({'type': 'paper_reminder', 'notificationId': 'n1'}), garage);
      expect(pushTargetFor({'type': 'paper_reminder', 'relatedId': '', 'notificationId': 'n1'}), garage);
      expect(pushTargetFor({'type': ' paper_reminder '}), garage);
      expect(garage.id, isNull);
    });

    test('stray ids in the data never turn it into a chat or a ride', () {
      expect(pushTargetFor({'type': 'paper_reminder', 'rideId': 'r1'}), garage);
      expect(pushTargetFor({'type': 'paper_reminder', 'buddyId': 'u1'}), garage);
      expect(pushTargetFor({'type': 'paper_reminder', 'groupId': 'g1', 'relatedId': 'v1'}), garage);
    });

    test('the type is spelled as the server spells it', () {
      expect(paperReminderType, 'paper_reminder');
      // Anything else falls back to the notification list, as before.
      expect(pushTargetFor({'type': 'paper_reminders'}), const PushTarget(PushDestination.notifications));
      expect(pushTargetFor({'type': 'paper'}), const PushTarget(PushDestination.notifications));
    });
  });

  group('through the app', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      ApiService.wakeRetryPause = Duration.zero;
    });

    tearDown(() {
      ApiService.debugAdapter = null;
      ApiService.wakeRetryPause = const Duration(seconds: 2);
    });

    testWidgets('tapping the reminder marks it read and opens the Garage with the papers',
        (tester) async {
      final server = _FakeServer([_reminder()]);
      ApiService.debugAdapter = server;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: const NotificationsScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Insurance for Himalayan 450 expires in 7 days'));
      await tester.pumpAndSettle();

      expect(find.byType(GarageScreen), findsOneWidget);
      expect(server.calls, contains('POST /notifications/n1/read'));
      expect(server.calls, contains('GET /users/me/vehicles'));
      expect(server.calls, contains('GET /users/me/papers'));
      // The real page, with the server's papers read through the envelope.
      expect(find.byType(PapersSection), findsOneWidget);
      expect(find.text('18,240 km on the clock'), findsOneWidget);
      expect(find.text('Pollution certificate'), findsOneWidget);
      expect(find.text('Valid'), findsOneWidget);
      expect(find.text('760 km to go'), findsOneWidget);
      expect(find.text('Add a document'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('each call goes to its own route with only a date or a reading',
        (tester) async {
      final server = _FakeServer(const []);
      ApiService.debugAdapter = server;
      final api = ApiService();
      await tester.runAsync(() async {
        final papers = await api.getMyPapers();
        expect(papers.of(_vehicle).odometerKm, 18240);
        expect(papers.of(_vehicle).papers.map((p) => p.kind), [PaperKind.puc, PaperKind.service]);
        expect(papers.licence, isNull);

        final saved = await api.setVehiclePaper(_vehicle, PaperKind.insurance,
            paperPayload(PaperKind.insurance, expiresOn: DateTime.utc(2027, 1, 1)));
        expect(saved, VehiclePaper(kind: PaperKind.insurance, expiresOn: DateTime.utc(2027, 1, 1)));

        final licence = await api.setLicence(
            paperPayload(PaperKind.licence, expiresOn: DateTime.utc(2031, 6, 30)));
        expect(licence!.kind, PaperKind.licence);

        await api.setOdometer(_vehicle, 18500);
        await api.setOdometer(_vehicle, null);
        await api.clearVehiclePaper(_vehicle, PaperKind.puc);
        await api.clearLicence();
      });

      expect(server.calls, [
        'GET /users/me/papers',
        'PUT /users/me/vehicles/$_vehicle/papers/insurance',
        'PUT /users/me/papers/licence',
        'PUT /users/me/vehicles/$_vehicle/odometer',
        'PUT /users/me/vehicles/$_vehicle/odometer',
        'DELETE /users/me/vehicles/$_vehicle/papers/puc',
        'DELETE /users/me/papers/licence',
      ]);
      expect(server.bodies, [
        {'expiresOn': '2027-01-01'},
        {'expiresOn': '2031-06-30'},
        {'odometerKm': 18500},
        {'odometerKm': null},
      ]);
    });
  });
}
