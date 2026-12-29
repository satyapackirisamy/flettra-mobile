import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/utils/club.dart';

/// "Nilgiri Riders": Arjun owns it, Meera and Rhea are admins, Kabir and
/// Sana are members.
Map<String, dynamic> _club({
  String? myRole,
  bool withRoles = true,
  bool isPrivate = false,
  bool? approveRequests,
  String? whoCanPost,
  List<Map<String, dynamic>> pending = const [],
}) =>
    {
      'id': 'c1',
      'name': 'Nilgiri Riders',
      'description': 'Weekend rides in the Nilgiris.',
      'isPrivate': isPrivate,
      'adminId': 'arjun',
      if (approveRequests != null) 'approveRequests': approveRequests,
      if (whoCanPost != null) 'whoCanPost': whoCanPost,
      'members': [
        {'id': 'kabir', 'name': 'Kabir', if (withRoles) 'clubRole': 'member'},
        {'id': 'meera', 'name': 'Meera', if (withRoles) 'clubRole': 'admin'},
        {'id': 'arjun', 'name': 'Arjun', if (withRoles) 'clubRole': 'owner'},
        {'id': 'rhea', 'name': 'Rhea', if (withRoles) 'clubRole': 'admin'},
        {'id': 'sana', 'name': 'Sana', if (withRoles) 'clubRole': 'member'},
      ],
      'pendingRequests': pending,
      if (withRoles) ...{
        'ownerId': 'arjun',
        'memberCount': 5,
        'myRole': myRole,
      },
    };

