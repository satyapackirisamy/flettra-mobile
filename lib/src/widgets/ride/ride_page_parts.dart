import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/itinerary_titles.dart';
import '../../utils/user_display.dart';
import '../avatar.dart';
import '../motion.dart';

/// The pieces the ride page is built from. Each one is plain: it takes the
/// text it shows and a callback, and knows nothing about the ride map.

// ── Over the cover ───────────────────────────────────────────────────────────

/// A round dark button over the cover photo: back, share, more.
///
/// 36 across to look at, 48 to hit.
class RideRoundButton extends StatelessWidget {
  const RideRoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onTap,
    this.quiet = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  /// On a plain surface rather than a photo: a sunken fill with an ink icon.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: Pressable(
          onTap: onTap,
          scale: 0.9,
          child: SizedBox(
            width: AppTouch.min,
            height: AppTouch.min,
            child: Center(
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                    color: quiet ? c.surfaceSunken : c.ink,
                    shape: BoxShape.circle),
                child: Icon(icon, size: 18, color: quiet ? c.ink : c.onInk),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum RideChipTone { dark, lime, quiet, bad }

/// A chip on the lower edge of the cover: the dates, the seats, the status.
class RideHeroChip extends StatelessWidget {
  const RideHeroChip({super.key, required this.label, required this.tone});

  final String label;
  final RideChipTone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (Color fill, Color ink) = switch (tone) {
      RideChipTone.dark => (c.ink, c.onInk),
      RideChipTone.lime => (c.highlight, c.onHighlight),
      RideChipTone.quiet => (c.surfaceRaised, c.ink2),
      RideChipTone.bad => (c.badWash, c.bad),
    };
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm - 2, vertical: AppSpacing.xxs + 1),
      decoration: BoxDecoration(color: fill, borderRadius: AppRadius.pillR),
      child: Text(label,
          style: AppTypography.footnote
              .copyWith(color: ink, fontWeight: FontWeight.w600)),
    );
  }
}

/// "On the road" with a green dot, or "Paused" in amber, on a light chip.
class RideLiveChip extends StatelessWidget {
  const RideLiveChip({super.key, this.paused = false});

  final bool paused;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final tone = paused ? c.warn : c.ok;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm - 2, vertical: AppSpacing.xxs + 1),
      decoration:
          BoxDecoration(color: c.surfaceRaised, borderRadius: AppRadius.pillR),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpacing.xxs + 2),
          Text(paused ? 'Paused' : 'On the road',
              style: AppTypography.footnote
                  .copyWith(color: tone, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

// ── The route ────────────────────────────────────────────────────────────────

/// From and to as two big words with a dashed line between, then the way
/// there and where to meet. Every line but the first hides without its data.
class RideRouteBox extends StatelessWidget {
  const RideRouteBox({
    super.key,
    required this.origin,
    required this.destination,
    this.distance,
    this.via,
    this.onSeeRoute,
    this.meetingPoint,
    this.leaveTime,
  });

  final String origin;
  final String destination;

  /// "2,140 km", shown in a pill on the dashed line.
  final String? distance;

  /// "Hyderabad and Nagpur", without the word "via".
  final String? via;

  /// Opens the route on a map. Null hides "See route".
  final VoidCallback? onSeeRoute;

  final String? meetingPoint;

  /// "5:00 AM".
  final String? leaveTime;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final place = AppTypography.title.copyWith(color: c.ink, fontSize: 17);

    final ends = LayoutBuilder(builder: (context, box) {
      // Each name may take up to half of what the line leaves free, so a long
      // pair is cut short instead of pushing the line out of the box.
      final half = ((box.maxWidth - 96) / 2).clamp(40.0, box.maxWidth);
      return Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: half),
            child: Text(origin,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: place),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(child: _DashedLink(label: distance)),
          const SizedBox(width: AppSpacing.xs),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: half),
            child: Text(destination,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: place),
          ),
        ],
      );
    });

    final viaText = via;
    final meet = meetingPoint;
    final hasMeetRow = meet != null || leaveTime != null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.sm, AppSpacing.sm, AppSpacing.sm, AppSpacing.xxs),
      decoration:
          BoxDecoration(color: c.surfaceSunken, borderRadius: AppRadius.cardR),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            label: [
              'From $origin to $destination',
              if (distance != null) distance!,
            ].join(', '),
            excludeSemantics: true,
            child: ends,
          ),
          if (viaText == null) const SizedBox(height: AppSpacing.xs),
          if (viaText != null)
            _RouteLine(
              icon: Icons.route_rounded,
              iconColor: c.route,
              text: 'Via $viaText',
              textStyle: AppTypography.footnote
                  .copyWith(color: c.route, fontWeight: FontWeight.w600),
              trailing: onSeeRoute == null ? null : 'See route',
              trailingColor: c.brand,
              onTap: onSeeRoute,
            ),
          if (hasMeetRow) ...[
            Divider(height: 1, thickness: 1, color: c.rule),
            _RouteLine(
              icon: Icons.place_outlined,
              iconColor: c.ink2,
              text: meet == null ? 'Leaving' : 'Meet at $meet',
              textStyle: AppTypography.footnote.copyWith(color: c.ink),
              trailing: leaveTime,
              trailingColor: c.brand,
            ),
          ],
        ],
      ),
    );
  }
}

