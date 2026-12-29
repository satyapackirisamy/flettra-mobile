import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/club.dart';
import '../../utils/user_display.dart';
import '../avatar.dart';
import '../motion.dart';
import '../post_card.dart' show RoleBadge;
import '../settle/pill_button.dart';

/// The "Members" tab of a club's page: who asked to join (for the owner and
/// admins), then everyone in the club with the owner and admins first.
///
/// A row opens the rider's page. The owner and admins also get a ⋮ menu on
/// the rows they can act on (see [clubMemberActions]).
class ClubMembersTab extends StatelessWidget {
  const ClubMembersTab({
    super.key,
    required this.club,
    required this.myId,
    required this.onOpenRider,
    required this.onAction,
    required this.onReview,
    required this.onLeave,
  });

  final Club club;
  final String? myId;
  final ValueChanged<ClubMember> onOpenRider;
  final void Function(ClubMember member, ClubMemberAction action) onAction;

  /// Opens the list of riders who asked to join.
  final VoidCallback onReview;

  /// Leaves the club. Not offered to the owner, who hands it over first.
  final VoidCallback onLeave;

  static const Key reviewKey = ValueKey('club-review-requests');
  static Key menuKey(String memberId) => ValueKey('club-member-menu-$memberId');

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final waiting = club.canManage ? club.pending.length : 0;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.xs, AppSpacing.md, 120),
      children: [
        if (waiting > 0) ...[
          Semantics(
            button: true,
            label: '${clubAskedLine(waiting)}. Review',
            excludeSemantics: true,
            child: Pressable(
              key: reviewKey,
              onTap: onReview,
              scale: 0.985,
              child: Container(
                constraints: const BoxConstraints(minHeight: AppTouch.min),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                decoration: BoxDecoration(
                    color: c.surfaceSunken, borderRadius: AppRadius.cardR),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(clubAskedLine(waiting),
                          style: AppTypography.body.copyWith(color: c.ink)),
                    ),
                    Text('Review',
                        style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        for (final (i, member) in club.members.indexed)
          FadeSlideIn(
            key: ValueKey(member.id),
            index: i.clamp(0, 8),
            child: _MemberRow(
              member: member,
              you: member.id == myId,
              actions: clubMemberActions(club, member, myId),
              last: i == club.members.length - 1,
              onOpen: () => onOpenRider(member),
              onAction: (action) => onAction(member, action),
            ),
          ),
        if (club.isMember && !club.isOwner) ...[
          const SizedBox(height: AppSpacing.md),
          Center(
            child: TextButton.icon(
              onPressed: onLeave,
              style: TextButton.styleFrom(foregroundColor: c.bad),
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: const Text('Leave club'),
            ),
          ),
        ],
      ],
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.member,
    required this.you,
    required this.actions,
    required this.last,
    required this.onOpen,
    required this.onAction,
  });

  final ClubMember member;
  final bool you;
  final List<ClubMemberAction> actions;
  final bool last;
  final VoidCallback onOpen;
  final ValueChanged<ClubMemberAction> onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final badge = member.role.badge;
    return Semantics(
      button: true,
      label: [member.name, if (badge != null) badge, if (you) 'you'].join(', '),
      child: InkWell(
        onTap: onOpen,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppTouch.min + 4),
          decoration: BoxDecoration(
            border: last
                ? null
                : Border(bottom: BorderSide(color: c.ruleSoft)),
          ),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Avatar(imageUrl: member.picture, name: member.name, size: 36),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: ExcludeSemantics(
                  child: Text(
                    you ? '${member.name} (you)' : member.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body.copyWith(color: c.ink),
                  ),
                ),
              ),
              if (badge != null) ...[
                const SizedBox(width: AppSpacing.xs),
                ExcludeSemantics(child: RoleBadge(label: badge)),
              ],
              if (actions.isNotEmpty)
                PopupMenuButton<ClubMemberAction>(
                  key: ClubMembersTab.menuKey(member.id),
                  tooltip: 'More for ${member.name}',
                  icon: Icon(Icons.more_vert_rounded, color: c.ink2, size: 20),
                  color: c.surfaceRaised,
                  shape: RoundedRectangleBorder(
                    borderRadius: AppRadius.cardR,
                    side: BorderSide(color: c.rule),
                  ),
                  onSelected: onAction,
                  itemBuilder: (_) => [
                    for (final action in actions)
                      PopupMenuItem(
                        value: action,
                        child: Row(
                          children: [
                            Icon(_icon(action),
                                size: 18,
                                color: action == ClubMemberAction.remove ? c.bad : c.ink),
                            const SizedBox(width: AppSpacing.sm),
                            Flexible(
                              child: Text(
                                action.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.body.copyWith(
                                    color: action == ClubMemberAction.remove ? c.bad : c.ink),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _icon(ClubMemberAction action) => switch (action) {
        ClubMemberAction.makeAdmin => Icons.shield_outlined,
        ClubMemberAction.removeAdmin => Icons.remove_moderator_outlined,
        ClubMemberAction.viewProfile => Icons.person_outline_rounded,
        ClubMemberAction.remove => Icons.person_remove_outlined,
      };
}

/// The riders who asked to join, each with Accept and Decline. Shown to the
/// owner and admins from the "Review" banner.
///
/// [onAnswer] returns whether the answer went through; a row that did leaves
/// the sheet, and the sheet closes with the last one.
Future<void> showClubRequestsSheet(
  BuildContext context, {
  required List<Map> requests,
  required Future<bool> Function(String requestId, bool accept) onAnswer,
  required ValueChanged<Map> onOpenRider,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.c.surfaceRaised,
    shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetR),
    showDragHandle: true,
    builder: (_) => _Requests(
        requests: requests, onAnswer: onAnswer, onOpenRider: onOpenRider),
  );
}

class _Requests extends StatefulWidget {
  const _Requests({
    required this.requests,
    required this.onAnswer,
    required this.onOpenRider,
  });

  final List<Map> requests;
  final Future<bool> Function(String requestId, bool accept) onAnswer;
  final ValueChanged<Map> onOpenRider;

  @override
  State<_Requests> createState() => _RequestsState();
}

class _RequestsState extends State<_Requests> {
  late final List<Map> _left = [...widget.requests];
  final Set<String> _busy = {};

  Future<void> _answer(Map request, bool accept) async {
    final id = '${request['id']}';
    if (_busy.contains(id)) return;
    setState(() => _busy.add(id));
    final done = await widget.onAnswer(id, accept);
    if (!mounted) return;
    setState(() {
      _busy.remove(id);
      if (done) _left.removeWhere((r) => '${r['id']}' == id);
    });
    if (done && _left.isEmpty) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, 0, AppSpacing.md, AppSpacing.xs),
              child: Text('Asked to join',
                  style: AppTypography.heading.copyWith(color: c.ink)),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
                children: [
                  for (final request in _left)
                    _row(c, request),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(FlettraColors c, Map request) {
    final user = request['user'];
    final name = userName(user, fallback: 'A rider');
    final busy = _busy.contains('${request['id']}');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: Row(
        children: [
          Avatar(
            imageUrl: userPicture(user),
            name: name,
            size: 36,
            onTap: user is Map ? () => widget.onOpenRider(user) : null,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.body.copyWith(color: c.ink)),
          ),
          PillButton(
            label: 'Decline',
            style: PillStyle.text,
            compact: true,
            onTap: busy ? null : () => _answer(request, false),
          ),
          const SizedBox(width: AppSpacing.xxs),
          PillButton(
            label: 'Accept',
            compact: true,
            busy: busy,
            onTap: () => _answer(request, true),
          ),
        ],
      ),
    );
  }
}
