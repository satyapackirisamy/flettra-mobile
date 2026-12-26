import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import 'motion.dart';

/// The pieces the new-ride form is built from.
///
/// The form has to fit one screen, so each piece is as short as a 48 pt touch
/// target allows and never fixes its own height: at a larger text size it
/// grows and the screen scrolls instead of clipping.

/// A raised card with a hairline, the container for each block of the form.
class FormCard extends StatelessWidget {
  const FormCard({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: padding,
      // Rows inside paint their own background; this keeps them inside the
      // rounded corners.
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.cardR,
      ),
      // The hairline goes on top, or a row's background would paint over the
      // rounded corners of it.
      foregroundDecoration: BoxDecoration(
        borderRadius: AppRadius.cardR,
        border: Border.all(color: c.rule),
      ),
      child: child,
    );
  }
}

/// The small word above a value: "From", "Leave", "Seats".
class FormLabel extends StatelessWidget {
  const FormLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.footnote.copyWith(color: context.c.ink3),
      );
}

/// Seats, with a minus and a plus.
class SeatStepper extends StatelessWidget {
  const SeatStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 1,
    this.max = 20,
  });

  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return FormCard(
      padding: const EdgeInsets.only(left: AppSpacing.sm),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                label: 'Seats',
                value: '$value',
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const FormLabel('Seats'),
                      // As tall as the amount field beside it, so the two
                      // tiles' labels and values sit on the same lines.
                      Container(
                        constraints: const BoxConstraints(minHeight: 32),
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '$value',
                          key: const ValueKey('seats-value'),
                          style: AppTypography.heading.copyWith(color: c.ink),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _StepButton(
              icon: Icons.remove_rounded,
              label: 'One seat fewer',
              onTap: value > min ? () => onChanged(value - 1) : null,
            ),
            _StepButton(
              icon: Icons.add_rounded,
              label: 'One more seat',
              onTap: value < max ? () => onChanged(value + 1) : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Pressable(
        onTap: onTap,
        // Fires on every tap of a run of taps.
        haptic: false,
        child: SizedBox(
          width: AppTouch.min,
          height: AppTouch.min,
          child: Center(
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: c.surfaceSunken,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 18, color: enabled ? c.ink : c.ink3),
            ),
          ),
        ),
      ),
    );
  }
}

/// One count on a line of its own: what it is, a line about it, and a minus
/// and a plus. The car trip form uses three of these in one card.
class CountStepperRow extends StatelessWidget {
  const CountStepperRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
    this.min = 1,
    this.max = 20,
    this.fewerLabel = 'One fewer',
    this.moreLabel = 'One more',
  });

  final String label;
  final String? hint;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;
  final String fewerLabel;
  final String moreLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              label: hint == null ? label : '$label. $hint',
              value: '$value',
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: AppTypography.callout.copyWith(
                          color: c.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (hint != null)
                        Text(
                          hint!,
                          style: AppTypography.footnote.copyWith(color: c.ink3),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _StepButton(
            icon: Icons.remove_rounded,
            label: fewerLabel,
            onTap: value > min ? () => onChanged(value - 1) : null,
          ),
          ExcludeSemantics(
            child: SizedBox(
              width: 28,
              child: Text(
                '$value',
                textAlign: TextAlign.center,
                style: AppTypography.heading.copyWith(color: c.ink),
              ),
            ),
          ),
          _StepButton(
            icon: Icons.add_rounded,
            label: moreLabel,
            onTap: value < max ? () => onChanged(value + 1) : null,
          ),
        ],
      ),
    );
  }
}

/// A hairline between the rows of one card.
class FormRule extends StatelessWidget {
  const FormRule({super.key});

  @override
  Widget build(BuildContext context) =>
      Container(height: 1, color: context.c.rule);
}

