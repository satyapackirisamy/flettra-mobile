import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/packing_list_screen.dart';
import 'package:flettra_mobile/src/services/api_packing.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/packing/packing_entry.dart';

const _me = 'me-1';

DioException _refusal(int status, String message) => DioException(
      requestOptions: RequestOptions(path: '/x'),
      type: DioExceptionType.badResponse,
      response: Response<dynamic>(
        requestOptions: RequestOptions(path: '/x'),
        statusCode: status,
        data: {'statusCode': status, 'message': message},
      ),
    );

/// A ride's packing list held in memory, answering each call with the whole
/// list the way the server does, and refusing what the server refuses.
class _FakePacking {
  _FakePacking({this.isHost = false, bool starter = true}) {
    if (!starter) return;
    _put('s1', 'shared', 'First-aid kit', claimedBy: {'id': 'u-arjun', 'name': 'Arjun Menon'});
    _put('s2', 'shared', 'Tyre inflator', claimedBy: {'id': _me, 'name': 'Me Rider'});
    _put('s3', 'shared', 'Puncture kit');
    _put('s4', 'shared', 'Tool roll', claimedBy: {'id': 'u-kavya', 'name': 'Kavya'});
    _put('s5', 'shared', 'Tow strap');
    _put('e1', 'everyone', 'Riding jacket', checked: true, checkedCount: 3);
    _put('e2', 'everyone', 'Rain liner', checkedCount: 1);
    _put('e3', 'everyone', 'Licence and papers', checked: true, checkedCount: 5);
    _put('e4', 'everyone', 'Water, two litres');
  }

  final bool isHost;
  final int riderCount = 5;
  final List<Map<String, dynamic>> _items = [];
  final List<String> calls = [];
  int _next = 100;

  /// How many of the next loads fail, and how.
  int failLoads = 0;
  Object loadFailure = Exception('offline');

  /// Thrown by the next change, once.
  Object? failNext;

  /// Another rider takes this item just before my claim arrives.
  String? takenFirst;

  /// When set, a change waits for this before answering.
  Completer<void>? hold;

  void _put(String id, String scope, String label,
      {Map<String, dynamic>? claimedBy,
      bool checked = false,
      int checkedCount = 0,
      bool starter = true,
      bool mine = false}) {
    _items.add({
      'id': id,
      'scope': scope,
      'label': label,
      'starter': starter,
      'claimedBy': claimedBy,
      'checked': checked,
      'checkedCount': checkedCount,
      'createdBy': mine ? _me : 'someone',
    });
  }

  Map<String, dynamic> _find(String id) => _items.firstWhere(
      (item) => item['id'] == id,
      orElse: () => throw _refusal(404, 'That is no longer on the list'));

  PackingList get list {
    int order(Map<String, dynamic> item) => item['scope'] == 'shared' ? 0 : 1;
    final sorted = [..._items]..sort((a, b) => order(a) - order(b));
    return PackingList.fromJson({
      'rideId': 'ride-1',
      'riderCount': riderCount,
      'isHost': isHost,
      'maxItems': 60,
      'items': [
        for (final item in sorted)
          {
            ...item,
            'claimedByMe': (item['claimedBy'] as Map?)?['id'] == _me,
            'canRemove':
                isHost || (item['starter'] != true && item['createdBy'] == _me),
          },
      ],
    });
  }

  Future<PackingList> _answer(String call, void Function() change) async {
    calls.add(call);
    await hold?.future;
    final failure = failNext;
    if (failure != null) {
      failNext = null;
      throw failure;
    }
    change();
    return list;
  }

