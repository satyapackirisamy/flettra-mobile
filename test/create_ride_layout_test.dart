import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/create_ride_screen.dart';
import 'package:flettra_mobile/src/screens/ride_plan_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/my_gender.dart';
import 'package:flettra_mobile/src/services/places_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/ride_plan.dart';
import 'package:flettra_mobile/src/widgets/plan_day_edit_sheet.dart';
import 'package:flettra_mobile/src/widgets/plan_ride_box.dart';
import 'package:flettra_mobile/src/widgets/route_picker.dart';
import 'package:flettra_mobile/src/utils/route_options.dart';

/// Answers every route question with [routes] at once.
class _FakeRoutes extends RouteFetcher {
  _FakeRoutes(this.routes);

  final List<RouteOption> routes;
  final asked = <String>[];

  @override
  Future<RoutesAnswer> fetch({
    required String origin,
    required String destination,
    List<String> stops = const [],
    String? transportMode,
  }) async {
    asked.add('$origin > $destination ($transportMode)');
    return RoutesAnswer(routes);
  }
}

/// The new-ride form: everything on one screen, the rest in sheets.
///
/// The real DM Sans files are loaded so widths and heights are the ones a
/// phone would measure; the default test font is a row of squares.

/// Records what the app sends and answers the way the API does.
class _FakeServer implements HttpClientAdapter {
  final List<String> calls = [];
  final Map<String, dynamic> bodies = {};

