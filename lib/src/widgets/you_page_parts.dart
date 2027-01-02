import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/ride_status.dart';
import '../utils/rider_stats.dart' show formatCount;
import '../utils/user_display.dart' show looksEncrypted;
import 'motion.dart';
import 'ride_cover.dart';
import 'test_ride_mark.dart';

/// Pieces of the signed-in rider's own page (You), kept apart from the
/// screen's state so each can be pumped and checked on its own.

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

// ─── Words ───────────────────────────────────────────────────────────────────

/// "Chennai · Riding since Mar 2024", built only from what the profile holds.
///
/// The city is the first part of the saved place ("Chennai, Tamil Nadu" →
/// "Chennai"). Either half is left out when it is missing, and the line is
/// empty when both are.
String youMetaLine(Map<String, dynamic>? user) {
  final place = '${user?['location'] ?? ''}'.trim();
  final city = place.split(',').first.trim();
  final joined = DateTime.tryParse('${user?['createdAt'] ?? ''}')?.toLocal();
  return [
    if (city.isNotEmpty && !looksEncrypted(city)) city,
    if (joined != null) 'Riding since ${_months[joined.month - 1]} ${joined.year}',
  ].join(' · ');
}

/// The member level's name for a subscription plan.
String memberLevelName(String plan) => switch (plan.toLowerCase()) {
      'premium' => 'Sage Elite',
      'basic' => 'Road Ranger',
      'enterprise' => 'Legend Status',
      _ => 'Flettra Explorer',
    };

/// "10–18 Dec", "28 Nov – 2 Dec", "30 Dec 2026 – 2 Jan 2027" or "14 Nov":
/// the ride's dates, with the month and year said once where they are shared.
String rideDatesLabel(Map<String, dynamic> ride) {
  final leave = DateTime.tryParse('${ride['departureDate'] ?? ''}')?.toLocal();
  final back = DateTime.tryParse('${ride['arrivalDate'] ?? ''}')?.toLocal();
  if (leave == null) return '';
  String day(DateTime d, {bool year = false}) =>
      '${d.day} ${_months[d.month - 1]}${year ? ' ${d.year}' : ''}';
  final thisYear = DateTime.now().year;
  if (back == null ||
      (back.year == leave.year &&
          back.month == leave.month &&
          back.day == leave.day) ||
      back.isBefore(leave)) {
    return day(leave, year: leave.year != thisYear);
  }
  if (leave.year != back.year) {
    return '${day(leave, year: true)} – ${day(back, year: true)}';
  }
  final showYear = leave.year != thisYear;
  if (leave.month == back.month) {
    return '${leave.day}–${day(back, year: showYear)}';
  }
  return '${day(leave)} – ${day(back, year: showYear)}';
}

/// "Chennai to Jaisalmer · 10–18 Dec", with whichever parts the ride has.
String rideRouteLine(Map<String, dynamic> ride) {
  final origin = '${ride['origin'] ?? ''}'.trim().split(',').first.trim();
  final dest = '${ride['destination'] ?? ''}'.trim().split(',').first.trim();
  final route = [
    if (origin.isNotEmpty) origin,
    if (dest.isNotEmpty) dest,
  ].join(' to ');
  final dates = rideDatesLabel(ride);
  return [
    if (route.isNotEmpty) route,
    if (dates.isNotEmpty) dates,
  ].join(' · ');
}

// ─── Status chip ─────────────────────────────────────────────────────────────

enum YouRideStatus { upcoming, onRoad, resting, paused, completed, cancelled }

