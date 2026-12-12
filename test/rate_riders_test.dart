import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/rating_dialog.dart';
import 'package:flettra_mobile/src/widgets/ride/rate_riders_sheet.dart';
import 'package:flettra_mobile/src/widgets/ride/ride_bar_kind.dart';
import 'package:flettra_mobile/src/widgets/ride/ride_complete_sheet.dart';

/// Answers POST /ratings with [status] and [message].
class _RatingServer implements HttpClientAdapter {
  _RatingServer({this.status = 201, this.message});

  final int status;
  final String? message;
  int posts = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (options.method == 'POST' && options.uri.path == '/ratings') {
      posts++;
      final body = status < 300
          ? {'success': true, 'data': {'id': 'r1'}, 'timestamp': 'now'}
          : {'message': message};
      return ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });
    }
    return ResponseBody.fromString('{}', 404, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

const _asha = {'id': 'u1', 'name': 'Asha Rao', 'profilePicture': null};
const _ben = {'id': 'u2', 'name': 'Ben Paul', 'profilePicture': null};
const _chitra = {'id': 'u3', 'name': 'Chitra N', 'profilePicture': null};

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(body: child),
  ));
}

/// A button that opens the rate-riders flow, recording what it reports.
Widget _opener(List<Map<String, dynamic>> riders, Map<String, int> rated,
    Map<String, int> reported) {
  return Builder(
    builder: (context) => TextButton(
      onPressed: () => showRateRiders(
        context,
        rideId: 'ride-1',
        riders: riders,
        rated: rated,
        onRated: (id, stars) => reported[id] = stars,
      ),
      child: const Text('open'),
    ),
  );
}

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

  group('points for completing a ride', () {
    test('read only from a whole, non-negative pointsAwarded', () {
      expect(ridePointsAwarded({'id': 'r', 'pointsAwarded': 50}), 50);
      expect(ridePointsAwarded({'pointsAwarded': 140.0}), 140);
      expect(ridePointsAwarded({'id': 'r'}), isNull);
      expect(ridePointsAwarded({'pointsAwarded': '50'}), isNull);
      expect(ridePointsAwarded({'pointsAwarded': null}), isNull);
      expect(ridePointsAwarded({'pointsAwarded': 12.5}), isNull);
      expect(ridePointsAwarded({'pointsAwarded': -5}), isNull);
      expect(ridePointsAwarded(null), isNull);
      expect(ridePointsAwarded('ok'), isNull);
    });

    testWidgets('the sheet shows the number the server sent', (tester) async {
      await _pump(tester, const RideCompleteSheet(points: 50));
      expect(find.text('+50'), findsOneWidget);
      expect(find.text('Compass Points'), findsOneWidget);
      expect(find.text('Points added to your profile'), findsNothing);
    });

    testWidgets('without a number it names none', (tester) async {
      await _pump(tester, const RideCompleteSheet());
      expect(find.text('Points added to your profile'), findsOneWidget);
      expect(find.byKey(const Key('ride-complete-points')), findsNothing);
      expect(find.textContaining('+'), findsNothing);
      expect(find.textContaining('100'), findsNothing);
    });
  });

  group('who has been rated', () {
    test('only my ratings count, by ratee', () {
      final rows = [
        {'raterId': 'me', 'rateeId': 'u1', 'rating': 4},
        {'raterId': 'u2', 'rateeId': 'me', 'rating': 5},
        {'raterId': 'me', 'rateeId': 'u3'},
        {'raterId': 'me'},
        'junk',
      ];
      expect(myRatingsByRatee(rows, 'me'), {'u1': 4, 'u3': 0});
      expect(myRatingsByRatee(rows, null), isEmpty);
      expect(myRatingsByRatee({'not': 'a list'}, 'me'), isEmpty);
    });

    test('the bar stops asking once everyone is rated', () {
      final done = {'status': 'completed'};
      expect(rideBarKind(done, isHost: true, isMember: false),
          RideBarKind.rateRiders);
      expect(
          rideBarKind(done,
              isHost: true, isMember: false, ratedEveryone: true),
          RideBarKind.none);
      expect(rideBarKind(done, isHost: false, isMember: true),
          RideBarKind.rateHost);
      expect(
          rideBarKind(done,
              isHost: false, isMember: true, ratedEveryone: true),
          RideBarKind.none);
    });
  });

  group('rate riders', () {
    testWidgets('lists every rider; a rated one cannot be rated again',
        (tester) async {
      final reported = <String, int>{};
      await _pump(tester, _opener([_asha, _ben, _chitra], {'u2': 4, 'u3': 0}, reported));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Rate riders'), findsOneWidget);
      for (final name in ['Asha Rao', 'Ben Paul', 'Chitra N']) {
        expect(find.text(name), findsOneWidget);
      }
      // Only Asha is still to rate.
      expect(find.text('Rate'), findsOneWidget);
      expect(find.byKey(const Key('rate-rider-u1')), findsOneWidget);
      expect(find.byKey(const Key('rate-rider-u2')), findsNothing);
      expect(find.byKey(const Key('rated-rider-u2')), findsOneWidget);
      expect(find.byKey(const Key('rated-rider-u3')), findsOneWidget);
      // Ben's four stars show; Chitra's are not known, so "Rated".
      expect(
          find.descendant(
              of: find.byKey(const Key('rated-rider-u2')),
              matching: find.byIcon(Icons.star_rounded)),
          findsNWidgets(4));
      expect(find.text('Rated'), findsOneWidget);
    });

    testWidgets('rating a rider from the list marks the row', (tester) async {
      final server = _RatingServer();
      ApiService.debugAdapter = server;
      final reported = <String, int>{};
      await _pump(tester, _opener([_asha, _ben], const {}, reported));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('rate-rider-u2')));
      await tester.pumpAndSettle();
      expect(find.byType(RatingDialog), findsOneWidget);
      expect(find.text('Rate Ben Paul'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.star_border_rounded).at(2));
      // Submit fades from its disabled look to its live one.
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();

      expect(server.posts, 1);
      expect(find.byType(RatingDialog), findsNothing);
      expect(reported, {'u2': 3});
      expect(
          find.descendant(
              of: find.byKey(const Key('rated-rider-u2')),
              matching: find.byIcon(Icons.star_rounded)),
          findsNWidgets(3));
      expect(find.byKey(const Key('rate-rider-u2')), findsNothing);
      expect(find.byKey(const Key('rate-rider-u1')), findsOneWidget);
    });

    testWidgets('the server saying "already rated" is told kindly and marks the row',
        (tester) async {
      ApiService.debugAdapter = _RatingServer(
          status: 400,
          message: 'You have already rated this user for this ride');
      final reported = <String, int>{};
      await _pump(tester, _opener([_asha, _ben], const {}, reported));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('rate-rider-u1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.star_border_rounded).first);
      // Submit fades from its disabled look to its live one.
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();

      expect(find.byType(RatingDialog), findsNothing);
      expect(find.text("You've already rated Asha Rao"), findsOneWidget);
      expect(reported, {'u1': 0});
      expect(find.text('Rated'), findsOneWidget);
      expect(find.byKey(const Key('rate-rider-u1')), findsNothing);
    });

    testWidgets('one rider goes straight to the rating dialog', (tester) async {
      await _pump(tester, _opener([_asha], const {}, {}));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byType(RatingDialog), findsOneWidget);
      expect(find.text('Rate Asha Rao'), findsOneWidget);
      expect(find.text('Rate riders'), findsNothing);
      expect(find.byType(RateRidersSheet), findsNothing);
    });
  });
}
