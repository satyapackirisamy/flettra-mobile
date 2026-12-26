import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/passport_models.dart';
import 'stamp_badge.dart';

/// How many stamps the picture draws, and how many it only counts.
///
/// Up to twelve fit, three across. Past that the last cell says how many
/// more there are, so eleven are drawn.
({int shown, int more}) passportCardCells(int earned) {
  if (earned <= PassportShareCard.maxCells) return (shown: earned, more: 0);
  const shown = PassportShareCard.maxCells - 1;
  return (shown: shown, more: earned - shown);
}

/// "Asha's stamps", or "My stamps" without a name. The lime chip above it
/// already says "Ride passport".
String passportCardTitle(String? firstName) {
  final name = (firstName ?? '').trim();
  if (name.isEmpty) return 'My stamps';
  return name.toLowerCase().endsWith('s') ? "$name' stamps" : "$name's stamps";
}

/// The picture a rider shares of their passport.
///
/// On the Nightshift palette whatever theme the app is in, like the ride
/// recap: a dark card reads well in a chat, and the lime stays a fill. It
/// carries a first name, the totals and the newest stamps. Never a ride, a
/// date or anyone else.
class PassportShareCard extends StatelessWidget {
  const PassportShareCard({
    super.key,
    required this.stamps,
    required this.totals,
    this.firstName,
  });

  /// The logical size the picture is laid out at, a 9:16 story frame.
  static const Size size = Size(360, 640);

  /// Three across, four down.
  static const int columns = 3;
  static const int maxCells = 12;

  /// The earned stamps, newest first.
  final List<StampView> stamps;
  final PassportTotals totals;
  final String? firstName;

  static const FlettraColors _c = FlettraColors.dark;

  @override
  Widget build(BuildContext context) {
    const c = _c;
    final cells = passportCardCells(stamps.length);
    final total = cells.shown + (cells.more > 0 ? 1 : 0);
    final rows = total == 0 ? 1 : ((total - 1) ~/ columns) + 1;
    // A few stamps are drawn large; a full card smaller, so four rows fit.
    final badge = switch (rows) { 1 => 84.0, 2 => 72.0, 3 => 62.0, _ => 54.0 };

    final parts = [
      if (totals.places > 0)
        '${totals.places} ${totals.places == 1 ? 'place' : 'places'}',
      if (totals.milestones > 0)
        '${totals.milestones} ${totals.milestones == 1 ? 'milestone' : 'milestones'}',
    ];

    return MediaQuery(
      data: const MediaQueryData(size: size, textScaler: TextScaler.noScaling),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox.fromSize(
          size: size,
          child: ColoredBox(
            color: c.surface,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: _PassportChip(),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    passportCardTitle(firstName),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.display.copyWith(color: c.ink),
                  ),
                  if (parts.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      parts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.callout.copyWith(color: c.ink2),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (var row = 0; row < rows; row++)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (var col = 0; col < columns; col++)
                                Expanded(
                                  child: _cell(
                                      row * columns + col, cells, badge, rows),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _CardNumbers(totals: totals),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      Text('flettra',
                          style: AppTypography.title.copyWith(color: c.ink)),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text('Ride with us · flettra.com',
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.footnote
                                .copyWith(color: c.ink2)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cell(
      int index, ({int shown, int more}) cells, double badge, int rows) {
    if (index < cells.shown) {
      // A full card has room for one line under each stamp, the rest two.
      return _CardStamp(
          stamp: stamps[index], badge: badge, nameLines: rows > 3 ? 1 : 2);
    }
    if (index == cells.shown && cells.more > 0) {
      return _CardMore(more: cells.more, badge: badge);
    }
    return const SizedBox.shrink();
  }
}

class _PassportChip extends StatelessWidget {
  const _PassportChip();

  @override
  Widget build(BuildContext context) {
    const c = PassportShareCard._c;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xxs),
      decoration:
          BoxDecoration(color: c.highlight, borderRadius: AppRadius.pillR),
      child: Text('Ride passport',
          style: AppTypography.caption.copyWith(color: c.onHighlight)),
    );
  }
}

class _CardStamp extends StatelessWidget {
  const _CardStamp({
    required this.stamp,
    required this.badge,
    required this.nameLines,
  });

  final StampView stamp;
  final double badge;
  final int nameLines;

  @override
  Widget build(BuildContext context) {
    const c = PassportShareCard._c;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          StampBadge(
            kind: stamp.kind,
            stampKey: stamp.key,
            earned: true,
            size: badge,
            colors: c,
          ),
          const SizedBox(height: AppSpacing.xxs + 2),
          Text(
            stamp.name,
            maxLines: nameLines,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: AppTypography.footnote
                .copyWith(color: c.ink, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

/// The last cell of a full card: how many stamps are not drawn.
class _CardMore extends StatelessWidget {
  const _CardMore({required this.more, required this.badge});

  final int more;
  final double badge;

  @override
  Widget build(BuildContext context) {
    const c = PassportShareCard._c;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: badge,
            height: badge,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.surfaceSunken,
              shape: BoxShape.circle,
              border: Border.all(color: c.rule),
            ),
            child: Text(
              '+$more',
              maxLines: 1,
              style: AppTypography.bodyStrong.copyWith(color: c.ink),
            ),
          ),
          const SizedBox(height: AppSpacing.xxs + 2),
          Text(
            'more',
            maxLines: 1,
            textAlign: TextAlign.center,
            style: AppTypography.footnote.copyWith(color: c.ink2),
          ),
        ],
      ),
    );
  }
}

class _CardNumbers extends StatelessWidget {
  const _CardNumbers({required this.totals});

  final PassportTotals totals;

  @override
  Widget build(BuildContext context) {
    const c = PassportShareCard._c;
    final cells = <(String, String)>[
      ('${totals.stamps}', totals.stamps == 1 ? 'stamp' : 'stamps'),
      if (totals.kmRidden > 0)
        (kmLabel(totals.kmRidden), 'on completed rides'),
    ];
    return Container(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.rule)),
      ),
      child: Row(
        children: [
          for (final (value, label) in cells)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.title.copyWith(color: c.ink)),
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.footnote.copyWith(color: c.ink2)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
