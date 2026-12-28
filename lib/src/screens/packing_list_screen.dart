import 'package:dio/dio.dart' show DioException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/api_packing.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/avatar.dart';
import '../widgets/confirm_action_sheet.dart';
import '../widgets/motion.dart';
import '../widgets/settle/pill_button.dart';
import '../widgets/skeleton.dart';
import '../services/usage_data.dart';

/// A ride's shared packing list, for the riders on it.
///
/// "One for the group" holds the things the group needs one of: a rider says
/// "I'll bring it" and their name goes on it. "Everyone brings" holds what
/// each rider packs for themselves, ticked off one by one. Every change shows
/// the list the server answers with, so two riders never see different lists
/// for long.
class PackingListScreen extends StatefulWidget {
  const PackingListScreen({
    super.key,
    required this.rideId,
    this.rideName,
    this.initial,
    this.source,
  });

  final String rideId;

  /// Shown under the title with the rider count.
  final String? rideName;

  /// A list already read by the ride's page, shown while this one loads.
  final PackingList? initial;

  /// Null uses the server; a test passes its own.
  final PackingSource? source;

  static const String groupTitle = 'One for the group';
  static const String everyoneTitle = 'Everyone brings';
  static const String loadFailed = "Couldn't load the packing list.";
  static const String changeFailed =
      "Couldn't update the packing list. Please try again.";
  static const String justTaken = 'Someone just took that one.';
  static const String gone = 'That is no longer on the list.';
  static const String emptyTitle = 'Nothing on the list yet';
  static const String emptyLine =
      'Add what the group needs one of, and what everyone should pack.';

  @override
  State<PackingListScreen> createState() => _PackingListScreenState();
}

class _PackingListScreenState extends State<PackingListScreen> {
  late final PackingSource _source =
      widget.source ?? PackingSource.api(widget.rideId);

  PackingList? _list;
  bool _failed = false;

  /// Items with a change on its way to the server.
  final Set<String> _busy = {};

  /// A tick shown before the server answers, by item id.
  final Map<String, bool> _ticking = {};

