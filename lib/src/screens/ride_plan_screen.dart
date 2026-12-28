import 'package:flutter/material.dart';

import '../services/planner_api.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/ride_plan.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/confirm_action_sheet.dart';
import '../widgets/motion.dart';
import '../widgets/plan_day_edit_sheet.dart';
import '../widgets/settle/pill_button.dart';
import '../services/usage_data.dart';

/// What the rider did with the plan on "Your plan".
class PlanReview {
  /// "Use this plan": [plan] is the plan as it was on screen at that moment,
  /// the rider's own edits and any rewrites included.
  const PlanReview.use(RidePlan this.plan, {this.remaining});

  /// "Start over": the plan is discarded and the rider writes a new sentence.
  const PlanReview.startOver({this.remaining}) : plan = null;

  /// The plan to use, or null when the rider chose to start over.
  final RidePlan? plan;

  /// How many plans are left today after any changes asked for here, when
  /// that is known.
  final int? remaining;

  bool get startOver => plan == null;
}

/// The plan "Plan it for me" came back with, and the ways to change it before
/// it is used: a day edited by hand, or the whole plan rewritten from a
/// sentence.
///
/// Pops with a [PlanReview] when the rider chooses "Use this plan" or "Start
/// over"; going back pops with nothing and leaves the ride form as it was.
class RidePlanScreen extends StatefulWidget {
  const RidePlanScreen({
    super.key,
    required this.plan,
    this.api = const PlannerApi(),
    this.remaining,
  });

  /// The plan to open on.
  final RidePlan plan;

  /// Where "Rewrite plan" asks for changes. Tests pass their own.
  final PlannerApi api;

  /// How many plans the rider has left today, a change being one of them.
  /// Null when it is not known; the count is then left off.
  final int? remaining;

  @override
  State<RidePlanScreen> createState() => _RidePlanScreenState();
}

