import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/road_hazard.dart';
import '../motion.dart';
import 'hazard_pins.dart';

/// What a tap on a hazard's marker opens: what it is, how far, who reported
/// it and when, who else has seen it, and the two answers a rider can give.
///
/// The reporter gets "Remove report" in place of the two answers. With
/// neither [onVote] nor [onRemove] the card only tells.
class HazardCard extends StatelessWidget {
  const HazardCard({
    super.key,
    required this.hazard,
    required this.byline,
    required this.onClose,
    this.onVote,
    this.onRemove,
    this.busy = false,
  });

  final RoadHazard hazard;

  /// "12 km ahead · Vikram, 20 min ago".
  final String byline;
  final VoidCallback onClose;

  /// "Still there" and "Cleared". Null hides them.
  final ValueChanged<HazardVote>? onVote;

  /// "Remove report", shown for my own report. Null hides it.
  final VoidCallback? onRemove;

  /// A tap is on its way to the server: the buttons wait.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final colors = hazardColors(c, closed: hazard.closesRoad);
    final quiet = hazardConfirmLine(hazard);
    final vote = onVote;
    final remove = onRemove;

    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpacing.md, AppSpacing.sm, AppSpacing.xxs, AppSpacing.md),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.panelR,
        border: Border.all(color: c.rule),
        boxShadow: [
          BoxShadow(
              color: c.scrim.withValues(alpha: 0.18),
              blurRadius: 20,
              offset: const Offset(0, AppElevation.raised)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xxs),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration:
                      BoxDecoration(color: colors.wash, shape: BoxShape.circle),
                  child: Icon(hazardIcon(hazard.kind), size: 22, color: colors.fill),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Semantics(
                  container: true,
                  label: '${hazard.title}. $byline. $quiet',
                  child: ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xxs),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(hazard.title,
                              key: const Key('hazard-card-title'),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                          const SizedBox(height: 2),
                          Text(byline,
                              key: const Key('hazard-card-byline'),
                              style: AppTypography.footnote.copyWith(color: c.ink2)),
                          const SizedBox(height: 2),
                          Text(quiet,
                              key: const Key('hazard-card-confirmations'),
                              style: AppTypography.footnote.copyWith(color: c.ink3)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: 'Close',
                excludeSemantics: true,
                child: Pressable(
                  key: const Key('hazard-card-close'),
                  onTap: onClose,
                  scale: 0.9,
                  child: SizedBox(
                    width: AppTouch.min,
                    height: AppTouch.min,
                    child: Icon(Icons.close_rounded, size: 20, color: c.ink2),
                  ),
                ),
              ),
            ],
          ),
          if (hazard.mine && remove != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
              child: _CardButton(
                key: const Key('hazard-remove'),
                label: 'Remove report',
                icon: Icons.delete_outline_rounded,
                color: c.bad,
                onTap: busy ? null : remove,
              ),
            ),
          ] else if (!hazard.mine && vote != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
              child: Row(
                children: [
                  Expanded(
                    child: _CardButton(
                      key: const Key('hazard-still-there'),
                      label: 'Still there',
                      selected: hazard.myVote == HazardVote.confirm,
                      onTap: busy ? null : () => vote(HazardVote.confirm),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: _CardButton(
                      key: const Key('hazard-cleared'),
                      label: 'Cleared',
                      selected: hazard.myVote == HazardVote.clear,
                      onTap: busy ? null : () => vote(HazardVote.clear),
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

/// An outline button on the card. [selected], my own answer, fills it in
/// the brand's lime with a tick.
class _CardButton extends StatelessWidget {
  const _CardButton({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.icon,
    this.color,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final IconData? icon;

  /// The label's colour when not selected; ink otherwise.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fg = selected ? c.onHighlight : (color ?? c.ink);
    final shown = selected ? Icons.check_rounded : icon;
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        borderRadius: AppRadius.pillR,
        child: AnimatedContainer(
          duration: prefersReducedMotion(context) ? Duration.zero : AppDuration.fast,
          height: AppTouch.min,
          decoration: BoxDecoration(
            // Always painted: the card's own surface when not chosen.
            color: selected ? c.highlight : c.surfaceRaised,
            borderRadius: AppRadius.pillR,
            border: Border.all(color: selected ? c.highlight : c.rule),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (shown != null) ...[
                Icon(shown, size: 16, color: fg),
                const SizedBox(width: AppSpacing.xxs),
              ],
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.callout
                        .copyWith(color: fg, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
