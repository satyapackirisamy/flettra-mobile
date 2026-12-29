import 'package:flutter/material.dart';

import '../services/api_chat_groups.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../utils/chat_group.dart';
import '../utils/snackbar_helper.dart';
import '../utils/user_display.dart';
import '../widgets/add_members_sheet.dart';
import '../widgets/avatar.dart';
import '../widgets/confirm_action_sheet.dart';
import '../widgets/motion.dart';
import '../widgets/skeleton.dart';
import 'chat_groups_screen.dart';
import 'rider_profile_screen.dart';

/// A chat group's info page, opened from the (i) at the top of its chat.
///
/// Who is in the group, a way to add buddies, and a way out. Any member adds
/// their own buddies, who are in at once, and any member can leave. The
/// rider who made the group can also rename it and remove someone. There is
/// nothing else to set: a group has no posts, no rides and no admins.
///
/// Pops `true` when the rider left the group here.
class ChatGroupInfoScreen extends StatefulWidget {
  const ChatGroupInfoScreen({super.key, required this.groupId, this.name});

  final String groupId;

  /// The group's name while its details load.
  final String? name;

  static const Key addKey = ValueKey('group-info-add');
  static const Key leaveKey = ValueKey('group-info-leave');
  static const Key renameKey = ValueKey('group-info-rename');
  static Key removeKey(String memberId) => ValueKey('group-info-remove-$memberId');

  @override
  State<ChatGroupInfoScreen> createState() => _ChatGroupInfoScreenState();
}

class _ChatGroupInfoScreenState extends State<ChatGroupInfoScreen> {
  final ApiService _api = ApiService();
  final AuthService _auth = AuthService();

