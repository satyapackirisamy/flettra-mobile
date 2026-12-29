import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/club_settings_screen.dart';
import 'package:flettra_mobile/src/screens/group_details_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/club.dart';
import 'package:flettra_mobile/src/widgets/club/club_members_tab.dart';
import 'package:flettra_mobile/src/widgets/club/club_posts_tab.dart';
import 'package:flettra_mobile/src/widgets/club/club_rides_tab.dart';
import 'package:flettra_mobile/src/widgets/post_card.dart';
import 'package:flettra_mobile/src/widgets/sliding_segments.dart';

/// "Nilgiri Riders" as the server keeps it: Arjun owns it, Meera is an
/// admin, Kabir and Sana are members. The signed-in rider is `me`, whose
/// role each test chooses.
class _Server implements HttpClientAdapter {
  _Server({
    this.myRole,
    this.isPrivate = false,
    this.approveRequests = true,
    this.whoCanPost = 'members',
    List<Map<String, dynamic>>? pending,
  }) : pending = pending ?? [];

  /// 'owner', 'admin', 'member', or null for someone outside the club.
  String? myRole;
  bool isPrivate;
  bool approveRequests;
  String whoCanPost;
  List<Map<String, dynamic>> pending;
  bool deleted = false;
  final Set<String> admins = {'meera'};
  final Set<String> removed = {};
  final List<String> calls = [];
  final Map<String, dynamic> bodies = {};

  String get _ownerId => myRole == 'owner' ? 'me' : 'arjun';

  Map<String, dynamic> get club {
    String roleOf(String id) =>
        id == _ownerId ? 'owner' : (admins.contains(id) ? 'admin' : 'member');
    final ids = [
      if (myRole != null) 'me',
      if (myRole != 'owner') 'arjun',
      'meera',
      'kabir',
      'sana',
    ].where((id) => !removed.contains(id)).toList();
    if (myRole == 'admin') admins.add('me');
    const names = {'me': 'Me', 'arjun': 'Arjun', 'meera': 'Meera', 'kabir': 'Kabir', 'sana': 'Sana'};
    final canManage = myRole == 'owner' || myRole == 'admin';
    return {
      'id': 'c1',
      'name': 'Nilgiri Riders',
      'description': 'Weekend rides in the Nilgiris. Beginners welcome.',
      'isPrivate': isPrivate,
      'approveRequests': approveRequests,
      'whoCanPost': whoCanPost,
      'adminId': _ownerId,
      'ownerId': _ownerId,
      'members': [
        for (final id in ids) {'id': id, 'name': names[id], 'clubRole': roleOf(id)},
      ],
      'memberCount': ids.length,
      'pendingRequests': canManage
          ? pending
          : pending.where((r) => r['userId'] == 'me').toList(),
      'myRole': myRole,
      'canManage': canManage,
      'canPost': myRole != null && (whoCanPost == 'members' || canManage),
    };
  }

