import 'package:flutter/material.dart';

import '../constants/plans.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../widgets/motion.dart';

/// The three plans side by side, monthly or yearly.
///
/// Hidden: only reachable from Settings when the app is compiled with
/// `--dart-define=FLETTRA_PLANS=true` (see `feature_flags.dart`). There are no
/// payments yet, so the "Get …" buttons say the plan is not open rather than
/// starting a purchase.
class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key});

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  BillingPeriod _period = BillingPeriod.monthly;

  void _notOpenYet(Plan plan) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text("${plan.name} isn't open yet.")));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: () => Navigator.maybePop(context),
        ),
        title: const Text('Plans'),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xxl + bottom),
        children: [
          Text('Pick how you ride',
              style: AppTypography.display.copyWith(color: c.ink)),
          const SizedBox(height: AppSpacing.xxs),
          Text('Change or cancel any time.',
              style: AppTypography.body.copyWith(color: c.ink2)),
          const SizedBox(height: AppSpacing.lg),
          _PeriodSwitch(
            value: _period,
            onChanged: (p) => setState(() => _period = p),
          ),
          const SizedBox(height: AppSpacing.lg),
          for (final (i, plan) in planCatalogue.indexed) ...[
            FadeSlideIn(
              index: i.clamp(0, 8),
              child: _PlanCard(
                plan: plan,
                period: _period,
                onGet: plan.isFree ? null : () => _notOpenYet(plan),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ),
    );
  }
}

// ─── Monthly / yearly switch ─────────────────────────────────────────────────

class _PeriodSwitch extends StatelessWidget {
  const _PeriodSwitch({required this.value, required this.onChanged});

  final BillingPeriod value;
  final ValueChanged<BillingPeriod> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final saving = yearlySavingPercent;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.xxs),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: AppRadius.pillR,
      ),
      child: Row(
        children: [
          Expanded(
            child: _Segment(
              label: 'Monthly',
              selected: value == BillingPeriod.monthly,
              onTap: () => onChanged(BillingPeriod.monthly),
            ),
          ),
          Expanded(
            child: _Segment(
              label: saving == null ? 'Yearly' : 'Yearly, save $saving%',
              selected: value == BillingPeriod.yearly,
              onTap: () => onChanged(BillingPeriod.yearly),
            ),
          ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final reduced = prefersReducedMotion(context);
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: label,
      excludeSemantics: true,
      // Excluding the children's semantics also drops the gesture's tap
      // action, so hand it to the node a screen reader activates.
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        haptic: !selected,
        child: AnimatedContainer(
          duration: reduced ? Duration.zero : AppDuration.base,
          curve: Curves.easeOut,
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
          decoration: BoxDecoration(
            color: selected ? c.solid : c.surfaceSunken,
            borderRadius: AppRadius.pillR,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: AppTypography.bodyStrong
                .copyWith(color: selected ? c.onSolid : c.ink2),
          ),
        ),
      ),
    );
  }
}

// ─── A plan ──────────────────────────────────────────────────────────────────

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan, required this.period, this.onGet});

  final Plan plan;
  final BillingPeriod period;
  final VoidCallback? onGet;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final perMonth = plan.perMonthInr(period);
    final yearly = plan.yearlyInr;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.cardR,
        border: plan.highlighted
            ? Border.all(color: c.ink, width: 2)
            : Border.all(color: c.rule),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PlanTag(text: plan.tag, tone: plan.tagTone),
          const SizedBox(height: AppSpacing.xs),
          Text(plan.name, style: AppTypography.title.copyWith(color: c.ink)),
          if (perMonth != null) ...[
            const SizedBox(height: AppSpacing.xxs),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: AppSpacing.xxs,
              children: [
                Text(formatInr(perMonth),
                    style: AppTypography.display.copyWith(color: c.ink)),
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text('a month',
                      style: AppTypography.callout.copyWith(color: c.ink2)),
                ),
              ],
            ),
            if (period == BillingPeriod.yearly && yearly != null)
              Text('${formatInr(yearly)} billed yearly',
                  style: AppTypography.footnote.copyWith(color: c.ink2)),
          ],
          const SizedBox(height: AppSpacing.sm),
          for (final line in plan.features) _FeatureLine(line),
          if (onGet != null) ...[
            const SizedBox(height: AppSpacing.sm),
            PlanButton(
              label: 'Get ${plan.name}',
              emphasis: plan.highlighted
                  ? PlanButtonEmphasis.highlight
                  : PlanButtonEmphasis.outlined,
              onTap: onGet!,
            ),
          ],
        ],
      ),
    );
  }
}

class _PlanTag extends StatelessWidget {
  const _PlanTag({required this.text, required this.tone});

  final String text;
  final PlanTagTone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (Color ground, Color ink) = switch (tone) {
      PlanTagTone.neutral => (c.surfaceSunken, c.ink2),
      PlanTagTone.brand => (c.brandWash, c.brand),
      PlanTagTone.route => (c.routeWash, c.route),
    };
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs, vertical: AppSpacing.xxs),
      decoration: BoxDecoration(color: ground, borderRadius: AppRadius.pillR),
      child: Text(text, style: AppTypography.caption.copyWith(color: ink)),
    );
  }
}

class _FeatureLine extends StatelessWidget {
  const _FeatureLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: ExcludeSemantics(
              child: Icon(Icons.check_rounded, size: 16, color: c.brand),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(text,
                style: AppTypography.callout.copyWith(color: c.ink2)),
          ),
        ],
      ),
    );
  }
}

// ─── Buttons ─────────────────────────────────────────────────────────────────

enum PlanButtonEmphasis {
  /// The lime fill. One per screen.
  highlight,

  /// Ink outline on the surface.
  outlined,
}

/// The full-width pill button used on the plans screen and the limit sheet.
class PlanButton extends StatelessWidget {
  const PlanButton({
    super.key,
    required this.label,
    required this.emphasis,
    required this.onTap,
  });

  final String label;
  final PlanButtonEmphasis emphasis;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final lime = emphasis == PlanButtonEmphasis.highlight;
    return Semantics(
      // Its own node, or the card's text merges into it and the whole card
      // reads as one long button.
      container: true,
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.xs),
          decoration: BoxDecoration(
            color: lime ? c.highlight : c.surface,
            borderRadius: AppRadius.pillR,
            border: lime ? null : Border.all(color: c.ink, width: 1.5),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: AppTypography.bodyStrong
                .copyWith(color: lime ? c.onHighlight : c.ink),
          ),
        ),
      ),
    );
  }
}