class _RouteLine extends StatelessWidget {
  const _RouteLine({
    required this.icon,
    required this.iconColor,
    required this.text,
    required this.textStyle,
    this.trailing,
    required this.trailingColor,
    this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String text;
  final TextStyle textStyle;
  final String? trailing;
  final Color trailingColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // A tappable line ("See route") gets the full 48 to hit; the extra is
    // empty space around the same text.
    final row = ConstrainedBox(
      constraints: BoxConstraints(
          minHeight: onTap == null ? AppTouch.min - 4 : AppTouch.min),
      child: Row(
        children: [
          Icon(icon, size: 16, color: iconColor),
          const SizedBox(width: AppSpacing.xxs + 2),
          Expanded(
            child: Text(text,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: textStyle),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.xs),
            Text(trailing!,
                style: AppTypography.footnote.copyWith(
                    color: trailingColor, fontWeight: FontWeight.w700)),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      child: Pressable(onTap: onTap, scale: 0.98, child: row),
    );
  }
}

/// The dashed line between the two places, with the distance on it.
class _DashedLink extends StatelessWidget {
  const _DashedLink({this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SizedBox(
      height: 24,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _DashPainter(color: c.ink3)),
          ),
          if (label != null)
            Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs, vertical: 2),
              decoration: BoxDecoration(
                color: c.surfaceRaised,
                borderRadius: AppRadius.pillR,
                border: Border.all(color: c.rule),
              ),
              child: Text(label!,
                  maxLines: 1,
                  style: AppTypography.caption.copyWith(color: c.ink)),
            ),
        ],
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  _DashPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    final y = size.height / 2;
    const dash = 4.0;
    const gap = 3.0;
    for (var x = 0.0; x < size.width; x += dash + gap) {
      final end = (x + dash).clamp(0.0, size.width);
      canvas.drawLine(Offset(x, y), Offset(end, y), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

// ── Chips and tiles ──────────────────────────────────────────────────────────

/// A quiet fact about the ride: "Bike", "Anyone can ask to join".
class RideQuietChip extends StatelessWidget {
  const RideQuietChip({super.key, required this.label, this.icon, this.onTap});

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final chip = Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm - 2, vertical: AppSpacing.xxs + 1),
      decoration:
          BoxDecoration(color: c.surfaceSunken, borderRadius: AppRadius.pillR),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: c.ink2),
            const SizedBox(width: AppSpacing.xxs),
          ],
          Flexible(
            child: Text(label,
                style: AppTypography.footnote
                    .copyWith(color: c.ink2, fontWeight: FontWeight.w600)),
          ),
          if (onTap != null) ...[
            const SizedBox(width: AppSpacing.xxs),
            Icon(Icons.info_outline_rounded, size: 13, color: c.ink3),
          ],
        ],
      ),
    );
    if (onTap == null) return chip;
    // The chip stays small to look at; the hit area is a full 48.
    return Semantics(
      button: true,
      child: Pressable(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          child: Align(widthFactor: 1, child: chip),
        ),
      ),
    );
  }
}

