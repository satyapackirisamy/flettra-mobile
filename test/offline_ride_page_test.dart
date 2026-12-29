import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/screens/ride_details_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/my_gender.dart';
import 'package:flettra_mobile/src/services/offline_outbox.dart';
import 'package:flettra_mobile/src/services/offline_ride_saver.dart';
import 'package:flettra_mobile/src/services/offline_rides.dart';
import 'package:flettra_mobile/src/services/session.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/widgets/offline/offline_notices.dart';
import 'package:flettra_mobile/src/widgets/offline/saved_for_offline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'offline_rides_test.dart' show MemoryStorage;

const _rideId = 'ride-1';
const _meId = 'me-1';

/// Answers what the ride page and the offline saver ask for, or nothing at
/// all while [down].
class _Server implements HttpClientAdapter {
  _Server(this.ride);

  Map<String, dynamic> ride;
  bool down = false;
  final List<String> calls = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    calls.add('${options.method} $path');
    if (down) {
      throw DioException.connectionError(
          requestOptions: options, reason: 'no network');
    }
    if (path == '/health') return _ok({'status': 'ok'});
    if (path == '/users/profile') return _ok({'id': _meId, 'name': 'Me Rider'});
    if (path == '/rides/$_rideId') return _ok(ride);
    if (path == '/rides/$_rideId/requests') return _ok(<dynamic>[]);
    if (path == '/rides/my-request/$_rideId') return _ok(null);
    if (path == '/rides/my-rides') return _ok([ride]);
    if (path == '/rides/$_rideId/weather') return _ok({'status': 'unavailable'});
    if (path == '/rides/$_rideId/hazards') return _ok(<dynamic>[]);
    if (path == '/rides/$_rideId/signals') return _ok(<dynamic>[]);
    if (path == '/chat/ride/$_rideId') return _ok(<dynamic>[]);
    if (path == '/users/me/medical-card') {
      return _ok({'bloodGroup': 'O+', 'shared': false});
    }
    if (path == '/rides/$_rideId/medical-cards') {
      return _ok({'open': false, 'riderIds': <String>[]});
    }
    if (path == '/rides/$_rideId/packing') {
      return _ok({
        'rideId': _rideId,
        'riderCount': 3,
        'isHost': false,
        'maxItems': 60,
        'items': [
          {
            'id': 'e1',
            'scope': 'everyone',
            'label': 'Helmet',
            'starter': true,
            'claimedBy': null,
            'claimedByMe': false,
            'checked': false,
            'checkedCount': 0,
            'canRemove': false,
          },
        ],
      });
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

String _day(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Map<String, dynamic> _ride({
  bool onIt = true,
  Duration leavesIn = const Duration(days: 1),
  String status = 'scheduled',
}) =>
    {
      'id': _rideId,
      'name': 'Coorg coffee run',
      'origin': 'Bengaluru',
      'destination': 'Coorg',
      'departureDate': _day(DateTime.now().add(leavesIn)),
      'departureTime': '05:30',
      'duration': 2,
      'seatsAvailable': 2,
      'pricePerSeat': '0.00',
      'priceType': 'budget',
      'description': 'Coffee estates and back.',
      'rules': '',
      'transportMode': 'bike',
      'visibility': 'anyone',
      'status': status,
      'coverImage': null,
      'waypoints': [
        {'name': 'Hassan'},
        {'name': 'Sakleshpur'},
      ],
      'driver': {'id': 'host-1', 'name': 'Vikram S', 'profilePicture': null},
      'passengers': [
        if (onIt) {'id': _meId, 'name': 'Me Rider'},
        {'id': 'rider-2', 'name': 'Asha Rao'},
      ],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryStorage storage;
  String? medical;

  setUp(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
            .accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    FlutterSecureStorage.setMockInitialValues({Session.userIdKey: _meId});
    ApiService.wakeRetryPause = Duration.zero;
    forgetMyGender();
    storage = MemoryStorage();
    medical = null;
    OfflineRides.debugStorage = storage;
    OfflineRides.debugSecure = (
      read: () async => medical,
      write: (text) async => medical = text,
      delete: () async => medical = null,
    );
    OfflineRides.probeEvery = null;
    OfflineRides.instance.debugReset();
    OfflineOutbox.instance.debugReset();
    OfflineOutbox.debugSender = null;
    OfflineRideSaver.debugReset();
  });

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
    OfflineRides.debugStorage = null;
    OfflineRides.debugSecure = null;
    OfflineRides.probeEvery = const Duration(seconds: 30);
    OfflineOutbox.debugSender = null;
    OfflineRides.instance.debugReset();
    OfflineOutbox.instance.debugReset();
    OfflineRideSaver.debugReset();
  });