YouRideStatus youRideStatus(Map<String, dynamic> ride) {
  if (rideIsResting(ride)) return YouRideStatus.resting;
  if ('${ride['status'] ?? ''}'.toLowerCase() == 'paused') {
    return YouRideStatus.paused;
  }
  if (rideIsOnRoad(ride)) return YouRideStatus.onRoad;
  return switch ('${ride['status'] ?? ''}'.toLowerCase()) {
    'completed' => YouRideStatus.completed,
    'cancelled' || 'canceled' => YouRideStatus.cancelled,
    _ => YouRideStatus.upcoming,
  };
}

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status});

  final YouRideStatus status;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (label, fg, bg) = switch (status) {
      YouRideStatus.upcoming => ('Upcoming', c.route, c.routeWash),
      YouRideStatus.onRoad => ('On the road', c.ok, c.okWash),
      YouRideStatus.resting => ('Resting', c.warn, c.warnWash),
      YouRideStatus.paused => ('Paused', c.warn, c.warnWash),
      YouRideStatus.completed => ('Completed', c.ok, c.okWash),
      YouRideStatus.cancelled => ('Cancelled', c.bad, c.badWash),
    };
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: AppRadius.pillR),
      child: Text(label,
          maxLines: 1, style: AppTypography.caption.copyWith(color: fg)),
    );
  }
}

// ─── Stats strip ─────────────────────────────────────────────────────────────

/// Rides, km ridden and points in one recessed block. Tapping it opens the
/// full numbers.
class YouStatsStrip extends StatelessWidget {
  const YouStatsStrip({
    super.key,
    required this.rides,
    required this.km,
    required this.points,
    required this.onTap,
  });

