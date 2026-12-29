import 'package:flutter/material.dart';

import '../services/api_clubs.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../utils/chat_group.dart';
import '../utils/club.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/add_members_sheet.dart';
import '../widgets/chat_widget.dart';
import '../widgets/club/club_members_tab.dart';
import '../widgets/club/club_posts_tab.dart';
import '../widgets/club/club_rides_tab.dart';
import '../widgets/confirm_action_sheet.dart';
import '../widgets/group_chat_page.dart';
import '../widgets/motion.dart';
import '../widgets/sliding_segments.dart';
import 'club_settings_screen.dart';
import 'rider_profile_screen.dart';

/// The tabs of a club's page.
enum ClubTab {
  posts,
  rides,
  chat,
  members;

  String get label => switch (this) {
        posts => 'Posts',
        rides => 'Rides',
        chat => 'Chat',
        members => 'Members',
      };
}

/// A club's page: its posts, its rides, its chat and its members.
///
/// The class keeps the name it had when a club was a "group" and then a
/// "circle"; pushes, notifications and the chat header all open it by this
/// name.
class GroupDetailsScreen extends StatefulWidget {
  final String groupId;

  /// True when opened from the club's own chat header: the chat is right
  /// underneath, so the Chat tab goes back to it.
  final bool chatBelow;

  final ClubTab initialTab;

  /// Messages waiting in the club's chat, as the clubs list counted them.
  /// Shown on the Chat tab until that tab is opened.
  final int unreadChat;

  const GroupDetailsScreen({
    super.key,
    required this.groupId,
    this.chatBelow = false,
    this.initialTab = ClubTab.posts,
    this.unreadChat = 0,
  });

  static const Key joinKey = ValueKey('club-join');
  static const Key settingsKey = ValueKey('club-settings');
  static const Key addMembersKey = ValueKey('club-add-members');

  @override
  State<GroupDetailsScreen> createState() => _GroupDetailsScreenState();
}

class _GroupDetailsScreenState extends State<GroupDetailsScreen> {
  final ApiService _api = ApiService();
  final AuthService _auth = AuthService();

  Club? _club;
  Map<String, dynamic>? _me;
  String? _myId;
  bool _isLoading = true;
  bool _asked = false;
  late ClubTab _tab = widget.initialTab;

  /// The tabs opened so far. One is only built, and only asks the server,
  /// once it has been looked at.
  late final Set<ClubTab> _visited = {widget.initialTab};