void main() {
  group('Club', () {
    test('lists the owner first, then admins, then members', () {
      final club = Club.fromMap(_club(myRole: 'member'), myId: 'kabir');
      expect(club.members.map((m) => m.id), ['arjun', 'meera', 'rhea', 'kabir', 'sana']);
      expect(club.members.map((m) => m.role.badge),
          ['Owner', 'Admin', 'Admin', null, null]);
      expect(club.admins.map((m) => m.name), ['Meera', 'Rhea']);
    });

    test('reads what the viewer may do from their role', () {
      final member = Club.fromMap(_club(myRole: 'member'), myId: 'kabir');
      expect([member.isMember, member.canManage, member.isOwner, member.canPost],
          [true, false, false, true]);

      final admin = Club.fromMap(_club(myRole: 'admin'), myId: 'meera');
      expect([admin.isMember, admin.canManage, admin.isOwner], [true, true, false]);

      final owner = Club.fromMap(_club(myRole: 'owner'), myId: 'arjun');
      expect([owner.canManage, owner.isOwner], [true, true]);

      final outside = Club.fromMap(_club(myRole: null), myId: 'zoya');
      expect([outside.isMember, outside.canManage, outside.canPost],
          [false, false, false]);
    });

    test('only admins post when the club says so', () {
      final member =
          Club.fromMap(_club(myRole: 'member', whoCanPost: 'admins'), myId: 'kabir');
      expect(member.posting, ClubPosting.admins);
      expect(member.canPost, isFalse);
      final admin =
          Club.fromMap(_club(myRole: 'admin', whoCanPost: 'admins'), myId: 'meera');
      expect(admin.canPost, isTrue);
    });

    test('a server from before clubs reads as one owner and plain members', () {
      final mine = Club.fromMap(_club(withRoles: false), myId: 'arjun');
      expect(mine.isOwner, isTrue);
      expect(mine.admins, isEmpty);
      expect(mine.memberCount, 5);
      // It always asked before letting a rider in.
      expect(mine.approveRequests, isTrue);
      expect(mine.joinsAtOnce, isFalse);

      final member = Club.fromMap(_club(withRoles: false), myId: 'kabir');
      expect([member.isMember, member.canManage, member.canPost], [true, false, true]);
      final outside = Club.fromMap(_club(withRoles: false), myId: 'zoya');
      expect(outside.isMember, isFalse);
    });

    test('an open club lets riders straight in only when it does not approve', () {
      expect(Club.fromMap(_club(approveRequests: false), myId: 'z').joinsAtOnce, isTrue);
      expect(Club.fromMap(_club(approveRequests: true), myId: 'z').joinsAtOnce, isFalse);
      // A private club always asks, whatever the switch was left at.
      expect(
          Club.fromMap(_club(isPrivate: true, approveRequests: false), myId: 'z')
              .joinsAtOnce,
          isFalse);
    });

    test('a private club is closed to someone outside it', () {
      expect(Club.fromMap(_club(isPrivate: true, myRole: null), myId: 'z').openToRead,
          isFalse);
      expect(
          Club.fromMap(_club(isPrivate: true, myRole: 'member'), myId: 'kabir')
              .openToRead,
          isTrue);
      expect(Club.fromMap(_club(myRole: null), myId: 'z').openToRead, isTrue);
    });

    test('knows whether the viewer has already asked to join', () {
      final club = Club.fromMap(
          _club(myRole: null, pending: [
            {'id': 'r1', 'userId': 'zoya'}
          ]),
          myId: 'zoya');
      expect(club.hasAsked('zoya'), isTrue);
      expect(club.hasAsked('someone-else'), isFalse);
      expect(club.hasAsked(null), isFalse);
    });
  });

  group('wording', () {
    test('the line under the name', () {
      expect(clubSummary(Club.fromMap(_club(), myId: null)), 'Open club · 5 members');
      expect(clubSummary(Club.fromMap(_club(isPrivate: true), myId: null)),
          'Private club · 5 members');
      final one = Club.fromMap({
        'id': 'c2',
        'name': 'Solo',
        'adminId': 'a',
        'members': [
          {'id': 'a', 'name': 'A'}
        ],
      }, myId: 'a');
      expect(clubSummary(one), 'Open club · 1 member');
    });

    test('the riders waiting', () {
      expect(clubAskedLine(1), '1 rider asked to join');
      expect(clubAskedLine(3), '3 riders asked to join');
    });

    test('the admins row', () {
      expect(clubAdminNames(Club.fromMap(_club(), myId: null)), 'Meera, Rhea');
      expect(clubAdminNames(Club.fromMap(_club(withRoles: false), myId: null)), 'None yet');
    });

    test('who can post', () {
      expect(ClubPosting.members.label, 'All members');
      expect(ClubPosting.admins.label, 'Admins only');
      expect(ClubPosting.parse('admins'), ClubPosting.admins);
      expect(ClubPosting.parse(null), ClubPosting.members);
    });
  });

  group('the ⋮ menu on a member', () {
    List<String> menu(String viewerRole, String viewerId, String onId) {
      final club = Club.fromMap(_club(myRole: viewerRole), myId: viewerId);
      return clubMemberActions(club, club.memberById(onId)!, viewerId)
          .map((a) => a.label)
          .toList();
    }

    test('the owner makes admins, and removes anyone but themself', () {
      expect(menu('owner', 'arjun', 'kabir'),
          ['Make admin', 'View profile', 'Remove from club']);
      expect(menu('owner', 'arjun', 'meera'),
          ['Remove as admin', 'View profile', 'Remove from club']);
      expect(menu('owner', 'arjun', 'arjun'), isEmpty);
    });

    test('an admin removes members, never another admin or the owner', () {
      expect(menu('admin', 'meera', 'kabir'), ['View profile', 'Remove from club']);
      expect(menu('admin', 'meera', 'rhea'), ['View profile']);
      expect(menu('admin', 'meera', 'arjun'), isEmpty);
      expect(menu('admin', 'meera', 'meera'), isEmpty);
    });

    test('a member gets no menu at all', () {
      expect(menu('member', 'kabir', 'sana'), isEmpty);
      expect(menu('member', 'kabir', 'meera'), isEmpty);
    });
  });

  test('the badge beside a post is the writer\'s role in the club', () {
    final club = Club.fromMap(_club(myRole: 'member'), myId: 'kabir');
    expect(clubBadgeFor(club, 'meera'), 'Admin');
    expect(clubBadgeFor(club, 'arjun'), 'Owner');
    expect(clubBadgeFor(club, 'kabir'), isNull);
    // Someone who has since left the club.
    expect(clubBadgeFor(club, 'gone'), isNull);
  });
}
