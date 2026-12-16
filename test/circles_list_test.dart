import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/community_screen.dart';
import 'package:flettra_mobile/src/screens/groups_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/chat_time.dart';
import 'package:flettra_mobile/src/utils/circle_row.dart';
import 'package:flettra_mobile/src/widgets/group_chat_page.dart';
import 'package:flettra_mobile/src/widgets/unread_badge.dart';

const _sentAt = '2026-03-02T10:15:00.000Z';

Map<String, dynamic> _circle(
  String id,
  String name, {
  int unread = 0,
  Map<String, dynamic>? last,
  bool hasActivity = true,
  String description = 'Sunday ghats',
}) =>
    {
      'id': id,
      'name': name,
      'description': description,
      'isPrivate': false,
      'members': [
        {'id': 'm1'},
        {'id': 'm2'},
      ],
      if (hasActivity) ...{
        'memberCount': 2,
        'unreadCount': unread,
        'lastMessage': last,
        'lastActivityAt': last?['createdAt'] ?? _sentAt,
      },
    };

Map<String, dynamic> _message({
  String preview = 'See you at the toll',
  String messageType = 'text',
  String senderName = 'Priya',
  bool fromMe = false,
}) =>
    {
      'id': 'msg-1',
      'preview': preview,
      'messageType': messageType,
      'senderId': fromMe ? 'me' : 'u-priya',
      'senderName': senderName,
      'fromMe': fromMe,
      'createdAt': _sentAt,
    };

/// Answers what the Community page, the Circles list and a circle's chat ask
/// for, each answer inside `{success, data}` as the server sends it.
class _FakeServer implements HttpClientAdapter {
  _FakeServer(this.myGroups);

