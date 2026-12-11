import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/ride_recap_screen.dart';
import 'package:flettra_mobile/src/services/api_recap.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/recap/recap_route.dart';

Map<String, dynamic> recapJson({
  Object? polyline = '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
  Object? distance = 612.3,
  bool estimate = false,
  List<Map<String, dynamic>>? photos,
  int? photoCount,
  Object? spend = const {'total': 18450, 'myShare': 3690},
  Object? via = 'Mysore',
}) =>
    {
      'rideId': 'r1',
      'name': null,
      'origin': 'Chennai',
      'destination': 'Wayanad',
      'routeVia': via,
      'routePolyline': polyline,
      'startDate': '2026-12-12',
      'endDate': '2026-12-14',
      'days': 3,
      'distanceKm': distance,
      'distanceIsEstimate': estimate,
      'riders': [
        {'id': 'u1', 'firstName': 'Vikram', 'lastName': 'Rao', 'isHost': true},
        {'id': 'u2', 'firstName': 'Priya', 'lastName': 'S', 'isHost': false},
        {'id': 'u3', 'firstName': 'Arun', 'lastName': 'K', 'isHost': false},
        {'id': 'u4', 'firstName': 'Sara', 'lastName': 'M', 'isHost': false},
        {'id': 'u5', 'firstName': 'Ravi', 'lastName': 'N', 'isHost': false},
      ],
      'photos': photos ??
          [
            for (var i = 0; i < 4; i++)
              {
                'url': '',
                'senderId': 'u1',
                'createdAt': '2026-12-13T10:00:00Z'
              },
          ],
      'photoCount': photoCount ?? 0,
      'spend': spend,
    };

void main() {
  Future<void> show(
      WidgetTester tester, Future<RideRecap> Function(String) loader,
      {VoidCallback? onRateHost, ThemeData? theme}) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      home:
          RideRecapScreen(rideId: 'r1', loader: loader, onRateHost: onRateHost),
    ));
    await tester.pumpAndSettle();
  }

  Future<RideRecap> Function(String) serve(Map<String, dynamic> json) =>
      (id) async => RideRecap.fromJson(json, fallbackId: id);

  testWidgets('full recap: title, via, numbers, riders, photos, spend',
      (tester) async {
    var rated = 0;
    // Photo paths are blank so no test reaches the network; the grid still
    // lays them out from the server's list.
    final json = recapJson(photos: [
      for (var i = 0; i < 4; i++) {'url': 'photo$i.jpg', 'senderId': 'u1'},
    ], photoCount: 11);
    await show(tester, serve(json), onRateHost: () => rated++);

    expect(find.text('Ride recap'), findsOneWidget);
    expect(find.text('12 to 14 Dec 2026 · 3 days'), findsOneWidget);
    expect(find.text('Chennai to Wayanad'), findsOneWidget);
    expect(find.text('Via Mysore'), findsOneWidget);
    expect(find.byType(RecapRouteView), findsOneWidget);
    expect(find.text('612'), findsOneWidget);
    expect(find.text('km'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('days'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('riders'), findsOneWidget);
    expect(find.text('Rode together'), findsOneWidget);
    expect(find.text('Hosted by Vikram'), findsOneWidget);
    expect(find.text('From the ride chat'), findsOneWidget);
    expect(find.text('+9'), findsOneWidget);
    expect(find.text('Trip spend ₹18,450'), findsOneWidget);
    expect(find.text('Your share ₹3,690 · only you see this'), findsOneWidget);
    expect(find.text('Share recap'), findsOneWidget);

    await tester.tap(find.text('Rate the host'));
    expect(rated, 1);
  });

  testWidgets(
      'no photos hides the chat section; no rate button without a callback',
      (tester) async {
    await show(tester, serve(recapJson(photos: const [])));
    expect(find.text('From the ride chat'), findsNothing);
    expect(find.text('Rate the host'), findsNothing);
    expect(find.text('Share recap'), findsOneWidget);
  });

  testWidgets('no spend hides the spend row', (tester) async {
    await show(tester, serve(recapJson(spend: null, photos: const [])));
    expect(find.textContaining('₹'), findsNothing);
    expect(find.textContaining('Trip spend'), findsNothing);
  });

  testWidgets('an estimated distance says km planned', (tester) async {
    await show(tester,
        serve(recapJson(distance: 1611.6, estimate: true, photos: const [])));
    expect(find.text('1,612'), findsOneWidget);
    expect(find.text('km planned'), findsOneWidget);
    expect(find.text('km'), findsNothing);
  });

  testWidgets('no distance leaves that number out', (tester) async {
    await show(tester, serve(recapJson(distance: null, photos: const [])));
    expect(find.text('km'), findsNothing);
    expect(find.text('km planned'), findsNothing);
    expect(find.text('days'), findsOneWidget);
    expect(find.text('riders'), findsOneWidget);
  });

  testWidgets('no polyline draws the two place names', (tester) async {
    await show(
        tester, serve(recapJson(polyline: null, via: null, photos: const [])));
    expect(find.text('Via Mysore'), findsNothing);
    expect(
        find.descendant(
            of: find.byType(RecapRouteView), matching: find.text('Chennai')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(RecapRouteView), matching: find.text('Wayanad')),
        findsOneWidget);
  });

  testWidgets('reads in the dark theme too', (tester) async {
    await show(tester, serve(recapJson(photos: const [])),
        theme: AppTheme.dark);
    expect(find.text('Chennai to Wayanad'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  DioException refused(int status) => DioException(
        requestOptions: RequestOptions(path: '/rides/r1/recap'),
        response: Response(
          requestOptions: RequestOptions(path: '/rides/r1/recap'),
          statusCode: status,
          data: {'message': 'Ride is not completed'},
        ),
        type: DioExceptionType.badResponse,
      );

  testWidgets('a failure shows a plain sentence and retries', (tester) async {
    var calls = 0;
    await show(tester, (id) async {
      calls++;
      if (calls == 1) throw Exception('boom');
      return RideRecap.fromJson(recapJson(photos: const []));
    });
    expect(find.text("Couldn't load the recap"), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Chennai to Wayanad'), findsOneWidget);
  });

  testWidgets('400 means not ready yet', (tester) async {
    await show(tester, (_) async => throw refused(400));
    expect(find.text('The recap is not ready yet'), findsOneWidget);
    expect(find.textContaining('not completed'), findsNothing);
    expect(find.textContaining('DioException'), findsNothing);
  });

  testWidgets('403 says it is for the riders, with no retry', (tester) async {
    await show(tester, (_) async => throw refused(403));
    expect(find.text('This recap is for the riders'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Only riders on this ride can see its recap.'),
        findsOneWidget);
  });

  testWidgets('400 offers no retry', (tester) async {
    await show(tester, (_) async => throw refused(400));
    expect(find.text('The recap is ready once the ride is complete.'),
        findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('404 says the ride is gone, with no retry', (tester) async {
    await show(tester, (_) async => throw refused(404));
    expect(find.text('This ride is no longer available.'), findsOneWidget);
    expect(find.textContaining('on our side'), findsNothing);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('a server fault can be retried', (tester) async {
    await show(tester, (_) async => throw refused(500));
    expect(find.text("Couldn't load the recap"), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('photo labels count the photos the viewer holds', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(
        tester,
        serve(recapJson(photos: [
          for (var i = 0; i < 2; i++) {'url': 'p$i.jpg', 'senderId': 'u1'},
        ], photoCount: 2)));
    expect(find.bySemanticsLabel(RegExp(r'^Photo 1 of 2')), findsOneWidget);
    semantics.dispose();
  });
}
