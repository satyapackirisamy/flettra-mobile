import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flettra_mobile/src/screens/expenses_screen.dart' show SettleUpEntry;
import 'package:flettra_mobile/src/screens/settle_up_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/api_settle.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/expense_report_pdf.dart';

Map<String, dynamic> _person(String id, String first, [String last = '']) =>
    {'id': id, 'firstName': first, 'lastName': last, 'profilePicture': null};

Map<String, dynamic> _row(
  String key,
  Map<String, dynamic> from,
  Map<String, dynamic> to,
  num amount, {
  String status = 'due',
  String? settlementId,
  String note = '',
  String? claimedAt,
  String? settledAt,
  String? method,
}) =>
    {
      'key': key,
      'from': from,
      'to': to,
      'amount': amount,
      'status': status,
      'settlementId': settlementId,
      'method': method,
      'claimedAt': claimedAt,
      'settledAt': settledAt,
      'note': note,
    };

final _me = _person('me', 'Sathya', 'Prakash');
final _priya = _person('priya', 'Priya', 'Raman & Co');
final _vikram = _person('vikram', 'Vikram');
final _rahul = _person('rahul', 'Rahul');
final _arun = _person('arun', 'Arun');

Map<String, dynamic> _full() => {
      'totalSpend': 18450,
      'youOwe': 1240,
      'owedToYou': 920,
      'settledCount': 1,
      'totalCount': 6,
      'transfers': [
        _row('t1', _me, _priya, 850, note: 'Fuel and stay'),
        _row('t2', _me, _vikram, 390, status: 'claimed', settlementId: 's2', method: 'other', claimedAt: '2026-12-10T08:44:00Z'),
        _row('t3', _rahul, _me, 620, status: 'claimed', settlementId: 's3', method: 'other', claimedAt: '2026-12-10T08:44:00Z'),
        _row('t4', _arun, _me, 300),
        _row('t5', _rahul, _arun, 200, note: 'Food'),
        _row('t6', _me, _arun, 500, status: 'settled', settlementId: 's6', settledAt: '2026-12-09T08:00:00Z'),
      ],
    };

/// Answers the settle-up endpoints the way the server does, inside
/// `{success, data}`, and keeps every request it was sent.
class _SettleServer implements HttpClientAdapter {
  _SettleServer(this.data);

  Map<String, dynamic> data;
  final List<String> calls = [];
  final List<Object?> bodies = [];

  /// When set, POSTs wait for it, so a test can look at the row mid-request.
  Completer<void>? gate;

