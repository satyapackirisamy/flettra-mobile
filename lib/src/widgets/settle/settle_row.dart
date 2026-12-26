import 'package:flutter/material.dart';

import '../../services/api_settle.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/expenses.dart' show rupees;
import '../avatar.dart';

/// One payment on the settle-up screen: who, a line under it, the amount, and
/// whatever can be done about it.
class SettleRow extends StatelessWidget {
  const SettleRow({
    super.key,
    required this.person,
    required this.title,
    required this.subtitle,
    required this.amount,
    this.first = false,
    this.quiet = false,
    this.trailing,
    this.trailingLabel,
    this.below,
  });

  /// Whose face the row shows.
  final SettlePerson person;
  final String title;
  final String subtitle;
  final double amount;

  /// The first row of a section has no rule above it.
  final bool first;

  /// Settled and read-only rows read softer.
  final bool quiet;

  /// A button or chip at the end of the row.
  final Widget? trailing;

  /// The words on [trailing], so the row can tell whether it fits beside the
  /// amount or has to move to a line of its own.
  final String? trailingLabel;

  /// A second line of actions, right-aligned under the row.
  final Widget? below;

  static double _width(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    return painter.width;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final strong = quiet ? c.ink2 : c.ink;
    final amountStyle = AppTypography.bodyStrong.copyWith(color: strong, fontWeight: FontWeight.w700);
    final titleStyle = AppTypography.bodyStrong.copyWith(color: strong);
    final more = below;
    final action = trailing;

    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: Colors.transparent,
        border: first ? null : Border(top: BorderSide(color: c.rule)),
      ),
      child: LayoutBuilder(builder: (context, box) {
        // The button stays beside the amount only when the name still gets a
        // readable width; at large text sizes on a narrow phone it moves to a
        // line of its own instead of squeezing the row until it overflows.
        var inline = true;
        if (action != null) {
          final label = trailingLabel ?? '';
          final actionWidth =
              _width(context, label, AppTypography.callout.copyWith(fontWeight: FontWeight.w700)) + AppSpacing.xl + AppSpacing.xs;
          final amountWidth = _width(context, rupees(amount), amountStyle);
          final nameWidth = _width(context, title, titleStyle).clamp(0.0, _width(context, 'Rider name', titleStyle));
          final needed = 36 + AppSpacing.sm + nameWidth + AppSpacing.xs + amountWidth + AppSpacing.xs + actionWidth;
          inline = needed <= box.maxWidth;
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Row(
              children: [
                Avatar(imageUrl: person.profilePicture, name: person.fullName, size: 36),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.footnote.copyWith(color: c.ink2),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(rupees(amount), maxLines: 1, softWrap: false, style: amountStyle),
                if (action != null && inline) ...[
                  const SizedBox(width: AppSpacing.xs),
                  action,
                ],
              ],
            ),
            if (more != null || (action != null && !inline))
              Wrap(
                alignment: WrapAlignment.end,
                spacing: AppSpacing.xs,
                children: [
                  if (more != null) more,
                  if (action != null && !inline) action,
                ],
              ),
          ],
        );
      }),
    );
  }
}

/// The green "Settled" chip.
class SettledChip extends StatelessWidget {
  const SettledChip({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: AppSpacing.xxs),
      decoration: BoxDecoration(color: c.okWash, borderRadius: AppRadius.pillR),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_rounded, size: 14, color: c.ok),
          const SizedBox(width: AppSpacing.xxs),
          Text('Settled', style: AppTypography.caption.copyWith(color: c.ok)),
        ],
      ),
    );
  }
}
