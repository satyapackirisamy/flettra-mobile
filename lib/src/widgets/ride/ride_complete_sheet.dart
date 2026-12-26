import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';

/// The points the server says it gave for completing a ride, read from the
/// `pointsAwarded` field of the `POST /rides/:id/complete` answer.
///
/// Null when the field is missing or not a whole, non-negative number (an
/// older server): the sheet then shows no number rather than a guess.
int? ridePointsAwarded(Object? data) {
  if (data is! Map) return null;
  final raw = data['pointsAwarded'];
  if (raw is int) return raw >= 0 ? raw : null;
  if (raw is double && raw.isFinite && raw >= 0 && raw == raw.roundToDouble()) {
    return raw.toInt();
  }
  return null;
}

/// Shown once, when a ride is marked complete.
///
/// Replaces an AlertDialog whose title was "Ride Complete! 🏁", whose body was
/// bold 14pt, and whose only action shouted "GREAT". A moment worth marking
/// deserves composition rather than punctuation: the number is the hero, the
/// emoji are gone, and the button says what it does.
///
/// [points] is what the server reported. Without it the sheet says points
/// were added and names no figure: the amount depends on GPS and distance,
/// and only the server knows it.
class RideCompleteSheet extends StatelessWidget {
  const RideCompleteSheet({super.key, this.points});

  final int? points;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final points = this.points;
    return Dialog(
      backgroundColor: c.surfaceRaised,
      insetPadding: const EdgeInsets.all(AppSpacing.xl),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sheet)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl, AppSpacing.xl, AppSpacing.xl, AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration:
                  BoxDecoration(color: c.okWash, borderRadius: AppRadius.cardR),
              child: Icon(Icons.check_rounded, color: c.ok, size: 24),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Ride complete',
                style: AppTypography.title.copyWith(color: c.ink)),
            const SizedBox(height: AppSpacing.xxs),
            Text('Nice one. Everyone who travelled with you earned points too.',
                style: AppTypography.callout.copyWith(color: c.ink2)),
            const SizedBox(height: AppSpacing.lg),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                  vertical: AppSpacing.sm, horizontal: AppSpacing.md),
              decoration: BoxDecoration(
                  color: c.brandWash, borderRadius: AppRadius.cardR),
              child: points == null
                  ? Text('Points added to your profile',
                      key: const Key('ride-complete-points-none'),
                      style: AppTypography.bodyStrong.copyWith(color: c.brand))
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text('+$points',
                            key: const Key('ride-complete-points'),
                            style: AppTypography.display
                                .copyWith(color: c.brand, fontSize: 30)),
                        const SizedBox(width: AppSpacing.xs),
                        Flexible(
                          child: Text('Compass Points',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.callout
                                  .copyWith(color: c.brand)),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                style: TextButton.styleFrom(
                  foregroundColor: c.brand,
                  textStyle: AppTypography.bodyStrong,
                  minimumSize: const Size(0, AppTouch.min),
                ),
                child: const Text('Done'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