  /// What the Chat tab still shows as unread: nothing once it has been
  /// opened, since opening the chat reads it.
  int get _unreadChat =>
      _visited.contains(ClubTab.chat) || widget.unreadChat <= 0
          ? 0
          : widget.unreadChat;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      _me = Map<String, dynamic>.from(await _auth.getUser());
      _myId = _me?['id']?.toString();
    } catch (_) {}
    await _fetch();
  }

  /// [showLoader] is for the first load. A refresh after an action keeps
  /// the page up, so the button that was tapped can finish its answer.
  Future<void> _fetch({bool showLoader = true}) async {
    if (showLoader && mounted) setState(() => _isLoading = true);
    try {
      final res = await _api.getGroupDetails(widget.groupId);
      if (!mounted) return;
      if (res.data is Map) {
        final data = res.data as Map;
        // A chat group has no club page. Whatever led here (an old link, a
        // notification) gets the group's chat in this page's place.
        if (isChatGroup(data)) {
          Navigator.pushReplacement(
            context,
            GroupChatPage.route(widget.groupId,
                name: '${data['name'] ?? ''}',
                circleBelow: false,
                chatGroup: true),
          );
          return;
        }
        setState(() => _club = Club.fromMap(data, myId: _myId));
      }
    } catch (e) {
      debugPrint('Club did not load: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ─── Joining and leaving ──────────────────────────────────────────────────

  Future<bool> _join() async {
    final club = _club;
    if (club == null) return false;
    try {
      final res = await _api.joinGroup(widget.groupId);
      if (!mounted) return true;
      final joined = res.data is Map && (res.data as Map)['joined'] == true;
      setState(() => _asked = !joined);
      Haptic.success();
      showSuccess(context,
          joined ? "You're in. Welcome to ${club.name}." : 'Request sent. An admin will let you in.');
      _fetch(showLoader: false);
      return true;
    } catch (e) {
      if (mounted) {
        showError(context, serverMessage(e, fallback: "Couldn't join the club. Try again."));
      }
      return false;
    }
  }

  Future<void> _leave() async {
    final userId = _myId;
    if (userId == null) return;

    final leave = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Leave this club?'),
        content: const Text(
            'You will stop seeing its chat and will not be able to post in it. You can ask to join again later.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Stay')),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            style: TextButton.styleFrom(foregroundColor: context.c.bad),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (leave != true || !mounted) return;

    try {
      await _api.leaveGroup(widget.groupId, userId);
      if (!mounted) return;
      Haptic.warning();
      showSuccess(context, 'You left the club');
      Navigator.pop(context, true);
    } catch (_) {
      if (mounted) showError(context, "Couldn't leave the club. Try again.");
    }
  }

  // ─── Members ──────────────────────────────────────────────────────────────

  void _openRider(Map user) {
    final id = '${user['id'] ?? ''}';
    if (id.isEmpty) return;
    Navigator.push(
      context,
      fadeThroughRoute(RiderProfileScreen(
          userId: id, knownName: '${user['name'] ?? ''}'.trim().isEmpty ? null : '${user['name']}')),
    );
  }

  /// Opens the buddy picker. An owner's or admin's picks join at once;
  /// anyone else's wait for an admin, and the message says which happened.
  Future<void> _addMembers() async {
    final club = _club;
    if (club == null) return;
    final result = await showAddMembersSheet(
      context,
      groupId: widget.groupId,
      memberIds: club.members.map((m) => m.id).toSet(),
      pendingIds: club.pending.map((r) => '${r['userId']}').toSet(),
      isAdmin: club.canManage,
    );
    if (result == null || !mounted) return;

    String riders(int n) => n == 1 ? '1 rider' : '$n riders';
    if (result.added > 0) {
      showSuccess(context, '${riders(result.added)} added to the club');
    } else if (result.requested > 0) {
      showSuccess(context, '${riders(result.requested)} sent to the admins to approve');
    }
    _fetch(showLoader: false);
  }

  Future<bool> _answerRequest(String requestId, bool accept) async {
    try {
      await _api.respondToGroupRequest(
          widget.groupId, requestId, accept ? 'accepted' : 'rejected');
      if (accept) Haptic.success();
      return true;
    } catch (e) {
      if (mounted) {
        showError(context, serverMessage(e, fallback: "Couldn't answer the request. Try again."));
      }
      return false;
    }
  }

  Future<void> _review() async {
    final club = _club;
    if (club == null) return;
    await showClubRequestsSheet(
      context,
      requests: club.pending,
      onAnswer: _answerRequest,
      onOpenRider: _openRider,
    );
    if (mounted) _fetch(showLoader: false);
  }

  Future<void> _memberAction(ClubMember member, ClubMemberAction action) async {
    final club = _club;
    if (club == null) return;
    switch (action) {
      case ClubMemberAction.viewProfile:
        _openRider(member.raw);
        return;
      case ClubMemberAction.makeAdmin:
      case ClubMemberAction.removeAdmin:
        final make = action == ClubMemberAction.makeAdmin;
        try {
          final res = make
              ? await _api.makeClubAdmin(club.id, member.id)
              : await _api.removeClubAdmin(club.id, member.id);
          if (!mounted) return;
          Haptic.success();
          if (res.data is Map) {
            setState(() => _club = Club.fromMap(res.data as Map, myId: _myId));
          }
          showSuccess(context,
              make ? '${member.name} is now an admin' : '${member.name} is no longer an admin');
        } catch (e) {
          if (mounted) {
            showError(context, serverMessage(e, fallback: "Couldn't change that. Try again."));
          }
        }
        return;
      case ClubMemberAction.remove:
        final done = await showConfirmActionSheet(
          context,
          title: 'Remove ${member.name} from ${club.name}?',
          lines: [
            'They stop seeing the chat and cannot post in the club.',
            'They can ask to join again later.',
          ],
          confirmLabel: 'Remove from club',
          cancelLabel: 'Keep them',
          failure: "Couldn't remove them. Try again.",
          onConfirm: () => _api.leaveGroup(club.id, member.id),
        );
        if (done && mounted) _fetch(showLoader: false);
        return;
    }
  }

  // ─── Settings ─────────────────────────────────────────────────────────────

  Future<void> _openSettings() async {
    final club = _club;
    if (club == null) return;
    final result = await Navigator.push<ClubSettingsResult>(
      context,
      slideUpRoute(ClubSettingsScreen(club: club, myId: _myId)),
    );
    if (!mounted) return;
    if (result == ClubSettingsResult.deleted) {
      showSuccess(context, '${club.name} was deleted');
      Navigator.pop(context, true);
      return;
    }
    if (result == ClubSettingsResult.changed) _fetch(showLoader: false);
  }

  // ─── Tabs ─────────────────────────────────────────────────────────────────

  void _select(ClubTab tab) {
    // The chat is the page right underneath: go back to it instead of
    // opening a second copy on top.
    if (tab == ClubTab.chat && widget.chatBelow) {
      Navigator.pop(context);
      return;
    }
    if (tab == _tab) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _tab = tab;
      _visited.add(tab);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (_isLoading && _club == null) {
      return Scaffold(backgroundColor: c.surface, body: const Center(child: BikeLoader()));
    }
    final club = _club;
    if (club == null) {
      return Scaffold(
        backgroundColor: c.surface,
        appBar: AppBar(backgroundColor: c.surface, elevation: 0),
        body: Center(
          child: Text('Club not found',
              style: AppTypography.callout.copyWith(color: c.ink2)),
        ),
      );
    }

    final onMembers = _tab == ClubTab.members;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () => Navigator.pop(context),
          icon: Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: c.ink),
        ),
        title: Text(
          onMembers ? 'Members' : club.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.title.copyWith(color: c.ink),
        ),
        actions: [
          if (onMembers && club.isMember)
            IconButton(
              key: GroupDetailsScreen.addMembersKey,
              tooltip: 'Add members',
              onPressed: _addMembers,
              icon: Icon(Icons.person_add_alt_1_outlined, color: c.ink),
            )
          else if (!onMembers && club.canManage)
            IconButton(
              key: GroupDetailsScreen.settingsKey,
              tooltip: 'Club settings',
              onPressed: _openSettings,
              icon: Icon(Icons.settings_outlined, color: c.ink),
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!onMembers || !club.isMember)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, 0, AppSpacing.md, AppSpacing.xs),
              child: Text(
                // On someone else's Members tab the title already says
                // "Members", so the club is named here.
                onMembers ? '${club.name} · ${clubSummary(club)}' : clubSummary(club),
                style: AppTypography.footnote.copyWith(color: c.ink2),
              ),
            ),
          if (!club.isMember) _joinBlock(c, club),
          if (club.openToRead)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, 0, AppSpacing.md, AppSpacing.xs),
              child: SlidingSegments<ClubTab>(
                segments: [
                  for (final tab in ClubTab.values)
                    if (tab == ClubTab.chat && _unreadChat > 0)
                      SlidingSegment(
                        value: tab,
                        label: tab.label,
                        count: _unreadChat,
                        spokenAs: '${tab.label}, $_unreadChat unread',
                      )
                    else
                      SlidingSegment(value: tab, label: tab.label),
                ],
                selected: _tab,
                onChanged: _select,
              ),
            ),
          Expanded(child: _body(c, club)),
        ],
      ),
    );
  }

  /// What someone outside the club reads above the tabs: what the club is
  /// about and the button to get in.
  Widget _joinBlock(FlettraColors c, Club club) {
    final asked = _asked || club.hasAsked(_myId);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (club.description.isNotEmpty) ...[
            Text(club.description,
                style: AppTypography.body.copyWith(color: c.ink)),
            const SizedBox(height: AppSpacing.sm),
          ],
          // Stays in place when the request goes through, so its tick shows
          // before it settles on "Request sent".
          AnswerButton(
            key: GroupDetailsScreen.joinKey,
            label: club.joinsAtOnce ? 'Join club' : 'Ask to join',
            doneLabel: club.joinsAtOnce ? 'Joined' : 'Request sent',
            disabledLabel: 'Request sent',
            icon: asked ? Icons.check_rounded : Icons.group_add_outlined,
            background: c.solid,
            foreground: c.onSolid,
            disabledBackground: c.surfaceSunken,
            disabledForeground: c.ink2,
            borderRadius: AppRadius.pillR,
            height: AppTouch.min,
            textStyle: AppTypography.bodyStrong,
            onPressed: asked ? null : _join,
          ),
        ],
      ),
    );
  }

  Widget _body(FlettraColors c, Club club) {
    if (!club.openToRead) {
      return _Locked(text: ClubPostsTab.membersOnly);
    }
    // Posts, rides and members keep their place while another tab shows.
    // The chat is only there while it is the tab in front, so messages are
    // not marked read behind another tab.
    const stacked = [ClubTab.posts, ClubTab.rides, ClubTab.members];
    return Stack(
      children: [
        Offstage(
          offstage: _tab == ClubTab.chat,
          child: IndexedStack(
            index: stacked.contains(_tab) ? stacked.indexOf(_tab) : 0,
            children: [
              _visited.contains(ClubTab.posts)
                  ? ClubPostsTab(club: club, myId: _myId, me: _me)
                  : const SizedBox.shrink(),
              _visited.contains(ClubTab.rides)
                  ? ClubRidesTab(club: club, myId: _myId)
                  : const SizedBox.shrink(),
              _visited.contains(ClubTab.members)
                  ? ClubMembersTab(
                      club: club,
                      myId: _myId,
                      onOpenRider: (m) => _openRider(m.raw),
                      onAction: _memberAction,
                      onReview: _review,
                      onLeave: _leave,
                    )
                  : const SizedBox.shrink(),
            ],
          ),
        ),
        if (_tab == ClubTab.chat)
          club.isMember
              ? ChatWidget(groupId: widget.groupId, title: 'Chat')
              : const _Locked(text: 'Join the club to read and write in its chat.'),
      ],
    );
  }
}

class _Locked extends StatelessWidget {
  const _Locked({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline_rounded, size: 28, color: c.ink3),
            const SizedBox(height: AppSpacing.sm),
            Text(text,
                textAlign: TextAlign.center,
                style: AppTypography.callout.copyWith(color: c.ink2)),
          ],
        ),
      ),
    );
  }
}