  List<Map<String, dynamic>> posts = [
    {
      'id': 'p1',
      'content': 'Club rules: helmet and gloves on every ride.',
      'authorId': 'meera',
      'author': {'id': 'meera', 'name': 'Meera'},
      'groupId': 'c1',
      'pinnedAt': '2026-12-01T08:00:00.000Z',
      'createdAt': '2026-12-01T08:00:00.000Z',
      'likes': const [],
      'commentsCount': 6,
    },
    {
      'id': 'p2',
      'content': 'Anyone up for Kotagiri this Sunday?',
      'authorId': 'kabir',
      'author': {'id': 'kabir', 'name': 'Kabir'},
      'groupId': 'c1',
      'pinnedAt': null,
      'createdAt': '2026-12-20T08:00:00.000Z',
      'likes': const [],
      'commentsCount': 9,
    },
  ];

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
    if (path == '/groups/c1') {
      if (options.method == 'DELETE') {
        deleted = true;
        return _ok({'success': true});
      }
      if (options.method == 'PATCH') {
        final data = options.data as Map;
        if (data['isPrivate'] is bool) isPrivate = data['isPrivate'] as bool;
        if (data['approveRequests'] is bool) approveRequests = data['approveRequests'] as bool;
        if (data['whoCanPost'] is String) whoCanPost = data['whoCanPost'] as String;
      }
      return deleted ? _json(404, {'message': 'Group not found'}) : _ok(club);
    }
    if (path == '/groups/c1/join') {
      if (approveRequests || isPrivate) {
        pending = [...pending, {'id': 'r-me', 'userId': 'me', 'user': {'id': 'me', 'name': 'Me'}}];
        return _ok({'id': 'r-me', 'status': 'pending'});
      }
      myRole = 'member';
      return _ok({'joined': true, 'status': 'accepted'});
    }
    if (path.startsWith('/groups/c1/admins/')) {
      final id = path.split('/').last;
      options.method == 'PUT' ? admins.add(id) : admins.remove(id);
      return _ok(club);
    }
    if (path.startsWith('/groups/c1/members/') && options.method == 'DELETE') {
      removed.add(path.split('/').last);
      return _ok({'success': true});
    }
    if (path.startsWith('/groups/requests/')) {
      final id = path.split('/').last;
      pending = pending.where((r) => r['id'] != id).toList();
      return _ok({'success': true});
    }
    if (path == '/timeline/group/c1') {
      return _ok({'posts': posts, 'page': 1});
    }
    if (path == '/timeline/p2/pin') {
      posts = [
        for (final p in posts)
          p['id'] == 'p2' ? {...p, 'pinnedAt': '2026-12-29T08:00:00.000Z'} : p,
      ];
      return _ok(posts.last);
    }
    if (path == '/rides') return _ok(const []);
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

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.wakeRetryPause = Duration.zero;
  });

  tearDown(() {
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
  });

  Future<void> show(
    WidgetTester tester,
    _Server server, {
    ThemeData? theme,
    Size size = const Size(390, 844),
    ClubTab tab = ClubTab.posts,
  }) async {
    ApiService.debugAdapter = server;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<bool>(
                    builder: (_) => GroupDetailsScreen(groupId: 'c1', initialTab: tab)),
              ),
              child: const Text('open the club'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open the club'));
    await tester.pumpAndSettle();
  }

  Future<void> goTo(WidgetTester tester, ClubTab tab) async {
    await tester.tap(find.byKey(SlidingSegments.segmentKey(tab)));
    await tester.pumpAndSettle();
  }

  group('club page', () {
    testWidgets('a member sees the posts, pinned first, and can write',
        (tester) async {
      final server = _Server(myRole: 'member');
      await show(tester, server);

      expect(find.widgetWithText(AppBar, 'Nilgiri Riders'), findsOneWidget);
      expect(find.text('Open club · 5 members'), findsOneWidget);
      for (final tab in ['Posts', 'Rides', 'Chat', 'Members']) {
        expect(find.text(tab), findsOneWidget);
      }
      expect(find.byKey(ClubPostsTab.composerKey), findsOneWidget);
      expect(find.text('Write to the club'), findsOneWidget);

      // The pinned post leads, marked, with its writer's role beside the name.
      expect(find.text('Pinned by an admin'), findsOneWidget);
      final rules = tester.getTopLeft(find.textContaining('Club rules')).dy;
      final kotagiri = tester.getTopLeft(find.textContaining('Kotagiri')).dy;
      expect(rules, lessThan(kotagiri));
      expect(
        find.descendant(
            of: find.byType(PostCard).first, matching: find.widgetWithText(RoleBadge, 'Admin')),
        findsOneWidget,
      );
      expect(find.byType(RoleBadge), findsOneWidget);

      // A club's posts are not shared outside it.
      expect(find.bySemanticsLabel('Share'), findsNothing);
      // Settings are for the owner and admins.
      expect(find.byKey(GroupDetailsScreen.settingsKey), findsNothing);
      expect(find.byKey(GroupDetailsScreen.joinKey), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an admin gets the settings button; the owner too',
        (tester) async {
      await show(tester, _Server(myRole: 'admin'));
      expect(find.byKey(GroupDetailsScreen.settingsKey), findsOneWidget);
    });

    testWidgets('a member cannot write where only admins post', (tester) async {
      await show(tester, _Server(myRole: 'member', whoCanPost: 'admins'));
      expect(find.byKey(ClubPostsTab.composerKey), findsNothing);
      expect(find.text(ClubPostsTab.adminsPost), findsOneWidget);
    });

    testWidgets('someone outside an open club reads it and joins at once',
        (tester) async {
      final server = _Server(approveRequests: false);
      await show(tester, server);

      expect(find.textContaining('Beginners welcome'), findsOneWidget);
      expect(find.textContaining('Kotagiri'), findsOneWidget);
      expect(find.byKey(ClubPostsTab.composerKey), findsNothing);
      expect(find.text('Join club'), findsOneWidget);

      await tester.tap(find.byKey(GroupDetailsScreen.joinKey));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      expect(server.calls, contains('POST /groups/c1/join'));
      // In: the join block is gone and the composer is there.
      expect(find.byKey(GroupDetailsScreen.joinKey), findsNothing);
      expect(find.byKey(ClubPostsTab.composerKey), findsOneWidget);
    });

    testWidgets('a club that approves riders takes a request instead',
        (tester) async {
      final server = _Server();
      await show(tester, server);
      expect(find.text('Ask to join'), findsOneWidget);

      await tester.tap(find.byKey(GroupDetailsScreen.joinKey));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      expect(server.calls, contains('POST /groups/c1/join'));
      expect(find.text('Request sent'), findsOneWidget);
      expect(find.byKey(ClubPostsTab.composerKey), findsNothing);
    });

    testWidgets('a private club shows an outsider nothing but the way in',
        (tester) async {
      final server = _Server(isPrivate: true);
      await show(tester, server);

      expect(find.text('Private club · 4 members'), findsOneWidget);
      expect(find.text(ClubPostsTab.membersOnly), findsOneWidget);
      expect(find.text('Ask to join'), findsOneWidget);
      expect(find.byType(SlidingSegments<ClubTab>), findsNothing);
      expect(server.calls, isNot(contains('GET /timeline/group/c1')));
    });

    testWidgets('the rides tab offers members a ride for the club',
        (tester) async {
      final server = _Server(myRole: 'member');
      await show(tester, server);
      // Not asked for until the tab is opened.
      expect(server.calls, isNot(contains('GET /rides')));
      await goTo(tester, ClubTab.rides);
      expect(server.calls, contains('GET /rides'));
      expect(find.byKey(ClubRidesTab.planKey), findsOneWidget);
      expect(find.text('No rides planned for the club yet.'), findsOneWidget);
    });

    testWidgets('an outsider cannot read the chat', (tester) async {
      await show(tester, _Server());
      await goTo(tester, ClubTab.chat);
      expect(find.text('Join the club to read and write in its chat.'), findsOneWidget);
    });
  });

  group('members', () {
    testWidgets('roles show, and a member has no menus', (tester) async {
      await show(tester, _Server(myRole: 'member'), tab: ClubTab.members);

      expect(find.widgetWithText(AppBar, 'Members'), findsOneWidget);
      expect(find.widgetWithText(RoleBadge, 'Owner'), findsOneWidget);
      expect(find.widgetWithText(RoleBadge, 'Admin'), findsOneWidget);
      expect(find.text('Me (you)'), findsOneWidget);
      expect(find.byType(PopupMenuButton<ClubMemberAction>), findsNothing);
      expect(find.byKey(ClubMembersTab.reviewKey), findsNothing);
      expect(find.text('Leave club'), findsOneWidget);
      expect(find.byKey(GroupDetailsScreen.addMembersKey), findsOneWidget);
    });

    testWidgets('the owner makes a member an admin', (tester) async {
      final server = _Server(myRole: 'owner');
      await show(tester, server, tab: ClubTab.members);

      // The owner hands the club over before leaving it.
      expect(find.text('Leave club'), findsNothing);
      await tester.tap(find.byKey(ClubMembersTab.menuKey('kabir')));
      await tester.pumpAndSettle();
      expect(find.text('Make admin'), findsOneWidget);
      expect(find.text('View profile'), findsOneWidget);
      expect(find.text('Remove from club'), findsOneWidget);

      await tester.tap(find.text('Make admin'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      expect(server.calls, contains('PUT /groups/c1/admins/kabir'));
      expect(find.widgetWithText(RoleBadge, 'Admin'), findsNWidgets(2));
    });

    testWidgets('an admin removes a member, and has no say over another admin',
        (tester) async {
      final server = _Server(myRole: 'admin');
      await show(tester, server, tab: ClubTab.members);

      // Nothing on the owner; "View profile" alone on the other admin.
      expect(find.byKey(ClubMembersTab.menuKey('arjun')), findsNothing);
      await tester.tap(find.byKey(ClubMembersTab.menuKey('meera')));
      await tester.pumpAndSettle();
      expect(find.text('Make admin'), findsNothing);
      expect(find.text('Remove from club'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ClubMembersTab.menuKey('sana')));
      await tester.pumpAndSettle();
      expect(find.text('Make admin'), findsNothing);
      await tester.tap(find.text('Remove from club'));
      await tester.pumpAndSettle();
      // Asked first.
      expect(find.text('Remove Sana from Nilgiri Riders?'), findsOneWidget);
      expect(server.calls, isNot(contains('DELETE /groups/c1/members/sana')));
      await tester.tap(find.text('Remove from club').last);
      await tester.pumpAndSettle(const Duration(seconds: 5));

      expect(server.calls, contains('DELETE /groups/c1/members/sana'));
      expect(find.text('Sana'), findsNothing);
    });

    testWidgets('an admin reviews the riders who asked to join', (tester) async {
      final server = _Server(myRole: 'admin', pending: [
        {'id': 'r1', 'userId': 'zoya', 'user': {'id': 'zoya', 'name': 'Zoya'}},
        {'id': 'r2', 'userId': 'dev', 'user': {'id': 'dev', 'name': 'Dev'}},
      ]);
      await show(tester, server, tab: ClubTab.members);

      expect(find.text('2 riders asked to join'), findsOneWidget);
      await tester.tap(find.byKey(ClubMembersTab.reviewKey));
      await tester.pumpAndSettle();
      expect(find.text('Zoya'), findsOneWidget);
      expect(find.text('Dev'), findsOneWidget);

      await tester.tap(find.text('Accept').first);
      await tester.pumpAndSettle();
      expect(server.calls, contains('PUT /groups/requests/r1'));
      expect((server.bodies['PUT /groups/requests/r1'] as Map)['status'], 'accepted');
      expect(find.text('Zoya'), findsNothing);

      await tester.tap(find.text('Decline'));
      await tester.pumpAndSettle(const Duration(seconds: 5));
      expect((server.bodies['PUT /groups/requests/r2'] as Map)['status'], 'rejected');
      // The last one answered closes the sheet, and the banner is gone.
      expect(find.text('Asked to join'), findsNothing);
      expect(find.byKey(ClubMembersTab.reviewKey), findsNothing);
    });
  });

  group('pinning', () {
    testWidgets('an admin pins a post from its menu', (tester) async {
      final server = _Server(myRole: 'admin');
      await show(tester, server);
      expect(find.text('Pinned by an admin'), findsOneWidget);

      await tester.tap(find.byTooltip('More').last);
      await tester.pumpAndSettle();
      expect(find.text('Pin to the top'), findsOneWidget);
      expect(find.text('Remove from the club'), findsOneWidget);
      await tester.tap(find.text('Pin to the top'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      expect((server.bodies['POST /timeline/p2/pin'] as Map)['pinned'], isTrue);
      expect(find.text('Pinned by an admin'), findsNWidgets(2));
    });
  });

  group('club settings', () {
    Future<void> openSettings(WidgetTester tester) async {
      await tester.tap(find.byKey(GroupDetailsScreen.settingsKey));
      await tester.pumpAndSettle();
      expect(find.byType(ClubSettingsScreen), findsOneWidget);
    }

    testWidgets('an admin changes who can post and how riders join',
        (tester) async {
      final server = _Server(myRole: 'admin');
      await show(tester, server);
      await openSettings(tester);

      expect(find.text('Private club'), findsOneWidget);
      expect(find.text('Only members see posts and rides'), findsOneWidget);
      expect(find.text('Approve riders who ask to join'), findsOneWidget);
      expect(find.text('All members'), findsOneWidget);
      // Handing over and deleting are the owner's alone.
      expect(find.text('Owner only'), findsNothing);
      expect(find.byKey(ClubSettingsScreen.handOverKey), findsNothing);
      expect(find.byKey(ClubSettingsScreen.deleteKey), findsNothing);

      await tester.tap(find.byKey(ClubSettingsScreen.approveKey));
      await tester.pumpAndSettle();
      expect((server.bodies['PATCH /groups/c1'] as Map), {'approveRequests': false});

      await tester.tap(find.byKey(ClubSettingsScreen.whoCanPostKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Admins only'));
      await tester.pumpAndSettle();
      expect((server.bodies['PATCH /groups/c1'] as Map), {'whoCanPost': 'admins'});
      expect(find.text('Admins only'), findsOneWidget);
    });

    testWidgets('a private club always asks: its switch locks on',
        (tester) async {
      final server = _Server(myRole: 'owner', approveRequests: false);
      await show(tester, server);
      await openSettings(tester);

      Switch approve() => tester.widget<Switch>(find.byKey(ClubSettingsScreen.approveKey));
      expect(approve().value, isFalse);
      expect(approve().onChanged, isNotNull);

      await tester.tap(find.byKey(ClubSettingsScreen.privateKey));
      await tester.pumpAndSettle();
      expect((server.bodies['PATCH /groups/c1'] as Map), {'isPrivate': true});
      expect(approve().value, isTrue);
      expect(approve().onChanged, isNull);
      expect(find.text('A private club always asks'), findsOneWidget);
    });

    testWidgets('the owner deletes the club, after being asked', (tester) async {
      final server = _Server(myRole: 'owner');
      await show(tester, server);
      await openSettings(tester);

      expect(find.text('Owner only'), findsOneWidget);
      expect(find.text('Hand over the club'), findsOneWidget);
      await tester.tap(find.byKey(ClubSettingsScreen.deleteKey));
      await tester.pumpAndSettle();
      expect(find.text('Delete Nilgiri Riders?'), findsOneWidget);
      expect(server.deleted, isFalse);

      await tester.tap(find.text('Delete club').last);
      await tester.pumpAndSettle(const Duration(seconds: 5));

      expect(server.calls, contains('DELETE /groups/c1'));
      // Both the settings and the club's page are gone.
      expect(find.byType(ClubSettingsScreen), findsNothing);
      expect(find.byType(GroupDetailsScreen), findsNothing);
      expect(find.text('open the club'), findsOneWidget);
    });

    testWidgets('the owner sees who the admins are', (tester) async {
      final server = _Server(myRole: 'owner');
      await show(tester, server);
      await openSettings(tester);
      expect(
        find.descendant(
            of: find.byKey(ClubSettingsScreen.adminsKey), matching: find.text('Meera')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(ClubSettingsScreen.adminsKey));
      await tester.pumpAndSettle();
      expect(find.text('Make a member an admin'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(server.calls, contains('DELETE /groups/c1/admins/meera'));
      expect(find.text('No other admins yet.'), findsOneWidget);
    });
  });

  group('fits', () {
    for (final (name, theme) in [('light', AppTheme.light), ('dark', AppTheme.dark)]) {
      testWidgets('nothing overflows on a small phone, $name', (tester) async {
        final server = _Server(myRole: 'owner', pending: [
          {'id': 'r1', 'userId': 'zoya', 'user': {'id': 'zoya', 'name': 'Zoya'}},
        ]);
        await show(tester, server, theme: theme, size: const Size(320, 640));
        expect(tester.takeException(), isNull);
        await goTo(tester, ClubTab.rides);
        expect(tester.takeException(), isNull);
        await goTo(tester, ClubTab.members);
        expect(tester.takeException(), isNull);
        await goTo(tester, ClubTab.posts);
        await tester.tap(find.byKey(GroupDetailsScreen.settingsKey));
        await tester.pumpAndSettle();
        expect(find.byType(ClubSettingsScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