  final int rides;
  final int km;
  final int points;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget figure(int value, String label) => Expanded(
          child: Column(
            children: [
              Text(formatCount(value),
                  maxLines: 1,
                  style: AppTypography.title.copyWith(color: c.ink)),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.footnote.copyWith(color: c.ink2)),
            ],
          ),
        );
    Widget rule() => Container(width: 1, height: 26, color: c.rule);

    return Semantics(
      button: true,
      label: '${formatCount(rides)} rides, ${formatCount(km)} km ridden, '
          '${formatCount(points)} points. Your stats',
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          padding: const EdgeInsets.fromLTRB(
              0, AppSpacing.sm, AppSpacing.xxs, AppSpacing.sm),
          decoration: BoxDecoration(
            color: c.surfaceSunken,
            borderRadius: AppRadius.cardR,
          ),
          child: Row(
            children: [
              figure(rides, 'Rides'),
              rule(),
              figure(km, 'km ridden'),
              rule(),
              figure(points, 'Points'),
              Icon(Icons.chevron_right_rounded, size: 20, color: c.ink3),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Segmented control ───────────────────────────────────────────────────────

/// Posts, Rides and Buddies: a recessed track with the chosen one raised.
///
/// It follows [controller], so a swipe between the lists moves it too.
class YouSegments extends StatelessWidget {
  const YouSegments({
    super.key,
    required this.controller,
    required this.labels,
  });

  final TabController controller;
  final List<String> labels;

  /// The height the control takes, its gaps included. Each segment's tap area
  /// is this tall, which keeps it over the 48-pt minimum.
  static const double height = 56;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ColoredBox(
      color: c.surface,
      child: Padding(
        padding: AppSpacing.screenH,
        child: Stack(
          children: [
            Positioned.fill(
              top: AppSpacing.xxs + 2,
              bottom: AppSpacing.xxs + 2,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.surfaceSunken,
                  borderRadius: AppRadius.pillR,
                ),
              ),
            ),
            AnimatedBuilder(
              animation: controller,
              builder: (context, _) => Row(
                children: [
                  for (var i = 0; i < labels.length; i++)
                    Expanded(child: _segment(context, i)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _segment(BuildContext context, int i) {
    final c = context.c;
    final selected = controller.index == i;
    void press() => controller.animateTo(i);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: labels[i],
      onTap: press,
      excludeSemantics: true,
      child: Pressable(
        onTap: press,
        haptic: false,
        scale: 0.98,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(
                vertical: AppSpacing.xxs + 5, horizontal: 3),
            child: AnimatedContainer(
              duration: AppDuration.base,
              curve: Curves.easeOut,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected
                    ? c.surfaceRaised
                    : c.surfaceRaised.withValues(alpha: 0),
                borderRadius: AppRadius.pillR,
                border: Border.all(
                    color: selected ? c.rule : c.rule.withValues(alpha: 0)),
              ),
              // Four labels share a 320-pt phone at large text: a long one
              // shrinks a little rather than being cut off.
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    labels[i],
                    maxLines: 1,
                    style: AppTypography.callout.copyWith(
                      fontWeight: FontWeight.w600,
                      color: selected ? c.ink : c.ink2,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pins [YouSegments] under the page's top row once the header has scrolled
/// away.
class YouSegmentsDelegate extends SliverPersistentHeaderDelegate {
  const YouSegmentsDelegate(this.segments);
  final YouSegments segments;

  @override
  double get minExtent => YouSegments.height;
  @override
  double get maxExtent => YouSegments.height;

  @override
  Widget build(
          BuildContext context, double shrinkOffset, bool overlapsContent) =>
      segments;

  @override
  bool shouldRebuild(YouSegmentsDelegate oldDelegate) =>
      oldDelegate.segments.controller != segments.controller;
}

// ─── Ride row ────────────────────────────────────────────────────────────────

/// One of your rides: cover, name, where and when, and how it stands.
class YouRideRow extends StatelessWidget {
  const YouRideRow({
    super.key,
    required this.ride,
    this.onTap,
    this.first = false,
    this.heroTag,
  });

  final Map<String, dynamic> ride;
  final VoidCallback? onTap;

  /// Wraps the cover in a `Hero` with this tag, so it travels to the ride
  /// page this row opens.
  final String? heroTag;

  /// The first row has no hairline above it.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final rejected = '${ride['adminStatus'] ?? 'active'}' == 'rejected';
    final reason = '${ride['adminRejectionReason'] ?? ''}'.trim();
    final rawName = '${ride['name'] ?? ride['title'] ?? ''}'.trim();
    final name = rawName.isEmpty || rawName == 'null' ? 'Ride' : rawName;
    final line = rideRouteLine(ride);

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          _cover(),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WithTestMark(
                  ride: ride,
                  child: Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                ),
                if (line.isNotEmpty)
                  Text(line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.footnote.copyWith(color: c.ink2)),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          if (!rejected) StatusChip(status: youRideStatus(ride)),
        ],
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        border: first
            ? null
            : Border(top: BorderSide(color: c.ruleSoft)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (rejected)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs, vertical: AppSpacing.xxs),
                decoration: BoxDecoration(
                    color: c.badWash, borderRadius: AppRadius.chipR),
                child: Row(children: [
                  Icon(Icons.block_rounded, size: 12, color: c.bad),
                  const SizedBox(width: AppSpacing.xxs),
                  Text('Removed by admin',
                      style: AppTypography.caption.copyWith(color: c.bad)),
                  if (reason.isNotEmpty) ...[
                    Text('  ·  ',
                        style: AppTypography.caption.copyWith(color: c.bad)),
                    Expanded(
                      child: Text(reason,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(
                              color: c.bad, fontWeight: FontWeight.w500)),
                    ),
                  ],
                ]),
              ),
            ),
          Opacity(
            opacity: rejected ? 0.6 : 1,
            child: onTap == null || rejected
                ? row
                : Pressable(onTap: onTap, child: row),
          ),
        ],
      ),
    );
  }

  Widget _cover() {
    final cover = ClipRRect(
      borderRadius: AppRadius.cardR,
      child: RideCover(ride: ride, width: 52, height: 52),
    );
    final tag = heroTag;
    return tag == null ? cover : cardCoverHero(tag: tag, child: cover);
  }
}

// ─── Settings row ────────────────────────────────────────────────────────────

/// A row of the Settings sheet: an icon in a round well, a title, and an
/// optional line under it.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.danger = false,
    this.chevron = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  /// Draws the row in the warning colour, for the one that cannot be undone.
  final bool danger;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final sub = subtitle;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      minVerticalPadding: AppSpacing.xs,
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: danger ? c.badWash : c.surfaceSunken,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 20, color: danger ? c.bad : c.ink),
      ),
      title: Text(title,
          style: AppTypography.bodyStrong
              .copyWith(color: danger ? c.bad : c.ink)),
      subtitle: sub == null
          ? null
          : Text(sub,
              style: AppTypography.footnote.copyWith(color: c.ink2)),
      trailing: chevron
          ? Icon(Icons.chevron_right_rounded, color: c.ink3)
          : null,
      onTap: onTap,
    );
  }
}
