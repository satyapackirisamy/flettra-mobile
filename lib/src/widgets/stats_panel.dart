import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/rider_stats.dart';
import 'motion.dart';
import 'skeleton.dart';

/// The Stats tab on the You page: points and rank, four ride numbers, badges
/// and the routes hosted most.
///
/// It replaces the Analytics screen that sat three taps deep in Settings. That
/// screen drew a "30-day activity" chart from made-up bars and a "money saved"
/// figure that was really the money paid; neither is carried over.
class StatsPanel extends StatelessWidget {
  const StatsPanel({
    super.key,
    required this.stats,
    required this.failed,
    required this.onRetry,
    required this.onOpenLeaderboard,
  });

  /// Null while the numbers are loading, or when loading [failed].
  final RiderStats? stats;
  final bool failed;
  final VoidCallback onRetry;
  final VoidCallback onOpenLeaderboard;

  @override
  Widget build(BuildContext context) {
    final data = stats;
    // The numbers cross-fade in over their skeleton rather than cutting.
    return StateSwitcher(
      child: data == null
          ? (failed ? _Failed(onRetry: onRetry) : const _Loading())
          : _Loaded(data: data, onOpenLeaderboard: onOpenLeaderboard),
    );
  }
}

class _Loaded extends StatelessWidget {
  const _Loaded({required this.data, required this.onOpenLeaderboard});

  final RiderStats data;
  final VoidCallback onOpenLeaderboard;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PointsCard(stats: data, onTap: onOpenLeaderboard),
        const SizedBox(height: AppSpacing.xs),
        _TileRow(
          left: _Tile(
            label: 'Rides',
            value: formatCount(data.totalRides),
            caption: data.completedCaption,
          ),
          right: _Tile(
            label: 'Distance',
            value: data.distanceLabel,
            caption: 'on rides you hosted',
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        _TileRow(
          left: _Tile(
            label: 'Hosted and joined',
            value: '${formatCount(data.hosted)} · ${formatCount(data.joined)}',
            caption: 'hosted · joined',
            semanticValue: '${data.hosted} hosted, ${data.joined} joined',
          ),
          right: _Tile(
            label: 'Rating',
            value: data.ratingLabel,
            caption: data.ratingCaption,
            semanticValue: data.totalRatings > 0
                ? '${data.ratingLabel} ${data.ratingCaption}'
                : 'No ratings yet',
          ),
        ),
        _SectionHeader(
          title: 'Badges',
          trailing: '${data.badgesEarned} of ${data.badges.length}',
        ),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final badge in data.badges) _BadgePill(badge: badge),
          ],
        ),
        const _SectionHeader(title: 'Top routes'),
        if (data.topRoutes.isEmpty)
          Text(
            'Routes you host most will show up here.',
            style: AppTypography.callout.copyWith(color: context.c.ink2),
          )
        else
          for (var i = 0; i < data.topRoutes.length; i++)
            _RouteRow(
              route: data.topRoutes[i],
              last: i == data.topRoutes.length - 1,
            ),
      ],
    );
  }
}

/// Points, rank and how far the next rank is. Opens the leaderboard.
class _PointsCard extends StatelessWidget {
  const _PointsCard({required this.stats, required this.onTap});

  final RiderStats stats;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final rank = stats.rank;
    // The card is the one dark block on the page. Its text is the palette's
    // "on ink" colour, softened for the two supporting lines.
    final soft = c.onStrong.withValues(alpha: 0.72);