/// A check chip for a rule the host set.
class RideRuleChip extends StatelessWidget {
  const RideRuleChip({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm - 2, vertical: AppSpacing.xxs + 2),
      decoration:
          BoxDecoration(color: c.brandWash, borderRadius: AppRadius.pillR),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
              child: Icon(Icons.check_rounded, size: 14, color: c.brand)),
          const SizedBox(width: AppSpacing.xxs),
          Flexible(
            child: Text(label,
                style: AppTypography.footnote
                    .copyWith(color: c.brand, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

/// What a screen reader says for the Chat tile's count: "3 unread messages".
String unreadChatLabel(int n) =>
    n == 1 ? '1 unread message' : '$n unread messages';

/// One of the three equal tiles: Chat, Expenses, Riders.
class RideTile extends StatelessWidget {
  const RideTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge = 0,
    this.badgeLabel,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// A count in a brand dot on the icon, e.g. unread messages. Hidden at 0.
  final int badge;

  /// What a screen reader says for the count, e.g. "3 unread messages".
  final String? badgeLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final count = badge > 0 ? (badge > 99 ? '99+' : '$badge') : null;
    return Semantics(
      button: true,
      label: count == null || badgeLabel == null ? label : '$label, $badgeLabel',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        borderRadius: AppRadius.cardR,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          decoration: BoxDecoration(
              color: c.surfaceSunken, borderRadius: AppRadius.cardR),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 20, color: c.ink),
                  if (count != null)
                    PositionedDirectional(
                      start: 12,
                      top: -8,
                      child: Container(
                        key: const Key('ride-tile-badge'),
                        constraints:
                            const BoxConstraints(minWidth: 20, minHeight: 20),
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: c.brand,
                          borderRadius: AppRadius.pillR,
                          border: Border.all(color: c.surfaceSunken, width: 2),
                        ),
                        child: Text(count,
                            maxLines: 1,
                            style: AppTypography.caption.copyWith(
                                color: c.onBrand, fontWeight: FontWeight.w700)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(label,
                  style: AppTypography.footnote
                      .copyWith(color: c.ink, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A section title with an optional quiet count or a link on the right.
class RideSectionHeader extends StatelessWidget {
  const RideSectionHeader({
    super.key,
    required this.title,
    this.note,
    this.action,
    this.onAction,
    this.trailing,
  });

  final String title;

  /// Anything else for the right-hand end, e.g. the host's Generate control.
  final Widget? trailing;

  /// Quiet text at the right, e.g. "4 riders".
  final String? note;

  /// A link at the right, e.g. "View all".
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title,
                  style: AppTypography.heading
                      .copyWith(color: c.ink, fontWeight: FontWeight.w700)),
            ),
          ),
          if (note != null)
            Text(note!, style: AppTypography.footnote.copyWith(color: c.ink2)),
          if (action != null)
            RideLink(label: action!, onTap: onAction),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// A brand-coloured text link with a 48 hit area.
class RideLink extends StatelessWidget {
  const RideLink({super.key, required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      child: Pressable(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
              minHeight: AppTouch.min, minWidth: AppTouch.min),
          child: Align(
            widthFactor: 1,
            alignment: Alignment.centerLeft,
            child: Text(label,
                style: AppTypography.callout
                    .copyWith(color: onTap == null ? c.ink3 : c.brand,
                        fontWeight: FontWeight.w600)),
          ),
        ),
      ),
    );
  }
}

// ── Itinerary ────────────────────────────────────────────────────────────────

/// A day of the itinerary: number, title, a second line, and its activities
/// when opened.
class ItineraryDayRow extends StatefulWidget {
  const ItineraryDayRow({
    super.key,
    required this.number,
    required this.title,
    required this.subtitle,
    required this.activities,
    this.quiet = false,
    this.initiallyOpen = false,
    this.first = false,
  });

  final int number;
  final String title;
  final String subtitle;
  final List<Map<String, dynamic>> activities;

  /// A days-to-come row: the number sits on a sunken badge, not brand.
  final bool quiet;
  final bool initiallyOpen;

  /// The first row has no rule above it.
  final bool first;

  @override
  State<ItineraryDayRow> createState() => _ItineraryDayRowState();
}

class _ItineraryDayRowState extends State<ItineraryDayRow> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final reduced = prefersReducedMotion(context);
    final header = Semantics(
      button: true,
      expanded: _open,
      child: Pressable(
        onTap: () => setState(() => _open = !_open),
        scale: 0.99,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppTouch.min + 8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: widget.quiet ? c.surfaceSunken : c.brand,
                    shape: BoxShape.circle,
                  ),
                  child: Text('${widget.number}',
                      style: AppTypography.footnote.copyWith(
                          fontWeight: FontWeight.w700,
                          color: widget.quiet ? c.ink2 : c.onBrand)),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.bodyStrong
                              .copyWith(color: c.ink, fontSize: 14)),
                      const SizedBox(height: 1),
                      Text(widget.subtitle,
                          style: AppTypography.footnote
                              .copyWith(color: c.ink2)),
                    ],
                  ),
                ),
                AnimatedRotation(
                  turns: _open ? 0.5 : 0,
                  duration: reduced ? Duration.zero : AppDuration.base,
                  child: Icon(Icons.keyboard_arrow_down_rounded,
                      color: c.ink3, size: 22),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final body = !_open
        ? const SizedBox(width: double.infinity)
        : Padding(
            padding: const EdgeInsets.only(
                left: 30 + AppSpacing.sm, bottom: AppSpacing.sm),
            child: widget.activities.isEmpty
                ? Text('No activities listed',
                    style: AppTypography.footnote.copyWith(color: c.ink3))
                : ActivityTimeline(activities: widget.activities),
          );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        border: widget.first
            ? null
            : Border(top: BorderSide(color: c.ruleSoft)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (reduced)
            body
          else
            AnimatedSize(
              duration: AppDuration.base,
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: body,
            ),
        ],
      ),
    );
  }
}

