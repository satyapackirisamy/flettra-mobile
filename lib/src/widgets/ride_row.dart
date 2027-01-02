import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/money.dart';
import '../utils/ride_filters.dart';
import '../utils/ride_price.dart';
import '../utils/ride_status.dart';
import '../utils/user_display.dart';
import 'motion.dart';
import 'on_road_pill.dart';
import 'ride_cover.dart';
import 'test_ride_mark.dart';

IconData rideModeIcon(Object? ride) => switch (rideMode(ride)) {
      'bike' => Icons.two_wheeler_rounded,
      'bus' => Icons.directions_bus_rounded,
      'train' => Icons.train_rounded,
      _ => Icons.directions_car_rounded,
    };

/// A ride as one compact row: cover, name, route, the facts in a line, and
/// what it asks for. Used by every list of rides.
///
/// [distance] is where it starts from the rider ("Nearby", "12 km"), shown
/// first in the facts line. [query] is what was searched for; the letters that matched are
/// marked in the name and the route. [mine] says the rider posted it.
class RideRow extends StatelessWidget {
  const RideRow({
    super.key,
    required this.ride,
    required this.onTap,
    this.distance,
    this.query = '',
    this.mine = false,
    this.heroTag,
  });

  final Map ride;
  final VoidCallback onTap;
  final String? distance;
  final String query;
  final bool mine;

  /// Wraps the cover in a `Hero` with this tag, so it travels to the ride
  /// page opened from this row (see `openCardRoute`).
  final String? heroTag;

  static const double _thumb = 58;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final rejected = '${ride['adminStatus'] ?? 'active'}' == 'rejected';
    final reason = '${ride['adminRejectionReason'] ?? ''}';
    final date = rideDeparture(ride);
    final title = rideTitle(ride);
    final route = rideRoute(ride);
    // Many rides are simply named after their route. Printing it twice wastes
    // the line, so the title takes both lines instead and loses nothing.
    final namedAfterRoute = title.toLowerCase() == route.toLowerCase();
    final onRoad = rideIsOnRoad(ride);
    // A ride the rider left, still listed because their expenses are in it.
    final left = rideYouLeft(ride);
    final days = rideLengthDays(ride);
    final price = ridePrice(ride);

    final driver = ride['driver'] ?? ride['creator'] ?? ride['host'];
    final hostName = driver is Map ? userName(driver, fallback: '') : '';
    final host = mine ? 'Your ride' : hostName.split(RegExp(r'\s+')).first;
    final agency = driver is Map &&
        (const {'vendor', 'agency'}.contains('${driver['role'] ?? ''}'.toLowerCase()) ||
            driver['isAgency'] == true);

    final facts = [
      rideModeLabel(ride),
      if (onRoad) rideStartedLabel(ride) else if (date != null) DateFormat('d MMM').format(date),
      if (days > 1) '$days days',
      if (host.isNotEmpty) host,
    ].join(' · ');