  /// Remove buttons are showing.
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.packingList);
    _list = widget.initial;
    _load();
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final list = await _source.load();
      if (!mounted) return;
      setState(() {
        _take(list);
        _failed = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (_list == null) {
        setState(() => _failed = true);
      } else {
        // The list on screen stays; say the refresh did not go through.
        showError(context,
            isServerUnreachable(e) ? serverUnreachableMessage : PackingListScreen.loadFailed);
      }
    }
  }

  void _take(PackingList list) {
    _list = list;
    if (!list.canRemoveAny) _editing = false;
  }

  /// Runs one change on [itemId] and shows the list it answers with.
  Future<void> _change(String itemId, Future<PackingList> Function() run,
      {bool claiming = false}) async {
    if (_busy.contains(itemId)) return;
    setState(() => _busy.add(itemId));
    try {
      final list = await run();
      if (!mounted) return;
      setState(() {
        _busy.remove(itemId);
        _ticking.remove(itemId);
        _take(list);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy.remove(itemId);
        _ticking.remove(itemId);
      });
      final status = e is DioException ? e.response?.statusCode : null;
      if (claiming && status == 409) {
        showError(context, PackingListScreen.justTaken);
        await _load();
      } else if (status == 404) {
        showError(context, PackingListScreen.gone);
        await _load();
      } else {
        showError(context,
            isServerUnreachable(e) ? serverUnreachableMessage : PackingListScreen.changeFailed);
      }
    }
  }

  void _claim(PackingItem item) {
    Haptic.light();
    _change(item.id, () => _source.claim(item.id), claiming: true);
  }

  void _release(PackingItem item) {
    Haptic.light();
    _change(item.id, () => _source.release(item.id));
  }

  void _tick(PackingItem item, bool checked) {
    if (_busy.contains(item.id)) return;
    Haptic.selection();
    setState(() => _ticking[item.id] = checked);
    _change(item.id, () => _source.check(item.id, checked));
  }

  Future<void> _remove(PackingItem item) async {
    PackingList? after;
    final removed = await showConfirmActionSheet(
      context,
      title: 'Remove "${item.label}"?',
      lines: [
        item.scope == PackingScope.shared
            ? 'It comes off the list for every rider, along with who was bringing it.'
            : "It comes off the list for every rider, along with everyone's ticks.",
      ],
      confirmLabel: 'Remove',
      cancelLabel: 'Keep it',
      onConfirm: () async => after = await _source.remove(item.id),
      failure: "Couldn't remove it. Please try again.",
    );
    final list = after;
    if (!removed || list == null || !mounted) return;
    setState(() => _take(list));
  }

  Future<void> _add() async {
    final list = await showModalBottomSheet<PackingList>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.c.surfaceRaised,
      builder: (_) => AddPackingItemSheet(add: _source.add),
    );
    if (list == null || !mounted) return;
    setState(() => _take(list));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final list = _list;
    final name = widget.rideName?.trim();
    final under = [
      if (name != null && name.isNotEmpty) name,
      if (list != null && list.riderCount > 0)
        '${list.riderCount} ${list.riderCount == 1 ? 'rider' : 'riders'}',
    ].join(' · ');
    return Scaffold(
      backgroundColor: c.surfaceSunken,
      appBar: AppBar(
        backgroundColor: c.surfaceSunken,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Packing list',
                style: AppTypography.title.copyWith(color: c.ink)),
            if (under.isNotEmpty)
              Text(under,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.footnote.copyWith(color: c.ink2)),
          ],
        ),
        actions: [
          if (list != null && list.canRemoveAny)
            TextButton(
              key: const Key('packing-edit'),
              onPressed: () => setState(() => _editing = !_editing),
              child: Text(_editing ? 'Done' : 'Edit',
                  style: AppTypography.bodyStrong.copyWith(color: c.ink)),
            ),
          const SizedBox(width: AppSpacing.xxs),
        ],
      ),
      body: SafeArea(
        top: false,
        child: list == null
            ? (_failed ? _LoadFailed(onRetry: _load) : const _Loading())
            : RouteRefresh(
                onRefresh: _load,
                child: _body(c, list),
              ),
      ),
    );
  }

  Widget _body(FlettraColors c, PackingList list) {
    final shared = list.shared;
    final everyone = list.everyone;
    final addButton = list.isFull
        ? Text(
            'The list is full at ${list.maxItems} things. Remove one to add another.',
            textAlign: TextAlign.center,
            style: AppTypography.footnote.copyWith(color: c.ink2))
        : PillButton(
            key: const Key('packing-add'),
            label: 'Add something',
            style: PillStyle.outline,
            onTap: _add,
          );
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, 0, AppSpacing.md, AppSpacing.lg),
      children: [
        if (list.items.isEmpty) ...[
          const SizedBox(height: AppSpacing.xxl),
          Icon(Icons.backpack_outlined, size: 36, color: c.ink3),
          const SizedBox(height: AppSpacing.sm),
          Text(PackingListScreen.emptyTitle,
              textAlign: TextAlign.center,
              style: AppTypography.heading.copyWith(color: c.ink)),
          const SizedBox(height: AppSpacing.xxs),
          Text(PackingListScreen.emptyLine,
              textAlign: TextAlign.center,
              style: AppTypography.callout.copyWith(color: c.ink2)),
          const SizedBox(height: AppSpacing.lg),
        ],
        if (shared.isNotEmpty) ...[
          _SectionHeader(
              title: PackingListScreen.groupTitle, note: list.sharedLine),
          _Group(children: [
            for (final item in shared)
              _SharedRow(
                key: ValueKey('packing-${item.id}'),
                item: item,
                busy: _busy.contains(item.id),
                onClaim: () => _claim(item),
                onRelease: () => _release(item),
                onRemove:
                    _editing && item.canRemove ? () => _remove(item) : null,
              ),
          ]),
        ],
        if (everyone.isNotEmpty) ...[
          _SectionHeader(
              title: PackingListScreen.everyoneTitle, note: _mineLine(list)),
          _Group(children: [
            for (final item in everyone)
              _EveryoneRow(
                key: ValueKey('packing-${item.id}'),
                item: item,
                checked: _ticking[item.id] ?? item.checked,
                riderCount: list.riderCount,
                onChanged: (v) => _tick(item, v),
                onRemove:
                    _editing && item.canRemove ? () => _remove(item) : null,
              ),
          ]),
        ],
        const SizedBox(height: AppSpacing.md),
        addButton,
      ],
    );
  }

  /// "You: 2 of 4", counting a tick that is still on its way.
  String _mineLine(PackingList list) {
    final everyone = list.everyone;
    final mine =
        everyone.where((item) => _ticking[item.id] ?? item.checked).length;
    return 'You: $mine of ${everyone.length}';
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.note});

  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final note = this.note;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.xxs, AppSpacing.md, AppSpacing.xxs, AppSpacing.xs),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.sm,
        children: [
          Semantics(
            header: true,
            child: Text(title,
                style: AppTypography.heading
                    .copyWith(color: c.ink, fontWeight: FontWeight.w700)),
          ),
          if (note != null)
            Text(note, style: AppTypography.footnote.copyWith(color: c.ink2)),
        ],
      ),
    );
  }
}

