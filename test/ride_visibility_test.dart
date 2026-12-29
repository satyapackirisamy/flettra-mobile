import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/create_ride_screen.dart';
import 'package:flettra_mobile/src/screens/edit_ride_screen.dart';
import 'package:flettra_mobile/src/screens/ride_details_screen.dart';
import 'package:flettra_mobile/src/services/my_gender.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/places_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/ride_visibility.dart';
import 'package:flettra_mobile/src/widgets/plan_ride_box.dart';
import 'package:flettra_mobile/src/widgets/ride_form_parts.dart';
import 'package:flettra_mobile/src/widgets/route_picker.dart';

/// "Anyone", "My circle" and "Just me": the choice when making and editing a
/// ride, and what the ride page shows for a ride just for its host.

const _rideId = 'ride-1';
const _meId = 'me-1';

/// Records what the app sends and answers the way the API does.
class _FakeServer implements HttpClientAdapter {
  _FakeServer({this.ride});

  Map<String, dynamic>? ride;
  final calls = <String>[];
  final queries = <String, Map<String, dynamic>>{};
  final bodies = <String, dynamic>{};

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    final key = '${options.method} $path';
    calls.add(key);
    queries[key] = Map.of(options.uri.queryParameters);
    if (requestStream != null) {
      final bytes = <int>[];
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
      if (bytes.isNotEmpty) bodies[key] = jsonDecode(utf8.decode(bytes));
    }
    Object? data = <dynamic>[];
    if (path == '/users/profile') data = {'id': _meId, 'name': 'Me'};
    if (path == '/rides' && options.method == 'POST') data = {'id': _rideId};
    if (path == '/rides/$_rideId' && options.method == 'GET') data = ride;
    if (path == '/rides/my-request/$_rideId') data = null;
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': data, 'timestamp': 'now'}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _NoPlanner extends PlannerApi {
  @override
  Future<PlannerStatus> status() async =>
      PlannerStatus(available: false, remaining: 0);
}

