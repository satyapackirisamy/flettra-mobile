import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../motion.dart';

/// How a [PillButton] is drawn.
enum PillStyle {
  /// [FlettraColors.solid] fill, [FlettraColors.onSolid] text: the one thing to do.
  primary,

  /// Hairline outline: a second choice.
  outline,

  /// Text only, quiet: a way out.
  text,
}

/// The pill buttons of the settle-up screen and its sheets.
///
/// [compact] is the small one at the end of a row; the full one fills the
/// sheet's width. Both keep a 48pt touch target.
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.style = PillStyle.primary,
    this.compact = false,
    this.busy = false,
    this.danger = false,
  });

  final String label;

  /// Null draws it disabled.
  final VoidCallback? onTap;
  final PillStyle style;
  final bool compact;

  /// Shows a small spinner in place of the label, and ignores taps.
  final bool busy;

  /// Draws the label in the warning colour, for "Remove".
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final enabled = onTap != null && !busy;
    final fill = style == PillStyle.primary ? c.solid : Colors.transparent;
    final fg = style == PillStyle.primary
        ? c.onSolid
        : danger
            ? c.bad
            : c.ink;
    final textStyle = (compact ? AppTypography.callout : AppTypography.bodyStrong)
        .copyWith(color: fg, fontWeight: FontWeight.w700);

    final pill = AnimatedOpacity(
      duration: AppDuration.fast,
      opacity: enabled || busy ? 1 : 0.45,
      child: Container(
        // Grows with the text size; never shorter than the design.
        constraints: BoxConstraints(minHeight: compact ? AppTouch.min - AppSpacing.sm : AppTouch.min),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? AppSpacing.sm : AppSpacing.lg,
          vertical: AppSpacing.xs,
        ),
        alignment: compact ? null : Alignment.center,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: AppRadius.pillR,
          border: style == PillStyle.outline ? Border.all(color: c.rule) : null,
        ),
        child: busy
            ? SizedBox.square(
                dimension: AppSpacing.md,
                child: CircularProgressIndicator(strokeWidth: 2, color: fg),
              )
            : Text(label, textAlign: TextAlign.center, style: textStyle),
      ),
    );

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: enabled ? onTap : null,
        scale: 0.96,
        // The tap target is 48pt whatever the pill's drawn height.
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: AppTouch.min,
            minWidth: compact ? AppTouch.min : double.infinity,
          ),
          child: compact ? Center(widthFactor: 1, heightFactor: 1, child: pill) : Center(heightFactor: 1, child: pill),
        ),
      ),
    );
  }
}
