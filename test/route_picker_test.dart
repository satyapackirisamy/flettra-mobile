import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show CheckedState;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/edit_ride_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/places_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/route_options.dart';
import 'package:flettra_mobile/src/widgets/route_picker.dart';

const _poly = '_p~iF~ps|U_ulLnnqC_mqNvxq`@';

RouteOption _route(String via,
        {num km = 600, num min = 690, List<String> tags = const []}) =>
    RouteOption.from({
      'id': via,
      'via': via,
      'distanceKm': km,
      'durationMin': min,
      'polyline': _poly,
      'tags': tags,
    })!;

final _three = [
  _route('Bengaluru and Mysore', tags: ['fastest']),
  _route('Salem and Ooty', km: 640, min: 840),
  _route('Salem and Coimbatore', km: 580, min: 740, tags: ['shortest']),
];

class _Call {
  _Call(this.origin, this.destination, this.stops, this.mode);
  final String origin;
  final String destination;
  final List<String> stops;
  final String? mode;
  final answer = Completer<RoutesAnswer>();
}

/// Answers each call when the test says so, or straight away with [auto].
class _FakeFetcher extends RouteFetcher {
  RoutesAnswer? auto;
  final calls = <_Call>[];

  @override
  Future<RoutesAnswer> fetch({
    required String origin,
    required String destination,
    List<String> stops = const [],
    String? transportMode,
  }) {
    final call = _Call(origin, destination, stops, transportMode);
    calls.add(call);
    if (auto != null) call.answer.complete(auto);
    return call.answer.future;
  }
}

/// Answers every request with an empty list, the way the town search and the
/// ride endpoints do when there is nothing to say.
class _FakeServer implements HttpClientAdapter {
  _FakeServer({this.routesStatus = 200, this.routesData = const []});

