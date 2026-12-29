import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/chat_group_info_screen.dart';
import 'package:flettra_mobile/src/screens/chat_groups_screen.dart';
import 'package:flettra_mobile/src/screens/group_details_screen.dart';
import 'package:flettra_mobile/src/screens/groups_screen.dart';
import 'package:flettra_mobile/src/screens/messages_screen.dart';
import 'package:flettra_mobile/src/screens/new_group_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/chat_unread.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/chat_group.dart';
import 'package:flettra_mobile/src/utils/notification_target.dart';
import 'package:flettra_mobile/src/widgets/group_chat_page.dart';
import 'package:flettra_mobile/src/widgets/sliding_segments.dart';
import 'package:flettra_mobile/src/widgets/unread_badge.dart';

Map<String, dynamic> _row(String id, String name,
        {String? kind, int unread = 0, String sender = 'Meera'}) =>
    {
      'id': id,
      'name': name,
      if (kind != null) 'kind': kind,
      'memberCount': 4,
      'unreadCount': unread,
      'lastMessage': {
        'preview': "Idli at Murugan's?",
        'messageType': 'text',
        'senderName': sender,
        'fromMe': false,
        'createdAt': '2026-12-20T04:10:00.000Z',
      },
    };

/// The signed-in rider is `me`. They are in one club ("Nilgiri Riders") and
/// two groups: "Sunday breakfast gang", which Arjun made, and "Spiti 2027
/// planning", which they made themselves.
class _Server implements HttpClientAdapter {
  List<Map<String, dynamic>> mine = [
    _row('g1', 'Sunday breakfast gang', kind: 'group', unread: 4),
    _row('c1', 'Nilgiri Riders', kind: 'club', unread: 2),
    _row('g2', 'Spiti 2027 planning', kind: 'group'),
  ];
  List<Map<String, dynamic>> conversations = [
    {
      'buddy': {'id': 'arjun', 'name': 'Arjun'},
      'lastMessage': {
        'preview': 'Are you bringing the tool kit?',
        'messageType': 'text',
        'fromMe': false,
        'createdAt': '2026-12-20T03:42:00.000Z',
      },
      'unreadCount': 2,
      'online': false,
    },
  ];
  List<Map<String, dynamic>> buddies = [
    {'id': 'sana', 'name': 'Sana'},
    {'id': 'arjun', 'name': 'Arjun'},
    {'id': 'meera', 'name': 'Meera'},
  ];
  final List<String> calls = [];
  final Map<String, dynamic> bodies = {};

