import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';

/// Marks a ride that has set off: a dark pill with a lime dot.
///
/// It takes the place of "seats left" on a card, since a ride on the road has
/// no seats to offer, and it is the one dark mark among the pale ones so a
/// started ride is the first thing the eye lands on in a list.
///
/// [text] is "Resting" or "Paused" for a ride that has stopped (see
/// `rideOnRoadLabel`); the dot then goes quiet instead of lime.
class OnRoadPill extends StatelessWidget {
  const OnRoadPill({super.key, this.text = label});

  static const String label = 'On the road';

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      label: text,
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm - 1, vertical: AppSpacing.xs - 1),
          decoration:
              BoxDecoration(color: c.photoChip, borderRadius: AppRadius.pillR),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                    color: text == label
                        ? c.highlight
                        : c.onPhotoChip.withValues(alpha: 0.5),
                    shape: BoxShape.circle),
              ),
              const SizedBox(width: AppSpacing.xxs + 2),
              Text(text,
                  style: AppTypography.footnote
                      .copyWith(color: c.onPhotoChip, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}