  /// How `POST /places/routes` is answered.
  final int routesStatus;
  final Object routesData;
  final calls = <String>[];
  final bodies = <String, dynamic>{};

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final key = '${options.method} ${options.path}';
    calls.add(key);
    if (requestStream != null) {
      final bytes = <int>[];
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
      if (bytes.isNotEmpty) bodies[key] = jsonDecode(utf8.decode(bytes));
    }
    final routes = options.path == '/places/routes';
    return ResponseBody.fromString(
      jsonEncode({
        'success': true,
        'data': routes ? routesData : [],
        'timestamp': 'now',
      }),
      routes ? routesStatus : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late TextEditingController from;
  late TextEditingController to;
  late _FakeFetcher fetcher;
  RouteChoice? choice;
  var notified = 0;

  setUp(() {
    from = TextEditingController();
    to = TextEditingController();
    fetcher = _FakeFetcher();
    choice = null;
    notified = 0;
    PlacesService.client = Dio(BaseOptions(baseUrl: 'http://test.invalid'))
      ..httpClientAdapter = _FakeServer();
  });

  Future<void> pumpPicker(WidgetTester tester,
      {String mode = 'bike', RouteOption? initial}) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(controller: from),
              TextField(controller: to),
              RoutePicker(
                originController: from,
                destinationController: to,
                transportMode: mode,
                fetcher: fetcher,
                initialRoute: initial,
                onChanged: (c) {
                  choice = c;
                  notified++;
                },
              ),
            ],
          ),
        ),
      ),
    ));
  }

  /// Fills both towns and lets the pause before asking run out.
  Future<void> fillTowns(WidgetTester tester,
      [String a = 'Chennai', String b = 'Wayanad']) async {
    from.text = a;
    to.text = b;
    await tester.pump(const Duration(milliseconds: 650));
  }

  testWidgets('shows nothing until both towns are filled', (tester) async {
    await pumpPicker(tester);
    from.text = 'Chennai';
    await tester.pump(const Duration(seconds: 1));
    expect(fetcher.calls, isEmpty);
    expect(find.text('Which way are you going?'), findsNothing);
  });

  testWidgets('shows a skeleton, then one row per route, the first chosen',
      (tester) async {
    await pumpPicker(tester);
    from.text = 'Chennai';
    to.text = 'Wayan';
    await tester.pump(const Duration(milliseconds: 300));
    to.text = 'Wayanad';
    await tester.pump(const Duration(milliseconds: 650));
    // Asked once, after the typing stopped, with the mode.
    expect(fetcher.calls, hasLength(1));
    expect(fetcher.calls.single.destination, 'Wayanad');
    expect(fetcher.calls.single.mode, 'bike');
    expect(find.text('Which way are you going?'), findsOneWidget);
    expect(find.bySemanticsLabel('Finding routes'), findsOneWidget);

    fetcher.calls.single.answer.complete(RoutesAnswer(_three));
    await tester.pumpAndSettle();

    expect(find.text('Riders see this route on the ride page.'), findsOneWidget);
    expect(find.text('Via Bengaluru and Mysore'), findsOneWidget);
    expect(find.text('Via Salem and Ooty'), findsOneWidget);
    expect(find.text('600 km · about 11 h 30 min'), findsOneWidget);
    expect(find.text('640 km · about 14 h'), findsOneWidget);
    expect(find.text('Fastest'), findsOneWidget);
    expect(find.text('Shortest'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Route preview, via Bengaluru and Mysore'),
      findsOneWidget,
    );
    expect(choice?.route.via, 'Bengaluru and Mysore');
    expect(choice?.label, 'Bengaluru and Mysore');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the rows are a radio group and a tap picks one',
      (tester) async {
    final semantics = tester.ensureSemantics();
    fetcher.auto = RoutesAnswer(_three);
    await pumpPicker(tester);
    await fillTowns(tester);
    await tester.pumpAndSettle();

    SemanticsData row(String via) => tester
        .getSemantics(find.byKey(ValueKey(
            'route-option-${_three.indexWhere((r) => r.via == via)}')))
        .getSemanticsData();

    final first = row('Bengaluru and Mysore');
    expect(first.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
    expect(first.flagsCollection.isChecked, CheckedState.isTrue);
    expect(row('Salem and Ooty').flagsCollection.isChecked, isNot(CheckedState.isTrue));

    await tester.tap(find.text('Via Salem and Ooty'));
    await tester.pumpAndSettle();
    expect(choice?.route.via, 'Salem and Ooty');
    expect(row('Salem and Ooty').flagsCollection.isChecked, CheckedState.isTrue);
    expect(row('Bengaluru and Mysore').flagsCollection.isChecked,
        isNot(CheckedState.isTrue));
    expect(
      find.bySemanticsLabel('Route preview, via Salem and Ooty'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('the chosen route can be renamed, and empty resets it',
      (tester) async {
    fetcher.auto = RoutesAnswer(_three);
    await pumpPicker(tester);
    await fillTowns(tester);
    await tester.pumpAndSettle();

    // Only the chosen row offers it.
    expect(find.text('Rename'), findsOneWidget);
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    expect(find.text('Name this route'), findsOneWidget);
    await tester.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        'the coast road');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Via the coast road'), findsOneWidget);
    expect(choice?.label, 'the coast road');
    expect(choice?.toRideFields()['routeVia'], 'the coast road');
    // The route itself is the one suggested.
    expect(choice?.route.via, 'Bengaluru and Mysore');

    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        '');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Via Bengaluru and Mysore'), findsOneWidget);
    expect(choice?.label, 'Bengaluru and Mysore');
  });

  testWidgets('changing a town asks again and forgets the choice and name',
      (tester) async {
    fetcher.auto = RoutesAnswer(_three);
    await pumpPicker(tester);
    await fillTowns(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Via Salem and Ooty'));
    await tester.pumpAndSettle();
    expect(choice?.route.via, 'Salem and Ooty');

    // A swap.
    from.text = 'Wayanad';
    to.text = 'Chennai';
    await tester.pump();
    expect(choice, isNull);
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(fetcher.calls.last.origin, 'Wayanad');
    expect(fetcher.calls.last.destination, 'Chennai');
    expect(choice?.route.via, 'Bengaluru and Mysore');
  });

  testWidgets('a late answer to an older question is dropped',
      (tester) async {
    await pumpPicker(tester);
    await fillTowns(tester, 'Chennai', 'Ooty');
    final old = fetcher.calls.single;
    to.text = 'Wayanad';
    await tester.pump(const Duration(milliseconds: 650));
    final fresh = fetcher.calls.last;
    expect(fetcher.calls, hasLength(2));

    fresh.answer.complete(RoutesAnswer([_route('Hosur')]));
    await tester.pumpAndSettle();
    old.answer.complete(RoutesAnswer(_three));
    await tester.pumpAndSettle();

    expect(find.text('Via Hosur'), findsOneWidget);
    expect(find.text('Via Bengaluru and Mysore'), findsNothing);
    expect(choice?.route.via, 'Hosur');
  });

  testWidgets('switched off: the section folds away and is not asked again',
      (tester) async {
    fetcher.auto = const RoutesAnswer([], switchedOff: true);
    await pumpPicker(tester);
    await fillTowns(tester);
    await tester.pumpAndSettle();
    expect(find.text('Which way are you going?'), findsNothing);
    expect(find.byType(RoutePreview), findsNothing);
    expect(choice, isNull);
    expect(
        tester.getSize(find.byType(RoutePicker)).height, closeTo(0, 0.01));

    to.text = 'Munnar';
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(fetcher.calls, hasLength(1));
    expect(find.text('Which way are you going?'), findsNothing);
  });

  testWidgets('no routes or a failed call hides it too', (tester) async {
    fetcher.auto = const RoutesAnswer([]);
    await pumpPicker(tester);
    await fillTowns(tester);
    await tester.pumpAndSettle();
    expect(find.text('Which way are you going?'), findsNothing);
    expect(choice, isNull);

    // Not switched off, so the next towns are asked about.
    fetcher.auto = RoutesAnswer(_three);
    to.text = 'Munnar';
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(fetcher.calls, hasLength(2));
    expect(find.text('Which way are you going?'), findsOneWidget);
  });

  testWidgets('a stop is added from the town search and asked about',
      (tester) async {
    fetcher.auto = RoutesAnswer(_three);
    await pumpPicker(tester);
    await fillTowns(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add a stop on the way'));
    await tester.pumpAndSettle();
    expect(find.text('Add a stop'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Town on the way'),
        'Ooty');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    fetcher.auto = RoutesAnswer([_route('Ooty')]);
    await tester.tap(find.text('Add stop'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();

    expect(fetcher.calls.last.stops, ['Ooty']);
    expect(find.bySemanticsLabel('Stop: Ooty. Remove'), findsOneWidget);
    expect(find.text('Via Ooty'), findsOneWidget);

    // Taking it off asks again without it.
    fetcher.auto = RoutesAnswer(_three);
    await tester.tap(find.bySemanticsLabel('Stop: Ooty. Remove'));
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(fetcher.calls.last.stops, isEmpty);
    expect(find.text('Via Bengaluru and Mysore'), findsOneWidget);
  });

  testWidgets('a saved route shows without asking, until a town changes',
      (tester) async {
    from.text = 'Chennai';
    to.text = 'Wayanad';
    final saved = RouteOption.fromRide({
      'routeVia': 'the coast road',
      'routePolyline': _poly,
      'estimatedDistanceKm': 600,
      'estimatedDurationMin': 690,
    })!;
    await pumpPicker(tester, initial: saved);
    await tester.pump(const Duration(seconds: 1));
    expect(fetcher.calls, isEmpty);
    expect(find.text('Via the coast road'), findsOneWidget);
    expect(notified, 0);

    fetcher.auto = const RoutesAnswer([]);
    to.text = 'Munnar';
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(fetcher.calls, hasLength(1));
    expect(find.text('Via the coast road'), findsNothing);
    expect(choice, isNull);
    expect(notified, greaterThan(0));
  });

  testWidgets('closing the stop sheet adds nothing; a town on the route is '
      'turned away', (tester) async {
    fetcher.auto = RoutesAnswer(_three);
    await pumpPicker(tester);
    await fillTowns(tester);
    await tester.pumpAndSettle();
    final asked = fetcher.calls.length;

    Finder field() => find.widgetWithText(TextFormField, 'Town on the way');

    // Cancel.
    await tester.tap(find.text('Add a stop on the way'));
    await tester.pumpAndSettle();
    await tester.enterText(field(), 'Ooty');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Stop: Ooty. Remove'), findsNothing);

    // A tap outside.
    await tester.tap(find.text('Add a stop on the way'));
    await tester.pumpAndSettle();
    await tester.enterText(field(), 'Ooty');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Stop: Ooty. Remove'), findsNothing);
    expect(fetcher.calls.length, asked);

    // The destination again, in other case and spacing.
    await tester.tap(find.text('Add a stop on the way'));
    await tester.pumpAndSettle();
    await tester.enterText(field(), '  wayanad ');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Add stop'));
    await tester.pumpAndSettle();
    expect(find.text("That's already on the route."), findsOneWidget);
    expect(find.text('Add stop'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fetcher.calls.length, asked);
  });

  testWidgets('a rename is dropped if the routes changed meanwhile',
      (tester) async {
    fetcher.auto = RoutesAnswer(_three);
    await pumpPicker(tester);
    await fillTowns(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        'the coast road');
    // The towns change under the open dialog.
    to.text = 'Munnar';
    await tester.pump(const Duration(milliseconds: 650));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Via the coast road'), findsNothing);
    expect(choice?.label, 'Bengaluru and Mysore');
  });

  testWidgets('with selectFirstByDefault off nothing is chosen until a tap',
      (tester) async {
    fetcher.auto = RoutesAnswer(_three);
    var hostChanges = 0;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: SingleChildScrollView(
          child: RoutePicker(
            originController: from..text = 'Chennai',
            destinationController: to..text = 'Wayanad',
            transportMode: 'bike',
            fetcher: fetcher,
            selectFirstByDefault: false,
            onChanged: (c) => choice = c,
            onHostChange: () => hostChanges++,
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(find.text('Via Bengaluru and Mysore'), findsOneWidget);
    expect(find.text('Rename'), findsNothing);
    expect(choice, isNull);
    expect(hostChanges, 0);
    await tester.tap(find.text('Via Salem and Ooty'));
    await tester.pumpAndSettle();
    expect(choice?.route.via, 'Salem and Ooty');
    expect(hostChanges, 1);
  });

  group('edit ride', () {
    late _FakeServer server;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      server = _FakeServer();
      ApiService.debugAdapter = server;
    });
    tearDown(() => ApiService.debugAdapter = null);

    Map<String, dynamic> ride() => {
          'id': 'r1',
          'origin': 'Chennai',
          'destination': 'Wayanad',
          'departureDate': '2030-01-10',
          'departureTime': '05:00',
          'arrivalDate': '2030-01-11',
          'arrivalTime': '20:00',
          'seatsAvailable': 3,
          'pricePerSeat': 0,
          'description': 'Easy pace',
          'transportMode': 'bike',
          'meetingPoint': 'Maduravoyal toll plaza',
          'routeVia': 'the coast road',
          'routePolyline': _poly,
          'estimatedDistanceKm': 600,
          'estimatedDurationMin': 690,
        };

    Future<void> open(WidgetTester tester,
        {Map<String, dynamic>? withRide, RouteFetcher? routes}) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: EditRideScreen(
            ride: withRide ?? ride(), routeFetcher: routes ?? fetcher),
      ));
      await tester.pumpAndSettle();
    }

    /// A ride saved before routes existed.
    Map<String, dynamic> routeless() => ride()
      ..remove('routeVia')
      ..remove('routePolyline')
      ..remove('estimatedDistanceKm')
      ..remove('estimatedDurationMin')
      ..remove('meetingPoint');

    const routeKeys = [
      'routeVia',
      'routePolyline',
      'estimatedDistanceKm',
      'estimatedDurationMin',
      'originLat',
      'originLng',
      'destinationLat',
      'destinationLng',
      'waypoints',
    ];

    Future<Map<String, dynamic>> save(WidgetTester tester) async {
      await tester.tap(find.text('Apply Changes'));
      await tester.pumpAndSettle();
      return server.bodies['PATCH /rides/r1'] as Map<String, dynamic>;
    }

    final serverRoutes = {
      'available': true,
      'routes': [
        {
          'id': 'r1',
          'via': 'Bengaluru and Mysore',
          'distanceKm': 600,
          'durationMin': 690,
          'polyline': _poly,
          'tags': ['fastest'],
          'origin': {'lat': 13.08, 'lng': 80.27},
          'destination': {'lat': 11.6, 'lng': 76.08},
          'stops': [],
        },
        {
          'id': 'r2',
          'via': 'Salem and Ooty',
          'distanceKm': 640,
          'durationMin': 840,
          'polyline': _poly,
          'tags': [],
          'origin': {'lat': 13.08, 'lng': 80.27},
          'destination': {'lat': 11.6, 'lng': 76.08},
          'stops': [],
        },
      ],
    };

    for (final entry in {
      'with routes': () => _FakeServer(routesData: serverRoutes),
      'switched off': () => _FakeServer(
          routesData: {'available': false, 'routes': []}),
      'answering 404': () => _FakeServer(routesStatus: 404),
    }.entries) {
      testWidgets(
          'a ride with no route saved untouched sends no route fields '
          '(server ${entry.key})', (tester) async {
        server = entry.value();
        ApiService.debugAdapter = server;
        await open(tester,
            withRide: routeless(), routes: const RouteFetcher());
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pumpAndSettle();
        expect(server.calls, contains('POST /places/routes'));
        expect(find.text('Rename'), findsNothing);
        final sent = await save(tester);
        for (final key in [...routeKeys, 'meetingPoint']) {
          expect(sent.containsKey(key), isFalse, reason: key);
        }
      });
    }

    testWidgets('a ride with no route: picking one sends the full set',
        (tester) async {
      server = _FakeServer(routesData: serverRoutes);
      ApiService.debugAdapter = server;
      await open(tester, withRide: routeless(), routes: const RouteFetcher());
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Via Salem and Ooty'));
      await tester.pumpAndSettle();
      final sent = await save(tester);
      expect(sent['routeVia'], 'Salem and Ooty');
      expect(sent['routePolyline'], _poly);
      expect(sent['estimatedDistanceKm'], 640);
      expect(sent['estimatedDurationMin'], 840);
      expect(sent['originLat'], 13.08);
      expect(sent['originLng'], 80.27);
      expect(sent['destinationLat'], 11.6);
      expect(sent['destinationLng'], 76.08);
      expect(sent['waypoints'], isEmpty);
    });

    testWidgets('a changed meeting point is sent', (tester) async {
      await open(tester);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Meeting point'), 'Koyambedu');
      final sent = await save(tester);
      expect(sent['meetingPoint'], 'Koyambedu');
      expect(sent.containsKey('routeVia'), isFalse);
    });

    testWidgets('a meeting point that is not text reads as none',
        (tester) async {
      await open(tester, withRide: ride()..['meetingPoint'] = 42);
      expect(tester.takeException(), isNull);
      final sent = await save(tester);
      expect(sent.containsKey('meetingPoint'), isFalse);
    });

    testWidgets('saving without touching the route sends none of it',
        (tester) async {
      await open(tester);
      expect(find.text('Via the coast road'), findsOneWidget);
      expect(find.text('Maduravoyal toll plaza'), findsWidgets);
      await tester.tap(find.text('Apply Changes'));
      await tester.pumpAndSettle();
      final sent = server.bodies['PATCH /rides/r1'] as Map<String, dynamic>;
      // Neither was touched, so neither is sent.
      expect(sent.containsKey('meetingPoint'), isFalse);
      expect(sent.containsKey('routeVia'), isFalse);
      expect(fetcher.calls, isEmpty);
    });

    testWidgets('a new town with no routes clears the stored one',
        (tester) async {
      fetcher.auto = const RoutesAnswer([]);
      await open(tester);
      await tester.enterText(find.widgetWithText(TextFormField, 'To'), 'Munnar');
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(find.text('Via the coast road'), findsNothing);

      await tester.enterText(
          find.widgetWithText(TextFormField, 'Meeting point'), '');
      await tester.tap(find.text('Apply Changes'));
      await tester.pumpAndSettle();
      final sent = server.bodies['PATCH /rides/r1'] as Map<String, dynamic>;
      expect(sent.containsKey('routeVia'), isTrue);
      expect(sent['routeVia'], isNull);
      expect(sent.containsKey('meetingPoint'), isTrue);
      expect(sent['meetingPoint'], isNull);
    });

    testWidgets('a new town with routes sends the new choice', (tester) async {
      fetcher.auto = RoutesAnswer(_three);
      await open(tester);
      await tester.enterText(find.widgetWithText(TextFormField, 'To'), 'Munnar');
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(fetcher.calls.single.destination, 'Munnar');
      await tester.tap(find.text('Apply Changes'));
      await tester.pumpAndSettle();
      final sent = server.bodies['PATCH /rides/r1'] as Map<String, dynamic>;
      expect(sent['routeVia'], 'Bengaluru and Mysore');
      expect(sent['routePolyline'], _poly);
      expect(sent['estimatedDistanceKm'], 600);
      expect(sent['estimatedDurationMin'], 690);
    });
  });
}
