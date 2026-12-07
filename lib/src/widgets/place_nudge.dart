import 'package:flutter/material.dart';

import '../services/ride_locator.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';

/// One line saying which place "nearby" is measured from, with a way to
/// switch location on when the app is going by the rider's home city or by
/// nothing at all.
///
/// The app never asks for location on its own here. The prompt only appears
/// when the rider presses "Turn on location".
class PlaceNudge extends StatelessWidget {
  const PlaceNudge({
    super.key,
    required this.place,
    required this.onTurnOn,
    this.padding = const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.xxs, 0),
  });

  /// Null when the app has no place for the rider at all.
  final RiderPlace? place;
  final VoidCallback onTurnOn;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final place = this.place;
    final fromGps = place?.fromGps ?? false;

    final String line;
    if (fromGps) {
      line = place!.city.isEmpty ? 'Showing rides near you first' : 'Near ${place.city} first';
    } else if (place != null) {
      line = 'Using your home city, ${place.city}';
    } else {
      line = 'See rides near you first';
    }

    return Padding(
      padding: fromGps ? padding.copyWith(right: AppSpacing.md) : padding,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: fromGps ? 28 : AppTouch.iosMin),
        child: Row(
          children: [
            Icon(
              fromGps ? Icons.near_me_rounded : Icons.location_off_outlined,
              size: 16,
              color: fromGps ? c.brand : c.ink3,
            ),
            const SizedBox(width: AppSpacing.xxs + 2),
            Expanded(
              child: Text(
                line,
                maxLines: 2,
                style: AppTypography.footnote.copyWith(color: c.ink2),
              ),
            ),
            if (!fromGps)
              TextButton(
                onPressed: onTurnOn,
                style: TextButton.styleFrom(
                  foregroundColor: c.brand,
                  minimumSize: const Size(AppTouch.iosMin, AppTouch.iosMin),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                  textStyle: AppTypography.footnote.copyWith(fontWeight: FontWeight.w700),
                ),
                child: const Text('Turn on location'),
              ),
          ],
        ),
      ),
    );
  }
}
