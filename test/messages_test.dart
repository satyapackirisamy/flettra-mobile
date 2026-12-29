import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/chats_screen.dart';
import 'package:flettra_mobile/src/screens/groups_screen.dart';
import 'package:flettra_mobile/src/screens/messages_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/chat_unread.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/main_dock.dart';
import 'package:flettra_mobile/src/widgets/messages_button.dart';

Map<String, dynamic> _chat(String id, String name, {int unread = 0}) => {
      'buddy': {'id': id, 'name': name},
      'lastMessage': {
        'preview': 'See you at the toll',
        'messageType': 'text',
        'fromMe': false,
        'createdAt': '2026-03-02T10:15:00.000Z',
      },
      'unreadCount': unread,
      'online': false,
    };

/// Answers what the Clubs list and the Messages list ask for, each answer
/// inside `{success, data}` as the server sends it.
class _FakeServer implements HttpClientAdapter {
  _FakeServer(this.conversations);

  final List<Map<String, dynamic>> conversations;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    if (path == '/chat/conversations') return _ok(conversations);
    if (path == '/groups/my-groups') return _ok(const []);
    if (path == '/groups') return _ok(const []);
    if (path == '/notifications') return _ok(const []);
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

  group('the count on the message button', () {
    test('a chat counts once, however many messages wait in it', () {
      expect(
        unreadConversations([
          _chat('a', 'Arjun', unread: 2),
          _chat('b', 'Meera', unread: 1),
          _chat('c', 'Sana'),
        ]),
        2,
      );
    });

    test('nothing unread, an empty list and a strange answer are all zero', () {
      expect(unreadConversations([_chat('a', 'Arjun')]), 0);
      expect(unreadConversations(const []), 0);
      expect(unreadConversations(null), 0);
      expect(unreadConversations({'unreadCount': 4}), 0);
      expect(unreadConversations(['x', 3, null]), 0);
    });

    test('a count sent as text is still read', () {
      expect(
        unreadConversations([
          {'buddy': const {}, 'unreadCount': '3'},
        ]),
        1,
      );
    });

    test('what a screen reader says', () {
      expect(messagesButtonLabel(0), 'Messages');
      expect(messagesButtonLabel(1), 'Messages, 1 unread chat');
      expect(messagesButtonLabel(4), 'Messages, 4 unread chats');
    });
  });

  group('Messages', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      ApiService.wakeRetryPause = Duration.zero;
    });

    tearDown(() {
      ApiService.debugAdapter = null;
      ApiService.wakeRetryPause = const Duration(seconds: 2);
      ChatUnread.instance.stop();
    });

    Future<void> show(WidgetTester tester, Widget home,
        {ThemeData? theme, Size size = const Size(390, 844)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
          MaterialApp(theme: theme ?? AppTheme.light, home: home));
      await tester.pumpAndSettle();
    }

    testWidgets('the button shows how many chats are unread', (tester) async {
      ApiService.debugAdapter = _FakeServer(const []);
      await show(
          tester, const Scaffold(body: Center(child: MessagesButton())));
      expect(find.byTooltip('Messages'), findsOneWidget);
      expect(find.text('3'), findsNothing);

      ChatUnread.instance.count.value = 3;
      await tester.pump();
      expect(find.text('3'), findsOneWidget);
      expect(find.byTooltip('Messages, 3 unread chats'), findsOneWidget);

      ChatUnread.instance.count.value = 12;
      await tester.pump();
      expect(find.text('9+'), findsOneWidget);
    });

    testWidgets('the raised button, as on Rides, is at least 44 across',
        (tester) async {
      ApiService.debugAdapter = _FakeServer(const []);
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await show(
          tester,
          const Scaffold(body: Center(child: MessagesButton(raised: true))),
          theme: theme,
        );
        final size = tester.getSize(find.byType(IconButton));
        expect(size.width, greaterThanOrEqualTo(44));
        expect(size.height, greaterThanOrEqualTo(44));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('tapping it opens Messages with the chats, newest first',
        (tester) async {
      ApiService.debugAdapter = _FakeServer([
        _chat('a', 'Arjun', unread: 2),
        _chat('b', 'Meera'),
      ]);
      await show(
          tester, const Scaffold(body: Center(child: MessagesButton())));
      await tester.tap(find.byType(MessagesButton));
      await tester.pumpAndSettle();

      expect(find.byType(MessagesScreen), findsOneWidget);
      // The page's title, and the first of its two tabs.
      expect(find.text('Messages'), findsNWidgets(2));
      expect(find.text('Groups'), findsOneWidget);
      expect(find.byTooltip('New chat'), findsOneWidget);
      expect(find.byType(ChatsScreen), findsOneWidget);
      expect(find.text('Arjun'), findsOneWidget);
      expect(find.text('Meera'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(MessagesScreen), findsNothing);
    });

    testWidgets('with no chats it offers to message a buddy', (tester) async {
      ApiService.debugAdapter = _FakeServer(const []);
      await show(tester, const MessagesScreen());
      expect(find.text('Start a conversation'), findsOneWidget);
      expect(find.text('Message a buddy'), findsOneWidget);
    });

    testWidgets('Messages fits a 360-wide phone, light and dark',
        (tester) async {
      ApiService.debugAdapter =
          _FakeServer([_chat('a', 'Arjun', unread: 2)]);
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await show(tester, const MessagesScreen(),
            theme: theme, size: const Size(360, 740));
        expect(tester.takeException(), isNull);
        expect(find.text('Messages'), findsNWidgets(2));
        expect(find.text('Groups'), findsOneWidget);
      }
    });
  });

  group('the Clubs tab', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      ApiService.wakeRetryPause = Duration.zero;
    });

    tearDown(() {
      ApiService.debugAdapter = null;
      ApiService.wakeRetryPause = const Duration(seconds: 2);
      ChatUnread.instance.stop();
    });

    test('the bottom bar says Clubs where it said Community', () {
      expect([for (final tab in MainDock.tabs) tab.label],
          ['Rides', 'Feed', 'Clubs', 'You']);
    });

    testWidgets('opens on the clubs list, with messages beside the bell',
        (tester) async {
      ApiService.debugAdapter = _FakeServer(const []);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
          MaterialApp(theme: AppTheme.light, home: const GroupsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Clubs'), findsOneWidget);
      // No Chats tab across the top any more.
      expect(find.byType(TabBar), findsNothing);
      expect(find.text('Chats'), findsNothing);
      final messages = tester.getCenter(find.byType(MessagesButton));
      final bell = tester.getCenter(find.byTooltip('Notifications'));
      expect(messages.dx, lessThan(bell.dx));
      expect((messages.dy - bell.dy).abs(), lessThan(1));
    });
  });
}
