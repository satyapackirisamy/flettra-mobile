import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/destination_detail_screen.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/destination_page.dart';

Map<String, dynamic> _munnar() => {
      'destination': {
        'id': 'd1',
        'name': 'Munnar',
        'location': 'Kerala',
        'kind': 'Hill station',
        'tagline': 'Tea estates over every hill',
        'description': 'A hill town ringed by tea estates.',
        'imageUrl': '',
        'bestFrom': 9,
        'bestTo': 3,
        'idealDays': '2 to 3 days',
        'roads': 'Ghat, good',
        'altitudeM': 1600,
        'highlights': [
          {'title': 'Gap Road', 'text': 'Sunrise run to Bodimettu'},
          {'title': '', 'text': 'no name, dropped'},
        ],
        'routes': [
          {'from': 'Kochi', 'km': 130, 'time': '4 h'},
          {'from': 'Nowhere', 'km': 0, 'time': ''},
        ],
        'goodToKnow': [
          {'kind': 'fuel', 'text': 'Last reliable fuel at Adimali.'},
        ],
      },
      'name': 'Munnar',
      'rides': [
        {
          'id': 'r1',
          'name': null,
          'origin': 'Chennai',
          'destination': 'Munnar',
          'departureDate': '2026-12-12',
          'transportMode': 'bike',
          'seatsAvailable': 2,
          'duration': 3,
        },
      ],
      'ridesCount': 3,
      'photos': <Map<String, dynamic>>[],
      'photosCount': 0,
    };

/// Answers the page endpoints the way the server does.
class _FakeServer implements HttpClientAdapter {
  _FakeServer(this.answer, {this.status = 200});

  final Object? answer;
  final int status;
  final List<String> asked = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    asked.add(options.uri.toString());
    return ResponseBody.fromString(
      jsonEncode(answer),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(_FakeServer server) =>
    Dio(BaseOptions(baseUrl: 'http://test.local'))..httpClientAdapter = server;

Future<void> _open(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: screen));
  await tester.pumpAndSettle();
}

