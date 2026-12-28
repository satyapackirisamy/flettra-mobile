import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/medical_card_screen.dart';
import 'package:flettra_mobile/src/screens/packing_list_screen.dart';
import 'package:flettra_mobile/src/screens/ride_details_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/my_gender.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/medical/rider_medical_card_sheet.dart';

const _rideId = 'ride-1';
const _hostId = 'host-1';
const _meId = 'me-1';
const _ashaId = 'rider-2';
const _kiranId = 'rider-3';

/// Answers what the ride page asks for, each answer inside `{success, data}`,
/// with the medical card and packing routes as the server has them.
class _FakeServer implements HttpClientAdapter {
  _FakeServer({required this.ride, this.cards, this.packing = true});

  final Map<String, dynamic> ride;

  /// What `GET /rides/:id/medical-cards` answers. Null answers 403.
  Map<String, dynamic>? cards;

  /// Whether the packing list answers; false refuses it (not a member).
  bool packing;

  /// A rider's card by user id. Missing answers 404.
  final Map<String, Map<String, dynamic>> riderCards = {};

  /// What `GET /users/me/medical-card` answers on the Medical card screen.
  Map<String, dynamic> myCard = {
    'bloodGroup': null,
    'allergies': null,
    'conditions': null,
    'medicines': null,
    'shared': false,
    'emergencyContact': null,
  };

  final List<String> calls = [];
  final List<Map<String, dynamic>> _claims = [];

  int count(String call) => calls.where((c) => c == call).length;

