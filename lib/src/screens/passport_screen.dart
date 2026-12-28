import 'dart:async';

import 'package:flutter/material.dart';

import '../services/api_passport.dart';
import '../services/api_service.dart';
import '../services/rides_changed.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/passport_share.dart';
import '../utils/rider_stats.dart' show formatCount;
import '../utils/share_sheet.dart' show shareOriginOf;
import '../widgets/motion.dart';
import '../widgets/passport/stamp_badge.dart';
import '../widgets/passport/stamp_sheet.dart';
import '../widgets/skeleton.dart';
import 'ride_details_screen.dart';
import '../services/usage_data.dart';

/// Shares [passport] as a picture; the screen's default is [sharePassport].
typedef PassportShare = Future<void> Function(
    BuildContext context, Passport passport, String? firstName, Rect? origin);

/// The rider's ride passport: the stamps they hold, the milestones they are
/// working towards, and the places still to ride.
///
/// A stamp comes from a ride completed on Flettra whose plan reaches the
/// place. Nothing on this page asks where the phone is.
class PassportScreen extends StatefulWidget {
  const PassportScreen({super.key, this.firstName, this.share});

  /// The rider's first name for the shared picture, when the page that
  /// opened this one already has it. Otherwise it is fetched on sharing.
  final String? firstName;

  /// For tests: what "Share passport" does.
  @visibleForTesting
  final PassportShare? share;

  @override
  State<PassportScreen> createState() => _PassportScreenState();
}

class _PassportScreenState extends State<PassportScreen> {
  final ApiService _api = ApiService();

  Passport? _passport;
  bool _failed = false;
  PassportZone? _zone;
  bool _sharing = false;
  String? _firstName;

  /// Earned since the passport was last opened: marked "New" for this visit.
  Set<String> _new = const {};

  /// Every stamp this visit has shown, so a refresh marks only what it adds.
  Set<String> _shown = const {};