/// One card holding a section's rows, with a hairline between them.
class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      decoration:
          BoxDecoration(color: c.surface, borderRadius: AppRadius.panelR),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(height: 1, thickness: 1, indent: AppSpacing.md, color: c.rule),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _RemoveButton extends StatelessWidget {
  const _RemoveButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return IconButton(
      tooltip: 'Remove $label',
      constraints: const BoxConstraints(
          minWidth: AppTouch.min, minHeight: AppTouch.min),
      padding: EdgeInsets.zero,
      icon: Icon(Icons.remove_circle_outline_rounded, color: c.bad, size: 22),
      onPressed: onTap,
    );
  }
}

class _SharedRow extends StatelessWidget {
  const _SharedRow({
    super.key,
    required this.item,
    required this.busy,
    required this.onClaim,
    required this.onRelease,
    required this.onRemove,
  });

  final PackingItem item;
  final bool busy;
  final VoidCallback onClaim;
  final VoidCallback onRelease;

  /// Null hides the remove button.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final claimer = item.claimedBy;
    final Widget action;
    if (item.claimedByMe) {
      action = _ClaimChip(
        key: Key('packing-mine-${item.id}'),
        label: 'You',
        mine: true,
        busy: busy,
        semantics: 'You are bringing ${item.label}. Tap to give it back',
        onTap: onRelease,
      );
    } else if (claimer != null) {
      action = _ClaimChip(
        label: claimer.firstName,
        picture: claimer.profilePicture,
        fullName: claimer.name,
        mine: false,
        busy: false,
        semantics: '${claimer.firstName} is bringing ${item.label}',
        onTap: null,
      );
    } else {
      action = PillButton(
        key: Key('packing-claim-${item.id}'),
        label: "I'll bring it",
        style: PillStyle.outline,
        compact: true,
        busy: busy,
        onTap: onClaim,
      );
    }
    final remove = onRemove;
    return Padding(
      padding: EdgeInsets.only(
          left: AppSpacing.md, right: remove == null ? AppSpacing.sm : 0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppTouch.min + 8),
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              Expanded(
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: Text(item.label,
                      style: AppTypography.body.copyWith(color: c.ink)),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              // Never more than half the row: it shrinks before the name of
              // the thing is squeezed out.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * 0.5),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: action,
                ),
              ),
              if (remove != null)
                _RemoveButton(label: item.label, onTap: remove),
            ],
          ),
        ),
      ),
    );
  }
}

/// Who is bringing a shared item. Mine is filled and can be tapped to give
/// the item back; another rider's is quiet.
class _ClaimChip extends StatelessWidget {
  const _ClaimChip({
    super.key,
    required this.label,
    required this.mine,
    required this.busy,
    required this.semantics,
    required this.onTap,
    this.picture,
    this.fullName,
  });

