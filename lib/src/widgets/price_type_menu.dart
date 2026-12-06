import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/ride_price.dart';

/// The Budget / Cost choice that sits inside a ride's amount field.
///
/// It lives in the field rather than beside it because the two are one answer:
/// the number means nothing until you know which of these it is. Each option
/// carries a line saying what it commits the organiser to.
class PriceTypeMenu extends StatelessWidget {
  const PriceTypeMenu({super.key, required this.value, required this.onChanged});

  final RidePriceType value;
  final ValueChanged<RidePriceType> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return PopupMenuButton<RidePriceType>(
      initialValue: value,
      onSelected: onChanged,
      tooltip: 'What this amount means',
      position: PopupMenuPosition.under,
      color: c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.cardR,
        side: BorderSide(color: c.rule),
      ),
      constraints: const BoxConstraints(maxWidth: 300),
      itemBuilder: (context) => [
        for (final type in RidePriceType.values)
          PopupMenuItem<RidePriceType>(
            value: type,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 24,
                  child: type == value
                      ? Icon(Icons.check_rounded, size: 18, color: c.brand)
                      : null,
                ),
                Expanded(
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(type.label,
                            style: AppTypography.bodyStrong
                                .copyWith(color: c.ink)),
                        Text(type.organiserHint,
                            style: AppTypography.footnote
                                .copyWith(color: c.ink2)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        // Tall enough to be a comfortable target inside a 48pt field.
        constraints: const BoxConstraints(minHeight: 32),
        padding: const EdgeInsets.only(left: AppSpacing.sm, right: AppSpacing.xxs + 2),
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          borderRadius: AppRadius.pillR,
          border: Border.all(color: c.rule),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(value.label,
                style: AppTypography.footnote
                    .copyWith(color: c.ink, fontWeight: FontWeight.w700)),
            Icon(Icons.expand_more_rounded, size: 18, color: c.ink2),
          ],
        ),
      ),
    );
  }
}
