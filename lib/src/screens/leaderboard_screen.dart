import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/rider_stats.dart';
import '../widgets/avatar.dart';
import '../widgets/motion.dart';
import '../widgets/skeleton.dart';
import 'rider_profile_screen.dart';
import '../services/usage_data.dart';

/// The riders with the most compass points, opened from the rank on the
/// Stats tab.
///
/// One plain list. The old screen had a podium, and a Weekly / Global switch
/// that changed nothing: the server keeps one all-time board.
class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({
    super.key,
    this.myId,
    this.myRank,
    this.myPoints,
    this.load,
  });

  /// Whose row to mark as "You".
  final String? myId;

  /// The rider's own rank and points, shown under the list when they are not
  /// among the riders listed.
  final int? myRank;
  final int? myPoints;

  /// Where the rows come from. Tests pass their own; the app asks the server.
  final Future<List<dynamic>> Function()? load;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  List<dynamic>? _rows;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.leaderboard);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _rows = null;
      _failed = false;
    });
    try {
      final load = widget.load;
      final List<dynamic> rows;
      if (load != null) {
        rows = await load();
      } else {
        final res = await ApiService().getLeaderboard();
        rows = res.data is List ? res.data as List : const [];
      }
      if (!mounted) return;
      setState(() => _rows = rows);
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          'Leaderboard',
          style: AppTypography.title.copyWith(color: c.ink),
        ),
      ),
      body: StateSwitcher(child: _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    final c = context.c;
    final rows = _rows;

    if (_failed) {
      return _Message(
        key: const ValueKey('failed'),
        title: "Couldn't load the leaderboard",
        detail: 'Check your connection and try again.',
        action: TextButton(onPressed: _load, child: const Text('Try again')),
      );
    }
    if (rows == null) {
      return const ListSkeleton(key: ValueKey('loading'), count: 8);
    }
    if (rows.isEmpty) {
      return const _Message(
        key: ValueKey('empty'),
        title: 'No riders yet',
        detail: 'Riders appear here once they earn compass points.',
      );
    }

    final myId = widget.myId;
    final listed =
        myId != null && rows.any((row) => row is Map && '${row['id']}' == myId);
    final myRank = widget.myRank;
    final showOwnRow = !listed && myRank != null;

    return ListView.builder(
      key: const ValueKey('rows'),
      padding: EdgeInsets.only(
        bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.xl,
      ),
      itemCount: rows.length + 1 + (showOwnRow ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.md,
              AppSpacing.xs,
            ),
            child: Text(
              'Riders with the most compass points',
              style: AppTypography.callout.copyWith(color: c.ink2),
            ),
          );
        }
        if (index > rows.length) {
          return _Row(
            rank: myRank!,
            name: 'You',
            photo: null,
            points: widget.myPoints ?? 0,
            mine: true,
            last: true,
          );
        }

        final row = rows[index - 1];
        final map = row is Map ? row : const {};
        final mine = myId != null && '${map['id']}' == myId;
        final name = '${map['name'] ?? ''}'.trim();
        final riderId = '${map['id'] ?? ''}';
        return FadeSlideIn(
          index: (index - 1).clamp(0, 8),
          child: _Row(
            rank: map['rank'] is int ? map['rank'] as int : index,
            name: mine ? 'You' : (name.isEmpty ? 'Rider' : name),
            avatarName: name,
            photo: map['profilePicture']?.toString(),
            points: map['compassPoints'] is num
                ? (map['compassPoints'] as num).round()
                : 0,
            mine: mine,
            last: index == rows.length && !showOwnRow,
            // A rider's row opens their page. Your own row does not: your
            // page is the You tab you came from.
            onTap: mine || riderId.isEmpty
                ? null
                : () => Navigator.push(
                      context,
                      fadeThroughRoute(RiderProfileScreen(
                        userId: riderId,
                        knownName: name.isEmpty ? null : name,
                      )),
                    ),
          ),
        );
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.rank,
    required this.name,
    required this.photo,
    required this.points,
    required this.mine,
    required this.last,
    this.avatarName,
    this.onTap,
  });

  /// Opens the rider's page. Null for a row that leads nowhere.
  final VoidCallback? onTap;

  final int rank;
  final String name;

  /// The rider's real name for the initials, where [name] reads "You".
  final String? avatarName;
  final String? photo;
  final int points;
  final bool mine;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final top = rank <= 3;
    final strong = top || mine;

    return Semantics(
      container: true,
      excludeSemantics: true,
      button: onTap != null,
      onTap: onTap,
      label: 'Rank $rank, $name, ${formatCount(points)} points',
      child: Pressable(
        onTap: onTap,
        scale: 0.985,
        child: Container(
        constraints: const BoxConstraints(minHeight: AppTouch.min + 8),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: mine ? c.brandWash : c.surface,
          border: last || mine
              ? null
              : Border(bottom: BorderSide(color: c.ruleSoft)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Text(
                '$rank',
                textAlign: TextAlign.center,
                style: AppTypography.bodyStrong.copyWith(
                  color: mine ? c.brand : (top ? c.ink : c.ink2),
                  fontWeight: top || mine ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Avatar(size: 36, imageUrl: photo, name: avatarName ?? name),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                name,
                maxLines: 2,
                style: (strong ? AppTypography.bodyStrong : AppTypography.body)
                    .copyWith(color: c.ink),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              formatCount(points),
              style: (mine ? AppTypography.bodyStrong : AppTypography.body)
                  .copyWith(color: c.ink),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    super.key,
    required this.title,
    required this.detail,
    this.action,
  });

  final String title;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTypography.bodyStrong.copyWith(color: c.ink),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: AppTypography.callout.copyWith(color: c.ink2),
            ),
            if (action != null) ...[
              const SizedBox(height: AppSpacing.sm),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
