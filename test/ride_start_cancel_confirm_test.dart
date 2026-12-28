import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'package:flettra_mobile/src/screens/ride_details_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/widgets/confirm_action_sheet.dart';

const _rideId = 'ride-1';
const _meId = 'user-me';

/// Answers what the ride page asks for, and takes a start or a cancel.
class _FakeServer implements HttpClientAdapter {
  _FakeServer(this.ride);

  Map<String, dynamic> ride;

  /// When set, starting and cancelling are refused with this.
  String? refuse;

  /// Every request that changes something, as `METHOD path`.
  final List<String> writes = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    if (options.method != 'GET') writes.add('${options.method} $path');
    if (path == '/users/profile') return _ok({'id': _meId, 'name': 'Me'});
    if (options.method == 'POST' &&
        (path == '/rides/$_rideId/start' || path == '/rides/$_rideId/cancel')) {
      if (refuse != null) return _json(400, {'message': refuse});
      ride = {
        ...ride,
        'status': path.endsWith('/start') ? 'ongoing' : 'cancelled',
      };
      return _ok(ride);
    }
    if (path == '/rides/$_rideId') return _ok(ride);
    if (path == '/rides/$_rideId/requests') return _ok(<dynamic>[]);
    if (path == '/rides/my-request/$_rideId') return _ok(null);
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

/// My own scheduled ride, leaving [leaves].
Map<String, dynamic> _ride(DateTime leaves,
        {List<Map<String, dynamic>> passengers = const []}) =>
    {
      'id': _rideId,
      'name': 'Kanthalloor run',
      'origin': 'Chennai',
      'destination': 'Kanthalloor',
      'departureDate': DateFormat('yyyy-MM-dd').format(leaves),
      'departureTime': DateFormat('HH:mm').format(leaves),
      'duration': 2,
      'seatsAvailable': 2,
      'pricePerSeat': '2500.00',
      'priceType': 'budget',
      'transportMode': 'bike',
      'visibility': 'anyone',
      'status': 'scheduled',
      'coverImage': null,
      'driver': {'id': _meId, 'name': 'Me', 'profilePicture': null},
      'passengers': passengers,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // As with "reduce motion" on: the ride page's buttons hold still, so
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
      {ThemeData? theme}) async {
    ApiService.debugAdapter = server;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      home: const RideDetailsScreen(rideId: _rideId),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
  }

  final early = DateTime.now().add(const Duration(hours: 8));

