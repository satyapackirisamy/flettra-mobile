import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/group_details_screen.dart';
import 'package:flettra_mobile/src/screens/groups_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/chat_time.dart';
import 'package:flettra_mobile/src/utils/circle_row.dart';
import 'package:flettra_mobile/src/widgets/group_chat_page.dart';
import 'package:flettra_mobile/src/widgets/sliding_segments.dart';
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

/// Answers what the Clubs list and a club's chat ask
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
    if (path.startsWith('/timeline/group/')) return _ok({'posts': const [], 'page': 1});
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
      expect(find.text('Your clubs'), findsOneWidget);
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

    testWidgets('a tap opens the club on Posts, with the unread count on Chat',
        (tester) async {
      final server = _FakeServer([
        _circle('c1', 'Nilgiri Riders', unread: 3, last: _message()),
      ]);
      await show(tester, server, circles());

      await tester.tap(find.text('Nilgiri Riders'));
      await tester.pumpAndSettle();

      // The club's page, on Posts, and not its chat.
      expect(find.byType(GroupChatPage), findsNothing);
      expect(find.byType(GroupDetailsScreen), findsOneWidget);
      final page =
          tester.widget<GroupDetailsScreen>(find.byType(GroupDetailsScreen));
      expect(page.groupId, 'c1');
      expect(page.initialTab, ClubTab.posts);
      expect(page.chatBelow, isFalse);
      expect(find.text('Open club · 2 members'), findsOneWidget);
      expect(server.calls, contains('GET /timeline/group/c1'));
      // Nothing is read until the chat is looked at.
      expect(server.calls, isNot(contains('POST /groups/c1/chat/read')));

      // The Chat tab says what is waiting there.
      final chatTab = find.byKey(SlidingSegments.segmentKey(ClubTab.chat));
      final count = find.descendant(
          of: find.byType(SlidingSegments<ClubTab>), matching: find.text('3'));
      expect(count, findsOneWidget);
      expect(find.bySemanticsLabel('Chat, 3 unread'), findsOneWidget);

      // Opening it reads the chat, here on the page, and the count goes.
      await tester.tap(chatTab);
      await tester.pumpAndSettle();
      expect(find.byType(GroupChatPage), findsNothing);
      expect(server.calls, contains('POST /groups/c1/chat/read'));
      expect(count, findsNothing);
      expect(find.bySemanticsLabel('Chat, 3 unread'), findsNothing);

      // Back on the list the count is gone too.
      server.myGroups = [
        _circle('c1', 'Nilgiri Riders', last: _message()),
      ];
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(GroupDetailsScreen), findsNothing);
      expect(find.byType(UnreadBadge), findsNothing);
    });

    testWidgets('a club with nothing unread shows no count on Chat',
        (tester) async {
      final server = _FakeServer([
        _circle('c1', 'Nilgiri Riders', last: _message()),
      ]);
      await show(tester, server, circles());

      await tester.tap(find.text('Nilgiri Riders'));
      await tester.pumpAndSettle();
      expect(find.byType(GroupDetailsScreen), findsOneWidget);
      expect(find.bySemanticsLabel('Chat'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('unread')), findsNothing);
    });

    testWidgets('a chat opened by a push leads to the club; Chat comes back',
        (tester) async {
      final server = _FakeServer(const []);
      ApiService.debugAdapter = server;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
                context,
                GroupChatPage.route('c1',
                    name: 'Nilgiri Riders', circleBelow: false)),
            child: const Text('open chat'),
          ),
        ),
      ));
      await tester.tap(find.text('open chat'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Nilgiri Riders'), findsOneWidget);
      await tester.tap(find.byTooltip('Club info'));
      await tester.pumpAndSettle();

      // The club's page, on its Posts tab.
      expect(find.byType(GroupDetailsScreen), findsOneWidget);
      expect(find.text('Open club · 2 members'), findsOneWidget);
      await tester.tap(find.byKey(SlidingSegments.segmentKey(ClubTab.chat)));
      await tester.pumpAndSettle();

      // Back on the same chat, not a second one stacked on the club.
      expect(find.byType(GroupChatPage), findsOneWidget);
      expect(find.byType(GroupDetailsScreen), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(GroupChatPage), findsNothing);
      expect(find.text('open chat'), findsOneWidget);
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
      expect(find.widgetWithText(AppBar, 'Club chat'), findsOneWidget);
      expect(server.calls, contains('POST /groups/c1/chat/read'));

      await tester.tap(find.byTooltip('Club info'));
      await tester.pumpAndSettle();
      expect(find.byType(GroupChatPage), findsNothing);
      expect(find.text('circle page'), findsOneWidget);
    });
  });
}
