import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import 'motion.dart';
import 'settle/pill_button.dart';

/// What the filled button of a confirmation looks like.
enum ConfirmTone {
  /// The warning colour: something that cannot be taken back.
  danger,

  /// The lime fill: going ahead with something ordinary, asked about only
  /// because of when it is being done.
  go,
}

/// Asks before something that cannot be taken back, or that is being done at
/// an unusual time, and does it.
///
/// A title, an optional [fact] in a chip (what the question turns on), the
/// consequences as [lines], a filled button in the [tone]'s colour and an
/// outlined way out. The filled button runs [onConfirm] itself:
/// it shows a spinner and ignores taps while the call runs, and the sheet
/// closes only once it went through. A failure stays on the sheet, in the
/// server's own words when it gave any, else [failure].
///
/// True when [onConfirm] went through.
Future<bool> showConfirmActionSheet(
  BuildContext context, {
  required String title,
  required List<String> lines,
  required String confirmLabel,
  required String cancelLabel,
  required Future<void> Function() onConfirm,
  required String failure,
  String? fact,
  IconData? factIcon,
  ConfirmTone tone = ConfirmTone.danger,
}) async {
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => ConfirmActionSheet(
      title: title,
      lines: lines,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      onConfirm: onConfirm,
      failure: failure,
      fact: fact,
      factIcon: factIcon,
      tone: tone,
    ),
  );
  return done == true;
}

class ConfirmActionSheet extends StatefulWidget {
  const ConfirmActionSheet({
    super.key,
    required this.title,
    required this.lines,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.onConfirm,
    required this.failure,
    this.fact,
    this.factIcon,
    this.tone = ConfirmTone.danger,
  });

  final String title;
  final List<String> lines;
  final String confirmLabel;
  final String cancelLabel;
  final Future<void> Function() onConfirm;
  final String failure;

  /// One short fact shown in a chip under the title, with [factIcon].
  final String? fact;
  final IconData? factIcon;
  final ConfirmTone tone;

  @override
  State<ConfirmActionSheet> createState() => _ConfirmActionSheetState();
}

class _ConfirmActionSheetState extends State<ConfirmActionSheet> {
  bool _busy = false;
  String? _failed;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = null;
    });
    try {
      await widget.onConfirm();
      Haptic.success();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      Haptic.warning();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failed = serverMessage(e, fallback: widget.failure);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final failed = _failed;
    final fact = widget.fact;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(widget.title,
                  style: AppTypography.title.copyWith(color: c.ink)),
            ),
            if (fact != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: _FactChip(text: fact, icon: widget.factIcon),
              ),
              const SizedBox(height: AppSpacing.xxs),
            ],
            for (final line in widget.lines) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(line, style: AppTypography.body.copyWith(color: c.ink2)),
            ],
            if (failed != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Text(failed,
                    style: AppTypography.callout.copyWith(color: c.bad)),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            _ConfirmButton(
                label: widget.confirmLabel,
                tone: widget.tone,
                busy: _busy,
                onTap: _confirm),
            const SizedBox(height: AppSpacing.xs),
            PillButton(
              label: widget.cancelLabel,
              style: PillStyle.outline,
              onTap: _busy ? null : () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}

/// The one fact a confirmation turns on: when the ride leaves, how many
/// riders are on it.
class _FactChip extends StatelessWidget {
  const _FactChip({required this.text, this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
          color: c.surfaceSunken, borderRadius: AppRadius.chipR),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: c.ink2),
            const SizedBox(width: AppSpacing.xs),
          ],
          Flexible(
            child: Text(text,
                style: AppTypography.callout
                    .copyWith(color: c.ink, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

/// The filled button of a confirmation. Danger is the warning colour, with
/// the same foreground the SOS button puts on it; go is the lime fill.
class _ConfirmButton extends StatelessWidget {
  const _ConfirmButton({
    required this.label,
    required this.tone,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final ConfirmTone tone;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final danger = tone == ConfirmTone.danger;
    final fill = danger ? c.bad : c.highlight;
    final ink = danger ? c.onInk : c.onHighlight;
    return Semantics(
      button: true,
      enabled: !busy,
      label: label,
      excludeSemantics: true,
      onTap: busy ? null : onTap,
      child: Pressable(
        onTap: busy ? null : onTap,
        scale: 0.98,
        borderRadius: AppRadius.pillR,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
          alignment: Alignment.center,
          decoration:
              BoxDecoration(color: fill, borderRadius: AppRadius.pillR),
          child: busy
              ? SizedBox.square(
                  dimension: AppSpacing.md,
                  child: CircularProgressIndicator(strokeWidth: 2, color: ink),
                )
              : Text(label,
                  textAlign: TextAlign.center,
                  style: AppTypography.bodyStrong
                      .copyWith(color: ink, fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }
}
