import 'package:flutter/material.dart';

import '../services/moderation_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../utils/blocked_riders.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/avatar.dart';
import '../widgets/motion.dart';
import '../widgets/settle/pill_button.dart';
import '../widgets/skeleton.dart';

/// Settings > Account > Blocked riders: everyone this person has blocked, and
/// the one place to let someone back in.
///
/// Unblocking takes the row away at once and offers Undo, which blocks the
/// rider again and puts the row back where it was.
class BlockedRidersScreen extends StatefulWidget {
  const BlockedRidersScreen({super.key, this.source});

  /// Where the list is read and changed. Null uses the server; a test passes
  /// its own.
  final BlockedRidersSource? source;

  /// What the screen says under the list, and nowhere else.
  static const String note =
      "A blocked rider can't message you, send you a buddy request or ask to "
      'join your rides. They are not told.';

  @override
  State<BlockedRidersScreen> createState() => _BlockedRidersScreenState();
}

class _BlockedRidersScreenState extends State<BlockedRidersScreen> {
  late final BlockedRidersSource _source =
      widget.source ?? BlockedRidersSource.api();

  /// Null until the first answer.
  List<BlockedRider>? _riders;
  bool _failed = false;

  /// Riders with an unblock or a block-again on its way: one call each.
  final Set<String> _busy = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Reads the list. What is on screen stays while it reloads.
  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final riders = await _source.load();
      if (!mounted) return;
      setState(() {
        // A rider being unblocked right now is already gone from the screen.
        _riders = [
          for (final r in riders)
            if (!_busy.contains(r.id)) r,
        ];
        _failed = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (_riders == null) {
        setState(() => _failed = true);
      } else {
        showError(
            context,
            serverMessage(e,
                fallback: "Couldn't refresh the list. Try again."));
      }
    }
  }

  void _putBack(BlockedRider rider, int index) {
    final riders = _riders;
    if (riders == null || riders.any((r) => r.id == rider.id)) return;
    setState(() => riders.insert(index.clamp(0, riders.length), rider));
  }

  Future<void> _unblock(BlockedRider rider) async {
    final riders = _riders;
    if (riders == null || _busy.contains(rider.id)) return;
    final index = riders.indexWhere((r) => r.id == rider.id);
    if (index < 0) return;
    _busy.add(rider.id);
    // Take the row away straight off; put it back if the server says no.
    setState(() => riders.removeAt(index));
    try {
      await _source.unblock(rider.id);
    } catch (e) {
      _busy.remove(rider.id);
      if (!mounted) return;
      _putBack(rider, index);
      showError(
          context,
          serverMessage(e,
              fallback: "Couldn't unblock ${rider.name}. Try again."));
      return;
    }
    _busy.remove(rider.id);
    if (!mounted) return;
    // One Undo at a time: the newest unblock is the one on offer.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    showSuccess(
      context,
      '${rider.name} unblocked',
      actionLabel: 'Undo',
      onAction: () => _blockAgain(rider, index),
    );
  }

  /// Undo. The row comes back only once the rider is blocked again.
  Future<void> _blockAgain(BlockedRider rider, int index) async {
    if (_busy.contains(rider.id)) return;
    _busy.add(rider.id);
    try {
      await _source.block(rider.id);
      if (mounted) _putBack(rider, index);
    } catch (e) {
      if (mounted) {
        showError(
            context,
            serverMessage(e,
                fallback: "Couldn't block ${rider.name} again. Try again."));
      }
    } finally {
      _busy.remove(rider.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final riders = _riders;

    final Widget body;
    if (riders == null && !_failed) {
      body = _list(const ValueKey('loading'), [
        Semantics(
          label: 'Loading',
          child: const ListSkeleton(count: 5, avatarSize: 40),
        ),
      ]);
    } else if (riders == null) {
      body = _list(const ValueKey('failed'), [
        _Notice(
          icon: Icons.cloud_off_rounded,
          title: "Couldn't load blocked riders",
          line: 'Check your connection and try again.',
          action:
              ElevatedButton(onPressed: _load, child: const Text('Try again')),
        ),
      ]);
    } else if (riders.isEmpty) {
      body = _list(const ValueKey('empty'), const [
        _Notice(
          icon: Icons.block_outlined,
          title: "You haven't blocked anyone.",
          line:
              'If someone bothers you, open their profile or a post and choose Block.',
        ),
      ]);
    } else {
      body = _list(const ValueKey('list'), [
        for (var i = 0; i < riders.length; i++) ...[
          if (i > 0)
            Divider(
                height: 1,
                indent: AppSpacing.md + 40 + AppSpacing.sm,
                endIndent: AppSpacing.md,
                color: c.rule),
          FadeSlideIn(
            key: ValueKey(riders[i].id),
            index: i.clamp(0, 8),
            child: _BlockedRow(
              rider: riders[i],
              onUnblock: () => _unblock(riders[i]),
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
          child: Text(BlockedRidersScreen.note,
              style: AppTypography.footnote.copyWith(color: c.ink3)),
        ),
      ]);
    }

    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        title: Text('Blocked riders',
            style: AppTypography.title.copyWith(color: c.ink)),
      ),
      body: RouteRefresh(
        onRefresh: _load,
        color: c.brand,
        backgroundColor: c.surfaceRaised,
        child: StateSwitcher(child: body),
      ),
    );
  }

  Widget _list(Key key, List<Widget> children) => ListView(
        key: key,
        physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics()),
        padding: EdgeInsets.only(
            top: AppSpacing.xs,
            bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.xl),
        children: children,
      );
}

/// One blocked rider: who, since when, and the way back.
class _BlockedRow extends StatelessWidget {
  const _BlockedRow({required this.rider, required this.onUnblock});

  final BlockedRider rider;
  final VoidCallback onUnblock;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.xxs, AppSpacing.md, AppSpacing.xxs),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppTouch.min + 8),
        child: Row(
          children: [
            Expanded(
              child: MergeSemantics(
                child: Row(
                  children: [
                    Avatar(
                        size: 40,
                        imageUrl: rider.profilePicture,
                        name: rider.name),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(rider.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyStrong
                                  .copyWith(color: c.ink)),
                          Text(blockedOnLabel(rider.blockedAt),
                              style: AppTypography.footnote
                                  .copyWith(color: c.ink2)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Semantics(
              button: true,
              label: 'Unblock ${rider.name}',
              onTap: onUnblock,
              excludeSemantics: true,
              child: PillButton(
                label: 'Unblock',
                style: PillStyle.outline,
                compact: true,
                onTap: onUnblock,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Nothing to list, or nothing could be read: a round icon, a heading, a
/// line and, for a failure, the way to try again.
class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.title,
    required this.line,
    this.action,
  });

  final IconData icon;
  final String title;
  final String line;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xl, vertical: AppSpacing.xxl),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration:
                BoxDecoration(color: c.surfaceSunken, shape: BoxShape.circle),
            child: Icon(icon, color: c.ink3, size: 32),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(title,
              textAlign: TextAlign.center,
              style: AppTypography.heading.copyWith(color: c.ink)),
          const SizedBox(height: AppSpacing.xxs),
          Text(line,
              textAlign: TextAlign.center,
              style: AppTypography.callout.copyWith(color: c.ink3)),
          if (action != null) ...[
            const SizedBox(height: AppSpacing.lg),
            action!,
          ],
        ],
      ),
    );
  }
}