  /// The new stamps whose press has already played.
  final Set<String> _pressed = {};
  bool _buzzed = false;

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.passport);
    _firstName = widget.firstName;
    ridesChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    ridesChanged.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final passport = await _api.getMyPassport();
      final keys = [for (final stamp in passport.earned) stamp.key];
      final first = _passport == null;
      final fresh =
          newStampKeys(keys, first ? await PassportCache.seen() : _shown);
      if (!mounted) return;
      setState(() {
        _passport = passport;
        _failed = false;
        _new = {..._new, ...fresh};
        _shown = {..._shown, ...keys};
      });
      // They are on screen now, so the next visit starts without the marks.
      unawaited(PassportCache.markSeen(keys));
    } catch (_) {
      // What is already on screen stays; only an empty page says it failed.
      if (mounted) setState(() => _failed = _passport == null);
    }
  }

  void _open(StampView stamp) {
    showStampSheet(
      context,
      stamp: stamp,
      isNew: _new.contains(stamp.key),
      onOpenRide: (rideId) {
        if (!mounted) return;
        Navigator.push(
            context, fadeThroughRoute(RideDetailsScreen(rideId: rideId)));
      },
    );
  }

  /// The name for the picture: the one this page was given, else the
  /// profile's. Sharing goes ahead without one when it cannot be had.
  Future<String?> _nameForCard() async {
    if (_firstName != null) return _firstName;
    try {
      final res = await _api.getProfile();
      _firstName = passportFirstName(res.data);
    } catch (_) {}
    return _firstName;
  }

  Future<void> _share(BuildContext button) async {
    final passport = _passport;
    if (passport == null || _sharing) return;
    final origin = shareOriginOf(button);
    setState(() => _sharing = true);
    try {
      final name = await _nameForCard();
      if (!mounted) return;
      final share = widget.share;
      if (share != null) {
        await share(context, passport, name, origin);
      } else {
        await sharePassport(context, passport, firstName: name, origin: origin);
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  void _pressLanded(String key) {
    _pressed.add(key);
    if (_buzzed) return;
    _buzzed = true;
    Haptic.success();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final passport = _passport;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        title: Text('Ride passport',
            style: AppTypography.title.copyWith(color: c.ink)),
      ),
      body: RouteRefresh(
        onRefresh: _load,
        color: c.brand,
        backgroundColor: c.surfaceRaised,
        child: ListView(
          physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xl),
          children: passport == null
              ? [
                  StateSwitcher(
                    child: _failed
                        ? _Failed(key: const ValueKey('failed'), onRetry: _load)
                        : const _Loading(key: ValueKey('loading')),
                  ),
                ]
              : _page(context, passport),
        ),
      ),
      bottomNavigationBar: passport == null
          ? null
          : _ShareBar(
              enabled: passport.earned.isNotEmpty,
              busy: _sharing,
              onShare: _share,
            ),
    );
  }

  List<Widget> _page(BuildContext context, Passport passport) {
    final c = context.c;
    final columns = StampRow.columnsFor(context);
    final earned = earnedStamps(passport);
    final milestones = milestonesToReach(passport);
    final toRide = placesToRide(passport, zone: _zone);
    final leftByZone = placesToRideByZone(passport);
    final leftEverywhere = leftByZone.values.fold<int>(0, (a, b) => a + b);
    final totals = passport.totals;

    var order = 0;
    final earnedCells = <Widget>[
      for (final stamp in earned)
        StampTile(
          key: ValueKey('earned-${stamp.key}'),
          stamp: stamp,
          isNew: _new.contains(stamp.key),
          skipPress: _pressed.contains(stamp.key),
          pressOrder: _new.contains(stamp.key) ? order++ : 0,
          onPressLanded: () => _pressLanded(stamp.key),
          onTap: () => _open(stamp),
        ),
    ];

    return [
      FadeSlideIn(
        child: _TileRow(
          left: _Tile(
            label: 'Stamps',
            value: formatCount(totals.stamps),
            caption: 'of ${formatCount(passport.catalog.total)}',
            semantics:
                '${stampCountLabel(totals.stamps)} of ${passport.catalog.total}',
          ),
          right: _Tile(
            label: 'Ridden',
            value: kmLabel(totals.kmRidden),
            caption: _ridesCaption(totals.rides),
            semantics:
                '${kmLabel(totals.kmRidden)} ridden, ${_ridesCaption(totals.rides)}',
          ),
        ),
      ),
      _SectionHeader(
        title: 'Earned',
        trailing: earned.isEmpty ? null : formatCount(earned.length),
      ),
      if (earned.isEmpty)
        const FadeSlideIn(index: 1, child: _EmptyEarned())
      else ...[
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
          child: Text(
            passportSourceLine,
            style: AppTypography.footnote.copyWith(color: c.ink2),
          ),
        ),
        ...StampRow.rowsOf(earnedCells, columns),
      ],
      if (milestones.isNotEmpty) ...[
        _SectionHeader(
          title: 'Milestones',
          trailing: '${totals.milestones} of ${passport.catalog.milestones.length}',
        ),
        for (var i = 0; i < milestones.length; i++)
          _MilestoneRow(
            key: ValueKey('milestone-${milestones[i].key}'),
            stamp: milestones[i],
            last: i == milestones.length - 1,
            onTap: () => _open(milestones[i]),
          ),
      ],
      if (passport.catalog.places.isNotEmpty) ...[
        _SectionHeader(
          title: 'Still to ride',
          trailing: leftEverywhere == 1
              ? '1 place'
              : '${formatCount(leftEverywhere)} places',
        ),
        _ZoneChips(
          selected: _zone,
          left: leftByZone,
          onSelect: (zone) => setState(() => _zone = zone),
        ),
        const SizedBox(height: AppSpacing.xxs),
        if (toRide.isEmpty)
          _NothingLeft(zone: _zone)
        else
          ...StampRow.rowsOf(
            [
              for (final stamp in toRide)
                StampTile(
                  key: ValueKey('place-${stamp.key}'),
                  stamp: stamp,
                  onTap: () => _open(stamp),
                ),
            ],
            columns,
          ),
      ],
    ];
  }
}

String _ridesCaption(int rides) => switch (rides) {
      0 => 'no completed rides yet',
      1 => 'route length of 1 completed ride',
      _ => 'route length of ${formatCount(rides)} completed rides',
    };

