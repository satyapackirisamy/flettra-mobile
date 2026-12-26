import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/car_join_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The sheet a person fills in before asking to join a car trip.
void main() {
  Map<String, dynamic> ride({int seats = 3, String joinMode = 'either'}) => {
        'id': 'r1',
        'transportMode': 'car',
        'carCount': 2,
        'peopleCount': 4,
        'seatsAvailable': seats,
        'joinMode': joinMode,
      };

  Future<List<CarJoinRequest>> open(
    WidgetTester tester,
    Map<String, dynamic> ride, {
    Object? fails,
    ThemeData? theme,
    List<bool>? results,
  }) async {
    final sent = <CarJoinRequest>[];
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              final ok = await showCarJoinSheet(
                context,
                ride: ride,
                onSend: (request) async {
                  if (fails != null) throw fails;
                  sent.add(request);
                },
              );
              results?.add(ok);
            },
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return sent;
  }

  Finder plus(Key row) => find.descendant(
      of: find.byKey(row), matching: find.byIcon(Icons.add_rounded));

  /// One tap on a row's plus, and the frame after it.
  Future<void> bump(WidgetTester tester, Key row) async {
    await tester.tap(plus(row));
    await tester.pump(const Duration(milliseconds: 300));
  }

  String line(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const ValueKey('join-line'))).data!;

  testWidgets('asks how many and how, and says how many seats are open',
      (tester) async {
    await open(tester, ride());
    expect(find.text('Ask to join'), findsOneWidget);
    expect(find.text('How many of you?'), findsOneWidget);
    expect(find.text('Count everyone, children too'), findsOneWidget);
    expect(find.text('We need seats'), findsOneWidget);
    expect(find.text('Bringing our car'), findsOneWidget);
    expect(find.text('Pick us up at'), findsOneWidget);
    expect(line(tester), '3 seats are open. Your request goes to the host.');
    expect(tester.takeException(), isNull);
  });

  testWidgets('needing seats sends the party and the pickup point',
      (tester) async {
    final results = <bool>[];
    final sent = await open(tester, ride(), results: results);
    await bump(tester, const ValueKey('join-party'));
    await bump(tester, const ValueKey('join-party'));
    await tester.pump();
    await tester.enterText(
        find.byKey(const ValueKey('join-pickup')), ' Tambaram, Chennai ');
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();

    expect(sent.single.toJson(), {
      'partySize': 3,
      'bringsCar': false,
      'pickupPlace': 'Tambaram, Chennai',
    });
    expect(results, [true]);
    expect(find.text('Ask to join'), findsNothing);
  });

  testWidgets('more people than seats cannot be sent, and it says why',
      (tester) async {
    final sent = await open(tester, ride(seats: 2));
    await bump(tester, const ValueKey('join-party'));
    await bump(tester, const ValueKey('join-party'));
    await tester.pump();
    expect(line(tester),
        '2 seats are open. Ask for fewer people, or bring your car.');
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(find.text('Ask to join'), findsOneWidget);
  });

  testWidgets('bringing a car asks for its free seats, not a pickup point',
      (tester) async {
    final sent = await open(tester, ride());
    await tester.tap(find.text('Bringing our car'));
    await tester.pumpAndSettle();
    expect(find.text('Pick us up at'), findsNothing);
    expect(find.text('Free seats in your car'), findsOneWidget);
    expect(line(tester),
        'Your request goes to the host. You drive your own car.');

    await bump(tester, const ValueKey('join-party'));
    await bump(tester, const ValueKey('join-car-seats'));
    await bump(tester, const ValueKey('join-car-seats'));
    await tester.pump();
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(sent.single.toJson(),
        {'partySize': 2, 'bringsCar': true, 'carSeats': 2});
  });

  testWidgets('a seats-only trip offers no car', (tester) async {
    final sent = await open(tester, ride(joinMode: 'seat'));
    expect(find.text('Bringing our car'), findsNothing);
    expect(find.text('In a seat on this trip.'), findsOneWidget);
    expect(find.text('Pick us up at'), findsOneWidget);
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(sent.single.toJson(), {'partySize': 1, 'bringsCar': false});
  });

  testWidgets('a cars-only trip asks nothing about seats', (tester) async {
    final sent = await open(tester, ride(seats: 0, joinMode: 'car'));
    expect(find.text('We need seats'), findsNothing);
    expect(
        find.text('In your own car. This trip is for people bringing one.'),
        findsOneWidget);
    expect(find.text('Pick us up at'), findsNothing);
    // Nobody takes a seat on this trip, so nobody is asked to offer one.
    expect(find.text('Free seats in your car'), findsNothing);
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(sent.single.toJson(),
        {'partySize': 1, 'bringsCar': true, 'carSeats': 0});
  });

  testWidgets('seats gone on an either trip: own car is the only way in',
      (tester) async {
    final sent = await open(tester, ride(seats: 0));
    expect(find.text('We need seats'), findsNothing);
    expect(find.text('In your own car. The seats on this trip are taken.'),
        findsOneWidget);
    expect(find.text('Free seats in your car'), findsOneWidget);
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(sent.single.bringsCar, isTrue);
  });

  testWidgets("a refusal stays on the sheet in the server's words",
      (tester) async {
    final results = <bool>[];
    await open(
      tester,
      ride(),
      results: results,
      fails: DioException(
        requestOptions: RequestOptions(path: '/rides/r1/request'),
        response: Response(
          requestOptions: RequestOptions(path: '/rides/r1/request'),
          statusCode: 400,
          data: {'message': 'Only 1 seat is left.'},
        ),
      ),
    );
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(line(tester), 'Only 1 seat is left.');
    expect(find.text('Ask to join'), findsOneWidget);
    expect(results, isEmpty);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(results, [false]);
  });

  testWidgets('draws in the dark theme without overflow', (tester) async {
    await open(tester, ride(), theme: AppTheme.dark);
    expect(find.text('Send request'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
