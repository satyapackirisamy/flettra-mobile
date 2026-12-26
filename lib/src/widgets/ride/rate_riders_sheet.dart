import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/user_display.dart';
import '../avatar.dart';
import '../motion.dart';
import '../rating_dialog.dart';

/// Who the viewer has already rated on a ride, from the list
/// `GET /ratings/ride/:rideId` returns: ratee id to the stars given.
///
/// Rows by anyone else are left out, as are rows without ids.
Map<String, int> myRatingsByRatee(Object? ratings, String? me) {
  final out = <String, int>{};
  if (me == null || me.isEmpty || ratings is! List) return out;
  for (final r in ratings) {
    if (r is! Map) continue;
    if ('${r['raterId'] ?? ''}' != me) continue;
    final ratee = '${r['rateeId'] ?? ''}';
    if (ratee.isEmpty) continue;
    final stars = r['rating'];
    out[ratee] = stars is num ? stars.toInt() : 0;
  }
  return out;
}

/// Lets the host rate the riders of a finished ride.
///
/// One rider who has not been rated goes straight to the rating dialog, as
/// before. Otherwise a sheet lists every rider; a rider already rated shows
/// the stars given (or "Rated" when the number is not known) and cannot be
/// rated again.
///
/// [rated] maps a rider's id to the stars given, 0 when unknown.
/// [onRated] hears about each rating that lands, or that the server says was
/// already there (with 0 stars).
Future<void> showRateRiders(
  BuildContext context, {
  required String rideId,
  required List<Map<String, dynamic>> riders,
  required Map<String, int> rated,
  required void Function(String riderId, int stars) onRated,
}) async {
  final list = [
    for (final r in riders)
      if ('${r['id'] ?? ''}'.isNotEmpty) r,
  ];
  if (list.isEmpty) return;
  if (list.length == 1 && !rated.containsKey('${list.first['id']}')) {
    final rider = list.first;
    final id = '${rider['id']}';
    await showDialog<void>(
      context: context,
      builder: (_) => RatingDialog(
        rideId: rideId,
        rateeId: id,
        rateeName: userName(rider, fallback: 'Rider'),
        rateeRole: 'passenger',
        onSubmitted: () {},
        onRated: (stars) => onRated(id, stars),
        onAlreadyRated: () => onRated(id, 0),
      ),
    );
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: context.c.surfaceRaised,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => RateRidersSheet(
      rideId: rideId,
      riders: list,
      rated: rated,
      onRated: onRated,
    ),
  );
}

/// The list behind "Rate riders": each rider, and a Rate button for the ones
/// not rated yet.
class RateRidersSheet extends StatefulWidget {
  const RateRidersSheet({
    super.key,
    required this.rideId,
    required this.riders,
    required this.rated,
    required this.onRated,
  });

  final String rideId;
  final List<Map<String, dynamic>> riders;
  final Map<String, int> rated;
  final void Function(String riderId, int stars) onRated;

  @override
  State<RateRidersSheet> createState() => _RateRidersSheetState();
}

class _RateRidersSheetState extends State<RateRidersSheet> {
  late final Map<String, int> _rated = Map.of(widget.rated);

  void _mark(String id, int stars) {
    if (mounted) setState(() => _rated[id] = stars);
    widget.onRated(id, stars);
  }

  Future<void> _rate(Map<String, dynamic> rider) async {
    final id = '${rider['id']}';
    if (_rated.containsKey(id)) return;
    await showDialog<void>(
      context: context,
      builder: (_) => RatingDialog(
        rideId: widget.rideId,
        rateeId: id,
        rateeName: userName(rider, fallback: 'Rider'),
        rateeRole: 'passenger',
        onSubmitted: () {},
        onRated: (stars) => _mark(id, stars),
        onAlreadyRated: () => _mark(id, 0),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.75;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xxs),
              child: Text('Rate riders',
                  style: AppTypography.title.copyWith(color: c.ink)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.sm),
              child: Text('You can rate each rider once for this ride.',
                  style: AppTypography.callout.copyWith(color: c.ink2)),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                itemCount: widget.riders.length,
                separatorBuilder: (_, __) => Divider(
                  height: 1,
                  thickness: AppElevation.hairline,
                  color: c.rule,
                  indent: AppSpacing.xl,
                  endIndent: AppSpacing.xl,
                ),
                itemBuilder: (context, i) {
                  final rider = widget.riders[i];
                  final id = '${rider['id']}';
                  return FadeSlideIn(
                    index: i.clamp(0, 8),
                    child: _RiderRow(
                      rider: rider,
                      stars: _rated[id],
                      onRate: () => _rate(rider),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RiderRow extends StatelessWidget {
  const _RiderRow({required this.rider, required this.stars, required this.onRate});

  final Map<String, dynamic> rider;

  /// Null when not rated yet; 0 when rated but the stars are not known.
  final int? stars;
  final VoidCallback onRate;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final name = userName(rider, fallback: 'Rider');
    final stars = this.stars;
    final Widget trailing;
    if (stars == null) {
      trailing = Semantics(
        key: Key('rate-rider-${rider['id']}'),
        button: true,
        label: 'Rate $name',
        excludeSemantics: true,
        child: Pressable(
          onTap: onRate,
          borderRadius: AppRadius.pillR,
          child: Container(
            height: AppTouch.min,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: AppRadius.pillR,
              border: Border.all(color: c.rule),
            ),
            child: Text('Rate',
                style: AppTypography.bodyStrong.copyWith(color: c.ink)),
          ),
        ),
      );
    } else if (stars > 0) {
      trailing = Semantics(
        key: Key('rated-rider-${rider['id']}'),
        label: 'Rated $stars ${stars == 1 ? 'star' : 'stars'}',
        excludeSemantics: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var s = 1; s <= 5; s++)
              Icon(s <= stars ? Icons.star_rounded : Icons.star_border_rounded,
                  size: 18, color: s <= stars ? c.ink2 : c.rule),
          ],
        ),
      );
    } else {
      trailing = Text('Rated',
          key: Key('rated-rider-${rider['id']}'),
          style: AppTypography.callout.copyWith(color: c.ink3));
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppTouch.min + AppSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl, vertical: AppSpacing.xs),
        child: Row(
          children: [
            Avatar(
                size: 40, imageUrl: userPicture(rider), name: name),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodyStrong.copyWith(color: c.ink)),
            ),
            const SizedBox(width: AppSpacing.sm),
            trailing,
          ],
        ),
      ),
    );
  }
}
