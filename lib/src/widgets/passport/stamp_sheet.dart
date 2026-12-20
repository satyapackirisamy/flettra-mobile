import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/passport_models.dart';
import '../motion.dart';
import 'stamp_badge.dart';

/// Opens what there is to know about one stamp.
///
/// [onOpenRide] is given the id of the ride it came from when the rider taps
/// the "Earned on" line, after the sheet has closed. Leave it out where the
/// ride is not this rider's to open.
Future<void> showStampSheet(
  BuildContext context, {
  required StampView stamp,
  bool isNew = false,
  void Function(String rideId)? onOpenRide,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => StampSheet(
      stamp: stamp,
      isNew: isNew,
      onOpenRide: onOpenRide,
    ),
  );
}

class StampSheet extends StatelessWidget {
  const StampSheet({
    super.key,
    required this.stamp,
    this.isNew = false,
    this.onOpenRide,
  });

  final StampView stamp;
  final bool isNew;
  final void Function(String rideId)? onOpenRide;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final earned = stamp.earned;
    final metres = stamp.elevationM;
    final note = stamp.elevationNote;
    final progress = stamp.progress;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: ExcludeSemantics(
                  child: StampBadge(
                    kind: stamp.kind,
                    stampKey: stamp.key,
                    earned: stamp.isEarned,
                    size: 96,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Semantics(
                header: true,
                child: Text(
                  stamp.name,
                  textAlign: TextAlign.center,
                  style: AppTypography.title.copyWith(color: c.ink),
                ),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                stampWhereLine(stamp),
                textAlign: TextAlign.center,
                style: AppTypography.callout.copyWith(color: c.ink2),
              ),
              if (isNew && earned != null) ...[
                const SizedBox(height: AppSpacing.xs),
                const Center(child: StampNewMark()),
              ],
              if (stamp.blurb.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                Text(
                  stamp.blurb,
                  textAlign: TextAlign.center,
                  style: AppTypography.body.copyWith(color: c.ink),
                ),
              ],
              if (metres != null) ...[
                const SizedBox(height: AppSpacing.md),
                _Fact(
                  icon: Icons.height_rounded,
                  title: elevationLabel(metres),
                  detail: note,
                  semantics: 'Elevation ${elevationLabel(metres)}'
                      '${note == null ? '' : '. $note'}',
                ),
              ],
              if (stamp.permit) ...[
                const SizedBox(height: AppSpacing.xs),
                const _PermitNote(),
              ],
              const SizedBox(height: AppSpacing.md),
              if (earned != null)
                _EarnedBox(
                  earned: earned,
                  onOpenRide: onOpenRide == null || earned.rideId == null
                      ? null
                      : () {
                          Navigator.of(context).pop();
                          onOpenRide!(earned.rideId!);
                        },
                )
              else
                _LockedBox(stamp: stamp, progress: progress),
            ],
          ),
        ),
      ),
    );
  }
}

/// One fact with an icon: the elevation, and the note that goes with it.
class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.title,
    required this.semantics,
    this.detail,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final String semantics;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      label: semantics,
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 20, color: c.ink2),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                if ((detail ?? '').isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(detail!,
                      style: AppTypography.footnote.copyWith(color: c.ink2)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PermitNote extends StatelessWidget {
  const _PermitNote();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: c.warnWash,
        borderRadius: AppRadius.cardR,
      ),
      child: Row(
        children: [
          Icon(Icons.assignment_outlined, size: 18, color: c.warn),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              stampPermitLine,
              style: AppTypography.callout
                  .copyWith(color: c.warn, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// When it was earned and on which ride. Tapping it opens that ride, when
/// the ride is still there.
class _EarnedBox extends StatelessWidget {
  const _EarnedBox({required this.earned, this.onOpenRide});

  final EarnedStamp earned;
  final VoidCallback? onOpenRide;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final line = earnedLine(earned);
    final box = Container(
      padding: AppSpacing.card,
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: AppRadius.cardR,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
                minHeight: onOpenRide == null ? 0 : AppTouch.iosMin - 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    line,
                    style: AppTypography.bodyStrong.copyWith(color: c.ink),
                  ),
                ),
                if (onOpenRide != null) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Icon(Icons.chevron_right_rounded, size: 22, color: c.ink2),
                ],
              ],
            ),
          ),
          if (earned.verified) ...[
            const SizedBox(height: AppSpacing.xxs),
            Row(
              children: [
                Icon(Icons.check_circle_rounded, size: 16, color: c.ok),
                const SizedBox(width: AppSpacing.xxs + 2),
                Expanded(
                  child: Text(
                    stampVerifiedLine,
                    style: AppTypography.footnote.copyWith(color: c.ink2),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.xxs),
          Text(
            passportSourceLine,
            style: AppTypography.footnote.copyWith(color: c.ink2),
          ),
        ],
      ),
    );

    if (onOpenRide == null) {
      return Semantics(container: true, child: box);
    }
    return Semantics(
      container: true,
      button: true,
      label: [
        line,
        if (earned.verified) stampVerifiedLine,
        passportSourceLine,
      ].join('. '),
      hint: 'Opens the ride',
      excludeSemantics: true,
      onTap: onOpenRide,
      child: Pressable(onTap: onOpenRide, child: box),
    );
  }
}

/// How a locked stamp is earned, with how far along it is when that counts.
class _LockedBox extends StatelessWidget {
  const _LockedBox({required this.stamp, this.progress});

  final StampView stamp;
  final StampProgress? progress;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final progress = this.progress;
    return Semantics(
      container: true,
      child: Container(
        padding: AppSpacing.card,
        decoration: BoxDecoration(
          color: c.surfaceSunken,
          borderRadius: AppRadius.cardR,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(Icons.lock_outline_rounded,
                      size: 18, color: c.ink2),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    lockedLine(stamp),
                    style: AppTypography.bodyStrong.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
            if (progress != null) ...[
              const SizedBox(height: AppSpacing.sm),
              ExcludeSemantics(
                child: StampProgressBar(
                    fraction: progress.fraction, track: c.rule),
              ),
              const SizedBox(height: AppSpacing.xxs + 2),
              Text(
                progressLabel(progress),
                style: AppTypography.footnote.copyWith(color: c.ink2),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