/// Activities as "6:00 AM · Roll out from Hyderabad", down a hairline.
class ActivityTimeline extends StatelessWidget {
  const ActivityTimeline({super.key, required this.activities});

  final List<Map<String, dynamic>> activities;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      margin: const EdgeInsets.only(left: AppSpacing.xxs + 2),
      padding: const EdgeInsets.only(left: AppSpacing.sm + 2),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(left: BorderSide(color: c.rule, width: 2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < activities.length; i++)
            Padding(
              padding: EdgeInsets.only(
                  top: i == 0 ? 0 : AppSpacing.xs + 2),
              child: Text.rich(
                TextSpan(children: [
                  if ('${activities[i]['time'] ?? ''}'.trim().isNotEmpty) ...[
                    TextSpan(
                      text: '${activities[i]['time']}'.trim(),
                      style: AppTypography.callout.copyWith(
                          color: c.brand, fontWeight: FontWeight.w700),
                    ),
                    const TextSpan(text: ' · '),
                  ],
                  TextSpan(text: activityText(activities[i])),
                ]),
                style: AppTypography.callout.copyWith(color: c.ink),
              ),
            ),
        ],
      ),
    );
  }
}

// ── On the road ──────────────────────────────────────────────────────────────

/// The dark card at the top of a ride that is on the road: which day it is,
/// how far along, and the live map.
///
/// With [live], that part sits edge to edge under the heading (the small map
/// for a moving ride); without it, the card ends in "Open live map".
class RideLiveCard extends StatelessWidget {
  const RideLiveCard({
    super.key,
    required this.dayLabel,
    this.headline,
    this.progress,
    required this.origin,
    required this.destination,
    required this.onOpenMap,
    this.live,
  });

