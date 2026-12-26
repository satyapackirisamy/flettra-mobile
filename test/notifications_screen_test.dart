import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/notifications_screen.dart';
import 'package:flettra_mobile/src/screens/ride_details_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/notification_detail_sheet.dart';
import 'package:flettra_mobile/src/widgets/notification_tile_text.dart';

/// Answers the notifications list and its "read" calls the way the server
/// does: each answer inside `{success, data}`.
class _FakeServer implements HttpClientAdapter {
  _FakeServer(this.notifications);

  final List<Map<String, dynamic>> notifications;
  final List<String> calls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    calls.add('${options.method} $path');
    if (options.method == 'GET' && path == '/notifications') return _ok(notifications);
    if (options.method == 'POST' && path.startsWith('/notifications/')) {
      return _ok({'ok': true});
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

const _longBroadcast = 'Monsoon riding tips from the Flettra team.\n\n'
    'Roads in the Western Ghats are slippery after the first showers, so keep '
    'your speed down on the descents and leave twice the usual gap to the '
    'rider ahead of you.\n\n'
    'Check your tyres and brakes before every ride, and carry a rain liner.';

Map<String, dynamic> _row(String id, String type, String title, String message,
        {Object? relatedId, bool read = false}) =>
    {
      'id': id,
      'title': title,
      'message': message,
      'type': type,
      'isRead': read,
      'relatedId': relatedId,
      'createdAt': DateTime.now().subtract(const Duration(minutes: 12)).toUtc().toIso8601String(),
    };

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

  Future<_FakeServer> show(WidgetTester tester, List<Map<String, dynamic>> rows,
      {double textScale = 1}) async {
    final server = _FakeServer(rows);
    ApiService.debugAdapter = server;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const NotificationsScreen(),
    ));
    await tester.pumpAndSettle();
    return server;
  }

  testWidgets('a long body offers Read more, a short one does not', (tester) async {
    await show(tester, [
      _row('n1', 'system', 'Riding in the rain', _longBroadcast),
      _row('n2', 'ride_joined', 'Ooty run', 'Priya joined your ride', relatedId: 'r1'),
    ]);

    expect(find.byKey(NotificationTileText.readMoreKey), findsOneWidget);
    expect(find.text('From Flettra · 12 min ago'), findsOneWidget);
    expect(find.text('12 min ago'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short body at a large text size can still need Read more',
      (tester) async {
    // Two lines at the usual size, three once the letters are twice as big.
    const message = 'Meet at the toll plaza before six.';
    await show(tester, [_row('n1', 'payment', 'Meeting point', message)]);
    expect(find.byKey(NotificationTileText.readMoreKey), findsNothing);

    await show(tester, [_row('n1', 'payment', 'Meeting point', message)], textScale: 2);
    expect(find.byKey(NotificationTileText.readMoreKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a message from Flettra opens it in full with Got it',
      (tester) async {
    final server = await show(tester, [
      _row('n1', 'system', 'Riding in the rain', _longBroadcast),
    ]);

    await tester.tap(find.text('Riding in the rain'));
    await tester.pumpAndSettle();

    expect(server.calls, contains('POST /notifications/n1/read'));
    final sheet = find.byType(NotificationDetailSheet);
    expect(sheet, findsOneWidget);
    for (final paragraph in notificationParagraphs(_longBroadcast)) {
      expect(find.descendant(of: sheet, matching: find.text(paragraph)), findsOneWidget);
    }
    expect(find.descendant(of: sheet, matching: find.textContaining('From Flettra · ')),
        findsOneWidget);
    expect(find.text('Got it'), findsOneWidget);

    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.byType(NotificationDetailSheet), findsNothing);
    expect(find.byType(NotificationsScreen), findsOneWidget);
  });

  testWidgets('Read more opens the sheet with the way to the ride, not the ride',
      (tester) async {
    final long = List.filled(8, 'Day two starts at six from the hotel parking.').join(' ');
    final server = await show(tester, [
      _row('n1', 'ride_rest', 'Ooty run', long, relatedId: 'r1'),
    ]);

    await tester.tap(find.byKey(NotificationTileText.readMoreKey));
    await tester.pumpAndSettle();

    expect(server.calls, contains('POST /notifications/n1/read'));
    expect(find.byType(NotificationDetailSheet), findsOneWidget);
    expect(find.text('Open ride'), findsOneWidget);
    expect(find.byType(RideDetailsScreen), findsNothing);
  });

  testWidgets('the sheet scrolls rather than overflowing at a large text size',
      (tester) async {
    final huge = List.filled(30, _longBroadcast).join('\n\n');
    await show(tester, [_row('n1', 'system', 'Riding in the rain', huge)], textScale: 2);

    await tester.tap(find.text('Riding in the rain'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(find.text('Got it'), 300,
        scrollable: find.descendant(
            of: find.byType(NotificationDetailSheet), matching: find.byType(Scrollable)));
    expect(find.text('Got it'), findsOneWidget);
  });

  test('paragraphs split at blank lines and keep single line breaks', () {
    expect(notificationParagraphs('One\nstill one\n\n\nTwo\r\n  \r\nThree  '),
        ['One\nstill one', 'Two', 'Three']);
  });
}
