import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/services/places_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/places_autocomplete_field.dart';

/// Answers `/places/cities` the way the server does, or fails like a phone
/// with no signal.
class _FakeServer implements HttpClientAdapter {
  _FakeServer({this.offline = false});

  final bool offline;
  final List<String> asked = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'no signal',
      );
    }
    final q = '${options.queryParameters['q']}';
    asked.add(q);
    final rows = q.toLowerCase().startsWith('pon')
        ? [
            {
              'id': 'in:puducherry-py',
              'name': 'Puducherry',
              'state': 'Puducherry',
              'label': 'Puducherry',
            },
            {
              'id': 'in:ponmudi-kl',
              'name': 'Ponmudi',
              'state': 'Kerala',
              'label': 'Ponmudi, Kerala',
            },
          ]
        : [];
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': rows}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late TextEditingController controller;

  setUp(() => controller = TextEditingController());
  tearDown(() => controller.dispose());

  Future<_FakeServer> show(
    WidgetTester tester, {
    bool offline = false,
    Size size = const Size(390, 844),
  }) async {
    final server = _FakeServer(offline: offline);
    PlacesService.client = Dio(BaseOptions(baseUrl: 'http://test.invalid'))
      ..httpClientAdapter = server;

    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: PlacesAutocompleteField(
            controller: controller,
            hint: 'City',
            icon: Icons.location_on_outlined,
            decorationBuilder: (hint, icon) =>
                InputDecoration(hintText: hint, prefixIcon: Icon(icon)),
          ),
        ),
      ),
    ));
    return server;
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.tap(find.byType(TextFormField));
    await tester.enterText(find.byType(TextFormField), text);
    // The field waits for the rider to stop typing before it asks.
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
  }

  testWidgets('typing lists cities, and picking one fills the field',
      (tester) async {
    final server = await show(tester);
    await type(tester, 'pon');

    expect(server.asked, ['pon']);
    expect(find.text('Puducherry'), findsOneWidget);
    expect(find.text('Kerala'), findsOneWidget);
    expect(find.text('Ponmudi, Kerala'), findsNothing);

    await tester.tap(find.text('Ponmudi'));
    await tester.pumpAndSettle();

    expect(controller.text, 'Ponmudi');
    expect(find.text('Kerala'), findsNothing);
    expect(server.asked, ['pon'], reason: 'picking a row is not a new search');
  });

  testWidgets('the list is as wide as the field, not the screen',
      (tester) async {
    await show(tester);
    await type(tester, 'pon');

    final field = tester.getRect(find.byType(TextFormField));
    final row = tester.getRect(find.text('Puducherry'));
    final list = tester.getRect(find.byType(ListView));

    expect(list.width, field.width);
    expect(list.left, field.left);
    expect(list.top, greaterThanOrEqualTo(field.bottom));
    expect(list.height, lessThan(240.1));
    expect(row.top, greaterThan(field.bottom));
  });

  testWidgets('a place the list does not know stays as typed', (tester) async {
    await show(tester);
    await type(tester, 'Thirukoilur');

    expect(find.byType(ListView), findsNothing);
    expect(controller.text, 'Thirukoilur');
  });

  testWidgets('with no signal the big cities still show', (tester) async {
    await show(tester, offline: true);
    await type(tester, 'chen');

    expect(find.text('Chennai'), findsOneWidget);
  });

  testWidgets('fits a small phone at the largest text size', (tester) async {
    await show(tester, size: const Size(320, 640));
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(
        size: Size(320, 640),
        textScaler: TextScaler.linear(2),
      ),
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: PlacesAutocompleteField(
              controller: controller,
              hint: 'City',
              icon: Icons.location_on_outlined,
              decorationBuilder: (hint, icon) =>
                  InputDecoration(hintText: hint, prefixIcon: Icon(icon)),
            ),
          ),
        ),
      ),
    ));
    await type(tester, 'pon');
    expect(tester.takeException(), isNull);
    expect(find.text('Puducherry'), findsOneWidget);
  });
}