  List<Map<String, dynamic>> myGroups;
  final List<String> calls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    calls.add('${options.method} $path');
    if (path == '/groups/my-groups') return _ok(myGroups);
    if (path == '/groups') return _ok(const []);
    if (path == '/notifications') return _ok(const []);
    if (path == '/chat/conversations') return _ok(const []);
    if (path == '/users/profile') return _ok({'id': 'me', 'name': 'Me'});
    if (path.startsWith('/chat/group/')) return _ok(const []);
    if (path == '/groups/c1') {
      return _ok({
        'id': 'c1',
        'name': 'Nilgiri Riders',
        'description': '',
        'isPrivate': false,
        'members': [
          {'id': 'me', 'name': 'Me'},
          {'id': 'u-priya', 'name': 'Priya'},
        ],
        'admin': {'id': 'u-priya', 'name': 'Priya'},
        'pendingRequests': const [],
      });
    }
    if (options.method == 'POST' && path.endsWith('/chat/read')) {
      return _ok({'unreadCount': 0});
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CircleRow', () {
    test('another rider wrote last: their name, the words and the time', () {
      final row = CircleRow.fromMap(
          _circle('c1', 'Nilgiri Riders', unread: 3, last: _message()));
      expect(row.name, 'Nilgiri Riders');
      expect(row.initial, 'N');
      expect(row.preview, 'Priya: See you at the toll');
      expect(row.muted, isFalse);
      expect(row.sentAt, DateTime.parse(_sentAt));
      expect(row.unread, 3);
      expect(row.hasUnread, isTrue);
    });

    test('my own message reads "You:"', () {
      final row = CircleRow.fromMap(
          _circle('c1', 'Nilgiri Riders', last: _message(fromMe: true)));
      expect(row.preview, 'You: See you at the toll');
      expect(row.hasUnread, isFalse);
    });

    test('a photo with no caption reads "Photo", entities are decoded', () {
      expect(
        CircleRow.fromMap(_circle('c1', 'N',
                last: _message(preview: '', messageType: 'image')))
            .preview,
        'Priya: Photo',
      );
      expect(
        CircleRow.fromMap(
                _circle('c1', 'N', last: _message(preview: 'Tea &amp; vada')))
            .preview,
        'Priya: Tea & vada',
      );
    });

    test('no messages yet only when the server says so', () {
      final row = CircleRow.fromMap(_circle('c1', 'Quiet Circle'));
      expect(row.preview, 'No messages yet');
      expect(row.muted, isTrue);
      expect(row.sentAt, isNull);
    });

    test('an old server without the new keys keeps the description', () {
      final row = CircleRow.fromMap(
          _circle('c1', 'Old Circle', hasActivity: false)..['unreadCount'] = 4);
      expect(row.preview, 'Sunday ghats');
      expect(row.muted, isFalse);
      expect(row.sentAt, isNull);
      expect(row.unread, 0);
      expect(
        CircleRow.fromMap(
                _circle('c1', 'Old', hasActivity: false, description: ''))
            .preview,
        '2 members',
      );
    });

    test('the tab total adds every circle, and an old server gives 0', () {
      expect(
        circlesUnreadTotal([
          _circle('a', 'A', unread: 2, last: _message()),
          _circle('b', 'B', unread: 5, last: _message()),
          _circle('c', 'C'),
          _circle('d', 'D', hasActivity: false),
        ]),
        7,
      );
      expect(circlesUnreadTotal(const []), 0);
    });
  });

  group('Circles list', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      ApiService.wakeRetryPause = Duration.zero;
    });

    tearDown(() {
      ApiService.debugAdapter = null;
      ApiService.wakeRetryPause = const Duration(seconds: 2);
    });

    Future<void> show(WidgetTester tester, _FakeServer server, Widget home) async {
      ApiService.debugAdapter = server;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: home));
      await tester.pumpAndSettle();
    }

    Widget circles() =>
        const Scaffold(body: GroupsScreen(embedded: true));

    testWidgets('rows: unread, read, no messages, old server', (tester) async {
      final server = _FakeServer([
        _circle('c1', 'Nilgiri Riders', unread: 3, last: _message()),
        _circle('c2', 'Coast Crew', last: _message(fromMe: true, preview: 'Done')),
        _circle('c3', 'Quiet Circle'),
        _circle('c4', 'Old Circle', hasActivity: false),
      ]);
      await show(tester, server, circles());

      final when = chatListTime(DateTime.parse(_sentAt));
      expect(find.text('Your circles'), findsOneWidget);
      expect(find.text('Nilgiri Riders'), findsOneWidget);
      expect(find.text('Priya: See you at the toll'), findsOneWidget);
      expect(find.text('You: Done'), findsOneWidget);
      expect(find.text('No messages yet'), findsOneWidget);
      expect(find.text('Sunday ghats'), findsOneWidget);
      // A time on the two rows with a message, a count only where unread.
      expect(find.text(when), findsNWidgets(2));
      expect(find.byType(UnreadBadge), findsOneWidget);
      expect(find.widgetWithText(UnreadBadge, '3'), findsOneWidget);

      // Unread is bold; read is not.
      final unreadName = tester.widget<Text>(find.text('Nilgiri Riders'));
      final readName = tester.widget<Text>(find.text('Coast Crew'));
      expect(unreadName.style?.fontWeight, FontWeight.w800);
      expect(readName.style?.fontWeight, FontWeight.w600);

      // Server order is kept.
      final y1 = tester.getTopLeft(find.text('Nilgiri Riders')).dy;
      final y2 = tester.getTopLeft(find.text('Coast Crew')).dy;
      final y4 = tester.getTopLeft(find.text('Old Circle')).dy;
      expect(y1 < y2 && y2 < y4, isTrue);
    });

    testWidgets('a tap opens the chat titled with the circle and reads it',
        (tester) async {
      final server = _FakeServer([
        _circle('c1', 'Nilgiri Riders', unread: 3, last: _message()),
      ]);
      await show(tester, server, circles());

      await tester.tap(find.text('Nilgiri Riders'));
      await tester.pumpAndSettle();

      expect(find.byType(GroupChatPage), findsOneWidget);
      final page = tester.widget<GroupChatPage>(find.byType(GroupChatPage));
      expect(page.groupId, 'c1');
      expect(page.name, 'Nilgiri Riders');
      expect(page.circleBelow, isFalse);
      expect(find.widgetWithText(AppBar, 'Nilgiri Riders'), findsOneWidget);
      expect(find.byTooltip('Circle info'), findsOneWidget);
      expect(server.calls, contains('POST /groups/c1/chat/read'));

      // Back on the list the count is gone at once.
      server.myGroups = [
        _circle('c1', 'Nilgiri Riders', last: _message()),
      ];
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(GroupChatPage), findsNothing);
      expect(find.byType(UnreadBadge), findsNothing);
    });

    testWidgets('chat header opens the circle; its chat card comes back',
        (tester) async {
      final server = _FakeServer([
        _circle('c1', 'Nilgiri Riders', last: _message()),
      ]);
      await show(tester, server, circles());

      await tester.tap(find.text('Nilgiri Riders'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Circle info'));
      await tester.pumpAndSettle();

      expect(find.text('Members (2)'), findsOneWidget);
      await tester.tap(find.text('Group Chat'));
      await tester.pumpAndSettle();

      // Back on the same chat, not a second one stacked on the circle.
      expect(find.byType(GroupChatPage), findsOneWidget);
      expect(find.text('Members (2)'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(GroupChatPage), findsNothing);
      expect(find.text('Your circles'), findsOneWidget);
    });

    testWidgets('on top of the circle page the header goes back to it',
        (tester) async {
      final server = _FakeServer(const []);
      ApiService.debugAdapter = server;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                Navigator.push(context, GroupChatPage.route('c1')),
            child: const Text('circle page'),
          ),
        ),
      ));
      await tester.tap(find.text('circle page'));
      await tester.pumpAndSettle();
      // The push path does not know the name.
      expect(find.widgetWithText(AppBar, 'Group Chat'), findsOneWidget);
      expect(server.calls, contains('POST /groups/c1/chat/read'));

      await tester.tap(find.byTooltip('Circle info'));
      await tester.pumpAndSettle();
      expect(find.byType(GroupChatPage), findsNothing);
      expect(find.text('circle page'), findsOneWidget);
    });

    testWidgets('the Circles tab shows the total unread', (tester) async {
      final server = _FakeServer([
        _circle('c1', 'Nilgiri Riders', unread: 3, last: _message()),
        _circle('c2', 'Coast Crew', unread: 4, last: _message()),
      ]);
      await show(tester, server, const CommunityScreen());

      final circlesTab = find.ancestor(
          of: find.text('Circles'), matching: find.byType(Tab));
      expect(
        find.descendant(of: circlesTab, matching: find.text('7')),
        findsOneWidget,
      );
    });

    testWidgets('no badge on the tab when nothing is unread', (tester) async {
      final server = _FakeServer([
        _circle('c1', 'Nilgiri Riders', last: _message()),
      ]);
      await show(tester, server, const CommunityScreen());

      final circlesTab = find.ancestor(
          of: find.text('Circles'), matching: find.byType(Tab));
      expect(
        find.descendant(of: circlesTab, matching: find.byType(UnreadBadge)),
        findsNothing,
      );
    });
  });
}