  Map? _group;
  String? _myId;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      _myId = (await _auth.getUser())['id']?.toString();
    } catch (_) {}
    await _load();
  }

  Future<void> _load() async {
    try {
      final res = await _api.getGroupDetails(widget.groupId);
      if (!mounted) return;
      setState(() {
        _group = res.data is Map ? res.data as Map : null;
        _failed = _group == null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = _group == null;
      });
    }
  }

  String get _name {
    final sent = '${_group?['name'] ?? widget.name ?? ''}'.trim();
    return sent.isEmpty ? 'Group' : sent;
  }

  String get _makerId => '${_group?['ownerId'] ?? _group?['adminId'] ?? ''}';

  bool get _iMadeIt => _myId != null && _myId == _makerId;

  /// The maker first, then everyone else in the order sent.
  List<Map> get _members {
    final all = [
      for (final m in (_group?['members'] as List? ?? const []))
        if (m is Map && '${m['id'] ?? ''}'.isNotEmpty) m,
    ];
    return [
      ...all.where((m) => '${m['id']}' == _makerId),
      ...all.where((m) => '${m['id']}' != _makerId),
    ];
  }

  Future<void> _add() async {
    final members = _members;
    if (members.length >= chatGroupLimit) {
      showError(context, 'A group holds up to $chatGroupLimit riders.');
      return;
    }
    final result = await showAddMembersSheet(
      context,
      groupId: widget.groupId,
      memberIds: {for (final m in members) '${m['id']}'},
      pendingIds: const {},
      isAdmin: true,
      chatGroup: true,
    );
    if (!mounted || result == null) return;
    if (result.added > 0) {
      showSuccess(context,
          'Added ${result.added} ${result.added == 1 ? 'rider' : 'riders'}');
    }
    _load();
  }

  Future<void> _rename() async {
    final renamed = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _RenameSheet(
        current: _name,
        save: (name) => _api.renameChatGroup(widget.groupId, name),
      ),
    );
    if (!mounted || renamed == null) return;
    setState(() => _group = {...?_group, 'name': renamed});
  }

  Future<void> _leave() async {
    final myId = _myId;
    if (myId == null) return;
    final others = _members.length - 1;
    final left = await showConfirmActionSheet(
      context,
      title: 'Leave $_name?',
      lines: [
        'You stop getting its messages and it leaves your Groups list.',
        if (_iMadeIt && others > 0)
          'You made this group. It passes to the rider who has been in it longest.',
        if (others <= 0) 'You are the last one in it, so the group and its chat are deleted.',
        'A rider in the group can add you back.',
      ],
      confirmLabel: 'Leave group',
      cancelLabel: 'Stay',
      onConfirm: () => _api.leaveGroup(widget.groupId, myId),
      failure: "Couldn't leave the group. Try again.",
    );
    if (left && mounted) Navigator.pop(context, true);
  }

  Future<void> _remove(Map member) async {
    final id = '${member['id']}';
    final name = userName(member, fallback: 'this rider');
    final removed = await showConfirmActionSheet(
      context,
      title: 'Remove $name?',
      lines: [
        'They stop getting this group\'s messages.',
        'Anyone in the group can add them back.',
      ],
      confirmLabel: 'Remove',
      cancelLabel: 'Keep',
      onConfirm: () => _api.leaveGroup(widget.groupId, id),
      failure: "Couldn't remove them. Try again.",
    );
    if (removed && mounted) _load();
  }

  void _openRider(Map member) {
    Navigator.push(
      context,
      fadeThroughRoute(RiderProfileScreen(userId: '${member['id']}')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        title: Text('Group info',
            style: AppTypography.dmSans(fontWeight: FontWeight.w800)),
        backgroundColor: c.surface,
        elevation: 0,
      ),
      body: StateSwitcher(
        child: _loading
            ? const ListSkeleton(count: 5, avatarSize: 40)
            : _failed
                ? _buildFailed(c)
                : _buildBody(c),
      ),
    );
  }

  Widget _buildFailed(FlettraColors c) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text("Couldn't load this group",
                style: AppTypography.title.copyWith(color: c.ink)),
            const SizedBox(height: AppSpacing.xs),
            Text('It may have been deleted, or you may no longer be in it.',
                textAlign: TextAlign.center,
                style: AppTypography.body.copyWith(color: c.ink2)),
            const SizedBox(height: AppSpacing.md),
            TextButton(
              onPressed: () {
                setState(() => _loading = true);
                _load();
              },
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(FlettraColors c) {
    final members = _members;
    final count = members.length;
    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxxl),
      children: [
        const SizedBox(height: AppSpacing.md),
        Center(
          child: GroupPicture(
              photoUrl: _group?['photoUrl']?.toString(), size: 84),
        ),
        const SizedBox(height: AppSpacing.sm),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  _name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.title.copyWith(color: c.ink),
                ),
              ),
              if (_iMadeIt)
                IconButton(
                  key: ChatGroupInfoScreen.renameKey,
                  onPressed: _rename,
                  tooltip: 'Rename group',
                  iconSize: 20,
                  color: c.ink2,
                  constraints: const BoxConstraints(
                      minWidth: AppTouch.iosMin, minHeight: AppTouch.iosMin),
                  icon: const Icon(Icons.edit_outlined),
                ),
            ],
          ),
        ),
        Text(
          'Private group · $count ${count == 1 ? 'rider' : 'riders'}',
          textAlign: TextAlign.center,
          style: AppTypography.callout.copyWith(color: c.ink2),
        ),
        const SizedBox(height: AppSpacing.lg),
        Divider(height: 1, thickness: 1, color: c.rule),
        _ActionRow(
          key: ChatGroupInfoScreen.addKey,
          icon: Icons.person_add_alt_1_outlined,
          label: 'Add buddies',
          onTap: _add,
        ),
        Divider(height: 1, thickness: 1, color: c.rule),
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xxs),
          child: Text(
            'In this group',
            style: AppTypography.footnote
                .copyWith(color: c.ink2, fontWeight: FontWeight.w700),
          ),
        ),
        for (final member in members) _memberRow(member, c),
        const SizedBox(height: AppSpacing.md),
        Divider(height: 1, thickness: 1, color: c.rule),
        _ActionRow(
          key: ChatGroupInfoScreen.leaveKey,
          icon: Icons.logout_rounded,
          label: 'Leave group',
          color: c.bad,
          onTap: _leave,
        ),
        Divider(height: 1, thickness: 1, color: c.rule),
      ],
    );
  }

  Widget _memberRow(Map member, FlettraColors c) {
    final id = '${member['id']}';
    final me = id == _myId;
    final maker = id == _makerId;
    final name = userName(member, fallback: 'Rider');
    final shown = me ? '$name (you)' : name;
    final canRemove = _iMadeIt && !me;

    return Semantics(
      button: !me,
      label: maker ? '$shown, made the group' : shown,
      excludeSemantics: !canRemove,
      child: InkWell(
        onTap: me ? null : () => _openRider(member),
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.only(left: AppSpacing.md, right: AppSpacing.xxs),
          child: Row(
            children: [
              Avatar(size: 40, name: name, imageUrl: userPicture(member)),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      shown,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong.copyWith(color: c.ink),
                    ),
                    if (maker)
                      Text('Made the group',
                          style:
                              AppTypography.footnote.copyWith(color: c.ink2)),
                  ],
                ),
              ),
              if (canRemove)
                IconButton(
                  key: ChatGroupInfoScreen.removeKey(id),
                  onPressed: () => _remove(member),
                  tooltip: 'Remove $name',
                  iconSize: 20,
                  color: c.ink3,
                  constraints: const BoxConstraints(
                      minWidth: AppTouch.iosMin, minHeight: AppTouch.iosMin),
                  icon: const Icon(Icons.person_remove_outlined),
                )
              else
                const SizedBox(width: AppSpacing.sm),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ink = color ?? c.ink;
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: Row(
          children: [
            Icon(icon, size: 22, color: ink),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(label,
                  style: AppTypography.bodyStrong.copyWith(color: ink)),
            ),
          ],
        ),
      ),
    );
  }
}

/// The rename sheet. Pops the new name once the server has it.
class _RenameSheet extends StatefulWidget {
  const _RenameSheet({required this.current, required this.save});

  final String current;
  final Future<dynamic> Function(String name) save;

  @override
  State<_RenameSheet> createState() => _RenameSheetState();
}

class _RenameSheetState extends State<_RenameSheet> {
  late final TextEditingController _name =
      TextEditingController(text: widget.current);

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String get _tidy => tidyGroupName(_name.text);

  Future<bool> _save() async {
    try {
      await widget.save(_tidy);
      return true;
    } catch (e) {
      if (mounted) {
        showError(context,
            serverMessage(e, fallback: "Couldn't rename the group. Try again."));
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final changed = _tidy.isNotEmpty && _tidy != widget.current;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Rename group',
                  style: AppTypography.title.copyWith(color: c.ink)),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _name,
                autofocus: true,
                maxLength: 60,
                textCapitalization: TextCapitalization.sentences,
                style: AppTypography.body.copyWith(color: c.ink),
                decoration: const InputDecoration(
                    hintText: 'Group name', counterText: ''),
              ),
              const SizedBox(height: AppSpacing.md),
              AnswerButton(
                label: 'Save',
                doneLabel: 'Saved',
                onPressed: changed ? _save : null,
                onDone: () {
                  if (mounted) Navigator.pop(context, _tidy);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
