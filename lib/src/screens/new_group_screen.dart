import 'package:flutter/material.dart';

import '../services/api_chat_groups.dart';
import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../utils/chat_group.dart';
import '../utils/snackbar_helper.dart';
import '../utils/user_display.dart';
import '../widgets/avatar.dart';
import '../widgets/group_chat_page.dart';
import '../widgets/motion.dart';
import '../widgets/skeleton.dart';
import 'buddies_screen.dart';
import 'chat_groups_screen.dart';

/// New group: a name and the buddies to start it with.
///
/// Only the rider's own buddies can be picked, and they are in at once:
/// there is nothing to accept. On Create the group's chat opens in place of
/// this page, so Back from it leads to the Groups list.
class NewGroupScreen extends StatefulWidget {
  const NewGroupScreen({super.key});

  static const Key nameKey = ValueKey('new-group-name');
  static const Key createKey = ValueKey('new-group-create');

  @override
  State<NewGroupScreen> createState() => _NewGroupScreenState();
}

class _NewGroupScreenState extends State<NewGroupScreen> {
  final ApiService _api = ApiService();
  final TextEditingController _name = TextEditingController();

  List<Map> _buddies = [];
  final Set<String> _picked = {};
  bool _loading = true;
  bool _failed = false;
  Map? _made;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final raw = (await _api.getBuddies()).data;
      final list = raw is List
          ? raw
          : (raw is Map && raw['data'] is List ? raw['data'] as List : const []);
      final buddies = list
          .whereType<Map>()
          .where((b) => b['id'] != null)
          .toList()
        ..sort((a, b) =>
            userName(a).toLowerCase().compareTo(userName(b).toLowerCase()));
      if (!mounted) return;
      setState(() {
        _buddies = buddies;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  String get _title => tidyGroupName(_name.text);

  /// A group holds [chatGroupLimit] riders, the maker among them.
  bool get _full => _picked.length >= chatGroupLimit - 1;

  String? get _notReady {
    if (_title.isEmpty) return 'Name the group';
    if (_picked.isEmpty) return 'Pick buddies to add';
    return null;
  }

  Future<bool> _create() async {
    try {
      final res = await _api.createChatGroup(_title, _picked.toList());
      _made = res.data is Map ? res.data as Map : null;
      return _made != null && '${_made!['id'] ?? ''}'.isNotEmpty;
    } catch (e) {
      if (mounted) {
        showError(
            context, serverMessage(e, fallback: "Couldn't make the group. Try again."));
      }
      return false;
    }
  }

  void _openMade() {
    final made = _made;
    if (!mounted || made == null) return;
    Navigator.pushReplacement(
      context,
      GroupChatPage.route('${made['id']}',
          name: '${made['name'] ?? _title}',
          circleBelow: false,
          chatGroup: true),
    );
  }

  Future<void> _findBuddies() async {
    await Navigator.push(context, fadeThroughRoute(const BuddiesScreen()));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final count = _picked.length;
    final notReady = _notReady;

    return Scaffold(
      backgroundColor: c.surface,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xxs, AppSpacing.xs, AppSpacing.md, AppSpacing.xs),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.maybePop(context),
                    tooltip: 'Close',
                    iconSize: 22,
                    color: c.ink,
                    constraints: const BoxConstraints(
                        minWidth: AppTouch.iosMin, minHeight: AppTouch.iosMin),
                    icon: const Icon(Icons.close_rounded),
                  ),
                  Expanded(
                    child: Text('New group',
                        style: AppTypography.display.copyWith(color: c.ink)),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.sm),
              child: Row(
                children: [
                  const GroupPicture(size: 52),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: TextField(
                      key: NewGroupScreen.nameKey,
                      controller: _name,
                      maxLength: 60,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      style: AppTypography.body.copyWith(color: c.ink),
                      decoration: InputDecoration(
                        hintText: 'Group name',
                        hintStyle: AppTypography.body.copyWith(color: c.ink3),
                        counterText: '',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Text(
                count == 0
                    ? 'Add your buddies'
                    : 'Add your buddies · $count picked',
                style: AppTypography.footnote.copyWith(
                    color: c.ink2, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Expanded(child: _list(c)),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Only the riders in a group can see it. It is never listed or searchable.',
                    textAlign: TextAlign.center,
                    style: AppTypography.footnote.copyWith(color: c.ink2),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AnswerButton(
                    key: NewGroupScreen.createKey,
                    label: 'Create group',
                    disabledLabel: notReady,
                    doneLabel: 'Created',
                    onPressed: notReady == null ? _create : null,
                    onDone: _openMade,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(FlettraColors c) {
    if (_loading) return const ListSkeleton(count: 5, avatarSize: 36);
    if (_failed) {
      return _Note(
        text: "Couldn't load your buddies.",
        action: 'Try again',
        onAction: _load,
      );
    }
    if (_buddies.isEmpty) {
      return _Note(
        text: 'A group is made from your buddies, and you have none yet. '
            'Add riders as buddies first.',
        action: 'Find buddies',
        onAction: _findBuddies,
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      itemCount: _buddies.length,
      itemBuilder: (_, i) {
        final buddy = _buddies[i];
        final id = '${buddy['id']}';
        final name = userName(buddy, fallback: 'Rider');
        final picked = _picked.contains(id);
        // Full: the ones picked can still be dropped, no more can be added.
        final blocked = !picked && _full;

        void toggle() => setState(() {
              if (!_picked.remove(id)) _picked.add(id);
            });

        return Semantics(
          button: true,
          enabled: !blocked,
          checked: picked,
          label: blocked ? '$name, the group is full' : name,
          // The row's own tap is hidden with the rest of it, so a screen
          // reader is given the action here.
          onTap: blocked ? null : toggle,
          excludeSemantics: true,
          child: Pressable(
            onTap: blocked ? null : toggle,
            scale: 0.985,
            haptic: !blocked,
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.ruleSoft)),
              ),
              child: Row(
                children: [
                  Opacity(
                    opacity: blocked ? 0.5 : 1,
                    child: Avatar(
                        size: 36,
                        name: name,
                        imageUrl: buddy['profilePicture']?.toString()),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong
                          .copyWith(color: blocked ? c.ink3 : c.ink),
                    ),
                  ),
                  Icon(
                    picked
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 24,
                    color: picked ? c.brand : c.ink3,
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
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xl, vertical: AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text,
              textAlign: TextAlign.center,
              style: AppTypography.body.copyWith(color: c.ink2)),
          if (action != null) ...[
            const SizedBox(height: AppSpacing.sm),
            TextButton(onPressed: onAction, child: Text(action!)),
          ],
        ],
      ),
    );
  }
}