// ─────────────────────────────────────────────────────────────────────────────
// Pieces
// ─────────────────────────────────────────────────────────────────────────────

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
    required this.semantics,
  });

  final String label;
  final String value;
  final String caption;
  final String semantics;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: semantics,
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

/// Shown in place of the stamps while the rider has none.
class _EmptyEarned extends StatelessWidget {
  const _EmptyEarned();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.lg),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: AppRadius.cardR,
        border: Border.all(color: c.rule),
      ),
      child: Column(
        children: [
          const ExcludeSemantics(
            child: StampBadge(
              kind: milestoneKind,
              stampKey: 'first_ride',
              earned: false,
              size: 56,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Complete your first ride to start your passport',
            textAlign: TextAlign.center,
            style: AppTypography.bodyStrong.copyWith(color: c.ink),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'A stamp is added when a ride you complete on Flettra reaches '
            'one of the places below.',
            textAlign: TextAlign.center,
            style: AppTypography.callout.copyWith(color: c.ink2),
          ),
        ],
      ),
    );
  }
}

/// A milestone still to reach: what earns it and, where it can be counted,
/// how far along the rider is.
class _MilestoneRow extends StatelessWidget {
  const _MilestoneRow({
    super.key,
    required this.stamp,
    required this.last,
    required this.onTap,
  });

  final StampView stamp;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final progress = stamp.progress;
    return Semantics(
      container: true,
      button: true,
      label: [
        '${stamp.name}, not earned yet',
        if (stamp.blurb.isNotEmpty) stamp.blurb,
        if (progress != null) progressLabel(progress),
      ].join('. '),
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        scale: 0.985,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          decoration: BoxDecoration(
            color: c.surface,
            border: last ? null : Border(bottom: BorderSide(color: c.ruleSoft)),
          ),
          child: Row(
            children: [
              StampBadge(
                kind: stamp.kind,
                stampKey: stamp.key,
                earned: false,
                size: 40,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stamp.name,
                      style: AppTypography.callout.copyWith(
                          color: c.ink, fontWeight: FontWeight.w600),
                    ),
                    if (progress == null) ...[
                      if (stamp.blurb.isNotEmpty)
                        Text(
                          stamp.blurb,
                          style:
                              AppTypography.footnote.copyWith(color: c.ink2),
                        ),
                    ] else ...[
                      const SizedBox(height: AppSpacing.xxs + 2),
                      StampProgressBar(fraction: progress.fraction),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        progressLabel(progress),
                        style: AppTypography.footnote.copyWith(color: c.ink2),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Icon(Icons.chevron_right_rounded, size: 20, color: c.ink3),
            ],
          ),
        ),
      ),
    );
  }
}

/// All, then the six zones. The chips scroll sideways rather than wrap, so
/// the grid under them does not jump when the text is large.
class _ZoneChips extends StatelessWidget {
  const _ZoneChips({
    required this.selected,
    required this.left,
    required this.onSelect,
  });

  final PassportZone? selected;
  final Map<PassportZone, int> left;
  final ValueChanged<PassportZone?> onSelect;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          _ZoneChip(
            label: 'All',
            selected: selected == null,
            onTap: () => onSelect(null),
          ),
          for (final zone in PassportZone.values) ...[
            const SizedBox(width: AppSpacing.xs),
            _ZoneChip(
              label: zone.label,
              count: left[zone] ?? 0,
              selected: selected == zone,
              onTap: () => onSelect(zone),
            ),
          ],
        ],
      ),
    );
  }
}