  final String label;
  final bool mine;
  final bool busy;
  final String semantics;
  final VoidCallback? onTap;
  final String? picture;
  final String? fullName;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fg = mine ? c.onHighlight : c.ink;
    final chip = Container(
      constraints: const BoxConstraints(minHeight: 32),
      padding: EdgeInsets.only(
          left: mine ? AppSpacing.sm : AppSpacing.xxs,
          right: AppSpacing.sm,
          top: AppSpacing.xxs,
          bottom: AppSpacing.xxs),
      decoration: BoxDecoration(
        // Lime as a fill for "this one is yours".
        color: mine ? c.highlight : c.surfaceSunken,
        borderRadius: AppRadius.pillR,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: fg),
            )
          else if (mine)
            Icon(Icons.check_rounded, size: 16, color: fg)
          else
            Avatar(size: 24, imageUrl: picture, name: fullName ?? label),
          const SizedBox(width: AppSpacing.xxs + 2),
          Text(label,
              style: AppTypography.callout
                  .copyWith(color: fg, fontWeight: FontWeight.w700)),
        ],
      ),
    );
    return Semantics(
      button: onTap != null,
      label: semantics,
      excludeSemantics: true,
      child: onTap == null
          ? chip
          : Pressable(
              onTap: busy ? null : onTap,
              scale: 0.95,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppTouch.min),
                child: Center(widthFactor: 1, child: chip),
              ),
            ),
    );
  }
}

class _EveryoneRow extends StatelessWidget {
  const _EveryoneRow({
    super.key,
    required this.item,
    required this.checked,
    required this.riderCount,
    required this.onChanged,
    required this.onRemove,
  });

  final PackingItem item;

  /// My tick as shown, which may be ahead of the server's.
  final bool checked;
  final int riderCount;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final remove = onRemove;
    // The count moves with my own tick while the server catches up.
    final count = item.checkedCount +
        (checked == item.checked ? 0 : (checked ? 1 : -1));
    final others = riderCount > 1 && count > 0
        ? '$count of $riderCount'
        : null;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            checked: checked,
            label: item.label,
            hint: others == null ? null : '$others riders have packed it',
            excludeSemantics: true,
            child: Pressable(
              key: Key('packing-tick-${item.id}'),
              onTap: () => onChanged(!checked),
              scale: 0.99,
              child: Container(
                color: Colors.transparent,
                constraints:
                    const BoxConstraints(minHeight: AppTouch.min + 8),
                padding: EdgeInsets.only(
                    left: AppSpacing.md,
                    right: remove == null ? AppSpacing.md : 0),
                child: Row(
                  children: [
                    _TickBox(checked: checked),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.xs),
                        child: Text(item.label,
                            style: AppTypography.body.copyWith(
                              color: checked ? c.ink2 : c.ink,
                              decoration: checked
                                  ? TextDecoration.lineThrough
                                  : TextDecoration.none,
                              decorationColor: c.ink3,
                            )),
                      ),
                    ),
                    if (others != null) ...[
                      const SizedBox(width: AppSpacing.xs),
                      Text(others,
                          style: AppTypography.footnote
                              .copyWith(color: c.ink3)),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        if (remove != null) _RemoveButton(label: item.label, onTap: remove),
      ],
    );
  }
}

