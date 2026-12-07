import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/ride_plan.dart';
import '../widgets/motion.dart';

/// The plan "Plan it for me" came back with.
///
/// Pops with true when the rider chooses "Use this plan"; anything else
/// leaves the ride form as it was.
class RidePlanScreen extends StatelessWidget {
  const RidePlanScreen({super.key, required this.plan});

  final RidePlan plan;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          'Your plan',
          style: AppTypography.title.copyWith(color: c.ink),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.xl,
        ),
        children: [
          Text(
            plan.title,
            style: AppTypography.display.copyWith(color: c.ink),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            '${plan.bike ? 'Bike' : 'Car'} · ${plan.riders} '
            '${plan.riders == 1 ? 'rider' : 'riders'}',
            style: AppTypography.callout.copyWith(color: c.ink2),
          ),
          const SizedBox(height: AppSpacing.md),
          _Totals(plan: plan),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < plan.dayPlans.length; i++)
            FadeSlideIn(
              index: i.clamp(0, 8),
              child: _DayCard(day: plan.dayPlans[i]),
            ),
          if (plan.tips.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xxs),
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: c.warnWash,
                borderRadius: AppRadius.cardR,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final tip in plan.tips)
                    Padding(
                      padding:
                          const EdgeInsets.symmetric(vertical: AppSpacing.xxs / 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.shield_outlined, size: 16, color: c.warn),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: Text(
                              tip,
                              style:
                                  AppTypography.callout.copyWith(color: c.ink),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Text(
            'Written by AI. Check road and weather conditions before you ride.',
            textAlign: TextAlign.center,
            style: AppTypography.footnote.copyWith(color: c.ink2),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.sm,
        ),
        child: FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: c.brand,
            foregroundColor: c.onBrand,
            minimumSize: const Size.fromHeight(52),
            shape: const RoundedRectangleBorder(borderRadius: AppRadius.pillR),
          ),
          child: const Text('Use this plan'),
        ),
      ),
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals({required this.plan});

  final RidePlan plan;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget cell(String label, String value) => Expanded(
          child: Semantics(
            container: true,
            excludeSemantics: true,
            label: '$label $value',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: AppTypography.footnote.copyWith(color: c.ink2),
                ),
                const SizedBox(height: AppSpacing.xxs / 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: AppTypography.heading.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
          ),
        );

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: AppRadius.cardR,
      ),
      child: Row(
        children: [
          cell('Distance', plan.distanceLabel),
          const SizedBox(width: AppSpacing.sm),
          cell('Days', plan.daysLabel),
          const SizedBox(width: AppSpacing.sm),
          cell('Per head', plan.perHeadLabel),
        ],
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.day});

  final PlanDay day;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final km = day.distanceLabel;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.cardR,
        border: Border.all(color: c.rule),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  day.heading,
                  style: AppTypography.bodyStrong.copyWith(color: c.ink),
                ),
              ),
              if (km.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.xs),
                Text(
                  km,
                  style: AppTypography.callout.copyWith(color: c.ink2),
                ),
              ],
            ],
          ),
          for (final note in day.notes)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: c.ink3,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      note.line,
                      style: AppTypography.callout.copyWith(color: c.ink),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