/// One choice in a [SegmentedChoice].
class SegmentOption<T> {
  const SegmentOption({required this.value, required this.label, this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// A pill with two or three sides; the chosen side is filled with ink.
class SegmentedChoice<T> extends StatelessWidget {
  const SegmentedChoice({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<SegmentOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: AppRadius.pillR,
        border: Border.all(color: c.rule),
      ),
      child: Row(
        children: [
          for (final option in options)
            Expanded(
              child: Semantics(
                button: true,
                selected: option.value == value,
                label: option.label,
                child: Pressable(
                  onTap: () => onChanged(option.value),
                  child: AnimatedContainer(
                    duration: AppDuration.fast,
                    constraints: const BoxConstraints(minHeight: 42),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs,
                      vertical: AppSpacing.xxs,
                    ),
                    decoration: BoxDecoration(
                      color: option.value == value ? c.solid : c.surfaceSunken,
                      borderRadius: AppRadius.pillR,
                    ),
                    child: ExcludeSemantics(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (option.icon != null) ...[
                            Icon(
                              option.icon,
                              size: 18,
                              color: option.value == value ? c.onSolid : c.ink2,
                            ),
                            const SizedBox(width: AppSpacing.xxs + 2),
                          ],
                          Flexible(
                            child: Text(
                              option.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.callout.copyWith(
                                fontWeight: FontWeight.w600,
                                color:
                                    option.value == value ? c.onSolid : c.ink2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A row that opens a sheet: an icon, what it is, and what is chosen now.
class OptionRow extends StatelessWidget {
  const OptionRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onTap,
    this.divider = true,
  });

  final IconData icon;
  final String title;

  /// What is chosen now, or "Add" when nothing is.
  final String value;
  final VoidCallback onTap;

  /// A hairline under the row; off for the last row in a card.
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: title,
      value: value,
      child: Pressable(
        onTap: onTap,
        scale: 0.99,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            border: divider
                ? Border(bottom: BorderSide(color: c.ruleSoft))
                : null,
          ),
          child: ExcludeSemantics(
            child: Row(
              children: [
                Icon(icon, size: 20, color: c.brand),
                const SizedBox(width: AppSpacing.sm),
                // The title keeps its words; the value gives way first and
                // ends at the chevron on the right edge.
                Expanded(
                  flex: 3,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.callout.copyWith(
                      color: c.ink,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  flex: 2,
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: AppTypography.footnote.copyWith(color: c.ink3),
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 20, color: c.ink3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A card to choose between, as in "Anyone" against "My circle".
class ChoiceCard extends StatelessWidget {
  const ChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      selected: selected,
      label: '$title. $subtitle',
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: AppDuration.fast,
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: selected ? c.brandWash : c.surfaceRaised,
            borderRadius: AppRadius.cardR,
            border: Border.all(
              color: selected ? c.brand : c.rule,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: selected ? c.brand : c.ink2),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  title,
                  style: AppTypography.callout.copyWith(
                    color: c.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  subtitle,
                  style: AppTypography.footnote.copyWith(color: c.ink2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Same day trip?": a ticked ride comes back on the day it leaves. Sits
/// under the return date on the forms that ask for one.
class SameDayCheck extends StatelessWidget {
  const SameDayCheck({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      checked: value,
      label: 'Same day trip',
      hint: 'Back on the day you leave',
      child: InkWell(
        onTap: () => onChanged(!value),
        child: ExcludeSemantics(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppTouch.min),
            child: Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: Row(
                children: [
                  IgnorePointer(
                    child: Checkbox(
                      value: value,
                      onChanged: (_) {},
                      activeColor: c.brand,
                      checkColor: c.onBrand,
                      side: BorderSide(color: c.ink3, width: 1.5),
                    ),
                  ),
                  Text(
                    'Same day trip?',
                    style: AppTypography.callout
                        .copyWith(color: c.ink, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      value ? 'Back the day you leave' : '',
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.footnote.copyWith(color: c.ink3),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A quiet note under a control: a shield and a few lines that say what the
/// choice above it means, as under "Women only".
class FormNote extends StatelessWidget {
  const FormNote({
    super.key,
    required this.text,
    this.icon = Icons.verified_user_outlined,
  });

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: AppRadius.cardR,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Icon(icon, size: 18, color: c.ink2)),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              text,
              style: AppTypography.footnote.copyWith(color: c.ink2),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens one of the form's sheets: a title, the sheet's own content, and a
/// "Done" button. Grows with its content and stays above the keyboard.
Future<void> showFormSheet(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final c = sheetContext.c;
      return Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: AppTypography.title.copyWith(color: c.ink),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Builder(builder: builder),
                const SizedBox(height: AppSpacing.md),
                FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.brand,
                    foregroundColor: c.onBrand,
                    minimumSize: const Size.fromHeight(AppTouch.min),
                    shape: const RoundedRectangleBorder(
                      borderRadius: AppRadius.pillR,
                    ),
                  ),
                  child: const Text('Done'),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