  Future<void> host(WidgetTester tester, Widget child, {ThemeData? theme}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openRide(WidgetTester tester, _Server server) async {
    ApiService.debugAdapter = server;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const RideDetailsScreen(rideId: _rideId),
    ));
    await tester.pumpAndSettle();
  }

  group('the banners', () {
    testWidgets('take no room while there is nothing to say', (tester) async {
      await host(tester, const OfflineNotices());
      expect(find.byKey(const Key('offline-banner')), findsNothing);
      expect(find.byKey(const Key('back-online-banner')), findsNothing);
    });

    testWidgets('amber while a saved copy is on screen, with what waits',
        (tester) async {
      await host(tester, const OfflineNotices());

      OfflineRides.instance.serving.value = OfflineReason.noSignal;
      await tester.pump();
      expect(find.text('No signal. Showing your saved ride.'), findsOneWidget);
      expect(find.textContaining('wait on your phone'), findsNothing);

      OfflineOutbox.instance.waiting.value = 2;
      await tester.pump();
      expect(find.text('2 things wait on your phone to be sent.'), findsOneWidget);

      OfflineRides.instance.serving.value = OfflineReason.unreachable;
      await tester.pump();
      expect(find.text("Can't connect just now. Showing your saved ride."),
          findsOneWidget);

      OfflineRides.instance.reached();
      OfflineOutbox.instance.waiting.value = 0;
      await tester.pump();
      expect(find.byKey(const Key('offline-banner')), findsNothing);
    });

    testWidgets('back online says what was sent, then goes by itself',
        (tester) async {
      await host(tester, const OfflineNotices());
      OfflineOutbox.debugSender = (_) async => OutboxSend.sent;
      await OfflineOutbox.instance
          .add(OutboxKind.chat, _rideId, {'content': 'one'});
      await OfflineOutbox.instance
          .add(OutboxKind.chat, _rideId, {'content': 'two'});
      await OfflineOutbox.instance
          .add(OutboxKind.hazard, _rideId, {'kind': 'pothole'});
      await OfflineOutbox.instance.flush();
      await tester.pump();

      expect(find.text('Back online. 3 things sent.'), findsOneWidget);
      expect(find.text('2 chat messages, 1 hazard report'), findsOneWidget);

      await tester.pump(OfflineNotices.backOnlineFor);
      await tester.pump();
      expect(find.byKey(const Key('back-online-banner')), findsNothing);
    });

    testWidgets('the lime banner carries dark words in the dark theme too',
        (tester) async {
      await host(tester, const OfflineNotices(), theme: AppTheme.dark);
      OfflineOutbox.debugSender = (_) async => OutboxSend.sent;
      await OfflineOutbox.instance
          .add(OutboxKind.chat, _rideId, {'content': 'one'});
      await OfflineOutbox.instance.flush();
      await tester.pump();

      final c = tester.element(find.byKey(const Key('back-online-banner'))).c;
      final headline =
          tester.widget<Text>(find.text('Back online. 1 thing sent.'));
      expect(headline.style?.color, c.onBrand);
      expect(headline.style?.color, isNot(c.brand));

      await tester.pump(OfflineNotices.backOnlineFor);
    });
  });

  group('the Saved for offline card', () {
    testWidgets('takes no room for a ride that is not on the phone',
        (tester) async {
      await host(tester, const SavedForOfflineCard(rideId: _rideId));
      expect(find.byKey(const ValueKey('saved-for-offline')), findsNothing);
    });

    testWidgets('with only the route saved it says what is still to come',
        (tester) async {
      await OfflineRides.instance.keep(_rideId, _ride());
      await host(tester, const SavedForOfflineCard(rideId: _rideId, halts: 2));

      expect(find.text('Saved for offline'), findsOneWidget);
      expect(find.byKey(const ValueKey('offline-ready')), findsNothing);
      expect(find.text('Route and 2 halts'), findsOneWidget);
      expect(find.text('Not yet'), findsNWidgets(2)); // packing, weather
      expect(find.text('Your medical card'), findsNothing);
      expect(find.text('Update now'), findsOneWidget);
    });

    testWidgets('reads Ready with everything saved, and when', (tester) async {
      final at = DateTime(2027, 1, 3, 5, 10);
      final rides = OfflineRides.instance;
      await rides.keep(_rideId, _ride(), now: at);
      await rides.noteAnswer('/rides/$_rideId/packing', {'items': []}, now: at);
      await rides.noteAnswer('/rides/$_rideId/weather', {'status': 'ok'}, now: at);
      await rides.noteAnswer('/users/me/medical-card', {'bloodGroup': 'O+'}, now: at);

      await host(
          tester,
          SavedForOfflineCard(
            rideId: _rideId,
            halts: 1,
            clock: () => at.add(const Duration(minutes: 10)),
          ));

      expect(find.byKey(const ValueKey('offline-ready')), findsOneWidget);
      expect(find.textContaining('Updated 10 min ago'), findsOneWidget);
      expect(find.textContaining('on this phone'), findsOneWidget);
      expect(find.text('Route and 1 halt'), findsOneWidget);
      expect(find.text('as of 5:10 am'), findsOneWidget);
      expect(find.text('Your medical card'), findsOneWidget);
      expect(find.text('Not yet'), findsNothing);
      expect(find.text(SavedForOfflineCard.caption), findsOneWidget);
    });

    testWidgets('Ready is a lime fill with dark words, in both themes',
        (tester) async {
      final rides = OfflineRides.instance;
      await rides.keep(_rideId, _ride());
      await rides.noteAnswer('/rides/$_rideId/packing', {'items': []});
      await rides.noteAnswer('/rides/$_rideId/weather', {'status': 'ok'});

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await host(tester, const SavedForOfflineCard(rideId: _rideId),
            theme: theme);
        final pill = find.byKey(const ValueKey('offline-ready'));
        final c = tester.element(pill).c;
        expect((tester.widget<Container>(pill).decoration as BoxDecoration).color,
            c.brand);
        expect(tester.widget<Text>(find.text('Ready')).style?.color, c.onBrand);
      }
    });

    testWidgets('Update now fetches again, and says so when it cannot',
        (tester) async {
      await OfflineRides.instance.keep(_rideId, _ride());
      var asked = 0;
      var answer = false;
      await host(
          tester,
          SavedForOfflineCard(
            rideId: _rideId,
            save: (id) async {
              asked++;
              return answer;
            },
          ));

      await tester.tap(find.byKey(const Key('offline-update-now')));
      await tester.pumpAndSettle();
      expect(asked, 1);
      expect(find.text(SavedForOfflineCard.couldNotUpdate), findsOneWidget);

      answer = true;
      await tester.tap(find.byKey(const Key('offline-update-now')));
      await tester.pumpAndSettle();
      expect(asked, 2);
      expect(find.text(SavedForOfflineCard.couldNotUpdate), findsNothing);
    });
  });

  group('on the ride page', () {
    testWidgets('a rider on a ride that leaves tomorrow gets it saved in full',
        (tester) async {
      final server = _Server(_ride());
      await openRide(tester, server);

      expect(find.text('Saved for offline'), findsOneWidget);
      expect(find.byKey(const ValueKey('offline-ready')), findsOneWidget);
      expect(find.text('Route and 2 halts'), findsOneWidget);
      expect(find.text('Your medical card'), findsOneWidget);
      expect(await OfflineRides.instance.isKept(_rideId), isTrue);
      // The medical card went to the encrypted store, not the ride's file.
      expect(medical, contains('O+'));
      expect(storage.files.values.any((t) => t.contains('O+')), isFalse);
    });

    testWidgets('a ride weeks away is kept, without fetching the rest',
        (tester) async {
      final server = _Server(_ride(leavesIn: const Duration(days: 30)));
      await openRide(tester, server);

      // What the page itself read (packing, weather) is on the phone; the
      // rest waits for the ride to come near, or for "Update now".
      expect(find.text('Saved for offline'), findsOneWidget);
      expect(find.text('Your medical card'), findsNothing);
      expect(server.calls, isNot(contains('GET /chat/ride/$_rideId')));
      expect(server.calls, isNot(contains('GET /rides/my-rides')));
      expect(server.calls, isNot(contains('GET /users/me/medical-card')));
    });

    testWidgets('someone not on the ride gets nothing saved and no card',
        (tester) async {
      final server = _Server(_ride(onIt: false));
      await openRide(tester, server);

      expect(find.text('Coorg coffee run'), findsWidgets);
      expect(find.text('Saved for offline'), findsNothing);
      expect(await OfflineRides.instance.isKept(_rideId), isFalse);
      expect(storage.files, isEmpty);
    });

    testWidgets('a finished ride is dropped from the phone', (tester) async {
      await OfflineRides.instance.keep(_rideId, _ride());
      final server = _Server(_ride(status: 'completed'));
      await openRide(tester, server);

      expect(find.text('Saved for offline'), findsNothing);
      expect(await OfflineRides.instance.isKept(_rideId), isFalse);
    });

    testWidgets('with no signal the saved ride opens, and says so',
        (tester) async {
      final server = _Server(_ride());
      await openRide(tester, server);
      expect(find.byKey(const ValueKey('offline-ready')), findsOneWidget);

      // Close the page, lose the signal, open it again.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      server.down = true;
      await openRide(tester, server);

      expect(find.text('Coorg coffee run'), findsWidgets);
      expect(find.text('No signal. Showing your saved ride.'), findsOneWidget);
      expect(find.text('Saved for offline'), findsOneWidget);
      expect(find.text('Packing list'), findsWidgets);
      expect(find.text('Ride not found'), findsNothing);
      expect(OfflineRides.instance.serving.value, OfflineReason.noSignal);
    });

    testWidgets('when the signal returns the banner goes and the ride is read again',
        (tester) async {
      final server = _Server(_ride());
      await openRide(tester, server);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      server.down = true;
      await openRide(tester, server);
      expect(find.byKey(const Key('offline-banner')), findsOneWidget);

      server
        ..down = false
        ..ride = {..._ride(), 'name': 'Coorg coffee run, new time'}
        ..calls.clear();
      // What the check for the server does once it gets an answer.
      OfflineRides.instance.reached();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('offline-banner')), findsNothing);
      expect(server.calls, contains('GET /rides/$_rideId'));
      expect(find.text('Coorg coffee run, new time'), findsWidgets);
    });
  });
}