  PackingSource get source => PackingSource(
        load: () async {
          calls.add('load');
          if (failLoads > 0) {
            failLoads--;
            throw loadFailure;
          }
          return list;
        },
        add: (label, scope) => _answer('add $label ${scope.wire}', () {
          if (_items.any((item) =>
              item['scope'] == scope.wire &&
              '${item['label']}'.toLowerCase() == label.toLowerCase())) {
            throw _refusal(409, 'That is already on the list');
          }
          _put('n${_next++}', scope.wire, label, starter: false, mine: true);
        }),
        remove: (id) => _answer('remove $id', () {
          _find(id);
          _items.removeWhere((item) => item['id'] == id);
        }),
        claim: (id) => _answer('claim $id', () {
          final item = _find(id);
          if (takenFirst == id) {
            takenFirst = null;
            item['claimedBy'] = {'id': 'u-dev', 'name': 'Dev Patel'};
          }
          final by = item['claimedBy'] as Map?;
          if (by != null && by['id'] != _me) {
            throw _refusal(409, 'Another rider is already bringing this');
          }
          item['claimedBy'] = {'id': _me, 'name': 'Me Rider'};
        }),
        release: (id) => _answer('release $id', () {
          _find(id)['claimedBy'] = null;
        }),
        check: (id, checked) => _answer('check $id $checked', () {
          final item = _find(id);
          if (item['checked'] != checked) {
            item['checkedCount'] = (item['checkedCount'] as int) + (checked ? 1 : -1);
          }
          item['checked'] = checked;
        }),
      );
}