/// A filter that is on or off. On is the brand wash with a tick, so the
/// state is told by shape as well as colour.
class _ZoneChip extends StatelessWidget {
  const _ZoneChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// How many places are left there, for the screen reader.
  final int? count;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final left = count;
    return Semantics(
      button: true,
      selected: selected,
      label: left == null
          ? label
          : '$label, $left ${left == 1 ? 'place' : 'places'} to ride',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptic.selection();
          onTap();
        },
        // The chip itself is shorter than a finger; the tap target is not.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppTouch.iosMin),
          child: Center(
            widthFactor: 1,
            child: AnimatedContainer(
              duration: AppDuration.base,
              constraints: const BoxConstraints(minHeight: 34),
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm, vertical: AppSpacing.xxs + 2),
              decoration: BoxDecoration(
                color: selected ? c.brandWash : c.surfaceSunken,
                borderRadius: AppRadius.pillR,
                border: Border.all(
                    color: selected ? c.brand : c.rule,
                    width: selected ? 1.5 : 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) ...[
                    Icon(Icons.check_rounded, size: 16, color: c.brand),
                    const SizedBox(width: AppSpacing.xxs),
                  ],
                  Text(
                    label,
                    style: AppTypography.callout.copyWith(
                        color: selected ? c.brand : c.ink2,
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The filter has nothing to show: every place there is already earned, or
/// the catalogue has none in that zone.
class _NothingLeft extends StatelessWidget {
  const _NothingLeft({required this.zone});

  final PassportZone? zone;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final where = zone;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
      child: Text(
        where == null
            ? 'Nothing left to ride. You hold every place stamp.'
            : 'Nothing left to ride here. You hold every place stamp in '
                'the ${where.label}.',
        textAlign: TextAlign.center,
        style: AppTypography.callout.copyWith(color: c.ink2),
      ),
    );
  }
}

/// The page's own shape while it loads: two tiles and a grid of stamps.
class _Loading extends StatelessWidget {
  const _Loading({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading your passport',
      child: const SkeletonGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: SkeletonBox(height: 84, radius: AppRadius.card)),
                SizedBox(width: AppSpacing.xs),
                Expanded(child: SkeletonBox(height: 84, radius: AppRadius.card)),
              ],
            ),
            SizedBox(height: AppSpacing.xl),
            SkeletonBox(width: 96, height: 18),
            SizedBox(height: AppSpacing.md),
            _SkeletonStamps(),
            SizedBox(height: AppSpacing.lg),
            _SkeletonStamps(),
            SizedBox(height: AppSpacing.lg),
            _SkeletonStamps(),
          ],
        ),
      ),
    );
  }
}

class _SkeletonStamps extends StatelessWidget {
  const _SkeletonStamps();

  @override
  Widget build(BuildContext context) {
    const stamp = Expanded(
      child: Column(
        children: [
          SkeletonCircle(size: StampTile.badgeSize),
          SizedBox(height: AppSpacing.xs),
          SkeletonBox(width: 64, height: 12),
          SizedBox(height: AppSpacing.xxs),
          SkeletonBox(width: 40, height: 10),
        ],
      ),
    );
    return const Row(children: [stamp, stamp, stamp]);
  }
}

class _Failed extends StatelessWidget {
  const _Failed({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
      child: Column(
        children: [
          Text(
            "Couldn't load your passport",
            textAlign: TextAlign.center,
            style: AppTypography.bodyStrong.copyWith(color: c.ink),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Check your connection and try again.',
            textAlign: TextAlign.center,
            style: AppTypography.callout.copyWith(color: c.ink2),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

/// The lime button under the page. Lime is the fill; the words on it are
/// dark. With no stamps there is nothing to share, and it says so.
class _ShareBar extends StatelessWidget {
  const _ShareBar({
    required this.enabled,
    required this.busy,
    required this.onShare,
  });

  final bool enabled;
  final bool busy;
  final void Function(BuildContext button) onShare;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final label = enabled ? 'Share passport' : 'Earn a stamp to share';
    final ink = enabled ? c.onHighlight : c.ink3;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.ruleSoft)),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
        child: Builder(
          builder: (button) {
            final tap = enabled && !busy ? () => onShare(button) : null;
            return Semantics(
              container: true,
              button: true,
              enabled: enabled,
              label: label,
              excludeSemantics: true,
              onTap: tap,
              child: Pressable(
                onTap: tap,
                child: AnimatedOpacity(
                  opacity: busy ? 0.6 : 1,
                  duration: AppDuration.fast,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: enabled ? c.highlight : c.surfaceSunken,
                      borderRadius: AppRadius.cardR,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (enabled) ...[
                          Icon(Icons.ios_share_rounded, size: 20, color: ink),
                          const SizedBox(width: AppSpacing.xs),
                        ],
                        Flexible(
                          child: Text(
                            label,
                            textAlign: TextAlign.center,
                            style:
                                AppTypography.bodyStrong.copyWith(color: ink),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
