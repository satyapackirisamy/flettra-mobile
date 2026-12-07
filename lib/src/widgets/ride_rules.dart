import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import 'motion.dart';

/// A long list folds to this many rules, behind "Show all".
const int foldedRuleCount = 3;

/// A list this long or shorter is shown whole: folding four rules to three
/// would hide one line behind a button as tall as the line.
const int unfoldedRuleLimit = 4;

final RegExp _bullet = RegExp(r'^(?:[-•*·–—]+|\d{1,2}[.)])\s*');

/// The rules a host wrote, one a line, as the ride page lists them.
///
/// Hosts type them as free text, so blank lines go and a leading "-", "•" or
/// "1." is dropped: the page draws its own mark.
List<String> rideRules(Object? rules) {
  if (rules is! String) return const [];
  return [
    for (final line in rules.split('\n'))
      if (line.trim().replaceFirst(_bullet, '').trim().isNotEmpty)
        line.trim().replaceFirst(_bullet, '').trim(),
  ];
}

/// The host's rules on the ride page: one row a rule on a sunken card.
///
/// Up to [unfoldedRuleLimit] rules are all shown. A longer list shows the
/// first [foldedRuleCount] and a button that opens the rest in place.
class RideRulesCard extends StatefulWidget {
  const RideRulesCard({super.key, required this.rules});

  final List<String> rules;

  @override
  State<RideRulesCard> createState() => _RideRulesCardState();
}

class _RideRulesCardState extends State<RideRulesCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final all = widget.rules;
    final folds = all.length > unfoldedRuleLimit;
    final shown = folds && !_open ? all.take(foldedRuleCount).toList() : all;

    final card = DecoratedBox(
      decoration:
          BoxDecoration(color: c.surfaceSunken, borderRadius: AppRadius.cardR),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: c.rule),
            _RuleRow(text: shown[i]),
          ],
          if (folds) ...[
            Divider(height: 1, thickness: 1, color: c.rule),
            Semantics(
              button: true,
              child: InkWell(
                borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(AppRadius.card)),
                onTap: () => setState(() => _open = !_open),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: AppTouch.min),
                  child: Center(
                    child: Text(
                      _open ? 'Show fewer' : 'Show all ${all.length}',
                      style:
                          AppTypography.bodyStrong.copyWith(color: c.brand),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (prefersReducedMotion(context)) return card;
    return AnimatedSize(
      duration: AppDuration.base,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: card,
    );
  }
}

class _RuleRow extends StatelessWidget {
  const _RuleRow({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Decoration only: the rule's own words are what is read out.
          ExcludeSemantics(
            child: Container(
              width: 22,
              height: 22,
              margin: const EdgeInsets.only(top: 1),
              decoration:
                  BoxDecoration(color: c.brandWash, shape: BoxShape.circle),
              child: Icon(Icons.check_rounded, size: 14, color: c.brand),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(text,
                style: AppTypography.body.copyWith(color: c.ink)),
          ),
        ],
      ),
    );
  }
}