class _RidePlanScreenState extends State<RidePlanScreen> {
  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.ridePlan);
  }

  /// The plan on screen: what "Use this plan" hands back.
  late RidePlan _plan = widget.plan;
  late int? _remaining = widget.remaining;

  final TextEditingController _change = TextEditingController();

  /// A rewrite is on its way: everything that would change the plan waits.
  bool _working = false;
  String? _changeError;

  @override
  void dispose() {
    _change.dispose();
    super.dispose();
  }

  Future<void> _editDay(int index) async {
    final day = await showPlanDayEditSheet(
      context,
      day: _plan.dayPlans[index],
    );
    if (day == null || !mounted) return;
    setState(() => _plan = _plan.withDay(index, day));
  }

  Future<void> _rewrite() async {
    final text = _change.text.trim();
    if (text.length < minPlanChangeLength) {
      setState(() => _changeError = 'Say what should change.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _working = true;
      _changeError = null;
    });
    try {
      // The plan as it is on screen, so edits made by hand are kept.
      final answer = await widget.api.revise(_plan, text);
      if (!mounted) return;
      setState(() {
        _plan = answer.plan;
        _remaining = answer.remaining;
        _working = false;
        _change.clear();
      });
      Haptic.success();
      showSuccess(context, 'Plan updated');
    } on PlannerFailure catch (failure) {
      if (!mounted) return;
      Haptic.warning();
      setState(() {
        _working = false;
        _changeError = failure.message;
      });
      // The count may have moved (the daily limit, say), so ask again.
      _reloadRemaining();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _changeError =
            "Couldn't change the plan just now. Try again in a moment.";
      });
    }
  }

  Future<void> _reloadRemaining() async {
    try {
      final status = await widget.api.status();
      if (!mounted) return;
      setState(() => _remaining = status.remaining);
    } catch (_) {
      // Keep the last count rather than guess.
    }
  }

  Future<void> _startOver() async {
    final yes = await showConfirmActionSheet(
      context,
      title: 'Start over?',
      lines: const ['This plan will be discarded.'],
      confirmLabel: 'Start over',
      cancelLabel: 'Keep this plan',
      // Nothing to send: the plan only lives on this screen.
      onConfirm: () async {},
      failure: "Couldn't start over. Try again.",
    );
    if (!yes || !mounted) return;
    _leave(PlanReview.startOver(remaining: _remaining));
  }

  void _use() => _leave(PlanReview.use(_plan, remaining: _remaining));

  void _leave(PlanReview review) {
    // "Plan updated" belongs to this screen: taken down with it, so what the
    // ride form says next is not left waiting behind it.
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    Navigator.of(context).pop(review);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final plan = _plan;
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
              child: _DayCard(
                day: plan.dayPlans[i],
                onEdit: _working ? null : () => _editDay(i),
              ),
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
          const SizedBox(height: AppSpacing.sm),
          _AskForChanges(
            controller: _change,
            remaining: _remaining,
            working: _working,
            error: _changeError,
            onChanged: () {
              if (_changeError != null) setState(() => _changeError = null);
            },
            onRewrite: _rewrite,
          ),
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
        child: LayoutBuilder(
          builder: (context, bar) => Row(
            children: [
              // Its own width, up to two fifths of the bar: the label shrinks
              // before it can push "Use this plan" off a narrow phone.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: bar.maxWidth * 0.4),
                child: OutlinedButton(
                  onPressed: _working ? null : _startOver,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.ink,
                    minimumSize: const Size(AppTouch.min, 52),
                    padding:
                        const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                    shape: const RoundedRectangleBorder(
                        borderRadius: AppRadius.pillR),
                  ),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Start over', maxLines: 1, softWrap: false),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: FilledButton(
                  onPressed: _working ? null : _use,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.brand,
                    foregroundColor: c.onBrand,
                    minimumSize: const Size.fromHeight(52),
                    shape: const RoundedRectangleBorder(
                        borderRadius: AppRadius.pillR),
                  ),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Use this plan', maxLines: 1, softWrap: false),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Ask for changes": a sentence in, the whole plan rewritten. Shows what is
/// left today, and says so in place of the box once nothing is.
class _AskForChanges extends StatelessWidget {
  const _AskForChanges({
    required this.controller,
    required this.remaining,
    required this.working,
    required this.error,
    required this.onChanged,
    required this.onRewrite,
  });

  final TextEditingController controller;
  final int? remaining;
  final bool working;
  final String? error;
  final VoidCallback onChanged;
  final VoidCallback onRewrite;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final remaining = this.remaining;
    final spent = remaining != null && remaining <= 0;
    final error = this.error;

    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: AppRadius.chipR,
          borderSide: BorderSide(color: color, width: width),
        );

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.cardR,
        border: Border.all(color: c.rule),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Ask for changes',
              style: AppTypography.bodyStrong.copyWith(color: c.ink),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          if (spent)
            Text(
              "You have used today's plans. More tomorrow.",
              style: AppTypography.callout.copyWith(color: c.ink2),
            )
          else ...[
            TextField(
              controller: controller,
              enabled: !working,
              minLines: 2,
              maxLines: 4,
              maxLength: maxPlanChangeLength,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => onChanged(),
              style: AppTypography.body.copyWith(color: c.ink),
              decoration: InputDecoration(
                hintText: 'Skip Trichy, add a jeep safari on day 3',
                hintStyle: AppTypography.body.copyWith(color: c.ink3),
                hintMaxLines: 2,
                counterText: '',
                filled: true,
                fillColor: c.surfaceSunken,
                contentPadding: const EdgeInsets.all(AppSpacing.sm),
                border: border(c.rule),
                enabledBorder: border(c.rule),
                disabledBorder: border(c.ruleSoft),
                focusedBorder: border(c.brand, 1.5),
              ),
            ),
            if (error != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.error_outline_rounded, size: 16, color: c.bad),
                    const SizedBox(width: AppSpacing.xxs),
                    Expanded(
                      child: Text(
                        error,
                        style: AppTypography.footnote.copyWith(color: c.bad),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (working) ...[
              const SizedBox(height: AppSpacing.xs),
              Semantics(
                liveRegion: true,
                child: Text(
                  'Rewriting your plan. This can take up to a minute.',
                  style: AppTypography.footnote.copyWith(color: c.ink2),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.xxs),
            LayoutBuilder(
              builder: (context, row) => Row(
                children: [
                  Expanded(
                    child: remaining == null
                        ? const SizedBox.shrink()
                        : Text(
                            changesLeftLabel(remaining),
                            style:
                                AppTypography.footnote.copyWith(color: c.ink2),
                          ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  // The pill is as wide as its label; on a narrow phone at a
                  // large text size it shrinks rather than push the count out.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: row.maxWidth * 0.6),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: PillButton(
                        label: 'Rewrite plan',
                        compact: true,
                        busy: working,
                        onTap: working ? null : onRewrite,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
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
  const _DayCard({required this.day, required this.onEdit});

  final PlanDay day;

  /// Opens the day for editing by hand. Null while a rewrite is on its way.
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final km = day.distanceLabel;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      // Tighter at the top and the right, where the edit button brings its
      // own room: the heading and the notes still sit 16 from the edge.
      padding: EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xxs,
          AppSpacing.xxs, day.notes.isEmpty ? AppSpacing.xxs : AppSpacing.md),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.cardR,
        border: Border.all(color: c.rule),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Text(
                    day.heading,
                    style: AppTypography.bodyStrong.copyWith(color: c.ink),
                  ),
                ),
              ),
              if (km.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.xs),
                Text(
                  km,
                  style: AppTypography.callout.copyWith(color: c.ink2),
                ),
              ],
              IconButton(
                tooltip: 'Edit day ${day.day}',
                onPressed: onEdit,
                icon: Icon(
                  Icons.edit_outlined,
                  size: 20,
                  color: onEdit == null ? c.ink3 : c.brand,
                ),
              ),
            ],
          ),
          for (var i = 0; i < day.notes.length; i++)
            Padding(
              padding: EdgeInsets.only(
                  top: i == 0 ? 0 : AppSpacing.xs, right: AppSpacing.sm),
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
                      day.notes[i].line,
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