class _TickBox extends StatelessWidget {
  const _TickBox({required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AnimatedContainer(
      duration:
          prefersReducedMotion(context) ? Duration.zero : AppDuration.fast,
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: checked ? c.solid : Colors.transparent,
        borderRadius: AppRadius.chipR,
        border: Border.all(color: checked ? c.solid : c.ink3, width: 1.5),
      ),
      child: checked
          ? Icon(Icons.check_rounded, size: 18, color: c.onSolid)
          : null,
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget block(double height) => Container(
          height: height,
          decoration:
              BoxDecoration(color: c.surface, borderRadius: AppRadius.panelR),
        );
    return Semantics(
      label: 'Loading the packing list',
      child: SkeletonGroup(
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.md),
          children: [
            const SkeletonLine(widthFactor: 0.5, height: 16),
            const SizedBox(height: AppSpacing.sm),
            block(224),
            const SizedBox(height: AppSpacing.lg),
            const SkeletonLine(widthFactor: 0.4, height: 16),
            const SizedBox(height: AppSpacing.sm),
            block(224),
          ],
        ),
      ),
    );
  }
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 32, color: c.ink3),
            const SizedBox(height: AppSpacing.sm),
            Text(PackingListScreen.loadFailed,
                textAlign: TextAlign.center,
                style: AppTypography.body.copyWith(color: c.ink2)),
            const SizedBox(height: AppSpacing.sm),
            PillButton(
              label: 'Try again',
              style: PillStyle.outline,
              compact: true,
              onTap: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

/// "Add something": the thing's name and which part of the list it goes in.
/// Answers the list as the server holds it afterwards.
class AddPackingItemSheet extends StatefulWidget {
  const AddPackingItemSheet({super.key, required this.add});

  final Future<PackingList> Function(String label, PackingScope scope) add;

  @override
  State<AddPackingItemSheet> createState() => _AddPackingItemSheetState();
}

class _AddPackingItemSheetState extends State<AddPackingItemSheet> {
  final TextEditingController _label = TextEditingController();
  PackingScope _scope = PackingScope.shared;
  bool _busy = false;
  String? _failed;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final label = tidyPackingLabel(_label.text);
    if (_busy) return;
    if (label.isEmpty) {
      setState(() => _failed = 'Give it a name first.');
      return;
    }
    setState(() {
      _busy = true;
      _failed = null;
    });
    try {
      final list = await widget.add(label, _scope);
      if (mounted) Navigator.of(context).pop(list);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        // The server's own words are plain here: "That is already on the
        // list", "A packing list can hold 60 items".
        _failed = isServerUnreachable(e)
            ? serverUnreachableMessage
            : serverMessage(e, fallback: "Couldn't add it. Please try again.");
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final failed = _failed;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Add something',
                  style: AppTypography.title.copyWith(color: c.ink)),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: const Key('packing-label'),
                controller: _label,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  LengthLimitingTextInputFormatter(packingLabelMax),
                ],
                onSubmitted: (_) => _submit(),
                onChanged: (_) {
                  if (_failed != null) setState(() => _failed = null);
                },
                style: AppTypography.body.copyWith(color: c.ink),
                decoration: InputDecoration(
                  hintText: 'For example, a tyre inflator',
                  hintStyle: AppTypography.body.copyWith(color: c.ink3),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final (scope, title, line) in const [
                (
                  PackingScope.shared,
                  PackingListScreen.groupTitle,
                  'One rider brings it'
                ),
                (
                  PackingScope.everyone,
                  PackingListScreen.everyoneTitle,
                  'Each rider ticks their own'
                ),
              ])
                _ScopeChoice(
                  key: Key('packing-scope-${scope.wire}'),
                  title: title,
                  line: line,
                  selected: _scope == scope,
                  onTap: () => setState(() => _scope = scope),
                ),
              if (failed != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Semantics(
                  liveRegion: true,
                  child: Text(failed,
                      style: AppTypography.callout.copyWith(color: c.bad)),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              PillButton(
                key: const Key('packing-add-confirm'),
                label: 'Add to the list',
                busy: _busy,
                onTap: _busy ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScopeChoice extends StatelessWidget {
  const _ScopeChoice({
    super.key,
    required this.title,
    required this.line,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String line;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      label: '$title. $line',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.99,
        child: Container(
          color: Colors.transparent,
          constraints: const BoxConstraints(minHeight: AppTouch.min + 4),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 22,
                color: selected ? c.brand : c.ink3,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title,
                        style:
                            AppTypography.bodyStrong.copyWith(color: c.ink)),
                    Text(line,
                        style:
                            AppTypography.footnote.copyWith(color: c.ink2)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
