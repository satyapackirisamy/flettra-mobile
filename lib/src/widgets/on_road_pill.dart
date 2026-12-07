import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';

/// Marks a ride that has set off: a dark pill with a lime dot.
///
/// It takes the place of "seats left" on a card, since a ride on the road has
/// no seats to offer, and it is the one dark mark among the pale ones so a
/// started ride is the first thing the eye lands on in a list.
class OnRoadPill extends StatelessWidget {
  const OnRoadPill({super.key});

  static const String label = 'On the road';

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm - 1, vertical: AppSpacing.xs - 1),
          decoration:
              BoxDecoration(color: c.ink, borderRadius: AppRadius.pillR),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                    color: c.highlight, shape: BoxShape.circle),
              ),
              const SizedBox(width: AppSpacing.xxs + 2),
              Text(label,
                  style: AppTypography.footnote
                      .copyWith(color: c.onInk, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}
