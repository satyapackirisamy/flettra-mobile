import 'user_display.dart';

/// A rider's standing in a club.
///
/// The owner adds and removes admins, hands the club over and deletes it.
/// Admins approve riders who ask to join, add and remove members, change the
/// club's details, and pin and remove posts. "Circle" in older code is the
/// same thing as a club; the server still calls it a group.
enum ClubRole {
  owner,
  admin,
  member;

  /// The word on the pill beside a name. A plain member has none.
  String? get badge => switch (this) {
        owner => 'Owner',
        admin => 'Admin',
        member => null,
      };

  bool get manages => this != member;

  static ClubRole? tryParse(dynamic value) => switch ('${value ?? ''}') {
        'owner' => owner,
        'admin' => admin,
        'member' => member,
        _ => null,
      };
}

/// Who may write a post on the club's page.
enum ClubPosting {
  members,
  admins;

  String get label => switch (this) {
        members => 'All members',
        admins => 'Admins only',
      };

  String get wire => name;

  static ClubPosting parse(dynamic value) =>
      '$value' == 'admins' ? admins : members;
}

/// One rider in a club's member list.
class ClubMember {
  const ClubMember({
    required this.id,
    required this.name,
    required this.picture,
    required this.role,
    required this.raw,
  });

  final String id;
  final String name;
  final String? picture;
  final ClubRole role;

  /// The user as the server sent it, for opening their page.
  final Map raw;
}

/// A club as its page shows it, read from `GET /groups/:id`.
///
/// A server from before clubs sends no roles. The club is then read the old
/// way: its `adminId` is the owner, there are no other admins, every member
/// may post and nobody is let in without the owner's say.
class Club {
  const Club({
    required this.id,
    required this.name,
    required this.description,
    required this.photoUrl,
    required this.isPrivate,
    required this.approveRequests,
    required this.posting,
    required this.ownerId,
    required this.members,
    required this.pending,
    required this.memberCount,
    required this.myRole,
    required this.canPost,
  });

  factory Club.fromMap(Map map, {required String? myId}) {
    final ownerId = '${map['ownerId'] ?? map['adminId'] ?? ''}';
    final members = <ClubMember>[
      for (final m in (map['members'] as List? ?? const []))
        if (m is Map && '${m['id'] ?? ''}'.isNotEmpty)
          ClubMember(
            id: '${m['id']}',
            name: userName(m),
            picture: userPicture(m),
            role: '${m['id']}' == ownerId
                ? ClubRole.owner
                : (ClubRole.tryParse(m['clubRole']) == ClubRole.admin
                    ? ClubRole.admin
                    : ClubRole.member),
            raw: m,
          ),
    ];
    // Owner, admins, then everyone else, each in the order sent.
    final ordered = [
      ...members.where((m) => m.role == ClubRole.owner),
      ...members.where((m) => m.role == ClubRole.admin),
      ...members.where((m) => m.role == ClubRole.member),
    ];

    ClubRole? mine;
    if (map.containsKey('myRole')) {
      mine = ClubRole.tryParse(map['myRole']);
    } else if (myId != null && myId.isNotEmpty) {
      for (final m in ordered) {
        if (m.id == myId) mine = m.role;
      }
      if (ownerId == myId) mine = ClubRole.owner;
    }

    final posting = ClubPosting.parse(map['whoCanPost']);
    final canPost = map['canPost'] is bool
        ? map['canPost'] as bool
        : mine != null && (posting == ClubPosting.members || mine.manages);

    return Club(
      id: '${map['id'] ?? ''}',
      name: '${map['name'] ?? ''}'.trim().isEmpty ? 'Club' : '${map['name']}'.trim(),
      description: '${map['description'] ?? ''}'.trim(),
      photoUrl: '${map['photoUrl'] ?? ''}'.trim().isEmpty ? null : '${map['photoUrl']}'.trim(),
      isPrivate: map['isPrivate'] == true,
      // Not sent by an older server, which always asks.
      approveRequests: map['approveRequests'] != false,
      posting: posting,
      ownerId: ownerId,
      members: ordered,
      pending: [
        for (final r in (map['pendingRequests'] as List? ?? const []))
          if (r is Map) r,
      ],
      memberCount: int.tryParse('${map['memberCount'] ?? ''}') ?? ordered.length,
      myRole: mine,
      canPost: canPost,
    );
  }

  final String id;
  final String name;
  final String description;
  final String? photoUrl;
  final bool isPrivate;

  /// Riders who ask to join wait for an admin. Always so in a private club.
  final bool approveRequests;
  final ClubPosting posting;
  final String ownerId;
  final List<ClubMember> members;

  /// Riders waiting to be let in. Someone outside the club is only sent
  /// their own request.
  final List<Map> pending;
  final int memberCount;

  /// Null for someone who is not in the club.
  final ClubRole? myRole;
  final bool canPost;

  bool get isMember => myRole != null;
  bool get canManage => myRole?.manages ?? false;
  bool get isOwner => myRole == ClubRole.owner;

  /// Whether someone outside may read the posts and rides.
  bool get openToRead => !isPrivate || isMember;

  /// Whether asking to join lets the rider straight in.
  bool get joinsAtOnce => !isPrivate && !approveRequests;

  List<ClubMember> get admins =>
      members.where((m) => m.role == ClubRole.admin).toList();

  ClubMember? memberById(String? id) {
    for (final m in members) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// Whether [myId] has asked to join and is still waiting.
  bool hasAsked(String? myId) =>
      myId != null && pending.any((r) => '${r['userId']}' == myId);
}

/// "Open club · 148 members", the line under a club's name.
String clubSummary(Club club) {
  final kind = club.isPrivate ? 'Private club' : 'Open club';
  final n = club.memberCount;
  return '$kind · $n ${n == 1 ? 'member' : 'members'}';
}

/// "3 riders asked to join", the banner above the member list.
String clubAskedLine(int n) =>
    n == 1 ? '1 rider asked to join' : '$n riders asked to join';

/// The admins' names for the settings row: "Meera, Rhea", or "None yet".
String clubAdminNames(Club club) {
  final names = club.admins.map((m) => m.name).toList();
  return names.isEmpty ? 'None yet' : names.join(', ');
}

/// What a member's ⋮ menu offers [viewer] about [member]. Empty when there
/// is nothing to offer, and the row then has no menu.
///
/// Only the owner makes and unmakes admins and removes an admin; admins
/// remove plain members. Nobody gets a menu on themself or on the owner.
List<ClubMemberAction> clubMemberActions(Club club, ClubMember member, String? myId) {
  if (!club.canManage || member.id == myId || member.role == ClubRole.owner) {
    return const [];
  }
  final onAdmin = member.role == ClubRole.admin;
  return [
    if (club.isOwner)
      onAdmin ? ClubMemberAction.removeAdmin : ClubMemberAction.makeAdmin,
    ClubMemberAction.viewProfile,
    if (!onAdmin || club.isOwner) ClubMemberAction.remove,
  ];
}

enum ClubMemberAction {
  makeAdmin,
  removeAdmin,
  viewProfile,
  remove;

  String get label => switch (this) {
        makeAdmin => 'Make admin',
        removeAdmin => 'Remove as admin',
        viewProfile => 'View profile',
        remove => 'Remove from club',
      };
}

/// The badge beside a post's writer on the club's page, or null.
String? clubBadgeFor(Club club, dynamic authorId) =>
    club.memberById('${authorId ?? ''}')?.role.badge;