    return Semantics(
      button: true,
      label: [
        title,
        if (rideIsTest(ride)) 'Test ride',
        if (!namedAfterRoute) route,
        if (distance != null) distance,
        facts,
        if (left) 'You left',
      ].join(', '),
      child: Opacity(
        opacity: rejected ? 0.55 : 1,
        child: Pressable(
          onTap: onTap,
          scale: 0.98,
          child: ExcludeSemantics(
            child: ClipRRect(
              borderRadius: AppRadius.panelR,
              child: ColoredBox(
                color: c.surfaceRaised,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (rejected)
                      Container(
                        padding: const EdgeInsets.fromLTRB(
                            AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xxs + 2),
                        color: c.badWash,
                        child: Row(children: [
                          Icon(Icons.block_rounded, size: 13, color: c.bad),
                          const SizedBox(width: AppSpacing.xxs + 2),
                          Text('Removed by admin',
                              style: AppTypography.caption.copyWith(color: c.bad)),
                          if (reason.isNotEmpty) ...[
                            Text('  ·  ', style: TextStyle(color: c.bad)),
                            Expanded(
                              child: Text(reason,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.caption
                                      .copyWith(color: c.bad, fontWeight: FontWeight.w500)),
                            ),
                          ],
                        ]),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.xs + 1, AppSpacing.xs + 1, AppSpacing.md - 2, AppSpacing.xs + 1),
                      child: Row(
                        children: [
                          _cover(),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                WithTestMark(
                                  ride: ride,
                                  child: MatchText(
                                    title,
                                    query: query,
                                    maxLines: namedAfterRoute ? 2 : 1,
                                    style: AppTypography.bodyStrong.copyWith(color: c.ink),
                                  ),
                                ),
                                // A long route takes a second line rather than
                                // losing its destination to an ellipsis.
                                if (route.isNotEmpty && !namedAfterRoute)
                                  MatchText(
                                    route,
                                    query: query,
                                    maxLines: 2,
                                    style: AppTypography.callout.copyWith(color: c.ink2),
                                  ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Icon(
                                      distance != null ? Icons.near_me_rounded : rideModeIcon(ride),
                                      size: 14,
                                      color: distance != null ? c.brand : c.ink3,
                                    ),
                                    const SizedBox(width: AppSpacing.xxs),
                                    Flexible(
                                      child: Text.rich(
                                        TextSpan(children: [
                                          if (distance != null)
                                            TextSpan(
                                              text: '$distance · ',
                                              style: TextStyle(
                                                  color: c.brand, fontWeight: FontWeight.w600),
                                            ),
                                          TextSpan(text: facts),
                                        ]),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.footnote.copyWith(color: c.ink3),
                                      ),
                                    ),
                                    if (agency) ...[
                                      const SizedBox(width: AppSpacing.xxs),
                                      Icon(Icons.verified_rounded, size: 14, color: c.brand),
                                    ],
                                  ],
                                ),
                                if (left) ...[
                                  const SizedBox(height: AppSpacing.xxs),
                                  Container(
                                    key: const ValueKey('ride-row-you-left'),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.xs, vertical: 2),
                                    decoration: BoxDecoration(
                                        color: c.surfaceSunken, borderRadius: AppRadius.pillR),
                                    child: Text('You left',
                                        style: AppTypography.caption.copyWith(color: c.ink2)),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          if (onRoad && !left)
                            OnRoadPill(text: rideOnRoadLabel(ride))
                          else
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  price > 0 ? '₹${formatRupees(ride['pricePerSeat'])}' : 'TBD',
                                  style: AppTypography.bodyStrong.copyWith(
                                      color: price > 0 ? c.ink : c.ink3,
                                      fontWeight: FontWeight.w700),
                                ),
                                Text(
                                    ridePriceType(ride) == RidePriceType.cost
                                        ? 'cost'
                                        : 'est. budget',
                                    style: AppTypography.footnote.copyWith(color: c.ink3)),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cover() {
    final cover = ClipRRect(
      borderRadius: AppRadius.cardR,
      child: RideCover(ride: ride, width: _thumb, height: _thumb),
    );
    final tag = heroTag;
    return tag == null ? cover : cardCoverHero(tag: tag, child: cover);
  }
}

/// Text with the letters that match [query] marked, the way a highlighter pen
/// would. With no query it is plain text.
class MatchText extends StatelessWidget {
  const MatchText(
    this.text, {
    super.key,
    required this.query,
    required this.style,
    this.maxLines = 1,
    this.markColor,
  });

  final String text;
  final String query;
  final TextStyle style;
  final int maxLines;

  /// The marker's colour. Defaults to the app's lime at a strength dark text
  /// stays readable on.
  final Color? markColor;

  @override
  Widget build(BuildContext context) {
    if (query.trim().isEmpty) {
      return Text(text, maxLines: maxLines, overflow: TextOverflow.ellipsis, style: style);
    }
    // In Daylight a soft lime sits behind the dark letters. In Nightshift the
    // letters are pale, so the marker is the full lime with dark letters on
    // it, as on the best-match card.
    final dark = Theme.of(context).brightness == Brightness.dark;
    final mark = markColor ??
        (dark
            ? context.c.highlight
            : context.c.highlight.withValues(alpha: 0.55));
    return Text.rich(
      TextSpan(children: [
        for (final part in highlightParts(text, query))
          TextSpan(
            text: part.text,
            style: part.hit
                ? TextStyle(
                    backgroundColor: mark,
                    color: dark && markColor == null
                        ? context.c.onHighlight
                        : null,
                    fontWeight: FontWeight.w700)
                : null,
          ),
      ]),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}
