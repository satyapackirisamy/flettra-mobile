import 'package:flutter/material.dart';

import '../services/my_gender.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../utils/rider_gender.dart';
import 'motion.dart';

/// The words of the one-time question, kept in one place so every way into
/// the sheet says the same thing.
abstract final class GenderQuestionText {
  static const String title = 'One question first';
  static const String body =
      'Some rides are for women only or men only. Tell us which fits you so '
      'we can show the right rides.';

  /// The sheet's title when it is opened from Edit profile.
  static const String profileTitle = 'Which fits you?';

  static const String privacy =
      'Never shown on your profile. Used only for these rides.';

  /// The Gender row's helper line in Edit profile.
  static const String profileHelper =
      'Private. Used only for women-only and men-only rides.';

  /// The way into the sheet from a rides list or a gated ride.
  static const String ask = 'Tell us which fits you';
}

/// Asks the rider which fits them, for women-only and men-only rides, and
/// saves the answer to their profile.
///
/// Answers what was saved, or null when the sheet was closed without saving.
/// [body] is the paragraph under the title; null leaves it out, as in Edit
/// profile where the row already explains itself. [current] starts the sheet
/// on the rider's present answer. [save] is for tests; null saves to the
/// server and keeps the answer for the rest of the session.
Future<RiderGender?> showGenderQuestionSheet(
  BuildContext context, {
  String title = GenderQuestionText.title,
  String? body = GenderQuestionText.body,
  RiderGender? current,
  Future<RiderGender> Function(RiderGender choice)? save,
}) {
  return showModalBottomSheet<RiderGender>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => GenderQuestionSheet(
      title: title,
      body: body,
      current: current,
      save: save ?? saveMyGender,
    ),
  );
}

/// Whether the host may make their ride only for [only], asking them the
/// question first when they were never asked.
///
/// When it is not allowed the choice stays as it was, and [message], when
/// there is one, is what to tell the host (none means they closed the sheet
/// without answering: nothing to say). When the rider's own answer cannot be
/// read at all the choice is allowed, and the server has the last word.
Future<({bool allowed, String? message})> askHostMayPick(
    BuildContext context, RiderGender only) async {
  final mine = await readMyGender();
  if (!mine.known) return (allowed: true, message: null);
  var answer = mine.gender;
  if (answer == null) {
    if (!context.mounted) return (allowed: false, message: null);
    answer = await showGenderQuestionSheet(context);
    // Closed while the save was still running: it may have landed since.
    answer ??= myGender.value.gender;
    if (answer == null) return (allowed: false, message: null);
  }
  return mayHostRideFor(only, answer)
      ? (allowed: true, message: null)
      : (allowed: false, message: hostMustMatchLine(only));
}

class GenderQuestionSheet extends StatefulWidget {
  const GenderQuestionSheet({
    super.key,
    required this.save,
    this.title = GenderQuestionText.title,
    this.body = GenderQuestionText.body,
    this.current,
  });

  final String title;
  final String? body;
  final RiderGender? current;
  final Future<RiderGender> Function(RiderGender choice) save;

  @override
  State<GenderQuestionSheet> createState() => _GenderQuestionSheetState();
}

class _GenderQuestionSheetState extends State<GenderQuestionSheet> {
  late RiderGender? _choice = widget.current;
  bool _busy = false;
  String? _failed;

  void _pick(RiderGender gender) {
    if (_busy || _choice == gender) return;
    Haptic.selection();
    setState(() {
      _choice = gender;
      _failed = null;
    });
  }

  Future<void> _save() async {
    final choice = _choice;
    if (choice == null || _busy) return;
    setState(() {
      _busy = true;
      _failed = null;
    });
    try {
      final saved = await widget.save(choice);
      if (mounted) Navigator.of(context).pop(saved);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failed = serverMessage(e, fallback: "Couldn't save that. Try again.");
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final body = widget.body;
    final failed = _failed;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(widget.title,
                  style: AppTypography.title.copyWith(color: c.ink)),
            ),
            if (body != null) ...[
              const SizedBox(height: AppSpacing.xxs),
              Text(body, style: AppTypography.callout.copyWith(color: c.ink2)),
            ],
            const SizedBox(height: AppSpacing.md),
            for (final gender in RiderGender.values) ...[
              if (gender != RiderGender.values.first)
                const SizedBox(height: AppSpacing.xs),
              _OptionRow(
                key: ValueKey('gender-option-${gender.apiValue}'),
                label: riderGenderOption(gender),
                selected: _choice == gender,
                onTap: _busy ? null : () => _pick(gender),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: ExcludeSemantics(
                    child: Icon(Icons.lock_outline_rounded,
                        size: 14, color: c.ink3),
                  ),
                ),
                const SizedBox(width: AppSpacing.xxs + 2),
                Expanded(
                  child: Text(GenderQuestionText.privacy,
                      style: AppTypography.footnote.copyWith(color: c.ink2)),
                ),
              ],
            ),
            if (failed != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Text(failed,
                    style: AppTypography.callout.copyWith(color: c.bad)),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            _SaveButton(
              enabled: _choice != null,
              busy: _busy,
              onTap: _save,
            ),
          ],
        ),
      ),
    );
  }
}

/// One of the three answers. The chosen one carries a 2px ink border and a
/// tick, so the choice is told by shape as well as colour.
class _OptionRow extends StatelessWidget {
  const _OptionRow({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final border = selected ? 2.0 : 1.0;
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        scale: 0.98,
        // The pick has its own, quieter tick.
        haptic: false,
        child: AnimatedContainer(
          duration:
              prefersReducedMotion(context) ? Duration.zero : AppDuration.fast,
          constraints: const BoxConstraints(minHeight: AppTouch.min + 4),
          // The border grows inwards: the words do not move when it does.
          padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.md - border,
              vertical: AppSpacing.sm - border),
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            borderRadius: AppRadius.cardR,
            border: Border.all(color: selected ? c.ink : c.rule, width: border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: AppTypography.bodyStrong.copyWith(color: c.ink)),
              ),
              const SizedBox(width: AppSpacing.xs),
              AnimatedOpacity(
                opacity: selected ? 1 : 0,
                duration: AppDuration.fast,
                child: Icon(Icons.check_rounded, size: 20, color: c.ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The sheet's one action: a lime fill with its own dark text. Looks switched
/// off until an answer is picked, and shows a spinner while it saves.
class _SaveButton extends StatelessWidget {
  const _SaveButton({
    required this.enabled,
    required this.busy,
    required this.onTap,
  });

  final bool enabled;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final live = enabled && !busy;
    return Semantics(
      button: true,
      enabled: live,
      label: 'Save',
      excludeSemantics: true,
      onTap: live ? onTap : null,
      child: Pressable(
        onTap: live ? onTap : null,
        scale: 0.98,
        borderRadius: AppRadius.pillR,
        child: AnimatedOpacity(
          duration: AppDuration.fast,
          opacity: enabled ? 1 : 0.45,
          child: Container(
            key: const Key('gender-save'),
            height: AppTouch.min + 4,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: c.highlight, borderRadius: AppRadius.pillR),
            child: busy
                ? SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: c.onHighlight),
                  )
                : Text('Save',
                    style: AppTypography.bodyStrong
                        .copyWith(color: c.onHighlight, fontSize: 16)),
          ),
        ),
      ),
    );
  }
}
