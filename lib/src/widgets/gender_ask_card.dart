import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/my_gender.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import 'gender_question_sheet.dart';
import 'motion.dart';

const String _dismissedKey = 'flettra.gender_ask.dismissed';

/// Whether the card was closed on this phone. Closing it is for good.
Future<bool> genderAskDismissed() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_dismissedKey) ?? false;
  } catch (_) {
    // A store that cannot be read: say nothing rather than nag.
    return true;
  }
}

Future<void> dismissGenderAsk() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_dismissedKey, true);
  } catch (_) {}
}

/// One quiet card at the top of a list of rides, for a rider who was never
/// asked which fits them: some rides are women-only or men-only, and the
/// list can only show the right ones once they have said.
///
/// Takes no room unless the profile was read, holds no answer, and the card
/// was not closed on this phone before. Once an answer is saved it is gone
/// for good. [onAnswered] lets the list read its rides again.
class GenderAskCard extends StatefulWidget {
  const GenderAskCard({
    super.key,
    this.onAnswered,
    this.padding = const EdgeInsets.fromLTRB(
        AppSpacing.md, AppSpacing.xs, AppSpacing.md, 0),
  });

  final VoidCallback? onAnswered;
  final EdgeInsets padding;

  static const String line = 'Some rides are women-only or men-only.';

  @override
  State<GenderAskCard> createState() => _GenderAskCardState();
}

class _GenderAskCardState extends State<GenderAskCard> {
  /// Null until the store has answered: the card waits rather than flash.
  bool? _dismissed;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    myGender.addListener(_onGender);
    genderAskDismissed().then((dismissed) {
      if (mounted) setState(() => _dismissed = dismissed);
    });
  }

  @override
  void dispose() {
    myGender.removeListener(_onGender);
    super.dispose();
  }

  void _onGender() {
    if (mounted) setState(() {});
  }

  Future<void> _ask() async {
    if (_asking) return;
    _asking = true;
    try {
      final saved = await showGenderQuestionSheet(context);
      if (saved != null && mounted) widget.onAnswered?.call();
    } finally {
      _asking = false;
    }
  }

  void _close() {
    setState(() => _dismissed = true);
    dismissGenderAsk();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final show = _dismissed == false && myGender.value.neverAsked;
    if (prefersReducedMotion(context)) {
      return show ? _card(c) : const SizedBox(width: double.infinity);
    }
    // Leaves the list by closing up, not by a jump.
    return AnimatedSize(
      duration: AppDuration.base,
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      child: show ? _card(c) : const SizedBox(width: double.infinity),
    );
  }

  Widget _card(FlettraColors c) {
    return Padding(
      padding: widget.padding,
      child: Container(
        key: const Key('gender-ask-card'),
        padding: const EdgeInsets.only(left: AppSpacing.md),
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          borderRadius: AppRadius.panelR,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(GenderAskCard.line,
                        style: AppTypography.callout.copyWith(color: c.ink)),
                    TextButton(
                      onPressed: _ask,
                      style: TextButton.styleFrom(
                        foregroundColor: c.brand,
                        minimumSize:
                            const Size(AppTouch.iosMin, AppTouch.iosMin),
                        padding: EdgeInsets.zero,
                        alignment: Alignment.centerLeft,
                        tapTargetSize: MaterialTapTargetSize.padded,
                        textStyle: AppTypography.footnote
                            .copyWith(fontWeight: FontWeight.w700),
                      ),
                      child: const Text(GenderQuestionText.ask),
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Close',
              constraints: const BoxConstraints(
                  minWidth: AppTouch.min, minHeight: AppTouch.min),
              icon: Icon(Icons.close_rounded, size: 18, color: c.ink3),
              onPressed: _close,
            ),
          ],
        ),
      ),
    );
  }
}
