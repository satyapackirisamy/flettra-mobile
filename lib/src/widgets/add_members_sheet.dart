import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/snackbar_helper.dart';
import '../utils/user_display.dart';
import 'avatar.dart';
import 'motion.dart';
import 'skeleton.dart';

/// What adding came to: riders who are now members, and riders put to the
/// admin to approve.
class AddMembersResult {
  const AddMembersResult({required this.added, required this.requested});

  final int added;
  final int requested;
}

/// Opens the buddy picker for a circle. Resolves null when nothing was added.
///
/// [memberIds] and [pendingIds] are shown but cannot be picked: those riders
/// are already in, or already waiting on the admin.
Future<AddMembersResult?> showAddMembersSheet(
  BuildContext context, {
  required String groupId,
  required Set<String> memberIds,
  required Set<String> pendingIds,
  required bool isAdmin,
  bool chatGroup = false,
}) {
  return showModalBottomSheet<AddMembersResult>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _AddMembers(
      groupId: groupId,
      memberIds: memberIds,
      pendingIds: pendingIds,
      isAdmin: isAdmin,
      chatGroup: chatGroup,
    ),
  );
}

class _AddMembers extends StatefulWidget {
  const _AddMembers({
    required this.groupId,
    required this.memberIds,
    required this.pendingIds,
    required this.isAdmin,
    this.chatGroup = false,
  });

  /// True when adding to a chat group, where a buddy is in at once whoever
  /// adds them and the wording says "group".
  final bool chatGroup;

  final String groupId;
  final Set<String> memberIds;
  final Set<String> pendingIds;
  final bool isAdmin;

  @override
  State<_AddMembers> createState() => _AddMembersState();
}

class _AddMembersState extends State<_AddMembers> {
  final ApiService _api = ApiService();
  final TextEditingController _search = TextEditingController();

  List<Map> _buddies = [];
  final Set<String> _picked = {};
  bool _loading = true;
  bool _failed = false;
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final raw = (await _api.getBuddies()).data;
      final list = raw is List ? raw : (raw is Map && raw['data'] is List ? raw['data'] as List : const []);
      final buddies = list.whereType<Map>().where((b) => b['id'] != null).toList()
        ..sort((a, b) => userName(a).toLowerCase().compareTo(userName(b).toLowerCase()));
      if (mounted) {
        setState(() {
          _buddies = buddies;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  /// What the server said, held while the button shows its tick; the sheet
  /// closes with it once the tick has been seen.
  AddMembersResult? _result;

  Future<bool> _add() async {
    if (_picked.isEmpty || _adding) return false;
    setState(() => _adding = true);
    try {
      final data = (await _api.addGroupMembers(widget.groupId, _picked.toList())).data;
      final added = data is Map ? (data['added'] as List?)?.length ?? 0 : 0;
      final requested = data is Map ? (data['requested'] as List?)?.length ?? 0 : 0;
      _result = AddMembersResult(added: added, requested: requested);
      return true;
    } catch (_) {
      if (!mounted) return false;
      setState(() => _adding = false);
      showError(context, "Couldn't add them. Try again.");
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final query = _search.text.trim().toLowerCase();
    final shown = [
      for (final buddy in _buddies)
        if (query.isEmpty || userName(buddy).toLowerCase().contains(query)) buddy,
    ];
    final count = _picked.length;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.78),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Add from your buddies', style: AppTypography.title.copyWith(color: c.ink)),
                if (!widget.isAdmin && !widget.chatGroup) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    "The club's admins approve riders you add.",
                    style: AppTypography.callout.copyWith(color: c.ink2),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  style: AppTypography.body.copyWith(color: c.ink),
                  decoration: InputDecoration(
                    hintText: 'Search buddies',
                    hintStyle: AppTypography.body.copyWith(color: c.ink3),
                    prefixIcon: Icon(Icons.search_rounded, size: 20, color: c.ink3),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Flexible(child: _list(context, shown)),
                const SizedBox(height: AppSpacing.sm),
                AnswerButton(
                  label: 'Add $count ${count == 1 ? 'rider' : 'riders'}',
                  disabledLabel: count == 0 ? 'Pick riders to add' : null,
                  doneLabel: 'Added',
                  onPressed: count == 0 ? null : _add,
                  onDone: () {
                    if (mounted) Navigator.pop(context, _result);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, List<Map> shown) {
    final c = context.c;
    if (_loading) {
      return const ListSkeleton(count: 4, avatarSize: 36);
    }
    if (_failed) {
      return _Note(
        text: "Couldn't load your buddies.",
        action: 'Try again',
        onAction: _load,
      );
    }
    if (_buddies.isEmpty) {
      return const _Note(text: 'You have no buddies yet. Add riders as buddies first, then bring them in.');
    }
    if (shown.isEmpty) {
      return const _Note(text: 'No buddy by that name.');
    }

    return ListView.builder(
      shrinkWrap: true,
      itemCount: shown.length,
      itemBuilder: (_, i) {
        final buddy = shown[i];
        final id = '${buddy['id']}';
        final name = userName(buddy, fallback: 'Rider');
        final inCircle = widget.memberIds.contains(id);
        final waiting = widget.pendingIds.contains(id);
        final fixed = inCircle || waiting;
        final picked = _picked.contains(id);

        return Semantics(
          button: !fixed,
          checked: fixed ? null : picked,
          label: fixed ? '$name, ${inCircle ? (widget.chatGroup ? 'already in the group' : 'already in the club') : 'waiting for an admin'}' : name,
          excludeSemantics: true,
          child: Pressable(
            onTap: fixed
                ? null
                : () => setState(() {
                      if (!_picked.remove(id)) _picked.add(id);
                    }),
            scale: 0.985,
            haptic: !fixed,
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              color: Colors.transparent,
              child: Row(
                children: [
                  Opacity(
                    opacity: fixed ? 0.5 : 1,
                    child: Avatar(size: 36, name: name, imageUrl: buddy['profilePicture']?.toString()),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong.copyWith(color: fixed ? c.ink3 : c.ink),
                    ),
                  ),
                  if (fixed)
                    Text(
                      inCircle ? 'Already in' : 'Waiting for admin',
                      style: AppTypography.footnote.copyWith(color: c.ink3),
                    )
                  else
                    AnimatedContainer(
                      duration: AppDuration.fast,
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: picked ? c.brand : Colors.transparent,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: picked ? c.brand : c.ink3, width: 1.5),
                      ),
                      child: picked ? Icon(Icons.check_rounded, size: 16, color: c.onBrand) : null,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center, style: AppTypography.callout.copyWith(color: c.ink2)),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}