  /// "Today · Day 2 of 9", or "On the road".
  final String dayLabel;

  /// Today's itinerary title.
  final String? headline;

  /// 0 to 1. Null hides the bar.
  final double? progress;
  final String origin;
  final String destination;
  final VoidCallback onOpenMap;

  /// The live map part, in place of the button.
  final Widget? live;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final muted = c.onInk.withValues(alpha: 0.72);
    final header = <Widget>[
      Text(dayLabel, style: AppTypography.footnote.copyWith(color: muted)),
      if (headline != null) ...[
        const SizedBox(height: 2),
        Text(headline!, style: AppTypography.title.copyWith(color: c.onInk)),
      ],
      if (progress != null) ...[
        const SizedBox(height: AppSpacing.sm),
        Semantics(
          label: 'Ride progress',
          value: '${(progress! * 100).round()} percent',
          child: ClipRRect(
            borderRadius: AppRadius.pillR,
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: c.onInk.withValues(alpha: 0.18),
              valueColor: AlwaysStoppedAnimation(c.highlight),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xxs + 2),
        Row(
          children: [
            Expanded(
              child: Text(origin,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.footnote.copyWith(color: muted)),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(destination,
                  maxLines: 1,
                  textAlign: TextAlign.right,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.footnote.copyWith(color: muted)),
            ),
          ],
        ),
      ],
    ];

    final livepart = live;
    if (livepart != null) {
      return ClipRRect(
        borderRadius: AppRadius.panelR,
        child: ColoredBox(
          color: c.ink,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: header,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              livepart,
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(color: c.ink, borderRadius: AppRadius.panelR),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...header,
          const SizedBox(height: AppSpacing.sm + 2),
          Semantics(
            button: true,
            label: 'Open live map',
            excludeSemantics: true,
            child: Pressable(
              onTap: onOpenMap,
              borderRadius: AppRadius.pillR,
              child: Container(
                height: AppTouch.min,
                decoration: BoxDecoration(
                    color: c.highlight, borderRadius: AppRadius.pillR),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.map_outlined, size: 18, color: c.onHighlight),
                    const SizedBox(width: AppSpacing.xs),
                    Text('Open live map',
                        style: AppTypography.bodyStrong
                            .copyWith(color: c.onHighlight, fontSize: 14)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Riders ───────────────────────────────────────────────────────────────────

/// Up to [max] overlapping avatars, then "+N".
class RiderAvatarStack extends StatelessWidget {
  const RiderAvatarStack({super.key, required this.people, this.max = 5});

  final List<Map<String, dynamic>> people;
  final int max;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    const size = 32.0;
    final shown = people.length > max ? people.take(max - 1).toList() : people;
    final extra = people.length - shown.length;
    Widget ring(Widget child) => Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle),
          child: child,
        );
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < shown.length; i++)
            Align(
              widthFactor: i == 0 ? 1 : 0.72,
              child: ring(Avatar(
                size: size,
                imageUrl: shown[i]['profilePicture']?.toString(),
                name: userName(shown[i], fallback: ''),
              )),
            ),
          if (extra > 0)
            Align(
              widthFactor: 0.72,
              child: ring(Container(
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration:
                    BoxDecoration(color: c.surfaceSunken, shape: BoxShape.circle),
                child: Text('+$extra',
                    style: AppTypography.caption.copyWith(color: c.ink2)),
              )),
            ),
        ],
      ),
    );
  }
}