  /// When set, POSTs fail with this status and message.
  (int, String)? refuse;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    calls.add('${options.method} $path');
    if (options.method == 'POST') {
      bodies.add(options.data);
      final g = gate;
      if (g != null) await g.future;
      final r = refuse;
      if (r != null) return _json(r.$1, {'success': false, 'message': r.$2});
      if (path.endsWith('/remind')) return _ok({'sent': true});
      return _ok(data);
    }
    if (path == '/expenses/ride/r1/settle-up') return _ok(data);
    return _json(404, {'message': 'no such route in this test: $path'});
  }

  ResponseBody _ok(Object? body) => _json(200, {'success': true, 'data': body, 'timestamp': 'now'});

  ResponseBody _json(int status, Map<String, dynamic> body) => ResponseBody.fromString(jsonEncode(body), status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    ApiService.wakeRetryPause = Duration.zero;
  });

  tearDown(() {
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
  });

  Future<_SettleServer> show(
    WidgetTester tester,
    Map<String, dynamic> data, {
    double width = 390,
    double textScale = 1,
  }) async {
    final server = _SettleServer(data);
    ApiService.debugAdapter = server;
    tester.view.physicalSize = Size(width, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const SettleUpScreen(rideId: 'r1', myId: 'me', rideName: 'Chennai to Wayanad'),
    ));
    await tester.pumpAndSettle();
    return server;
  }

  int gets(_SettleServer server) => server.calls.where((c) => c == 'GET /expenses/ride/r1/settle-up').length;

  Map<String, dynamic> only(List<Map<String, dynamic>> rows, {num youOwe = 0, num owedToYou = 0}) => {
        'totalSpend': 1000,
        'youOwe': youOwe,
        'owedToYou': owedToYou,
        'settledCount': rows.where((r) => r['status'] == 'settled').length,
        'totalCount': rows.length,
        'transfers': rows,
      };

  group('model', () {
    test('reads the settle-up shape', () {
      final s = SettleUp.fromJson(_full());
      expect(s.totalSpend, 18450);
      expect(s.youOwe, 1240);
      expect(s.owedToYou, 920);
      expect(s.settledCount, 1);
      expect(s.totalCount, 6);
      expect(s.transfers, hasLength(6));
      final t1 = s.transfers.first;
      expect(t1.key, 't1');
      expect(t1.from.id, 'me');
      expect(t1.to.shortName, 'Priya');
      expect(t1.to.fullName, 'Priya Raman & Co');
      expect(t1.amount, 850);
      expect(t1.status, TransferStatus.due);
      expect(t1.note, 'Fuel and stay');
      final t3 = s.transfers[2];
      expect(t3.status, TransferStatus.claimed);
      expect(t3.settlementId, 's3');
      expect(t3.method, PayMethod.other);
      expect(t3.claimedAt, isNotNull);
      expect(s.transfers.last.status, TransferStatus.settled);
    });

    test('sorts rows into sections from where I stand', () {
      final s = SettleUp.fromJson(_full());
      expect(s.youPay('me').map((t) => t.key), ['t1', 't2']);
      expect(s.paysYou('me').map((t) => t.key), ['t3', 't4']);
      expect(s.betweenOthers('me').map((t) => t.key), ['t5']);
      expect(s.settled().map((t) => t.key), ['t6']);
    });

    test('survives junk, and methods it does not send', () {
      expect(SettleUp.fromJson('nope').transfers, isEmpty);
      final t = SettleUp.fromJson({
        'totalSpend': '120.50',
        'transfers': [
          {'key': 'x', 'amount': '12.5', 'status': 'weird', 'method': 'card'},
          'junk',
        ],
      });
      expect(t.totalSpend, 120.5);
      expect(t.transfers.single.status, TransferStatus.due);
      expect(t.transfers.single.method, isNull);
      expect(t.transfers.single.from.shortName, 'Rider');
    });
  });

  group('screen', () {
    testWidgets('shows every section that has rows', (tester) async {
      await show(tester, _full());
      expect(find.text('Chennai to Wayanad · trip spend ₹18,450'), findsOneWidget);
      expect(find.text('You owe'), findsOneWidget);
      expect(find.text('₹1,240'), findsOneWidget);
      expect(find.text('1 of 6 payments settled'), findsOneWidget);
      for (final title in ['You pay', 'Pays you', 'Between others']) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
      expect(find.byKey(const Key('pay-t1')), findsOneWidget);
      expect(find.text('Mark as paid'), findsOneWidget);
      expect(find.text('Waiting for Vikram to confirm'), findsOneWidget);
      expect(find.byKey(const Key('pay-t2')), findsNothing);
      expect(find.byKey(const Key('confirm-t3')), findsOneWidget);
      expect(find.text("I didn't get it"), findsOneWidget);
      expect(find.textContaining('Says paid'), findsOneWidget);
      expect(find.byKey(const Key('remind-t4')), findsOneWidget);
      expect(find.text('Rahul pays Arun'), findsOneWidget);
      expect(find.text('You paid Arun'), findsOneWidget);
      expect(find.text('Settled'), findsNWidgets(2)); // the title and the chip
    });

    testWidgets('hides the sections that are empty', (tester) async {
      await show(tester, only([
        _row('t6', _me, _arun, 500, status: 'settled', settlementId: 's6', settledAt: '2026-12-09T08:00:00Z'),
      ]));
      expect(find.text('All settled'), findsOneWidget);
      expect(find.text('1 of 1 payment settled'), findsOneWidget);
      expect(find.text('You pay'), findsNothing);
      expect(find.text('Pays you'), findsNothing);
      expect(find.text('Between others'), findsNothing);
      expect(find.text('You paid Arun'), findsOneWidget);
    });

    testWidgets('says so when nobody owes anybody', (tester) async {
      await show(tester, only(const []));
      expect(find.text('All settled'), findsOneWidget);
      expect(find.text('Nobody owes anybody on this ride.'), findsOneWidget);
      expect(find.textContaining('payments settled'), findsNothing);
    });

    testWidgets('I am owed', (tester) async {
      await show(tester, only([_row('t4', _arun, _me, 300)], owedToYou: 300));
      expect(find.text('You are owed'), findsOneWidget);
      expect(find.text('₹300'), findsNWidgets(2));
    });

    testWidgets('nothing for me, others still open', (tester) async {
      await show(tester, only([_row('t5', _rahul, _arun, 200)]));
      expect(find.text('Nothing for you to pay'), findsOneWidget);
      expect(find.text('All settled'), findsNothing);
    });

    testWidgets('only waiting for confirmations', (tester) async {
      await show(tester, only([_row('t2', _me, _vikram, 390, status: 'claimed', settlementId: 's2')]));
      expect(find.text('Waiting for confirmation'), findsOneWidget);
    });

    testWidgets('Mark as paid asks first, then posts method other', (tester) async {
      final server = await show(tester, _full());
      await tester.tap(find.byKey(const Key('pay-t1')));
      await tester.pumpAndSettle();
      expect(find.text('Did you pay Priya ₹850?'), findsOneWidget);
      expect(find.text('Pay outside Flettra, then mark it here. Priya will be asked to confirm.'), findsOneWidget);
      expect(server.bodies, isEmpty);
      await tester.tap(find.text('Yes, mark as paid'));
      await tester.pumpAndSettle();
      expect(server.calls, contains('POST /expenses/ride/r1/settlements'));
      expect(server.bodies.single, {'toUserId': 'priya', 'amount': 850.0, 'method': 'other'});
      expect(find.text('Marked as paid. Priya will be asked to confirm.'), findsOneWidget);
    });

    testWidgets('Not yet records nothing', (tester) async {
      final server = await show(tester, _full());
      await tester.tap(find.byKey(const Key('pay-t1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not yet'));
      await tester.pumpAndSettle();
      expect(find.text('Did you pay Priya ₹850?'), findsNothing);
      expect(server.bodies, isEmpty);
    });

    testWidgets('two quick taps on Mark as paid open one sheet', (tester) async {
      await show(tester, _full());
      await tester.tap(find.byKey(const Key('pay-t1')));
      await tester.tap(find.byKey(const Key('pay-t1')), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Did you pay Priya ₹850?'), findsOneWidget);
    });

    testWidgets('Confirm posts to the settlement and shows progress on its row', (tester) async {
      final server = await show(tester, _full());
      server.gate = Completer<void>();
      await tester.tap(find.byKey(const Key('confirm-t3')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final row = find.byKey(const Key('settle-row-t3'));
      expect(find.descendant(of: row, matching: find.byType(CircularProgressIndicator)), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('settle-row-t4')), matching: find.byType(CircularProgressIndicator)),
          findsNothing);
      await tester.tap(find.byKey(const Key('reject-t3')), warnIfMissed: false);
      await tester.pump();
      server.gate!.complete();
      await tester.pumpAndSettle();
      expect(server.calls.where((c) => c.startsWith('POST')), ['POST /expenses/settlements/s3/confirm']);
      expect(gets(server), 1);
    });

    testWidgets("I didn't get it posts reject", (tester) async {
      final server = await show(tester, _full());
      await tester.tap(find.byKey(const Key('reject-t3')));
      await tester.pumpAndSettle();
      expect(server.calls, contains('POST /expenses/settlements/s3/reject'));
    });

    testWidgets('Remind posts the payer and says so', (tester) async {
      final server = await show(tester, _full());
      await tester.tap(find.byKey(const Key('remind-t4')));
      await tester.pumpAndSettle();
      expect(server.calls, contains('POST /expenses/ride/r1/remind'));
      expect(server.bodies.single, {'userId': 'arun'});
      expect(find.text('Reminder sent to Arun'), findsOneWidget);
    });

    testWidgets("the server's 429 is shown as it is", (tester) async {
      final server = await show(tester, _full());
      server.refuse = (429, 'You reminded Arun recently. Try again later.');
      await tester.tap(find.byKey(const Key('remind-t4')));
      await tester.pumpAndSettle();
      expect(find.text('You reminded Arun recently. Try again later.'), findsOneWidget);
      expect(find.text('Reminder sent to Arun'), findsNothing);
    });

    for (final status in [400, 409]) {
      testWidgets('$status on mark paid: message, then a reload', (tester) async {
        final server = await show(tester, _full());
        server.refuse = (status, 'You no longer owe Priya that much.');
        await tester.tap(find.byKey(const Key('pay-t1')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Yes, mark as paid'));
        await tester.pumpAndSettle();
        expect(find.text('You no longer owe Priya that much.'), findsOneWidget);
        expect(gets(server), 2);
      });

      testWidgets('$status on confirm: message, then a reload', (tester) async {
        final server = await show(tester, _full());
        server.refuse = (status, 'This payment was already confirmed.');
        await tester.tap(find.byKey(const Key('confirm-t3')));
        await tester.pumpAndSettle();
        expect(find.text('This payment was already confirmed.'), findsOneWidget);
        expect(gets(server), 2);
      });

      testWidgets('$status on reject: message, then a reload', (tester) async {
        final server = await show(tester, _full());
        server.refuse = (status, 'This payment was already confirmed.');
        await tester.tap(find.byKey(const Key('reject-t3')));
        await tester.pumpAndSettle();
        expect(find.text('This payment was already confirmed.'), findsOneWidget);
        expect(gets(server), 2);
      });
    }

    testWidgets('pull to refresh shows a confirmation the other rider made', (tester) async {
      final server = await show(tester, only([_row('t2', _me, _vikram, 390, status: 'claimed', settlementId: 's2')]));
      expect(find.text('Waiting for confirmation'), findsOneWidget);
      expect(find.text('Waiting for Vikram to confirm'), findsOneWidget);

      // Vikram confirms on his phone.
      server.data = only([_row('t2', _me, _vikram, 390, status: 'settled', settlementId: 's2', settledAt: '2026-12-11T08:00:00Z')]);
      await tester.fling(find.byType(ListView), const Offset(0, 500), 1500);
      await tester.pumpAndSettle();

      expect(gets(server), 2);
      expect(server.calls.last, 'GET /expenses/ride/r1/settle-up');
      expect(find.text('Waiting for confirmation'), findsNothing);
      expect(find.text('Waiting for Vikram to confirm'), findsNothing);
      expect(find.text('All settled'), findsOneWidget);
      expect(find.text('You paid Vikram'), findsOneWidget);
    });

    testWidgets('a value an older version stored is deleted on open', (tester) async {
      SharedPreferences.setMockInitialValues({retiredPendingPaymentKey: '{"rideId":"r1"}'});
      final server = await show(tester, _full());
      expect((await SharedPreferences.getInstance()).containsKey(retiredPendingPaymentKey), isFalse);
      expect(find.text('Did you pay Priya ₹850?'), findsNothing);
      expect(server.bodies, isEmpty);
    });

    testWidgets('rows fit at 320 wide with text at 1.4', (tester) async {
      await show(tester, _full(), width: 320, textScale: 1.4);
      expect(tester.takeException(), isNull);
      for (final key in ['pay-t1', 'confirm-t3', 'remind-t4']) {
        expect(find.byKey(Key(key)), findsOneWidget);
        expect(tester.getSize(find.byKey(Key(key))).height, greaterThanOrEqualTo(48));
        expect(tester.getRect(find.byKey(Key(key))).right, lessThanOrEqualTo(320));
      }
      // The amount stays on the first line beside the name.
      final amount = tester.getCenter(find.text('₹850')).dy;
      final name = tester.getCenter(find.text('Priya')).dy;
      expect((amount - name).abs(), lessThan(24));
    });
  });

  group('reports', () {
    test('the PDF settle-up rows follow the settle-up, not the balances', () {
      final rows = settleUpReportRows(SettleUp.fromJson(_full()));
      expect(rows.first, ['Sathya Prakash → Priya Raman & Co', 'Owed', '₹850']);
      expect(rows[1][1], 'Marked paid, waiting for confirmation');
      expect(rows.last[1], 'Settled');
    });

    test('the expenses entry line reads the settle-up totals', () {
      expect(SettleUpEntry.lineFor(null), 'See who pays whom, and mark payments');
      expect(SettleUpEntry.lineFor(SettleUp.fromJson(_full())), 'You owe ₹1,240');
      expect(SettleUpEntry.lineFor(const SettleUp(owedToYou: 620.5, totalCount: 2)), 'You are owed ₹620.50');
      expect(SettleUpEntry.lineFor(const SettleUp(totalCount: 3, settledCount: 3)), 'All settled');
      expect(SettleUpEntry.lineFor(const SettleUp(totalCount: 5, settledCount: 3)), '3 of 5 payments settled');
      expect(SettleUpEntry.lineFor(const SettleUp()), 'Nobody owes anybody yet');
    });
  });
}
