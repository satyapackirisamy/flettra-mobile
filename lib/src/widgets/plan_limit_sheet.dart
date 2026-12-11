import 'package:flutter/material.dart';

import '../constants/plans.dart';
import '../screens/plans_screen.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import 'motion.dart';

/// Tells a free rider they have reached a limit and points at Ride Pro.
///
/// Built and tested, but deliberately not called from anywhere yet: nothing
/// in the app enforces plan limits, and the plans screen is hidden behind
/// `plansEnabled`. Wire it in only once both are true.
///
/// [resetNote], when given, is a small line at the foot such as
/// "Free plans come back on 1 January."
Future<void> showPlanLimitSheet(
  BuildContext context, {
  required String title,
  required String body,
  String? resetNote,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) =>
        PlanLimitSheet(title: title, body: body, resetNote: resetNote),
  );
}

class PlanLimitSheet extends StatelessWidget {
  const PlanLimitSheet({
    super.key,
    required this.title,
    required this.body,
    this.resetNote,
  });

  final String title;
  final String body;
  final String? resetNote;

  void _seePlans(BuildContext context) {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(fadeThroughRoute<void>(const PlansScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final from = rideProPlan.yearlyPerMonthInr ?? rideProPlan.monthlyInr;
    final note = resetNote;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: c.brandWash,
                  borderRadius: AppRadius.cardR,
                ),
                child: Icon(Icons.route_rounded, color: c.brand, size: 24),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Semantics(
              header: true,
              child: Text(title,
                  style: AppTypography.title.copyWith(color: c.ink)),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(body, style: AppTypography.body.copyWith(color: c.ink2)),
            const SizedBox(height: AppSpacing.lg),
            Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md, vertical: AppSpacing.sm),
              decoration: BoxDecoration(
                color: c.surfaceSunken,
                borderRadius: AppRadius.cardR,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(rideProPlan.name,
                        style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                  ),
                  if (from != null) ...[
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        'from ${formatInr(from)} a month',
                        textAlign: TextAlign.end,
                        style: AppTypography.callout.copyWith(color: c.ink2),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            PlanButton(
              label: 'See plans',
              emphasis: PlanButtonEmphasis.highlight,
              onTap: () => _seePlans(context),
            ),
            const SizedBox(height: AppSpacing.xxs),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(AppTouch.min),
                  foregroundColor: c.ink2,
                  shape: const RoundedRectangleBorder(
                      borderRadius: AppRadius.pillR),
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: Text('Not now',
                    style: AppTypography.bodyStrong.copyWith(color: c.ink2)),
              ),
            ),
            if (note != null && note.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xxs),
              SizedBox(
                width: double.infinity,
                child: Text(note,
                    textAlign: TextAlign.center,
                    style: AppTypography.footnote.copyWith(color: c.ink3)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