  group('starting a ride', () {
    testWidgets('hours early: the host is asked, and nothing is sent yet',
        (tester) async {
      final server = _FakeServer(_ride(early));
      await show(tester, server);
      await tester.tap(find.text('Start ride'));
      await tester.pumpAndSettle();

      expect(find.byType(ConfirmActionSheet), findsOneWidget);
      expect(find.text('Start this ride now?'), findsOneWidget);
      expect(find.textContaining('Leaves '), findsOneWidget);
      expect(
          find.textContaining('That is about 8 hours from now. Starting '
              'tells every rider the ride has begun'),
          findsOneWidget);
      expect(server.writes, isEmpty);
    });

    testWidgets('Not yet leaves the ride as it was', (tester) async {
      final server = _FakeServer(_ride(early));
      await show(tester, server);
      await tester.tap(find.text('Start ride'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not yet'));
      await tester.pumpAndSettle();

      expect(find.byType(ConfirmActionSheet), findsNothing);
      expect(server.writes, isEmpty);
      expect(find.text('Start ride'), findsOneWidget);
    });

    testWidgets('a tap outside the sheet does not start it either',
        (tester) async {
      final server = _FakeServer(_ride(early));
      await show(tester, server);
      await tester.tap(find.text('Start ride'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(195, 60));
      await tester.pumpAndSettle();

      expect(find.byType(ConfirmActionSheet), findsNothing);
      expect(server.writes, isEmpty);
    });

    testWidgets('Start now starts it', (tester) async {
      final server = _FakeServer(_ride(early));
      await show(tester, server);
      await tester.tap(find.text('Start ride'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start now'));
      await tester.pumpAndSettle();

      expect(server.writes, ['POST /rides/$_rideId/start']);
      expect(find.byType(ConfirmActionSheet), findsNothing);
      expect(find.text('Start ride'), findsNothing);
    });

    testWidgets('a refusal stays on the sheet', (tester) async {
      final server = _FakeServer(_ride(early))
        ..refuse = 'Ride is already cancelled';
      await show(tester, server);
      await tester.tap(find.text('Start ride'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start now'));
      await tester.pumpAndSettle();

      expect(find.byType(ConfirmActionSheet), findsOneWidget);
      expect(find.text('Ride is already cancelled'), findsOneWidget);
    });

    testWidgets('the Start now button is the lime fill, in light and dark',
        (tester) async {
      for (final (theme, colors) in [
        (AppTheme.light, FlettraColors.light),
        (AppTheme.dark, FlettraColors.dark),
      ]) {
        await show(tester, _FakeServer(_ride(early)), theme: theme);
        await tester.tap(find.text('Start ride'));
        await tester.pumpAndSettle();
        final box = tester.widget<Container>(find
            .ancestor(
                of: find.text('Start now'), matching: find.byType(Container))
            .first);
        expect((box.decoration! as BoxDecoration).color, colors.highlight);
        expect(tester.widget<Text>(find.text('Start now')).style!.color,
            colors.onHighlight);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    });

    testWidgets('ten minutes before leaving: one tap, no question',
        (tester) async {
      final server = _FakeServer(
          _ride(DateTime.now().add(const Duration(minutes: 10))));
      await show(tester, server);
      await tester.tap(find.text('Start ride'));
      await tester.pumpAndSettle();

      expect(find.byType(ConfirmActionSheet), findsNothing);
      expect(server.writes, ['POST /rides/$_rideId/start']);
    });

    testWidgets('after the leaving time: one tap, no question',
        (tester) async {
      final server = _FakeServer(
          _ride(DateTime.now().subtract(const Duration(hours: 1))));
      await show(tester, server);
      await tester.tap(find.text('Start ride'));
      await tester.pumpAndSettle();

      expect(find.byType(ConfirmActionSheet), findsNothing);
      expect(server.writes, ['POST /rides/$_rideId/start']);
    });
  });

  group('cancelling a ride', () {
    final riders = [
      {'id': 'user-a', 'name': 'Asha Rao'},
      {'id': 'user-k', 'name': 'Kiran Mehta'},
    ];

    testWidgets('asks first and says how many riders it reaches',
        (tester) async {
      final server = _FakeServer(_ride(early, passengers: riders));
      await show(tester, server);
      await openMenu(tester);
      await tester.tap(find.text('Cancel ride'));
      await tester.pumpAndSettle();

      expect(find.text('Cancel this ride?'), findsOneWidget);
      expect(find.text('2 riders have joined'), findsOneWidget);
      expect(find.text('Everyone on it is told the ride is cancelled.'),
          findsOneWidget);
      expect(find.text("You can't bring a cancelled ride back."),
          findsOneWidget);
      expect(server.writes, isEmpty);
    });

    testWidgets('Keep the ride changes nothing', (tester) async {
      final server = _FakeServer(_ride(early, passengers: riders));
      await show(tester, server);
      await openMenu(tester);
      await tester.tap(find.text('Cancel ride'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep the ride'));
      await tester.pumpAndSettle();

      expect(find.byType(ConfirmActionSheet), findsNothing);
      expect(server.writes, isEmpty);
    });

    testWidgets('Cancel ride on the sheet cancels it', (tester) async {
      final server = _FakeServer(_ride(early, passengers: riders));
      await show(tester, server);
      await openMenu(tester);
      await tester.tap(find.text('Cancel ride'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
          of: find.byType(ConfirmActionSheet),
          matching: find.text('Cancel ride')));
      await tester.pumpAndSettle();

      expect(server.writes, ['POST /rides/$_rideId/cancel']);
      expect(find.byType(ConfirmActionSheet), findsNothing);
    });

    testWidgets('one rider, and none', (tester) async {
      await show(tester, _FakeServer(_ride(early, passengers: [riders.first])));
      await openMenu(tester);
      await tester.tap(find.text('Cancel ride'));
      await tester.pumpAndSettle();
      expect(find.text('1 rider has joined'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      await show(tester, _FakeServer(_ride(early)));
      await openMenu(tester);
      await tester.tap(find.text('Cancel ride'));
      await tester.pumpAndSettle();
      expect(find.textContaining('joined'), findsNothing);
      expect(find.text('Everyone on it is told the ride is cancelled.'),
          findsNothing);
      expect(find.text("You can't bring a cancelled ride back."),
          findsOneWidget);
    });
  });
}