  Map<String, dynamic> group(String id) {
    final makerId = id == 'g2' ? 'me' : 'arjun';
    return {
      'id': id,
      'name': id == 'g2' ? 'Spiti 2027 planning' : 'Sunday breakfast gang',
      'kind': 'group',
      'isPrivate': true,
      'adminId': makerId,
      'ownerId': makerId,
      'members': [
        {'id': 'me', 'name': 'Me'},
        {'id': 'arjun', 'name': 'Arjun'},
        {'id': 'meera', 'name': 'Meera'},
      ],
      'memberCount': 3,
      'pendingRequests': const [],
      'myRole': makerId == 'me' ? 'owner' : 'member',
      'canManage': makerId == 'me',
      'canPost': false,
    };
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    final call = '${options.method} $path';
    calls.add(call);
    if (options.data != null) bodies[call] = options.data;

    if (path == '/users/profile') return _ok({'id': 'me', 'name': 'Me'});
    if (path == '/users/buddies') return _ok(buddies);
    if (path == '/chat/conversations') return _ok(conversations);
    if (path == '/notifications') return _ok(const []);
    if (path == '/groups/my-groups') return _ok(mine);
    if (path == '/groups' && options.method == 'GET') return _ok(const []);
    if (path == '/groups' && options.method == 'POST') {
      return _ok({...group('g1'), 'id': 'g9', 'name': options.data['name']});
    }
    if (path.startsWith('/chat/group/')) return _ok(const []);
    if (options.method == 'POST' && path.endsWith('/chat/read')) {
      return _ok({'unreadCount': 0});
    }
    if (options.method == 'DELETE' && path.contains('/members/')) {
      return _ok({'success': true});
    }
    for (final id in ['g1', 'g2', 'g9']) {
      if (path == '/groups/$id') {
        if (options.method == 'PATCH') {
          return _ok({...group(id), 'name': options.data['name']});
        }
        return _ok(group(id));
      }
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

  group('telling a group from a club', () {
    test('a group says so; a club, or a row from before groups, does not', () {
      expect(isChatGroup({'kind': 'group'}), isTrue);
      expect(isChatGroup({'kind': 'club'}), isFalse);
      expect(isChatGroup({'name': 'Old circle'}), isFalse);
      expect(isChatGroup(null), isFalse);
      expect(isChatGroup('group'), isFalse);
    });

    test('one answer from the server is split into clubs and groups', () {
      final mine = _Server().mine;
      expect([for (final g in clubsOnly(mine)) g['id']], ['c1']);
      expect([for (final g in chatGroupsOnly(mine)) g['id']], ['g1', 'g2']);
      expect(clubsOnly(null), isEmpty);
      expect(chatGroupsOnly('nothing'), isEmpty);
    });

    test('a group counts once, however many messages wait in it', () {
      expect(unreadChatGroups(_Server().mine), 1);
      // The club's unread messages are the club's own business.
      expect(unreadChatGroups([_row('c1', 'Club', kind: 'club', unread: 9)]), 0);
      expect(unreadChatGroups(null), 0);
    });

    test('a name is tidied before it is sent', () {
      expect(tidyGroupName('  Sunday   breakfast gang '), 'Sunday breakfast gang');
      expect(tidyGroupName('   '), '');
    });
  });

  group('what the Messages page says', () {
    test('the pencil starts what the tab lists', () {
      expect(messagesPencilLabel(MessagesTab.messages), 'New chat');
      expect(messagesPencilLabel(MessagesTab.groups), 'New group');
    });

    test('a tab is read out with what waits on it', () {
      expect(messagesTabLabel(MessagesTab.messages, 0), 'Messages');
      expect(messagesTabLabel(MessagesTab.messages, 1), 'Messages, 1 unread chat');
      expect(messagesTabLabel(MessagesTab.messages, 3), 'Messages, 3 unread chats');
      expect(messagesTabLabel(MessagesTab.groups, 1), 'Groups, 1 unread group');
      expect(messagesTabLabel(MessagesTab.groups, 2), 'Groups, 2 unread groups');
    });

    test('being added to a group opens the group, not a club page', () {
      final target = notificationTarget({
        'type': 'system',
        'title': 'You were added to a group',
        'message': 'Arjun added you to Sunday breakfast gang',
        'relatedId': 'g1',
      });
      expect(target, const NotificationTarget(NotificationDestination.chatGroup, 'g1'));
      expect(target!.label, 'Open group');
      // A club's own notification still opens the club.
      expect(
        notificationTarget({
          'type': 'system',
          'title': 'You joined a club',
          'message': 'Arjun added you to Nilgiri Riders',
          'relatedId': 'c1',
        }),
        const NotificationTarget(NotificationDestination.circle, 'c1'),
      );
    });
  });

  group('groups in the app', () {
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

    /// Takes the app down and lets a chat left open finish what it had
    /// queued (it schedules a scroll to the latest message as it closes).
    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    Finder inTab(MessagesTab tab, Finder what) => find.descendant(
        of: find.byKey(MessagesScreen.tabKey(tab)), matching: what);

    testWidgets('Messages has two tabs and opens on the buddy chats',
        (tester) async {
      await show(tester, const MessagesScreen());

      expect(find.byKey(MessagesScreen.tabKey(MessagesTab.messages)), findsOneWidget);
      expect(find.byKey(MessagesScreen.tabKey(MessagesTab.groups)), findsOneWidget);
      expect(find.text('Arjun'), findsOneWidget);
      expect(find.text('Sunday breakfast gang'), findsNothing);
      expect(find.byTooltip('New chat'), findsOneWidget);
      expect(find.byTooltip('New group'), findsNothing);
    });

    testWidgets('the Groups tab lists the groups and never the club',
        (tester) async {
      await show(tester, const MessagesScreen());
      await tester.tap(find.byKey(MessagesScreen.tabKey(MessagesTab.groups)));
      await tester.pumpAndSettle();

      expect(find.byType(ChatGroupsScreen), findsOneWidget);
      expect(find.text('Sunday breakfast gang'), findsOneWidget);
      expect(find.text('Spiti 2027 planning'), findsOneWidget);
      expect(find.text('Nilgiri Riders'), findsNothing);
      expect(find.text("Meera: Idli at Murugan's?"), findsNWidgets(2));
      expect(find.byTooltip('New group'), findsOneWidget);
      expect(find.byTooltip('New chat'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('each tab carries its own count once its list has loaded',
        (tester) async {
      await show(tester, const MessagesScreen());
      await ChatUnread.instance.start();
      await tester.pumpAndSettle();

      Finder count(MessagesTab tab, String n) =>
          inTab(tab, find.descendant(of: find.byType(UnreadBadge), matching: find.text(n)));
      // One buddy chat and one group have something unread.
      expect(count(MessagesTab.messages, '1'), findsOneWidget);
      expect(count(MessagesTab.groups, '1'), findsOneWidget);
      // The message button's number is the two together.
      expect(ChatUnread.instance.count.value, 2);
    });

    testWidgets('a swipe moves between the tabs', (tester) async {
      await show(tester, const MessagesScreen());
      await tester.fling(find.byType(TabBarView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Sunday breakfast gang'), findsOneWidget);
      expect(find.byTooltip('New group'), findsOneWidget);
    });

    testWidgets('the Clubs list leaves the groups out', (tester) async {
      await show(tester, const GroupsScreen());
      expect(find.text('Nilgiri Riders'), findsOneWidget);
      expect(find.text('Sunday breakfast gang'), findsNothing);
      expect(find.text('Spiti 2027 planning'), findsNothing);
    });

    testWidgets('a group row opens its chat, with group info and no club page',
        (tester) async {
      await show(tester, const MessagesScreen(initialTab: MessagesTab.groups));
      await tester.tap(find.text('Sunday breakfast gang'));
      await tester.pumpAndSettle();

      expect(find.byType(GroupChatPage), findsOneWidget);
      expect(find.byTooltip('Group info'), findsOneWidget);
      expect(find.byTooltip('Club info'), findsNothing);
      expect(server.calls, contains('POST /groups/g1/chat/read'));

      await tester.tap(find.byTooltip('Group info'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatGroupInfoScreen), findsOneWidget);
      expect(find.byType(GroupDetailsScreen), findsNothing);
      await close(tester);
    });

    testWidgets('with no groups it explains what one is and offers to make one',
        (tester) async {
      server.mine = [_row('c1', 'Nilgiri Riders', kind: 'club')];
      await show(tester, const MessagesScreen(initialTab: MessagesTab.groups));
      expect(find.text('Make a group'), findsOneWidget);
      await tester.tap(find.byKey(ChatGroupsScreen.newGroupKey));
      await tester.pumpAndSettle();
      expect(find.byType(NewGroupScreen), findsOneWidget);
    });

    testWidgets('a new group needs a name and a buddy, then opens its chat',
        (tester) async {
      await show(tester, const NewGroupScreen());
      // Buddies in name order.
      expect(tester.getTopLeft(find.text('Arjun')).dy,
          lessThan(tester.getTopLeft(find.text('Meera')).dy));
      expect(find.text('Name the group'), findsOneWidget);

      await tester.enterText(
          find.byKey(NewGroupScreen.nameKey), '  Sunday   breakfast gang ');
      await tester.pumpAndSettle();
      expect(find.text('Pick buddies to add'), findsOneWidget);
      expect(server.calls, isNot(contains('POST /groups')));

      await tester.tap(find.text('Arjun'));
      await tester.tap(find.text('Meera'));
      await tester.pumpAndSettle();
      expect(find.text('Add your buddies · 2 picked'), findsOneWidget);

      await tester.tap(find.byKey(NewGroupScreen.createKey));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(server.bodies['POST /groups'], {
        'name': 'Sunday breakfast gang',
        'kind': 'group',
        'memberIds': ['arjun', 'meera'],
      });
      expect(find.byType(NewGroupScreen), findsNothing);
      expect(find.byType(GroupChatPage), findsOneWidget);
      expect(find.byTooltip('Group info'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a rider with no buddies is sent to find some', (tester) async {
      server.buddies = [];
      await show(tester, const NewGroupScreen());
      expect(find.text('Find buddies'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a member sees who is in the group and can add or leave',
        (tester) async {
      await show(tester, const ChatGroupInfoScreen(groupId: 'g1'));

      expect(find.text('Sunday breakfast gang'), findsOneWidget);
      expect(find.text('Private group · 3 riders'), findsOneWidget);
      // The maker first, marked as such.
      expect(tester.getTopLeft(find.text('Arjun')).dy,
          lessThan(tester.getTopLeft(find.text('Me (you)')).dy));
      expect(find.text('Made the group'), findsOneWidget);
      expect(find.byKey(ChatGroupInfoScreen.addKey), findsOneWidget);
      expect(find.byKey(ChatGroupInfoScreen.leaveKey), findsOneWidget);
      // Renaming and removing are the maker's.
      expect(find.byKey(ChatGroupInfoScreen.renameKey), findsNothing);
      expect(find.byKey(ChatGroupInfoScreen.removeKey('meera')), findsNothing);
    });

    testWidgets('the rider who made it can rename it and remove someone',
        (tester) async {
      await show(tester, const ChatGroupInfoScreen(groupId: 'g2'));

      expect(find.byKey(ChatGroupInfoScreen.renameKey), findsOneWidget);
      expect(find.byKey(ChatGroupInfoScreen.removeKey('arjun')), findsOneWidget);
      expect(find.byKey(ChatGroupInfoScreen.removeKey('meera')), findsOneWidget);
      // Nobody removes themself: that is leaving.
      expect(find.byKey(ChatGroupInfoScreen.removeKey('me')), findsNothing);

      await tester.tap(find.byKey(ChatGroupInfoScreen.removeKey('meera')));
      await tester.pumpAndSettle();
      expect(find.text('Remove Meera?'), findsOneWidget);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(server.calls, contains('DELETE /groups/g2/members/meera'));
    });

    testWidgets('leaving asks first, then closes the page saying so',
        (tester) async {
      bool? left;
      await show(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  left = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                        builder: (_) =>
                            const ChatGroupInfoScreen(groupId: 'g1')),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ChatGroupInfoScreen.leaveKey));
      await tester.pumpAndSettle();
      expect(find.text('Leave Sunday breakfast gang?'), findsOneWidget);
      expect(server.calls, isNot(contains('DELETE /groups/g1/members/me')));

      await tester.tap(find.text('Leave group').last);
      await tester.pumpAndSettle();
      expect(server.calls, contains('DELETE /groups/g1/members/me'));
      expect(find.byType(ChatGroupInfoScreen), findsNothing);
      expect(left, isTrue);
    });

    testWidgets('a club page asked for a group gives the group\'s chat instead',
        (tester) async {
      await show(tester, const GroupDetailsScreen(groupId: 'g1'));
      expect(find.byType(GroupChatPage), findsOneWidget);
      expect(find.byType(GroupDetailsScreen), findsNothing);
      expect(find.byType(SlidingSegments<ClubTab>), findsNothing);
      expect(find.byTooltip('Group info'), findsOneWidget);
      await close(tester);
    });

    testWidgets('the new screens fit a 360-wide phone at large text, light and dark',
        (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        for (final Widget page in [
          const MessagesScreen(initialTab: MessagesTab.groups),
          const NewGroupScreen(),
          const ChatGroupInfoScreen(groupId: 'g2'),
        ]) {
          tester.view.physicalSize = const Size(360, 740);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(MaterialApp(
            theme: theme,
            home: MediaQuery(
              data: const MediaQueryData(
                  size: Size(360, 740), textScaler: TextScaler.linear(1.3)),
              child: page,
            ),
          ));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '${page.runtimeType}');
        }
      }
    });
  });
}