void main() {
  group('DestinationPageData', () {
    test('reads a written-up place, wrapped or not', () {
      final plain = DestinationPageData.from(_munnar())!;
      final wrapped =
          DestinationPageData.from({'success': true, 'data': _munnar()})!;

      for (final page in [plain, wrapped]) {
        expect(page.name, 'Munnar');
        expect(page.hasGuide, isTrue);
        expect(page.whereLine, 'Kerala · Hill station');
        expect(page.seasonLabel, 'Best Sep to Mar');
        expect(page.facts, [
          ('Ideal trip', '2 to 3 days'),
          ('Roads', 'Ghat, good'),
          ('Altitude', '1,600 m'),
        ]);
        expect(page.highlights.map((h) => h.title), ['Gap Road']);
        expect(page.routes.single.label, '130 km · 4 h');
        expect(page.rides.single.title, 'Chennai to Munnar');
        expect(page.rides.single.day, '12');
        expect(page.rides.single.month, 'Dec');
        expect(page.rides.single.detail, 'Bike · 3 days · 2 seats left');
        expect(page.ridesGoingLabel, '3 rides going');
      }
    });

    test('a place with no write-up keeps the name and photo of its tile', () {
      final page = DestinationPageData.from(
        {
          'destination': null,
          'name': 'Valparai',
          'rides': [],
          'ridesCount': 0,
          'photos': [
            {'postId': 'p1', 'imageUrl': '/a.jpg'},
            {'postId': '', 'imageUrl': '/dropped.jpg'},
          ],
          'photosCount': 1,
        },
        fallbackImage: 'https://img/valparai.jpg',
      )!;

      expect(page.hasGuide, isFalse);
      expect(page.name, 'Valparai');
      expect(page.imageUrl, 'https://img/valparai.jpg');
      expect(page.seasonLabel, isNull);
      expect(page.facts, isEmpty);
      expect(page.photos.single.postId, 'p1');
    });

    test('says nothing for an answer that is not a page', () {
      expect(DestinationPageData.from(null), isNull);
      expect(DestinationPageData.from('oops'), isNull);
      expect(DestinationPageData.from({'destination': null, 'name': ''}), isNull);
    });

    test('words the season and the rides plainly', () {
      const oneMonth = DestinationPageData(name: 'X', bestFrom: 5, bestTo: 5);
      expect(oneMonth.seasonLabel, 'Best in May');
      const halfSeason = DestinationPageData(name: 'X', bestFrom: 5);
      expect(halfSeason.seasonLabel, isNull);
      const one = DestinationPageData(name: 'X', ridesCount: 1);
      expect(one.ridesGoingLabel, '1 ride going');

      final full = PlaceRide.from({
        'id': 'r',
        'name': 'Tea trail',
        'origin': 'Kochi',
        'destination': 'Munnar',
        'departureDate': 'soon',
        'transportMode': 'car',
        'seatsAvailable': 0,
        'duration': 1,
      })!;
      expect(full.title, 'Tea trail');
      expect(full.day, '');
      expect(full.detail, 'Car · 1 day · Full');
    });
  });

  group('DestinationDetailScreen', () {
    testWidgets('shows the guide, the rides going and both buttons',
        (tester) async {
      final server = _FakeServer(_munnar());
      await _open(
        tester,
        DestinationDetailScreen(destinationId: 'd1', name: 'Munnar', client: _dio(server)),
      );

      expect(server.asked.single, contains('/destinations/d1/page'));
      // On the cover, and in the bar that takes over once it scrolls away.
      expect(find.text('Munnar'), findsWidgets);
      expect(find.text('Kerala · Hill station'), findsOneWidget);
      expect(find.text('Best Sep to Mar'), findsOneWidget);
      expect(find.text('1,600 m'), findsOneWidget);
      expect(find.text('Tea estates over every hill'), findsOneWidget);
      expect(find.text('3 rides going'), findsOneWidget);
      expect(find.text('Plan a ride here'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Chennai to Munnar'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('From Kochi'), findsOneWidget);
      expect(find.text('Last reliable fuel at Adimali.'), findsOneWidget);
      expect(find.text('Bike · 3 days · 2 seats left'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('once the cover scrolls away a bar keeps Back and the name',
        (tester) async {
      await _open(
        tester,
        DestinationDetailScreen(
            destinationId: 'd1', name: 'Munnar', client: _dio(_FakeServer(_munnar()))),
      );
      double barOpacity() => tester
          .widget<AnimatedOpacity>(find.ancestor(
              of: find.byTooltip('Back'), matching: find.byType(AnimatedOpacity)))
          .opacity;

      expect(barOpacity(), 0);

      await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(barOpacity(), 1);
      expect(find.text('Munnar'), findsWidgets);

      await tester.drag(find.byType(Scrollable).first, const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(barOpacity(), 0);
    });

    testWidgets('a place with no guide is asked for by name and says so',
        (tester) async {
      final server = _FakeServer({
        'destination': null,
        'name': 'Valparai',
        'rides': [],
        'ridesCount': 0,
        'photos': [],
        'photosCount': 0,
      });
      await _open(
        tester,
        DestinationDetailScreen(name: 'Valparai', client: _dio(server)),
      );

      expect(server.asked.single, contains('/destinations/page?name=Valparai'));
      expect(find.textContaining('No guide for Valparai yet'), findsOneWidget);
      expect(find.text('No rides going yet. Host the first one.'), findsOneWidget);
      // Nothing to jump to, so only the one button.
      expect(find.byType(OutlinedButton), findsNothing);
      expect(find.text('Plan a ride here'), findsOneWidget);
    });

    testWidgets('a failed load keeps the name and offers to try again',
        (tester) async {
      final server = _FakeServer({'message': 'boom'}, status: 500);
      await _open(
        tester,
        DestinationDetailScreen(name: 'Munnar', client: _dio(server)),
      );

      // On the cover, and in the bar that takes over once it scrolls away.
      expect(find.text('Munnar'), findsWidgets);
      expect(find.text("Couldn't load this place"), findsOneWidget);
      expect(find.text('Plan a ride here'), findsNothing);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(server.asked, hasLength(2));
    });

    testWidgets('holds together on a small phone with large text',
        (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
        home: DestinationDetailScreen(
            destinationId: 'd1', name: 'Munnar', client: _dio(_FakeServer(_munnar()))),
      ));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });
}