    return Semantics(
      button: true,
      container: true,
      excludeSemantics: true,
      label: [
        '${stats.pointsLabel} compass points',
        if (rank != null) 'rank $rank',
        stats.standingLine,
        'Opens the leaderboard',
      ].join('. '),
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        scale: 0.985,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.md,
          ),
          decoration: BoxDecoration(color: c.strong, borderRadius: AppRadius.cardR),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Compass points',
                      style: AppTypography.footnote.copyWith(color: soft),
                    ),
                  ),
                  _RankPill(rank: rank),
                ],
              ),
              const SizedBox(height: AppSpacing.xxs),
              AnimatedCount(
                value: stats.points.toDouble(),
                builder: (context, value) => Text(
                  formatCount(value.round()),
                  style: AppTypography.hero.copyWith(color: c.onStrong),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              _ProgressBar(value: stats.progress),
              const SizedBox(height: AppSpacing.xs),
              Text(
                stats.standingLine,
                style: AppTypography.footnote.copyWith(color: soft),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lime is a fill here, with dark text on it, never a text colour.
class _RankPill extends StatelessWidget {
  const _RankPill({required this.rank});

  final int? rank;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.only(left: 10, right: 4, top: 3, bottom: 3),
      decoration: BoxDecoration(color: c.highlight, borderRadius: AppRadius.pillR),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            rank == null ? 'Leaderboard' : 'Rank $rank',
            style: AppTypography.footnote.copyWith(
              color: c.onHighlight,
              fontWeight: FontWeight.w700,
            ),
          ),
          Icon(Icons.chevron_right_rounded, size: 16, color: c.onHighlight),
        ],
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ClipRRect(
      borderRadius: AppRadius.pillR,
      child: SizedBox(
        height: 6,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: c.onStrong.withValues(alpha: 0.16)),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: value.clamp(0.0, 1.0)),
              duration: prefersReducedMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 550),
              curve: Curves.easeOutCubic,
              builder: (context, shown, _) => FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: shown,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.highlight,
                    borderRadius: AppRadius.pillR,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Two tiles side by side, as tall as the taller of the two.
class _TileRow extends StatelessWidget {
  const _TileRow({required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: left),
          const SizedBox(width: AppSpacing.xs),
          Expanded(child: right),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.value,
    required this.caption,
    this.semanticValue,
  });

  final String label;
  final String value;
  final String caption;

  /// Read out in place of "[value], [caption]" where that would be unclear.
  final String? semanticValue;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '$label: ${semanticValue ?? '$value, $caption'}',
      child: Container(
        padding: AppSpacing.card,
        decoration: BoxDecoration(
          color: c.surfaceSunken,
          borderRadius: AppRadius.cardR,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppTypography.footnote.copyWith(color: c.ink2)),
            const SizedBox(height: AppSpacing.xxs),
            Text(value, style: AppTypography.title.copyWith(color: c.ink)),
            const SizedBox(height: 2),
            Text(caption, style: AppTypography.caption.copyWith(color: c.ink2)),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: AppTypography.heading.copyWith(color: c.ink),
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: AppTypography.footnote.copyWith(color: c.ink2),
            ),
        ],
      ),
    );
  }
}

/// Earned badges are tinted; the rest carry a lock, so the difference never
/// rests on colour alone.
class _BadgePill extends StatelessWidget {
  const _BadgePill({required this.badge});

  final RiderBadge badge;

  static const _icons = <String, IconData>{
    'first_ride': Icons.flag_rounded,
    'road_warrior': Icons.route_rounded,
    'km_100': Icons.straighten_rounded,
    'top_rated': Icons.star_rounded,
    'host': Icons.directions_car_filled_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final earned = badge.earned;
    final ink = earned ? c.brand : c.ink2;

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: earned
          ? '${badge.title} badge, earned'
          : '${badge.title} badge, locked. ${badge.hint}',
      child: Tooltip(
        message: earned ? 'Earned' : badge.hint,
        triggerMode: TooltipTriggerMode.tap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: earned ? c.brandWash : c.surfaceSunken,
            borderRadius: AppRadius.pillR,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                earned
                    ? (_icons[badge.id] ?? Icons.verified_rounded)
                    : Icons.lock_outline_rounded,
                size: 15,
                color: ink,
              ),
              const SizedBox(width: 5),
              // Flexible, so at the largest text size a long title wraps
              // inside the pill instead of running off the screen.
              Flexible(
                child: Text(
                  badge.title,
                  style: AppTypography.footnote.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RouteRow extends StatelessWidget {
  const _RouteRow({required this.route, required this.last});

  final TopRoute route;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: c.surface,
        border: last
            ? null
            : Border(bottom: BorderSide(color: c.ruleSoft)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              route.label,
              style: AppTypography.body.copyWith(color: c.ink),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            route.tripsLabel,
            style: AppTypography.footnote.copyWith(color: c.ink2),
          ),
        ],
      ),
    );
  }
}

/// The panel's own shape while the numbers load: the points card and the
/// four tiles.
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return const SkeletonGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SkeletonBox(height: 132, radius: AppRadius.card),
          SizedBox(height: AppSpacing.xs),
          _SkeletonTiles(),
          SizedBox(height: AppSpacing.xs),
          _SkeletonTiles(),
        ],
      ),
    );
  }
}

class _SkeletonTiles extends StatelessWidget {
  const _SkeletonTiles();

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        Expanded(child: SkeletonBox(height: 84, radius: AppRadius.card)),
        SizedBox(width: AppSpacing.xs),
        Expanded(child: SkeletonBox(height: 84, radius: AppRadius.card)),
      ],
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
      child: Column(
        children: [
          Text(
            "Couldn't load your stats",
            style: AppTypography.bodyStrong.copyWith(color: c.ink),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Check your connection and try again.',
            style: AppTypography.callout.copyWith(color: c.ink2),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}