Future<void> _loadDmSans() async {
  final loader = FontLoader('DMSans');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/DMSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

Map<String, dynamic> _ride({
  String hostId = _meId,
  String? visibility = 'anyone',
}) =>
    {
      'id': _rideId,
      'name': 'Coorg loop',
      'origin': 'Bengaluru',
      'destination': 'Coorg',
      'departureDate': '2030-01-10',
      'departureTime': '05:00',
      'arrivalDate': '2030-01-11',
      'arrivalTime': '20:00',
      'duration': 2,
      'seatsAvailable': 3,
      'pricePerSeat': '0',
      'priceType': 'budget',
      'description': 'Easy pace',
      'transportMode': 'bike',
      'genderPreference': 'any',
      if (visibility != null) 'visibility': visibility,
      'status': 'scheduled',
      'shareToken': 'tok-1',
      'coverImage': null,
      'driver': {'id': hostId, 'name': 'Vikram S', 'profilePicture': null},
      'passengers': <dynamic>[],
    };

void main() {
  late _FakeServer server;

  setUpAll(_loadDmSans);

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    server = _FakeServer();
    ApiService.debugAdapter = server;
    ApiService.wakeRetryPause = Duration.zero;
    PlacesService.client = Dio(BaseOptions(baseUrl: 'http://test.invalid'))
      ..httpClientAdapter = _FakeServer();
  });

  tearDown(() {
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
  });

  group('RideVisibility', () {
    test('reads the API values, and a ride without one is open to anyone', () {
      expect(rideVisibilityOf({'visibility': 'solo'}), RideVisibility.solo);
      expect(rideVisibilityOf({'visibility': 'circle'}), RideVisibility.circle);
      expect(rideVisibilityOf({'visibility': 'anyone'}), RideVisibility.anyone);
      expect(rideVisibilityOf(<String, dynamic>{}), RideVisibility.anyone);
      expect(RideVisibility.tryParse('friends'), isNull);
      expect(RideVisibility.values.map((v) => v.apiValue),
          ['anyone', 'circle', 'solo']);
      expect(RideVisibility.solo.explanation,
          'Only you can see this ride. Nobody can find it or ask to join.');
    });
  });

  group('new ride', () {
    Future<void> open(WidgetTester tester, {ThemeData? theme}) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: theme ?? AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => CreateRideScreen(
                    plannerApi: _NoPlanner(),
                    routeFetcher: const RouteFetcher(),
                  ),
                )),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Future<void> typeTown(WidgetTester tester, String label, String town) async {
      await tester.enterText(find.widgetWithText(TextFormField, label), town);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
    }

    for (final entry
        in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
      testWidgets('offers three choices, each with its line (${entry.key})',
          (tester) async {
        await open(tester, theme: entry.value);
        await tester.tap(find.text('Who can join'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (final v in RideVisibility.values) {
          expect(find.byKey(ValueKey('visibility-${v.apiValue}')),
              findsOneWidget);
          expect(find.text(v.explanation), findsOneWidget);
        }
        // Who may join is asked only while others can.
        expect(find.text('Women only'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('visibility-solo')));
        await tester.pumpAndSettle();
        expect(find.text('Women only'), findsNothing);
      });
    }

    testWidgets('Just me is summed up on its row and sent as solo',
        (tester) async {
      await open(tester);
      await typeTown(tester, 'From', 'Bengaluru');
      await typeTown(tester, 'To', 'Coorg');

      await tester.tap(find.text('Who can join'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('visibility-solo')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Just me'), findsOneWidget);

      await tester.tap(find.text('Name, notes and rules'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(
            TextField, "What's this trip about? Who should join?"),
        'A quiet ride alone',
      );
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Publish ride'));
      await tester.pumpAndSettle();
      final sent = server.bodies['POST /rides'] as Map<String, dynamic>;
      expect(sent['visibility'], 'solo');
      expect(sent.containsKey('passengerIds'), isFalse);
    });
  });

  group('edit ride', () {
    Future<void> open(WidgetTester tester, Map<String, dynamic> ride) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: EditRideScreen(ride: ride, routeFetcher: const RouteFetcher()),
      ));
      await tester.pumpAndSettle();
    }

    Future<Map<String, dynamic>> save(WidgetTester tester) async {
      await tester.tap(find.text('Apply Changes'));
      await tester.pumpAndSettle();
      return server.bodies['PATCH /rides/$_rideId'] as Map<String, dynamic>;
    }

    RideVisibility? chosen(WidgetTester tester) => tester
        .widget<SegmentedChoice<RideVisibility?>>(
            find.byKey(const ValueKey('edit-visibility')))
        .value;

    testWidgets('a solo ride shows Just me and keeps it on an unrelated save',
        (tester) async {
      await open(tester, _ride(visibility: 'solo'));
      expect(chosen(tester), RideVisibility.solo);
      expect(find.text(RideVisibility.solo.explanation), findsOneWidget);

      final sent = await save(tester);
      // Nothing about who can see it is sent, so nothing can turn it public.
      expect(sent.containsKey('visibility'), isFalse);
      expect(sent['origin'], 'Bengaluru');
    });

    testWidgets('changing the choice sends the new value', (tester) async {
      await open(tester, _ride(visibility: 'solo'));
      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('edit-visibility')),
          matching: find.text('Buddies and clubs')));
      await tester.pumpAndSettle();
      expect(find.text(RideVisibility.circle.explanation), findsOneWidget);
      final sent = await save(tester);
      expect(sent['visibility'], 'circle');
    });

    testWidgets('an anyone ride can be made just for the host', (tester) async {
      await open(tester, _ride(visibility: 'anyone'));
      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('edit-visibility')),
          matching: find.text('Just me')));
      await tester.pumpAndSettle();
      final sent = await save(tester);
      expect(sent['visibility'], 'solo');
    });

    group('women-only and men-only', () {
      Future<void> pick(WidgetTester tester, String label) async {
        final field = find.byType(DropdownButtonFormField<GenderPreference>);
        await tester.ensureVisible(field);
        await tester.tap(field);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      GenderPreference? shown(WidgetTester tester) => tester
          .widget<DropdownButton<GenderPreference>>(
              find.byType(DropdownButton<GenderPreference>))
          .value;

      tearDown(forgetMyGender);

      testWidgets('a host it fits gets the note, and it is saved',
          (tester) async {
        noteMyProfile({'gender': 'female'});
        await open(tester, _ride(visibility: 'anyone'));
        expect(find.byKey(const ValueKey('restricted-ride-note')), findsNothing);
        await pick(tester, 'Women only');
        expect(shown(tester), GenderPreference.femaleOnly);
        expect(find.textContaining('Only women riders will see this ride'),
            findsOneWidget);
        final sent = await save(tester);
        expect(sent['genderPreference'], 'female_only');
      });

      testWidgets('a host it does not fit keeps the old choice and is told why',
          (tester) async {
        noteMyProfile({'gender': 'female'});
        await open(tester, _ride(visibility: 'anyone'));
        await pick(tester, 'Men only');
        expect(find.text('Only a man can host a men-only ride.'),
            findsOneWidget);
        expect(shown(tester), GenderPreference.any);
        expect(find.byKey(const ValueKey('restricted-ride-note')), findsNothing);
        final sent = await save(tester);
        expect(sent['genderPreference'], 'any');
      });
    });

    testWidgets('a value this app does not know is never overwritten',
        (tester) async {
      await open(tester, _ride(visibility: 'friends_of_friends'));
      expect(chosen(tester), isNull);
      final sent = await save(tester);
      expect(sent.containsKey('visibility'), isFalse);
    });
  });

  group('ride page', () {
    Future<void> show(WidgetTester tester, Map<String, dynamic> ride,
        {String? shareToken, ThemeData? theme}) async {
      server.ride = ride;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      TestWidgetsFlutterBinding.instance.platformDispatcher
              .accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(TestWidgetsFlutterBinding
          .instance.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await tester.pumpWidget(MaterialApp(
        theme: theme ?? AppTheme.light,
        home: RideDetailsScreen(rideId: _rideId, shareToken: shareToken),
      ));
      await tester.pumpAndSettle();
    }

    for (final entry
        in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
      testWidgets(
          'a solo ride: Just me chip, no share, no call for riders '
          '(${entry.key})', (tester) async {
        await show(tester, _ride(visibility: 'solo'), theme: entry.value);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('ride-just-me-chip')), findsOneWidget);
        expect(find.text('Just me'), findsOneWidget);
        expect(find.byTooltip('Share ride'), findsNothing);
        expect(find.text('Waiting for riders'), findsNothing);
        expect(find.text('Share the ride so others can find it.'), findsNothing);
        expect(find.textContaining('seats left'), findsNothing);
      });
    }

    testWidgets('an anyone ride keeps its share button and its call for riders',
        (tester) async {
      await show(tester, _ride(visibility: 'anyone'));
      expect(find.byKey(const ValueKey('ride-just-me-chip')), findsNothing);
      expect(find.byTooltip('Share ride'), findsOneWidget);
      expect(find.text('Waiting for riders'), findsOneWidget);
    });

    testWidgets('a circle ride says who it is for', (tester) async {
      await show(tester, _ride(visibility: 'circle'));
      expect(find.text('Buddies and groups only'), findsOneWidget);
    });

    testWidgets('opened from a share link, the token goes with the load',
        (tester) async {
      await show(tester, _ride(hostId: 'host-1', visibility: 'circle'),
          shareToken: 'tok-1');
      expect(server.queries['GET /rides/$_rideId'], {'share': 'tok-1'});
    });

    testWidgets('opened any other way, no token is sent', (tester) async {
      await show(tester, _ride(visibility: 'anyone'));
      expect(server.queries['GET /rides/$_rideId'], isEmpty);
    });
  });
}