/// Answers the packing routes over HTTP, each answer inside `{success, data}`.
class _Server implements HttpClientAdapter {
  final List<String> calls = [];
  final List<Object?> bodies = [];
  Map<String, dynamic> list = {
    'rideId': 'ride-1',
    'riderCount': 3,
    'isHost': true,
    'maxItems': 60,
    'items': [
      {
        'id': 'i1',
        'scope': 'shared',
        'label': 'First-aid kit',
        'starter': true,
        'claimedBy': {'id': 'u1', 'name': 'Arjun Menon', 'profilePicture': null},
        'claimedByMe': false,
        'checked': false,
        'checkedCount': 0,
        'canRemove': true,
        'createdAt': '2026-12-01T00:00:00.000Z',
      },
      {'id': 'i2', 'scope': 'from_a_newer_server', 'label': 'Mystery'},
      {
        'id': 'i3',
        'scope': 'everyone',
        'label': 'Helmet',
        'starter': true,
        'claimedBy': null,
        'claimedByMe': false,
        'checked': true,
        'checkedCount': 2,
        'canRemove': true,
        'createdAt': '2026-12-01T00:00:00.000Z',
      },
    ],
  };

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    calls.add('${options.method} ${options.uri.path}');
    bodies.add(options.data);
    return ResponseBody.fromString(
        jsonEncode({'success': true, 'data': list, 'timestamp': 'now'}), 200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the list itself', () {
    test('counts what is taken and what I have ticked', () {
      final list = _FakePacking().list;
      expect(list.shared, hasLength(5));
      expect(list.everyone, hasLength(4));
      expect(list.sharedTaken, 3);
      expect(list.myTicks, 2);
      expect(list.sharedLine, '3 of 5 taken');
      expect(list.mineLine, 'You: 2 of 4');
      expect(list.summary, '3 of 5 taken · You: 2 of 4');
      expect(list.isFull, isFalse);
      // A rider cannot remove what the ride started with.
      expect(list.canRemoveAny, isFalse);
      expect(_FakePacking(isHost: true).list.canRemoveAny, isTrue);
    });

    test('an emptied list, or half of one, still reads sensibly', () {
      expect(const PackingList().summary, 'Nothing on the list yet');
      final onlyMine = PackingList.fromJson({
        'items': [
          {'id': 'a', 'scope': 'everyone', 'label': 'Helmet', 'checked': true},
        ],
      });
      expect(onlyMine.summary, 'You: 1 of 1');
      expect(onlyMine.sharedLine, isNull);
    });

    test('skips rows it cannot read and refuses an answer that is no list', () {
      final list = PackingList.fromJson({
        'rideId': 'r',
        'riderCount': '4',
        'items': [
          {'id': 'a', 'scope': 'shared', 'label': ' Tow strap '},
          {'id': 'b', 'scope': 'somewhere', 'label': 'x'},
          {'id': '', 'scope': 'shared', 'label': 'x'},
          {'id': 'c', 'scope': 'shared', 'label': '  '},
          'nonsense',
        ],
      });
      expect(list.items.single.label, 'Tow strap');
      expect(list.riderCount, 0);
      expect(list.maxItems, 60);
      expect(() => PackingList.fromJson([1, 2]), throwsFormatException);
    });

    test('a chip shows a first name, and a typed name is tidied', () {
      expect(const PackingClaimer(id: 'u', name: 'Arjun Menon').firstName, 'Arjun');
      expect(const PackingClaimer(id: 'u', name: '  ').firstName, 'A rider');
      expect(tidyPackingLabel('  tyre    inflator '), 'tyre inflator');
    });
  });

  group('the calls', () {
    late _Server server;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      ApiService.wakeRetryPause = Duration.zero;
      server = _Server();
      ApiService.debugAdapter = server;
    });

    tearDown(() {
      ApiService.debugAdapter = null;
      ApiService.wakeRetryPause = const Duration(seconds: 2);
    });

    test('every route answers the whole list', () async {
      final api = ApiService();
      final list = await api.ridePacking('ride-1');
      expect(list.isHost, isTrue);
      expect(list.riderCount, 3);
      // The row from a newer server is skipped, not a crash.
      expect([for (final item in list.items) item.id], ['i1', 'i3']);
      expect(list.items.first.claimedBy?.firstName, 'Arjun');

      await api.addPackingItem('ride-1', 'Tow strap', PackingScope.shared);
      await api.removePackingItem('ride-1', 'i1');
      await api.claimPackingItem('ride-1', 'i1');
      await api.releasePackingItem('ride-1', 'i1');
      await api.checkPackingItem('ride-1', 'i3', false);

      expect(server.calls, [
        'GET /rides/ride-1/packing',
        'POST /rides/ride-1/packing',
        'DELETE /rides/ride-1/packing/i1',
        'POST /rides/ride-1/packing/i1/claim',
        'DELETE /rides/ride-1/packing/i1/claim',
        'PUT /rides/ride-1/packing/i3/check',
      ]);
      expect(server.bodies[1], {'label': 'Tow strap', 'scope': 'shared'});
      expect(server.bodies[5], {'checked': false});
      expect((server.bodies[5] as Map)['checked'], isA<bool>());
    });
  });

  group('Packing list screen', () {
    Future<void> show(WidgetTester tester, _FakePacking fake,
        {ThemeData? theme,
        Size size = const Size(390, 844),
        double text = 1,
        PackingList? initial}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: theme ?? AppTheme.light,
        builder: (context, child) => MediaQuery(
          // Reduced motion: the pull-to-refresh loader holds still.
          data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(text), disableAnimations: true),
          child: child!,
        ),
        home: PackingListScreen(
          key: UniqueKey(),
          rideId: 'ride-1',
          rideName: 'Winter desert run',
          source: fake.source,
          initial: initial,
        ),
      ));
      await tester.pumpAndSettle();
    }

    for (final (name, theme) in [('light', AppTheme.light), ('dark', AppTheme.dark)]) {
      testWidgets('shows both parts of the list with their counts ($name)',
          (tester) async {
        await show(tester, _FakePacking(), theme: theme);
        expect(find.text('Packing list'), findsOneWidget);
        expect(find.text('Winter desert run · 5 riders'), findsOneWidget);
        expect(find.text(PackingListScreen.groupTitle), findsOneWidget);
        expect(find.text('3 of 5 taken'), findsOneWidget);
        expect(find.text(PackingListScreen.everyoneTitle), findsOneWidget);
        expect(find.text('You: 2 of 4'), findsOneWidget);
        // Who is bringing what: a first name, "You" for mine, a button for
        // what is still free.
        expect(find.text('Arjun'), findsOneWidget);
        expect(find.text('Kavya'), findsOneWidget);
        expect(find.text('You'), findsOneWidget);
        expect(find.text("I'll bring it"), findsNWidgets(2));
        expect(find.text('Add something'), findsOneWidget);
        // A rider cannot remove the ride's starter things: no Edit.
        expect(find.byKey(const Key('packing-edit')), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets("I'll bring it puts my name on it, from the server's list",
        (tester) async {
      final fake = _FakePacking();
      await show(tester, fake);
      await tester.tap(find.byKey(const Key('packing-claim-s3')));
      await tester.pumpAndSettle();

      expect(fake.calls, ['load', 'claim s3']);
      expect(find.byKey(const Key('packing-mine-s3')), findsOneWidget);
      expect(find.byKey(const Key('packing-claim-s3')), findsNothing);
      expect(find.text('4 of 5 taken'), findsOneWidget);
    });

    testWidgets('tapping my own chip gives the thing back', (tester) async {
      final fake = _FakePacking();
      await show(tester, fake);
      await tester.tap(find.byKey(const Key('packing-mine-s2')));
      await tester.pumpAndSettle();

      expect(fake.calls.last, 'release s2');
      expect(find.byKey(const Key('packing-mine-s2')), findsNothing);
      expect(find.byKey(const Key('packing-claim-s2')), findsOneWidget);
      expect(find.text('2 of 5 taken'), findsOneWidget);
    });

    testWidgets("another rider's chip does nothing when tapped", (tester) async {
      final fake = _FakePacking();
      await show(tester, fake);
      await tester.tap(find.text('Arjun'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['load']);
    });

    testWidgets('someone took it first: it says so and shows who', (tester) async {
      final fake = _FakePacking()..takenFirst = 's5';
      await show(tester, fake);
      await tester.tap(find.byKey(const Key('packing-claim-s5')));
      await tester.pumpAndSettle();

      expect(find.text(PackingListScreen.justTaken), findsOneWidget);
      expect(find.textContaining('Another rider'), findsNothing);
      // Refreshed: the other rider's name is on it now.
      expect(fake.calls, ['load', 'claim s5', 'load']);
      expect(find.text('Dev'), findsOneWidget);
      expect(find.byKey(const Key('packing-claim-s5')), findsNothing);
      expect(find.text('4 of 5 taken'), findsOneWidget);
    });

    testWidgets('a tick shows at once and is kept by the server', (tester) async {
      final fake = _FakePacking()..hold = Completer<void>();
      await show(tester, fake);
      await tester.tap(find.byKey(const Key('packing-tick-e2')));
      await tester.pump();
      // Before the server has answered.
      expect(find.text('You: 3 of 4'), findsOneWidget);
      expect(find.text('2 of 5'), findsOneWidget);
      // A second tap while it is on its way is not sent twice.
      await tester.tap(find.byKey(const Key('packing-tick-e2')));
      await tester.pump();
      expect(fake.calls, ['load', 'check e2 true']);

      fake.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.text('You: 3 of 4'), findsOneWidget);
      expect(fake.list.myTicks, 3);

      fake.hold = null;
      await tester.tap(find.byKey(const Key('packing-tick-e1')));
      await tester.pumpAndSettle();
      expect(fake.calls.last, 'check e1 false');
      expect(find.text('You: 2 of 4'), findsOneWidget);
    });

    testWidgets('a tick that fails goes back, with a plain message', (tester) async {
      final fake = _FakePacking()..failNext = Exception('offline');
      await show(tester, fake);
      await tester.tap(find.byKey(const Key('packing-tick-e4')));
      await tester.pumpAndSettle();

      expect(find.text(PackingListScreen.changeFailed), findsOneWidget);
      expect(find.textContaining('Exception'), findsNothing);
      expect(find.text('You: 2 of 4'), findsOneWidget);
    });

    testWidgets('a thing removed by someone else: says so and refreshes',
        (tester) async {
      final fake = _FakePacking();
      await show(tester, fake);
      fake._items.removeWhere((item) => item['id'] == 's3');
      await tester.tap(find.byKey(const Key('packing-claim-s3')));
      await tester.pumpAndSettle();

      expect(find.text(PackingListScreen.gone), findsOneWidget);
      expect(find.text('Puncture kit'), findsNothing);
      expect(find.text('3 of 4 taken'), findsOneWidget);
    });

    testWidgets('Add something: a name and which part it goes in', (tester) async {
      final fake = _FakePacking();
      await show(tester, fake);
      await tester.ensureVisible(find.byKey(const Key('packing-add')));
      await tester.tap(find.byKey(const Key('packing-add')));
      await tester.pumpAndSettle();
      expect(find.text('One rider brings it'), findsOneWidget);
      expect(find.text('Each rider ticks their own'), findsOneWidget);

      // Nothing typed: it asks for a name and sends nothing.
      await tester.tap(find.byKey(const Key('packing-add-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Give it a name first.'), findsOneWidget);
      expect(fake.calls, ['load']);

      await tester.enterText(find.byKey(const Key('packing-label')), '  Ear   plugs ');
      await tester.tap(find.byKey(const Key('packing-scope-everyone')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('packing-add-confirm')));
      await tester.pumpAndSettle();

      expect(fake.calls.last, 'add Ear plugs everyone');
      expect(find.text('Add to the list'), findsNothing);
      expect(find.text('Ear plugs'), findsOneWidget);
      expect(find.text('You: 2 of 5'), findsOneWidget);
      // What I added, I can remove.
      expect(find.byKey(const Key('packing-edit')), findsOneWidget);
    });

    testWidgets("Add something: the same thing twice stays in the sheet with the server's reason",
        (tester) async {
      final fake = _FakePacking();
      await show(tester, fake);
      await tester.ensureVisible(find.byKey(const Key('packing-add')));
      await tester.tap(find.byKey(const Key('packing-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('packing-label')), 'tow strap');
      await tester.tap(find.byKey(const Key('packing-add-confirm')));
      await tester.pumpAndSettle();

      expect(find.text('That is already on the list'), findsOneWidget);
      expect(find.text('Add to the list'), findsOneWidget);
    });

    testWidgets('removing asks first, and only where the server allows it',
        (tester) async {
      final fake = _FakePacking();
      fake._put('n1', 'shared', 'Chain lube', starter: false, mine: true);
      await show(tester, fake);
      // Remove buttons stay away until Edit.
      expect(find.byTooltip('Remove Chain lube'), findsNothing);
      await tester.tap(find.byKey(const Key('packing-edit')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove Chain lube'), findsOneWidget);
      expect(find.byTooltip('Remove First-aid kit'), findsNothing);

      await tester.tap(find.byTooltip('Remove Chain lube'));
      await tester.pumpAndSettle();
      expect(find.text('Remove "Chain lube"?'), findsOneWidget);
      await tester.tap(find.text('Keep it'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['load']);
      expect(find.text('Chain lube'), findsOneWidget);

      await tester.tap(find.byTooltip('Remove Chain lube'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(fake.calls.last, 'remove n1');
      expect(find.text('Chain lube'), findsNothing);
      // Nothing left that I may remove: Edit goes with it.
      expect(find.byKey(const Key('packing-edit')), findsNothing);
    });

    testWidgets('the host can remove anything', (tester) async {
      final fake = _FakePacking(isHost: true);
      await show(tester, fake);
      await tester.tap(find.byKey(const Key('packing-edit')));
      await tester.pumpAndSettle();
      expect(find.text('Done'), findsOneWidget);
      expect(find.byTooltip('Remove First-aid kit'), findsOneWidget);
      expect(find.byTooltip('Remove Riding jacket'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('pull to refresh reads the list again', (tester) async {
      final fake = _FakePacking();
      await show(tester, fake);
      fake._find('s5')['claimedBy'] = {'id': 'u-dev', 'name': 'Dev Patel'};
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(fake.calls, ['load', 'load']);
      expect(find.text('Dev'), findsOneWidget);
      expect(find.text('4 of 5 taken'), findsOneWidget);
    });

    testWidgets('a list that will not load offers another try', (tester) async {
      final fake = _FakePacking()..failLoads = 1;
      await show(tester, fake);
      expect(find.text(PackingListScreen.loadFailed), findsOneWidget);
      expect(find.text('Add something'), findsNothing);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('First-aid kit'), findsOneWidget);
    });

    testWidgets('shows a placeholder while the list loads', (tester) async {
      final gate = Completer<PackingList>();
      final fake = _FakePacking();
      final real = fake.source;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: PackingListScreen(
          rideId: 'ride-1',
          source: PackingSource(
            load: () => gate.future,
            add: real.add,
            remove: real.remove,
            claim: real.claim,
            release: real.release,
            check: real.check,
          ),
        ),
      ));
      await tester.pump();
      expect(find.bySemanticsLabel('Loading the packing list'), findsOneWidget);
      expect(find.text(PackingListScreen.groupTitle), findsNothing);
      gate.complete(fake.list);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(PackingListScreen.groupTitle), findsOneWidget);
    });

    testWidgets('a list the host emptied says so and can be added to',
        (tester) async {
      final fake = _FakePacking(starter: false, isHost: true);
      await show(tester, fake);
      expect(find.text(PackingListScreen.emptyTitle), findsOneWidget);
      expect(find.text(PackingListScreen.emptyLine), findsOneWidget);
      expect(find.text(PackingListScreen.groupTitle), findsNothing);
      expect(find.text('Add something'), findsOneWidget);
    });

    testWidgets("a list handed over by the ride's page shows at once and stays if the refresh fails",
        (tester) async {
      final fake = _FakePacking();
      final known = fake.list;
      fake.failLoads = 1;
      await show(tester, fake, initial: known);
      expect(find.text('First-aid kit'), findsOneWidget);
      expect(find.text(PackingListScreen.loadFailed), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('a full list stops offering Add', (tester) async {
      final fake = _FakePacking(starter: false);
      for (var i = 0; i < 60; i++) {
        fake._put('x$i', 'everyone', 'Thing $i');
      }
      await show(tester, fake);
      await tester.drag(find.byType(ListView), const Offset(0, -6000));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('packing-add')), findsNothing);
      expect(find.textContaining('The list is full at 60 things'), findsOneWidget);
    });

    for (final (name, theme) in [('light', AppTheme.light), ('dark', AppTheme.dark)]) {
      testWidgets('fits a small phone at large text without overflow ($name)',
          (tester) async {
        final fake = _FakePacking(isHost: true);
        fake._put('long', 'shared',
            'A spare clutch cable and the long tyre levers from the garage');
        fake._find('long')['claimedBy'] = {
          'id': 'u-x',
          'name': 'Venkataraghavan Subramanian'
        };
        fake._put('long2', 'everyone',
            'Thermal inner layers for the nights above three thousand metres',
            checkedCount: 4);
        await show(tester, fake,
            theme: theme, size: const Size(320, 568), text: 1.3);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('packing-edit')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (var i = 0; i < 6; i++) {
          await tester.drag(find.byType(ListView), const Offset(0, -400));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        await tester.tap(find.byKey(const Key('packing-add')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group("the ride page's entry", () {
    Future<void> show(WidgetTester tester, PackingSource source,
        {ThemeData? theme, Size size = const Size(390, 844), double text = 1}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: theme ?? AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(text), disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: ListView(children: [
            PackingEntry(
                rideId: 'ride-1', rideName: 'Winter desert run', source: source),
          ]),
        ),
      ));
      await tester.pumpAndSettle();
    }

    for (final (name, theme) in [('light', AppTheme.light), ('dark', AppTheme.dark)]) {
      testWidgets('says how the list stands in one line ($name)', (tester) async {
        await show(tester, _FakePacking().source, theme: theme);
        expect(find.text('Packing list'), findsOneWidget);
        expect(find.text('3 of 5 taken · You: 2 of 4'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('opens the list, and reads the line again on the way back',
        (tester) async {
      final fake = _FakePacking();
      await show(tester, fake.source);
      await tester.tap(find.byKey(const ValueKey('packing-entry')));
      await tester.pumpAndSettle();
      expect(find.byType(PackingListScreen), findsOneWidget);
      expect(find.text('Winter desert run · 5 riders'), findsOneWidget);

      await tester.tap(find.byKey(const Key('packing-claim-s3')));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(PackingListScreen), findsNothing);
      expect(find.text('4 of 5 taken · You: 2 of 4'), findsOneWidget);
    });

    testWidgets('stays hidden for someone the server turns away', (tester) async {
      final fake = _FakePacking()
        ..failLoads = 1
        ..loadFailure = _refusal(403, 'You are not a member of this ride');
      await show(tester, fake.source);
      expect(find.text('Packing list'), findsNothing);
      expect(find.byKey(const ValueKey('packing-entry')), findsNothing);
    });

    testWidgets('with no connection it still shows, with a plain line',
        (tester) async {
      final fake = _FakePacking()..failLoads = 1;
      await show(tester, fake.source);
      expect(find.text('Packing list'), findsOneWidget);
      expect(find.text(PackingEntry.plainLine), findsOneWidget);
    });

    testWidgets('fits a small phone at large text without overflow', (tester) async {
      await show(tester, _FakePacking().source,
          theme: AppTheme.dark, size: const Size(320, 568), text: 1.3);
      expect(find.text('Packing list'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
