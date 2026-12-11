import 'package:flutter/material.dart';

import '../../services/api_settle.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/expenses.dart' show rupees;
import 'pill_button.dart';

/// "Did you pay Vikram ₹200?" True only on "Yes, mark as paid", false on
/// "Not yet", null when the sheet was dismissed without an answer.
///
/// Riders pay each other outside Flettra; this only records that they did.
Future<bool?> showPaidConfirmSheet(BuildContext context, {required SettleTransfer transfer}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) {
      final c = sheet.c;
      final name = transfer.to.shortName;
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Did you pay $name ${rupees(transfer.amount)}?', style: AppTypography.title.copyWith(color: c.ink)),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                'Pay outside Flettra, then mark it here. $name will be asked to confirm.',
                style: AppTypography.callout.copyWith(color: c.ink2),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: PillButton(label: 'Yes, mark as paid', onTap: () => Navigator.of(sheet).pop(true)),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: PillButton(
                      label: 'Not yet',
                      style: PillStyle.outline,
                      onTap: () => Navigator.of(sheet).pop(false),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
