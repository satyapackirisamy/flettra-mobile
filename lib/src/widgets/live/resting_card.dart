import 'package:flutter/material.dart';

import '../../services/live_ride_session.dart' show RestEndResult;
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/ride_rest.dart';
import '../motion.dart';

/// The dark card of a ride resting for the night, in place of the live card.
///
/// "Day 1 of 5 · done", where the group stopped, that sharing is off, and
/// two ways on: start the next day now ("Still riding" in the first hour,
/// for a long break that was taken for the night's stop), and the next
/// day's plan. A rider left far behind is named under it with a way to
/// message the group.
class RestingCard extends StatefulWidget {
  const RestingCard({
    super.key,
    required this.rest,
    required this.endRest,
    required this.onReload,
    this.onOpenPlan,
    this.onMessage,
    this.clock,
  });

  final RideRest rest;

  /// `POST /rides/:id/rest/end` with the reason.
  final Future<RestEndResult> Function(String reason) endRest;

  /// Reads the ride again once the rest has ended, here or elsewhere.
  final Future<void> Function() onReload;

  /// Opens the itinerary at a day.
  final void Function(int day)? onOpenPlan;

  /// Opens the ride chat, for the straggler note.
  final VoidCallback? onMessage;

  /// For tests.
  final DateTime Function()? clock;

  @override
  State<RestingCard> createState() => _RestingCardState();
}

class _RestingCardState extends State<RestingCard> {
  bool _busy = false;
  bool _failed = false;

  bool get _stillRiding {
    final rest = widget.rest;
    final now = (widget.clock ?? DateTime.now)();
    return rest.nextDay == null || rest.justRested(now);
  }

  Future<void> _end() async {
    if (_busy) return;
    final reason = _stillRiding ? 'still_riding' : 'start_day';
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      // Started, or someone else already started it (409): read it again.
      await widget.endRest(reason);
      if (!mounted) return;
      await widget.onReload();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final rest = widget.rest;
    final muted = c.onStrong.withValues(alpha: 0.72);
    final next = rest.nextDay;
    final note = rest.note;
    final primary = _stillRiding ? 'Still riding' : 'Start day ${next!.day} now';
    final dayLabel = rest.dayLabel;

    return ClipRRect(
      key: const Key('resting-card'),
      borderRadius: AppRadius.panelR,
      child: ColoredBox(
        color: c.strong,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (dayLabel != null) ...[
                Text(dayLabel, style: AppTypography.footnote.copyWith(color: muted)),
                const SizedBox(height: 2),
              ],
              Text(rest.headline,
                  style: AppTypography.title.copyWith(color: c.onStrong)),
              const SizedBox(height: AppSpacing.xs),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.bedtime_outlined, size: 16, color: muted),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(rest.sharingLine,
                        key: const Key('resting-line'),
                        style: AppTypography.footnote.copyWith(color: c.onStrong)),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm + 2),
              Row(
                children: [
                  Expanded(
                    child: _CardButton(
                      key: const Key('resting-start'),
                      label: primary,
                      filled: true,
                      busy: _busy,
                      onTap: _busy ? null : _end,
                    ),
                  ),
                  if (next != null && widget.onOpenPlan != null) ...[
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: _CardButton(
                        key: const Key('resting-plan'),
                        label: "Tomorrow's plan",
                        filled: false,
                        onTap: () => widget.onOpenPlan!(next.day),
                      ),
                    ),
                  ],
                ],
              ),
              if (_failed) ...[
                const SizedBox(height: AppSpacing.xs),
                Text("Couldn't reach Flettra. Try again.",
                    key: const Key('resting-error'),
                    style: AppTypography.footnote.copyWith(color: muted)),
              ],
              if (note != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Divider(height: 1, color: c.onStrong.withValues(alpha: 0.14)),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.person_pin_circle_outlined, size: 16, color: muted),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(note.line,
                          key: const Key('resting-note'),
                          style: AppTypography.footnote.copyWith(color: c.onStrong)),
                    ),
                  ],
                ),
                if (widget.onMessage != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _CardButton(
                      key: const Key('resting-message'),
                      label: 'Message ${note.firstName}',
                      filled: false,
                      onTap: widget.onMessage,
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A pill on the dark card: lime-filled, or outlined in the card's own ink.
class _CardButton extends StatelessWidget {
  const _CardButton({
    super.key,
    required this.label,
    required this.filled,
    required this.onTap,
    this.busy = false,
  });

  final String label;
  final bool filled;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fg = filled ? c.onHighlight : c.onStrong;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        borderRadius: AppRadius.pillR,
        child: Container(
          height: AppTouch.min,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          decoration: BoxDecoration(
            // Outlined sits on the card's own ink.
            color: filled ? c.highlight : c.ink,
            borderRadius: AppRadius.pillR,
            border: filled
                ? null
                : Border.all(color: c.onStrong.withValues(alpha: 0.32)),
          ),
          child: Center(
            widthFactor: 1,
            child: busy
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        key: const Key('resting-busy'),
                        strokeWidth: 2,
                        color: fg),
                  )
                : Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.callout
                        .copyWith(color: fg, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }
}
