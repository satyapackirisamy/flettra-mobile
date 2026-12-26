import 'package:flutter/material.dart';

import '../../services/api_settle.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/expenses.dart' show rupees;
import '../motion.dart';
import 'pill_button.dart';

/// "Did you pay Vikram ₹200?" True only on "Yes, mark as paid", false on
/// "Not yet", null when the sheet was dismissed without an answer.
///
/// Riders pay each other outside Flettra; this only records that they did.
///
/// With [onRecord], "Yes, mark as paid" runs it in the sheet: the button
/// shows its progress and a tick, and the sheet closes with true once that has
/// shown, or at once with false when [onRecord] answers false (it reports the
/// failure itself).
Future<bool?> showPaidConfirmSheet(
  BuildContext context, {
  required SettleTransfer transfer,
  Future<bool> Function()? onRecord,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) {
      final c = sheet.c;
      final name = transfer.to.shortName;
      var recording = false;
      return StatefulBuilder(builder: (sheet, setSheet) => SafeArea(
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
                    child: onRecord == null
                        ? PillButton(label: 'Yes, mark as paid', onTap: () => Navigator.of(sheet).pop(true))
                        : AnswerButton(
                            label: 'Yes, mark as paid',
                            doneLabel: 'Marked as paid',
                            background: c.solid,
                            foreground: c.onSolid,
                            borderRadius: AppRadius.pillR,
                            textStyle: AppTypography.bodyStrong.copyWith(fontWeight: FontWeight.w700),
                            onPressed: () async {
                              setSheet(() => recording = true);
                              final ok = await onRecord();
                              if (!ok && sheet.mounted) Navigator.of(sheet).pop(false);
                              return ok;
                            },
                            onDone: () {
                              if (sheet.mounted) Navigator.of(sheet).pop(true);
                            },
                          ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: PillButton(
                      label: 'Not yet',
                      style: PillStyle.outline,
                      onTap: recording ? null : () => Navigator.of(sheet).pop(false),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ));
    },
  );
}