  /// Saving a ride's itinerary answers with a server error while this is set.
  bool itineraryFails = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final key = '${options.method} ${options.path}';
    calls.add(key);
    if (requestStream != null) {
      final bytes = <int>[];
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
      if (bytes.isNotEmpty) bodies[key] = jsonDecode(utf8.decode(bytes));
    }
    if (itineraryFails && options.path.startsWith('/itinerary/')) {
      return ResponseBody.fromString(
        jsonEncode({'statusCode': 500, 'message': 'Internal server error'}),
        500,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    final data = options.path == '/rides' ? {'id': 'ride-1'} : [];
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

class _FakePlanner extends PlannerApi {
  _FakePlanner({this.available = true});

  final bool available;

  @override
  Future<PlannerStatus> status() async =>
      PlannerStatus(available: available, remaining: 3);

  @override
  Future<PlannerAnswer> plan(String prompt) async =>
      PlannerAnswer(plan: _plan, remaining: 2);

  /// What "Rewrite plan" sent: the plan as the server would get it.
  final List<Map<String, dynamic>> revised = [];

  @override
  Future<PlannerAnswer> revise(RidePlan plan, String change) async {
    revised.add(plan.toJson());
    return PlannerAnswer(plan: _rewritten, remaining: 1);
  }
}

/// What the fake planner rewrites any plan into: a day longer, and to
/// another town.
final RidePlan _rewritten = RidePlan.from({
  'title': 'Chennai to Thekkady',
  'about': 'Highway south, then the ghat to Thekkady and a morning in Periyar.',
  'origin': 'Chennai',
  'destination': 'Thekkady',
  'transportMode': 'car',
  'riders': 6,
  'distanceKm': 640,
  'perHeadInr': 5100,
  'startDate': '',
  'dayPlans': [
    {
      'title': 'Chennai to Madurai',
      'distanceKm': 460,
      'notes': [
        {'time': '5:00 am', 'text': 'Leave before the Tambaram traffic'},
      ],
    },
    {
      'title': 'Madurai to Thekkady',
      'distanceKm': 140,
      'notes': [
        {'time': '', 'text': 'Kumily ghat after breakfast'},
      ],
    },
    {
      'title': 'Thekkady',
      'distanceKm': 0,
      'notes': [
        {'time': '6:30 am', 'text': 'Jeep safari in Periyar'},
      ],
    },
  ],
  'tips': ['Book the safari a day ahead'],
})!;

final RidePlan _plan = RidePlan.from({
  'title': 'Chennai to Munnar',
  'about': 'Highway to Dindigul, then the ghat up into tea country.',
  'origin': 'Chennai',
  'destination': 'Munnar',
  'transportMode': 'car',
  'riders': 6,
  'distanceKm': 590,
  'perHeadInr': 4200,
  'startDate': '',
  'dayPlans': [
    {
      'title': 'Chennai to Dindigul',
      'distanceKm': 420,
      'notes': [
        {'time': '5:00 am', 'text': 'Leave before the Tambaram traffic'},
      ],
    },
    {
      'title': 'Dindigul to Munnar',
      'distanceKm': 170,
      'notes': [
        {'time': '', 'text': 'Bodimettu ghat, slow hairpins'},
      ],
    },
  ],
  'tips': ['Carry rain liners'],
})!;

Future<void> _loadDmSans() async {
  final loader = FontLoader('DMSans');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/DMSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

void main() {
  late _FakeServer server;

  setUpAll(_loadDmSans);

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    server = _FakeServer();
    ApiService.debugAdapter = server;
    PlacesService.client = Dio(BaseOptions(baseUrl: 'http://test.invalid'))
      ..httpClientAdapter = _FakeServer();
  });

  tearDown(() {
    ApiService.debugAdapter = null;
    forgetMyGender();
  });

  /// Opens the form the way the app does: pushed over another screen, on a
  /// phone with a notch and a home indicator.
  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
    ThemeData? theme,
    bool planner = true,
    PlannerApi? plannerApi,
    List<dynamic>? members,
    RouteFetcher routes = const RouteFetcher(),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          padding: const EdgeInsets.only(top: 47, bottom: 34),
          viewPadding: const EdgeInsets.only(top: 47, bottom: 34),
        ),
        child: app!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => CreateRideScreen(
                  plannerApi:
                      plannerApi ?? _FakePlanner(available: planner),
                  selectedMembers: members,
                  routeFetcher: routes,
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

  ScrollPosition formScroll(WidgetTester tester) => tester
      .state<ScrollableState>(find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          )
          .first)
      .position;

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  String textOf(WidgetTester tester, String label) =>
      tester.widget<TextFormField>(field(label)).controller!.text;

  /// Typing in a town field starts the city search; this lets it finish.
  Future<void> typeTown(WidgetTester tester, String label, String town) async {
    await tester.enterText(field(label), town);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  group('on one screen', () {
    for (final entry
        in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
      testWidgets(
          'a 390 x 844 phone shows the whole form with nothing to scroll '
          '(${entry.key})', (tester) async {
        await open(tester, theme: entry.value);
        expect(tester.takeException(), isNull);

        expect(find.text('New ride'), findsOneWidget);
        expect(find.text('Plan it for me in one sentence'), findsOneWidget);
        expect(formScroll(tester).maxScrollExtent, 0);

        // Publish is pinned above the home indicator.
        final publish = tester.getRect(find.text('Publish ride'));
        expect(publish.bottom, lessThanOrEqualTo(844 - 34));

        // Every row is on screen, above the button.
        for (final row in [
          'Cover photo',
          'Who can join',
          'Name, notes and rules',
        ]) {
          final rect = tester.getRect(find.text(row));
          expect(rect.top, greaterThan(47), reason: row);
          expect(rect.bottom, lessThan(publish.top), reason: row);
        }

        // The switch the planner replaced is gone, and Publish is not in the
        // bar any more.
        expect(find.text('AI Itinerary'), findsNothing);
        expect(find.text('Publish'), findsNothing);
        expect(find.byType(Switch), findsNothing);
      });
    }

    testWidgets('it still fits with riders already chosen', (tester) async {
      await open(tester, members: [
        {'id': 'u1', 'name': 'Gowtham'},
        {'id': 'u2', 'name': 'Meera'},
      ]);
      expect(tester.takeException(), isNull);
      expect(find.text('Riding with'), findsOneWidget);
      expect(find.text('2 riders'), findsOneWidget);
      // The meeting point row is the one thing that may need a short scroll.
      expect(formScroll(tester).maxScrollExtent, lessThanOrEqualTo(48));
    });

    testWidgets('a 360 x 800 Android phone keeps seats and budget side by side',
        (tester) async {
      await open(tester, size: const Size(360, 800));
      expect(tester.takeException(), isNull);
      // The meeting point row is the one thing that may need a short scroll.
      expect(formScroll(tester).maxScrollExtent, lessThanOrEqualTo(48));
      final seats = tester.getRect(find.text('Seats'));
      final perHead = tester.getRect(find.text('Per head'));
      expect(perHead.left, greaterThan(seats.left + 120));
      // On the same line, labels level with each other.
      expect(perHead.top, closeTo(seats.top, 1));
    });
  });

  group('on a small phone or at a large text size', () {
    testWidgets('320 x 568 draws without overflow and scrolls to the last row',
        (tester) async {
      await open(tester, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
      expect(formScroll(tester).maxScrollExtent, greaterThan(0));

      await tester.ensureVisible(find.text('Name, notes and rules'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.text('Name, notes and rules')).bottom,
        lessThan(tester.getRect(find.text('Publish ride')).top),
      );
    });

    for (final size in const [Size(390, 844), Size(320, 568)]) {
      testWidgets('text at 1.3 draws without overflow on ${size.width.round()}',
          (tester) async {
        await open(tester, size: size, textScale: 1.3);
        expect(tester.takeException(), isNull);

        // Each sheet too.
        for (final row in ['Who can join', 'Name, notes and rules']) {
          await tester.ensureVisible(find.text(row));
          await tester.pumpAndSettle();
          await tester.tap(find.text(row));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: row);
          await tester.ensureVisible(find.text('Done'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Done'));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the controls', () {
    testWidgets('seats go up and down, and never below one', (tester) async {
      await open(tester);
      Text seats() => tester.widget<Text>(find.byKey(const ValueKey('seats-value')));
      expect(seats().data, '3');

      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pump();
      expect(seats().data, '4');

      for (var i = 0; i < 6; i++) {
        await tester.tap(find.byIcon(Icons.remove_rounded));
        await tester.pump();
      }
      expect(seats().data, '1');
    });

    testWidgets('the swap button trades From and To', (tester) async {
      await open(tester);
      await typeTown(tester, 'From', 'Chennai');
      await typeTown(tester, 'To', 'Munnar');

      await tester.tap(find.byKey(const ValueKey('swap-towns')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(textOf(tester, 'From'), 'Munnar');
      expect(textOf(tester, 'To'), 'Chennai');
    });

    testWidgets('who can join is chosen in a sheet and summed up on its row',
        (tester) async {
      await open(tester);
      expect(find.text('Anyone'), findsOneWidget);

      await tester.tap(find.text('Who can join'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buddies and clubs'));
      await tester.tap(find.text('Women only'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(find.text('Buddies and clubs · Women only'), findsOneWidget);
    });
  });

  group('women-only and men-only rides', () {
    Future<void> pick(WidgetTester tester, String label) async {
      await tester.tap(find.text('Who can join'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    testWidgets('a host it fits gets the note about who will see it',
        (tester) async {
      noteMyProfile({'gender': 'female'});
      await open(tester);
      await pick(tester, 'Women only');
      expect(
          find.text(
              'Only women riders will see this ride and be able to ask to join. '
              'Riders tell us this themselves. Flettra does not check ID.'),
          findsOneWidget);
      expect(find.byKey(const ValueKey('gender-refusal')), findsNothing);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Anyone · Women only'), findsOneWidget);
    });

    testWidgets('a host it does not fit keeps the old choice and is told why',
        (tester) async {
      noteMyProfile({'gender': 'male'});
      await open(tester);
      await pick(tester, 'Women only');
      expect(find.text('Only a woman can host a women-only ride.'),
          findsOneWidget);
      expect(find.byKey(const ValueKey('restricted-ride-note')), findsNothing);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Anyone'), findsOneWidget);
      expect(find.textContaining('Women only'), findsNothing);
    });

    testWidgets('a host never asked is asked first, and the answer decides',
        (tester) async {
      noteMyProfile({'gender': null});
      await open(tester);
      await pick(tester, 'Men only');
      expect(find.text('One question first'), findsOneWidget);
      await tester.tap(find.text('Man'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('gender-save')));
      await tester.pumpAndSettle();
      expect(server.bodies['PATCH /users/profile'], {'gender': 'male'});
      expect(find.text('One question first'), findsNothing);
      expect(find.byKey(const ValueKey('restricted-ride-note')), findsOneWidget);
      expect(find.textContaining('Only men riders will see this ride'),
          findsOneWidget);
    });

    testWidgets('riders added up front are set aside, and never sent',
        (tester) async {
      noteMyProfile({'gender': 'female'});
      await open(tester, members: [
        {'id': 'u1', 'name': 'Gowtham'},
        {'id': 'u2', 'name': 'Meera'},
      ]);
      expect(find.text('2 riders'), findsOneWidget);
      await pick(tester, 'Women only');
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('2 riders'), findsNothing);
      expect(find.text('Riders ask to join a women-only ride themselves.'),
          findsOneWidget);

      await typeTown(tester, 'From', 'Chennai');
      await typeTown(tester, 'To', 'Munnar');
      await tester.tap(find.text('Publish ride'));
      await tester.pumpAndSettle();
      // The description the form wrote named them, so it went with them.
      expect(find.text('Please describe the trip'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(
            TextField, "What's this trip about? Who should join?"),
        'Slow hairpins and tea country',
      );
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish ride'));
      await tester.pumpAndSettle();

      final sent = server.bodies['POST /rides'] as Map<String, dynamic>;
      expect(sent['description'], 'Slow hairpins and tea country');
      expect(sent['genderPreference'], 'female_only');
      expect(sent.containsKey('passengerIds'), isFalse);
      // The host's own answer goes nowhere but their profile.
      expect(sent.containsKey('gender'), isFalse);
    });

    testWidgets('going back to Any brings the riders back', (tester) async {
      noteMyProfile({'gender': 'female'});
      await open(tester, members: [
        {'id': 'u1', 'name': 'Gowtham'},
        {'id': 'u2', 'name': 'Meera'},
      ]);
      await pick(tester, 'Women only');
      await tester.tap(find.text('Any'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('2 riders'), findsOneWidget);
      expect(find.byKey(const ValueKey('riders-off-row')), findsNothing);
    });
  });

  group('publishing', () {
    testWidgets('says which towns are missing and sends nothing',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('Publish ride'));
      await tester.pumpAndSettle();

      expect(find.text('Required'), findsNWidgets(2));
      expect(server.calls.where((c) => c == 'POST /rides'), isEmpty);
    });

    testWidgets(
        'asks for the description in its sheet, then sends the ride as before',
        (tester) async {
      await open(tester);
      await typeTown(tester, 'From', 'Chennai');
      await typeTown(tester, 'To', 'Munnar');
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pump();

      await tester.tap(find.text('Publish ride'));
      await tester.pumpAndSettle();
      expect(find.text('Please describe the trip'), findsOneWidget);
      expect(server.calls.where((c) => c == 'POST /rides'), isEmpty);

      await tester.enterText(
        find.widgetWithText(
            TextField, "What's this trip about? Who should join?"),
        'Easy pace, tea estates',
      );
      await tester.pump();
      expect(find.text('Please describe the trip'), findsNothing);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Easy pace, tea estates'), findsOneWidget);

      await tester.tap(find.text('Publish ride'));
      await tester.pumpAndSettle();

      final sent = server.bodies['POST /rides'] as Map<String, dynamic>;
      expect(sent['origin'], 'Chennai');
      expect(sent['destination'], 'Munnar');
      expect(sent['seatsAvailable'], 4);
      expect(sent['pricePerSeat'], 0);
      expect(sent['priceType'], 'budget');
      expect(sent['transportMode'], 'bike');
      expect(sent['genderPreference'], 'any');
      expect(sent['visibility'], 'anyone');
      expect(sent['description'], 'Easy pace, tea estates');
      // Leaves today, back tomorrow: both days count.
      expect(sent['duration'], 2);
      expect(sent['generateItinerary'], false);
      // No cover was chosen, so none is sent: the ride shows the drawn
      // placeholder rather than a stock photograph.
      expect(sent.containsKey('coverImage'), isFalse);
      expect(sent.containsKey('name'), isFalse);
      // No plan was used, so no itinerary is saved.
      expect(server.calls.where((c) => c.startsWith('PATCH')), isEmpty);
      // Back where the form was opened from.
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('sends the chosen route and the meeting point',
        (tester) async {
      final routes = _FakeRoutes(parseRoutes({
        'available': true,
        'routes': [
          {
            'id': 'r1',
            'via': 'Krishnagiri',
            'distanceKm': 590,
            'durationMin': 600,
            'polyline': '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
            'tags': ['fastest'],
            'origin': {'lat': 13.08, 'lng': 80.27},
            'destination': {'lat': 10.09, 'lng': 77.06},
            'stops': [],
          },
          {
            'id': 'r2',
            'via': 'Madurai',
            'distanceKm': 620,
            'durationMin': 680,
            'polyline': '',
            'tags': ['shortest'],
          },
        ],
      }));
      await open(tester, routes: routes);
      await typeTown(tester, 'From', 'Chennai');
      await typeTown(tester, 'To', 'Munnar');
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(routes.asked.last, 'Chennai > Munnar (bike)');
      expect(find.text('Which way are you going?'), findsOneWidget);
      expect(find.text('Via Krishnagiri'), findsOneWidget);

      await tester.ensureVisible(field('Meeting point'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Meeting point'), 'Maduravoyal toll plaza');
      await tester.pump();
      await tester.ensureVisible(find.text('Name, notes and rules'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Name, notes and rules'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(
            TextField, "What's this trip about? Who should join?"),
        'Easy pace',
      );
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Publish ride'));
      await tester.pumpAndSettle();

      final sent = server.bodies['POST /rides'] as Map<String, dynamic>;
      expect(sent['meetingPoint'], 'Maduravoyal toll plaza');
      expect(sent['routeVia'], 'Krishnagiri');
      expect(sent['routePolyline'], '_p~iF~ps|U_ulLnnqC_mqNvxq`@');
      expect(sent['estimatedDistanceKm'], 590);
      expect(sent['estimatedDurationMin'], 600);
      expect(sent['originLat'], 13.08);
      expect(sent['destinationLng'], 77.06);
      expect(sent['waypoints'], isEmpty);
    });

    testWidgets('with no routes the ride is sent with no route fields',
        (tester) async {
      await open(tester);
      await typeTown(tester, 'From', 'Chennai');
      await typeTown(tester, 'To', 'Munnar');
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      // The fake server answers the route question with nothing usable.
      expect(server.calls, contains('POST /places/routes'));
      expect(server.bodies['POST /places/routes'], {
        'origin': 'Chennai',
        'destination': 'Munnar',
        'transportMode': 'bike',
      });
      expect(find.text('Which way are you going?'), findsNothing);

      await tester.tap(find.text('Name, notes and rules'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(
            TextField, "What's this trip about? Who should join?"),
        'Easy pace',
      );
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish ride'));
      await tester.pumpAndSettle();

      final sent = server.bodies['POST /rides'] as Map<String, dynamic>;
      for (final key in ['routeVia', 'routePolyline', 'waypoints', 'meetingPoint']) {
        expect(sent.containsKey(key), isFalse, reason: key);
      }
    });

    testWidgets('a plan fills the form, and its days are saved with the ride',
        (tester) async {
      await open(tester);

      await tester.tap(find.text('Plan it for me in one sentence'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byType(TextField).last, 'Chennai to Munnar by car, 2 days');
      await tester.tap(find.text('Make a plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use this plan'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(textOf(tester, 'From'), 'Chennai');
      expect(textOf(tester, 'To'), 'Munnar');
      // The plan is by car: its seats are the car trip's open seats.
      expect(find.byKey(const ValueKey('seats-value')), findsNothing);
      expect(
        find.descendant(
            of: find.byKey(const ValueKey('open-seats')),
            matching: find.text('5')),
        findsOneWidget,
      );
      expect(find.text('2 days'), findsOneWidget);
      // The ride takes the plan's name, shown on the notes row.
      expect(find.text('Chennai to Munnar'), findsOneWidget);

      await tester.tap(find.text('Publish ride'));
      await tester.pumpAndSettle();

      final sent = server.bodies['POST /rides'] as Map<String, dynamic>;
      expect(sent['name'], 'Chennai to Munnar');
      expect(sent['transportMode'], 'car');
      expect(sent['seatsAvailable'], 5);
      expect(sent['pricePerSeat'], 4200);
      expect(sent['duration'], 2);
      expect(sent['generateItinerary'], false);
      // "About the trip" is the short description; the days are not in it.
      expect(sent['description'],
          'Highway to Dindigul, then the ghat up into tea country.');
      expect(sent['rules'], 'Carry rain liners');
      // The days go to the ride's itinerary, and only there.
      expect(server.calls, contains('PATCH /itinerary/ride/ride-1'));
      final itinerary =
          server.bodies['PATCH /itinerary/ride/ride-1'] as Map<String, dynamic>;
      final days = itinerary['dailyPlan'] as List;
      expect(days, hasLength(2));
      expect(days.first['title'], 'Chennai to Dindigul');
    });
      /// From the form to "Your plan", with the fake planner's plan on it.
    Future<void> makePlan(WidgetTester tester) async {
      await tester.tap(find.text('Plan it for me in one sentence'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byType(TextField).last, 'Chennai to Munnar by car, 2 days');
      await tester.tap(find.text('Make a plan'));
      await tester.pumpAndSettle();
      expect(find.text('Your plan'), findsOneWidget);
    }

    Future<void> usePlan(WidgetTester tester) async {
      await tester.tap(find.text('Use this plan'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.byType(RidePlanScreen), findsNothing);
      // "Plan added" stays up for a few seconds, and the next message waits
      // its turn behind it: let it go, as a host reading the form would.
      expect(find.text('Plan added. Check the dates, then publish.'),
          findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Plan added. Check the dates, then publish.'),
          findsNothing);
    }

    testWidgets('a day edited by hand is what the form takes and what is '
        'saved with the ride', (tester) async {
      await open(tester);
      await makePlan(tester);

      await tester.tap(find.byTooltip('Edit day 1'));
      await tester.pumpAndSettle();
      Finder dayField(int index) => find
          .descendant(
            of: find.byType(PlanDayEditSheet),
            matching: find.byType(TextField),
          )
          .at(index);
      await tester.enterText(dayField(0), 'Chennai to Trichy');
      await tester.enterText(dayField(1), '4:30 am');
      await tester.enterText(dayField(2), 'Leave from Guindy');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Day 1 · Chennai to Trichy'), findsOneWidget);

      await usePlan(tester);
      // The towns and the rest of the form are the plan's, as before.
      expect(textOf(tester, 'From'), 'Chennai');
      expect(textOf(tester, 'To'), 'Munnar');

      await tester.tap(find.text('Publish ride'));
      await tester.pumpAndSettle();

      expect(server.calls, contains('POST /rides'));
      final itinerary =
          server.bodies['PATCH /itinerary/ride/ride-1'] as Map<String, dynamic>;
      final days = itinerary['dailyPlan'] as List;
      expect(days, hasLength(2));
      expect(days.first, {
        'day': 1,
        'title': 'Chennai to Trichy',
        'activities': [
          {'time': '4:30 am', 'description': 'Leave from Guindy'},
        ],
      });
      // The day that was not touched is as the planner wrote it.
      expect(days.last['title'], 'Dindigul to Munnar');
      expect(find.text('Ride created successfully!'), findsOneWidget);
    });

    testWidgets('a rewritten plan is what the form takes and what is saved '
        'with the ride', (tester) async {
      final planner = _FakePlanner();
      await open(tester, plannerApi: planner);
      await makePlan(tester);

      final list = find.descendant(
          of: find.byType(RidePlanScreen), matching: find.byType(ListView));
      await tester.drag(list, const Offset(0, -4000));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
            of: find.byType(RidePlanScreen), matching: find.byType(TextField)),
        'Go to Thekkady instead, with a jeep safari',
      );
      await tester.tap(find.text('Rewrite plan'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(planner.revised.single['destination'], 'Munnar');
      expect(find.text('Plan updated'), findsOneWidget);

      await usePlan(tester);
      expect(textOf(tester, 'From'), 'Chennai');
      expect(textOf(tester, 'To'), 'Thekkady');
      expect(find.text('3 days'), findsOneWidget);
      expect(find.text('Chennai to Thekkady'), findsOneWidget);

      await tester.tap(find.text('Publish ride'));
      await tester.pumpAndSettle();

      final sent = server.bodies['POST /rides'] as Map<String, dynamic>;
      expect(sent['name'], 'Chennai to Thekkady');
      expect(sent['destination'], 'Thekkady');
      expect(sent['duration'], 3);
      expect(sent['pricePerSeat'], 5100);
      expect(sent['rules'], 'Book the safari a day ahead');
      final itinerary =
          server.bodies['PATCH /itinerary/ride/ride-1'] as Map<String, dynamic>;
      expect(itinerary, _rewritten.asItinerary);
      expect((itinerary['dailyPlan'] as List).last['title'], 'Thekkady');
    });

    testWidgets('"Start over" comes back to the sentence and leaves the form '
        'alone', (tester) async {
      await open(tester);
      await makePlan(tester);

      await tester.tap(find.text('Start over'));
      await tester.pumpAndSettle();
      expect(find.text('This plan will be discarded.'), findsOneWidget);
      await tester.tap(find.text('Start over').last);
      await tester.pumpAndSettle();

      expect(find.byType(RidePlanScreen), findsNothing);
      expect(find.byType(PlanRideSheet), findsOneWidget);
      expect(
          tester
              .widget<TextField>(find.descendant(
                  of: find.byType(PlanRideSheet),
                  matching: find.byType(TextField)))
              .controller!
              .text,
          'Chennai to Munnar by car, 2 days');
      // Nothing was taken from the plan that was dropped.
      expect(textOf(tester, 'From'), '');
      expect(textOf(tester, 'To'), '');
    });

    testWidgets('when the plan cannot be saved the ride is still published, '
        'and the host is told', (tester) async {
      server.itineraryFails = true;
      await open(tester);
      await makePlan(tester);
      await usePlan(tester);

      await tester.tap(find.text('Publish ride'));
      await tester.pumpAndSettle();

      // The ride went out, and the save of its plan was tried.
      expect(server.calls.where((c) => c == 'POST /rides'), hasLength(1));
      expect(server.calls, contains('PATCH /itinerary/ride/ride-1'));
      expect(
        find.text('Ride published, but the plan could not be saved. '
            'Add it from the ride page.'),
        findsOneWidget,
      );
      expect(find.text('Ride created successfully!'), findsNothing);
      // The form closed as it does for any published ride.
      expect(find.text('open'), findsOneWidget);
      expect(find.text('Publish ride'), findsNothing);
    });
  });

  group('a car trip', () {
    Finder step(Key row, IconData icon) =>
        find.descendant(of: find.byKey(row), matching: find.byIcon(icon));

    Future<void> tapStep(WidgetTester tester, Key row, IconData icon) async {
      await tester.ensureVisible(step(row, icon));
      await tester.pumpAndSettle();
      await tester.tap(step(row, icon));
      await tester.pump(const Duration(milliseconds: 300));
    }

    /// The car form is taller than the screen: the button is scrolled to.
    /// It also asks for the description once, in its sheet, as any ride.
    Future<void> publish(WidgetTester tester) async {
      Future<void> tapPublish() async {
        await tester.ensureVisible(find.text('Publish ride'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Publish ride'));
        await tester.pumpAndSettle();
      }

      await tapPublish();
      final about = find.widgetWithText(
          TextField, "What's this trip about? Who should join?");
      if (about.evaluate().isEmpty) return;
      await tester.enterText(about, 'Two families, easy pace');
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tapPublish();
    }

    Future<void> chooseCar(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Car'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Car'));
      await tester.pumpAndSettle();
    }

    testWidgets('a bike ride asks for seats only, as before', (tester) async {
      await open(tester);
      expect(find.byKey(const ValueKey('seats-value')), findsOneWidget);
      expect(find.text('Cars'), findsNothing);
      expect(find.text('People who join can'), findsNothing);
    });

    for (final entry
        in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
      testWidgets(
          'choosing Car asks for cars, people and open seats (${entry.key})',
          (tester) async {
        await open(tester, theme: entry.value);
        await chooseCar(tester);
        expect(find.byKey(const ValueKey('seats-value')), findsNothing);
        expect(find.text('Cars'), findsOneWidget);
        expect(find.text('Going on this trip'), findsOneWidget);
        expect(find.text('People already coming'), findsOneWidget);
        expect(find.text('You and anyone with you'), findsOneWidget);
        expect(find.text('Seats open to others'), findsOneWidget);
        expect(find.text('People who join can'), findsOneWidget);
        expect(find.text('Take a seat'), findsOneWidget);
        expect(find.text('Bring a car'), findsOneWidget);
        expect(find.text('Either'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('sends the cars, the people, the open seats and the way in',
        (tester) async {
      await open(tester);
      await typeTown(tester, 'From', 'Chennai');
      await typeTown(tester, 'To', 'Munnar');
      await chooseCar(tester);
      await tapStep(tester, const ValueKey('car-count'), Icons.add_rounded);
      for (var i = 0; i < 3; i++) {
        await tapStep(
            tester, const ValueKey('people-count'), Icons.add_rounded);
      }
      await tester.ensureVisible(find.text('Either'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Either'));
      await tester.pumpAndSettle();

      await publish(tester);
      final sent = server.bodies['POST /rides'] as Map<String, dynamic>;
      expect(sent['transportMode'], 'car');
      expect(sent['carCount'], 2);
      expect(sent['peopleCount'], 4);
      expect(sent['seatsAvailable'], 3);
      expect(sent['joinMode'], 'either');
    });

    testWidgets('open seats can go to none, and it says what that means',
        (tester) async {
      await open(tester);
      await chooseCar(tester);
      for (var i = 0; i < 4; i++) {
        await tapStep(
            tester, const ValueKey('open-seats'), Icons.remove_rounded);
      }
      expect(find.text('0 keeps it to your group'), findsOneWidget);
      await tester.ensureVisible(find.text('Either'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Either'));
      await tester.pumpAndSettle();
      expect(find.text('0 means others bring their own car'), findsOneWidget);
    });

    testWidgets('a trip for people bringing cars offers no seats',
        (tester) async {
      await open(tester);
      await typeTown(tester, 'From', 'Chennai');
      await typeTown(tester, 'To', 'Munnar');
      await chooseCar(tester);
      await tester.ensureVisible(find.text('Bring a car'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bring a car'));
      await tester.pumpAndSettle();
      expect(find.text('Seats open to others'), findsNothing);

      await publish(tester);
      final sent = server.bodies['POST /rides'] as Map<String, dynamic>;
      expect(sent['joinMode'], 'car');
      expect(sent['seatsAvailable'], 0);
    });

    testWidgets('the people count starts at the host and the riders picked',
        (tester) async {
      await open(tester, members: [
        {'id': 'u1', 'firstName': 'Asha'},
        {'id': 'u2', 'firstName': 'Kabir'},
      ]);
      await typeTown(tester, 'From', 'Chennai');
      await typeTown(tester, 'To', 'Munnar');
      await chooseCar(tester);
      // The host and the two picked: it cannot go below three.
      await tapStep(
          tester, const ValueKey('people-count'), Icons.remove_rounded);
      await publish(tester);
      final sent = server.bodies['POST /rides'] as Map<String, dynamic>;
      expect(sent['peopleCount'], 3);
      expect(sent['carCount'], 1);
    });

    testWidgets('going back to Bike sends none of it, and one seat or more',
        (tester) async {
      await open(tester);
      await typeTown(tester, 'From', 'Chennai');
      await typeTown(tester, 'To', 'Munnar');
      await chooseCar(tester);
      for (var i = 0; i < 4; i++) {
        await tapStep(
            tester, const ValueKey('open-seats'), Icons.remove_rounded);
      }
      await tester.ensureVisible(find.text('Bike'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bike'));
      await tester.pumpAndSettle();
      await publish(tester);
      final sent = server.bodies['POST /rides'] as Map<String, dynamic>;
      expect(sent['transportMode'], 'bike');
      expect(sent['seatsAvailable'], 1);
      for (final key in ['carCount', 'peopleCount', 'joinMode']) {
        expect(sent.containsKey(key), isFalse, reason: key);
      }
    });
  });
}