  Map<String, dynamic> get _packingList => {
        'rideId': _rideId,
        'riderCount': 4,
        'isHost': false,
        'maxItems': 60,
        'items': [
          {
            'id': 's1',
            'scope': 'shared',
            'label': 'First-aid kit',
            'starter': true,
            'claimedBy': _claims.isEmpty ? null : _claims.last,
            'claimedByMe': _claims.isNotEmpty,
            'checked': false,
            'checkedCount': 0,
            'canRemove': false,
          },
          {
            'id': 'e1',
            'scope': 'everyone',
            'label': 'Helmet',
            'starter': true,
            'claimedBy': null,
            'claimedByMe': false,
            'checked': true,
            'checkedCount': 2,
            'canRemove': false,
          },
        ],
      };

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    calls.add('${options.method} $path');
    if (path == '/users/profile') return _ok({'id': _meId, 'name': 'Me Rider'});
    if (path == '/rides/$_rideId') return _ok(ride);
    if (path == '/rides/$_rideId/requests') return _ok(<dynamic>[]);
    if (path == '/rides/my-request/$_rideId') return _ok(null);
    if (path == '/users/me/medical-card') {
      if (options.method == 'PUT') {
        myCard = {...myCard, ...(options.data as Map).cast<String, dynamic>()};
      }
      return _ok(myCard);
    }
    if (path == '/rides/$_rideId/medical-cards') {
      final answer = cards;
      if (answer == null) {
        return _json(403, {'message': 'You are not a member of this ride'});
      }
      return _ok(answer);
    }
    final card = RegExp('^/rides/$_rideId/riders/([^/]+)/medical-card\$').firstMatch(path);
    if (card != null) {
      final found = riderCards[card.group(1)];
      if (found == null) return _json(404, {'message': 'No medical card to show'});
      return _ok(found);
    }
    if (path.startsWith('/rides/$_rideId/packing')) {
      if (!packing) {
        return _json(403, {'message': 'You are not a member of this ride'});
      }
      if (options.method == 'POST' && path.endsWith('/s1/claim')) {
        _claims.add({'id': _meId, 'name': 'Me Rider', 'profilePicture': null});
      }
      return _ok(_packingList);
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

const _others = [
  {'id': _ashaId, 'name': 'Asha Rao'},
  {'id': _kiranId, 'name': 'Kiran Mehta'},
];

const _onRide = [
  {'id': _meId, 'name': 'Me Rider'},
  ..._others,
];

Map<String, dynamic> _ride({
  String hostId = _hostId,
  String status = 'scheduled',
  String visibility = 'anyone',
  List<Map<String, dynamic>> passengers = _onRide,
}) =>
    {
      'id': _rideId,
      'name': 'Winter desert run',
      'origin': 'Chennai',
      'destination': 'Jaisalmer',
      'departureDate': '2026-12-10',
      'departureTime': '05:00',
      'duration': 9,
      'seatsAvailable': 2,
      'pricePerSeat': '25000.00',
      'priceType': 'budget',
      'description': 'Nine days across the Deccan to the Thar.',
      'rules': '',
      'transportMode': 'bike',
      'visibility': visibility,
      'status': status,
      'coverImage': null,
      'driver': {'id': hostId, 'name': 'Vikram S', 'profilePicture': null},
      'passengers': passengers,
    };

Map<String, dynamic> _open(List<String> riderIds) => {
      'open': true,
      'opensAt': '2026-12-09T00:00:00.000Z',
      'closesAt': null,
      'riderIds': riderIds,
    };

const _closed = {
  'open': false,
  'opensAt': '2026-12-09T00:00:00.000Z',
  'closesAt': '2026-12-20T00:00:00.000Z',
  'riderIds': <String>[],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // As with the system's "reduce motion" on: the ride page's action buttons
    // loop for as long as they show, and hold still with it on.
    TestWidgetsFlutterBinding.instance.platformDispatcher
            .accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.wakeRetryPause = Duration.zero;
    forgetMyGender();
  });

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
  });

  Future<void> show(WidgetTester tester, _FakeServer server,
      {ThemeData? theme, Size size = const Size(390, 844), double text = 1}) async {
    ApiService.debugAdapter = server;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: const RideDetailsScreen(rideId: _rideId),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openRiders(WidgetTester tester) async {
    await tester.tap(find.text('Riders'));
    await tester.pumpAndSettle();
  }

  group('the packing list on the ride page', () {
    for (final (name, theme) in [('light', AppTheme.light), ('dark', AppTheme.dark)]) {
      testWidgets('a rider on the ride gets the row with its line ($name)',
          (tester) async {
        final server = _FakeServer(ride: _ride(), cards: _closed);
        await show(tester, server, theme: theme);
        expect(find.text('Packing list'), findsOneWidget);
        expect(find.text('0 of 1 taken · You: 1 of 1'), findsOneWidget);
        expect(server.count('GET /rides/$_rideId/packing'), 1);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('it opens the list under the ride\'s name, and the line follows a claim',
        (tester) async {
      final server = _FakeServer(ride: _ride(), cards: _closed);
      await show(tester, server);
      await tester.tap(find.byKey(const ValueKey('packing-entry')));
      await tester.pumpAndSettle();
      expect(find.byType(PackingListScreen), findsOneWidget);
      expect(find.text('Winter desert run · 4 riders'), findsOneWidget);

      await tester.tap(find.byKey(const Key('packing-claim-s1')));
      await tester.pumpAndSettle();
      expect(server.calls, contains('POST /rides/$_rideId/packing/s1/claim'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('1 of 1 taken · You: 1 of 1'), findsOneWidget);
    });

    testWidgets('someone not on the ride is never shown it, and nothing is asked',
        (tester) async {
      final server = _FakeServer(ride: _ride(passengers: _others), cards: _closed);
      await show(tester, server);
      expect(find.text('Packing list'), findsNothing);
      expect(server.count('GET /rides/$_rideId/packing'), 0);
      expect(server.count('GET /rides/$_rideId/medical-cards'), 0);
    });

    testWidgets('a finished ride has no packing row', (tester) async {
      final server = _FakeServer(ride: _ride(status: 'completed'), cards: _closed);
      await show(tester, server);
      expect(find.text('Packing list'), findsNothing);
      expect(server.count('GET /rides/$_rideId/packing'), 0);
    });

    testWidgets('a ride just for me has no packing row', (tester) async {
      final server = _FakeServer(
          ride: _ride(hostId: _meId, visibility: 'solo', passengers: const []),
          cards: _closed);
      await show(tester, server);
      expect(find.text('Packing list'), findsNothing);
    });

    testWidgets('a refusal from the server leaves the row out', (tester) async {
      final server = _FakeServer(ride: _ride(), cards: _closed, packing: false);
      await show(tester, server);
      expect(find.text('Packing list'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('medical cards on the ride page', () {
    testWidgets('asked once; riders whose card opens get the button',
        (tester) async {
      final server = _FakeServer(ride: _ride(), cards: _open([_ashaId, _hostId]));
      server.riderCards[_ashaId] = {
        'userId': _ashaId,
        'name': 'Asha Rao',
        'bloodGroup': 'B+',
        'allergies': 'Peanuts',
        'conditions': null,
        'medicines': null,
        'emergencyContact': {'name': 'Ravi Rao', 'phone': '+919812345678'},
      };
      await show(tester, server);
      expect(server.count('GET /rides/$_rideId/medical-cards'), 1);

      await openRiders(tester);
      expect(find.byTooltip("Asha Rao's medical card"), findsOneWidget);
      expect(find.byTooltip("Vikram S's medical card"), findsOneWidget);
      expect(find.byTooltip("Kiran Mehta's medical card"), findsNothing);
      // What was on the rows before is still there.
      expect(find.byTooltip('Report or block Asha Rao'), findsOneWidget);
      // Still one call for the whole ride, not one per rider.
      expect(server.count('GET /rides/$_rideId/medical-cards'), 1);
      expect(server.calls.where((c) => c.contains('/riders/')), isEmpty);

      await tester.tap(find.byTooltip("Asha Rao's medical card"));
      await tester.pumpAndSettle();
      expect(find.byType(RiderMedicalCardSheet), findsOneWidget);
      expect(find.text('B+'), findsOneWidget);
      expect(find.text('Peanuts'), findsOneWidget);
      expect(find.text('Call Ravi Rao'), findsOneWidget);
      expect(find.text('Health conditions'), findsNothing);
      expect(server.count('GET /rides/$_rideId/riders/$_ashaId/medical-card'), 1);
    });

    testWidgets('a card that closed in the meantime is one quiet line',
        (tester) async {
      final server = _FakeServer(ride: _ride(), cards: _open([_kiranId]));
      await show(tester, server);
      await openRiders(tester);
      await tester.tap(find.byTooltip("Kiran Mehta's medical card"));
      await tester.pumpAndSettle();
      expect(find.text(medicalCardUnavailable), findsOneWidget);
      expect(find.textContaining('No medical card to show'), findsNothing);
    });

    testWidgets('outside the ride\'s days nobody has the button', (tester) async {
      final server = _FakeServer(ride: _ride(), cards: _closed);
      await show(tester, server);
      await openRiders(tester);
      expect(find.byIcon(Icons.medical_services_outlined), findsNothing);
      expect(find.byKey(const ValueKey('medical-card-line')), findsNothing);
    });

    testWidgets('a failed answer leaves the riders list as it was', (tester) async {
      final server = _FakeServer(ride: _ride());
      await show(tester, server);
      expect(tester.takeException(), isNull);
      await openRiders(tester);
      expect(find.text('Asha Rao'), findsOneWidget);
      expect(find.byIcon(Icons.medical_services_outlined), findsNothing);
    });

    testWidgets('my card is not showing: one quiet line opens the Medical card screen',
        (tester) async {
      final server = _FakeServer(ride: _ride(), cards: _open([_ashaId]));
      await show(tester, server);
      final line = find.byKey(const ValueKey('medical-card-line'));
      expect(line, findsOneWidget);
      expect(find.text('Show your medical card to this group'), findsOneWidget);

      await tester.ensureVisible(line);
      await tester.pumpAndSettle();
      await tester.tap(line);
      await tester.pumpAndSettle();
      expect(find.byType(MedicalCardScreen), findsOneWidget);

      // Turned on in there: back on the ride, the line has gone.
      await tester.tap(find.byKey(const Key('blood-O+')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('medical-share')));
      await tester.tap(find.byKey(const Key('medical-share')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('medical-save')));
      await tester.pumpAndSettle();
      expect(server.myCard['shared'], isTrue);
      expect(server.myCard['bloodGroup'], 'O+');
      server.cards = _open([_ashaId, _meId]);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('medical-card-line')), findsNothing);
      expect(server.count('GET /rides/$_rideId/medical-cards'), 2);
    });

    testWidgets('my card is showing: no line, and my own row opens it as riders see it',
        (tester) async {
      final server = _FakeServer(ride: _ride(), cards: _open([_meId]));
      await show(tester, server);
      expect(find.byKey(const ValueKey('medical-card-line')), findsNothing);
      await openRiders(tester);
      expect(find.byTooltip('Your medical card, as riders see it'), findsOneWidget);
    });

    testWidgets('the riders sheet fits a small phone at large text', (tester) async {
      final server = _FakeServer(
          ride: _ride(), cards: _open([_ashaId, _kiranId, _hostId, _meId]));
      await show(tester, server,
          theme: AppTheme.dark, size: const Size(320, 568), text: 1.3);
      expect(tester.takeException(), isNull);
      // Bring the tiles to the middle of the screen, clear of the pinned bar.
      final page = find.byType(Scrollable).first;
      final dy = tester.getCenter(find.text('Riders')).dy - 300;
      if (dy > 0) {
        await tester.drag(page, Offset(0, -dy));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      await openRiders(tester);
      expect(find.byTooltip("Asha Rao's medical card"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
