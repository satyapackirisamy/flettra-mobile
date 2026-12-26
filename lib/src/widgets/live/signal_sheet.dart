import 'package:flutter/material.dart';

import '../../services/signal_feed.dart';
import '../../services/signal_speech.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/signal_models.dart';
import '../motion.dart';

/// Opens "Signal the group" for [feed]'s ride.
Future<void> showSignalSheet(
  BuildContext context, {
  required RideSignalFeed feed,
  SignalSpeech? speech,
}) {
  final c = context.c;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.surfaceRaised,
    shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetR),
    builder: (_) => SignalSheet(feed: feed, speech: speech),
  );
}

/// "Signal the group": six large buttons, one tap each.
///
/// A tap is held for a moment under "Sent: Fuel stop" with "Undo"; it goes
/// to the group when that moment has passed, and the sheet then shows who
/// has tapped "Got it". Closing the sheet does not take a signal back.
class SignalSheet extends StatefulWidget {
  const SignalSheet({
    super.key,
    required this.feed,
    this.speech,
  });

  final RideSignalFeed feed;

  /// For tests; the app's own otherwise.
  final SignalSpeech? speech;

  @override
  State<SignalSheet> createState() => _SignalSheetState();
}

class _SignalSheetState extends State<SignalSheet>
    with SingleTickerProviderStateMixin {
  late final SignalSpeech _speech = widget.speech ?? SignalSpeech.instance;

  /// Runs down while "Undo" is there.
  late final AnimationController _undoBar;
  DateTime? _barFor;

  RideSignalFeed get _feed => widget.feed;

  @override
  void initState() {
    super.initState();
    _undoBar = AnimationController(vsync: this);
    _feed.addListener(_onFeed);
    _speech.load();
    // One sent a while ago is not what the sheet opens on: it opens on the
    // six buttons, with that one in a line above them. The feed is told
    // after this frame: its listeners may not be rebuilt during a build.
    if (_feed.out == SignalOut.sent || _feed.out == SignalOut.failed) {
      _stale = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _stale = false;
        _feed.another();
      });
    }
    _syncBar();
  }

  /// What the feed held when the sheet opened is from an earlier visit.
  bool _stale = false;

  @override
  void dispose() {
    _feed.removeListener(_onFeed);
    _undoBar.dispose();
    super.dispose();
  }

  void _onFeed() {
    if (!mounted) return;
    _syncBar();
    setState(() {});
  }

  void _syncBar() {
    final at = _feed.out == SignalOut.waiting ? _feed.outAt : null;
    if (at == _barFor) return;
    _barFor = at;
    if (at == null) {
      _undoBar.stop();
      return;
    }
    final left = at.difference(_feed.now);
    _undoBar
      ..duration = left.isNegative || left == Duration.zero
          ? const Duration(milliseconds: 1)
          : left
      ..forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final out = _feed.out;
    final choosing = _stale || out == SignalOut.idle || out == SignalOut.failed;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        // The sheet's own handle sits above this.
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text('Signal the group',
                  style: AppTypography.heading.copyWith(color: c.ink)),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text('One tap. Everyone sees it and hears it.',
                style: AppTypography.callout.copyWith(color: c.ink2)),
            const SizedBox(height: AppSpacing.md),
            if (choosing) ..._choose(c) else _status(c),
            const SizedBox(height: AppSpacing.sm),
            Divider(height: 1, thickness: 1, color: c.rule),
            _readAloudRow(c),
          ],
        ),
      ),
    );
  }

  // ── Choosing ─────────────────────────────────────────────────────────────

  List<Widget> _choose(FlettraColors c) {
    final last = _feed.lastMine;
    final error =
        !_stale && _feed.out == SignalOut.failed ? _feed.outError : null;
    return [
      if (error != null) ...[
        Semantics(
          liveRegion: true,
          child: Text(error,
              key: const Key('signal-error'),
              style: AppTypography.callout.copyWith(color: c.bad)),
        ),
        const SizedBox(height: AppSpacing.sm),
      ] else if (last != null) ...[
        _LastSent(signal: last, now: _feed.now),
        const SizedBox(height: AppSpacing.sm),
      ],
      for (var row = 0; row < 2; row++) ...[
        if (row > 0) const SizedBox(height: AppSpacing.xs),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var col = 0; col < 3; col++) ...[
                if (col > 0) const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: _SignalButton(
                    kind: SignalKind.values[row * 3 + col],
                    onTap: () => _feed.queue(SignalKind.values[row * 3 + col]),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
      const SizedBox(height: AppSpacing.sm),
      Text(
        'Need help is for a breakdown or a puncture. In an emergency, use SOS.',
        key: const Key('signal-sos-line'),
        style: AppTypography.footnote.copyWith(color: c.ink3),
      ),
    ];
  }

  // ── On its way, and sent ─────────────────────────────────────────────────

  Widget _status(FlettraColors c) {
    final out = _feed.out;
    final kind = _feed.outKind ?? SignalKind.allGood;
    final sent = _feed.sent;
    final waiting = out == SignalOut.waiting;
    final String line;
    if (out == SignalOut.sent && sent != null) {
      line = signalAckLine(sent);
    } else if (out == SignalOut.sending) {
      line = 'Sending to the group';
    } else {
      line = 'Everyone on the ride will see it.';
    }
    final reduced = prefersReducedMotion(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const Key('signal-status'),
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: c.surfaceSunken,
            borderRadius: AppRadius.cardR,
            border: Border.all(color: c.rule),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                container: true,
                liveRegion: true,
                label: 'Sent: ${kind.label}. $line',
                child: ExcludeSemantics(
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: c.highlight, shape: BoxShape.circle),
                        child: Icon(kind.icon, size: 24, color: c.onHighlight),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Sent: ${kind.label}',
                                key: const Key('signal-sent-title'),
                                style: AppTypography.bodyStrong.copyWith(
                                    color: c.ink, fontWeight: FontWeight.w700)),
                            Text(line,
                                key: const Key('signal-sent-line'),
                                style: AppTypography.footnote
                                    .copyWith(color: c.ink2)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (waiting && !reduced) ...[
                const SizedBox(height: AppSpacing.sm),
                ClipRRect(
                  borderRadius: AppRadius.pillR,
                  child: AnimatedBuilder(
                    animation: _undoBar,
                    builder: (_, __) => LinearProgressIndicator(
                      value: 1 - _undoBar.value,
                      minHeight: 4,
                      backgroundColor: c.rule,
                      valueColor: AlwaysStoppedAnimation<Color>(c.strong),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (kind == SignalKind.needHelp) ...[
          const SizedBox(height: AppSpacing.xs),
          Text('In an emergency, use SOS.',
              style: AppTypography.footnote.copyWith(color: c.ink3)),
        ],
        const SizedBox(height: AppSpacing.sm),
        if (waiting)
          _SheetButton(
            key: const Key('signal-undo'),
            label: 'Undo',
            onTap: _feed.undo,
          )
        else if (out == SignalOut.sent)
          Row(
            children: [
              Expanded(
                child: _SheetButton(
                  key: const Key('signal-another'),
                  label: 'Send another',
                  onTap: _feed.another,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: _SheetButton(
                  key: const Key('signal-done'),
                  label: 'Done',
                  filled: true,
                  onTap: () => Navigator.of(context).maybePop(),
                ),
              ),
            ],
          )
        else
          // Going: nothing to press for a moment. Keeps the sheet's height.
          const SizedBox(height: AppTouch.min),
      ],
    );
  }

  // ── Read aloud ───────────────────────────────────────────────────────────

  Widget _readAloudRow(FlettraColors c) {
    return ValueListenableBuilder<bool>(
      valueListenable: _speech.readAloud,
      builder: (context, on, _) => MergeSemantics(
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Text('Read signals aloud',
                    style: AppTypography.callout
                        .copyWith(color: c.ink, fontWeight: FontWeight.w600)),
              ),
            ),
            Switch.adaptive(
              key: const Key('signal-read-aloud'),
              value: on,
              onChanged: (v) => _speech.setReadAloud(v),
            ),
          ],
        ),
      ),
    );
  }
}

/// One of the six: its icon over its name. "All good" is the lime fill,
/// "Need help" the red wash, the rest plain.
class _SignalButton extends StatelessWidget {
  const _SignalButton({required this.kind, required this.onTap});

  final SignalKind kind;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (Color fill, Color ink, Color? edge) = switch (kind) {
      SignalKind.allGood => (c.highlight, c.onHighlight, null),
      SignalKind.needHelp => (c.badWash, c.bad, null),
      _ => (c.surfaceSunken, c.ink, c.rule),
    };
    return Semantics(
      button: true,
      label: kind.label,
      excludeSemantics: true,
      child: Pressable(
        key: Key('signal-${kind.wire}'),
        onTap: onTap,
        scale: 0.95,
        child: Container(
          constraints: const BoxConstraints(minHeight: 88),
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs, vertical: AppSpacing.sm),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: AppRadius.panelR,
            border: edge == null ? null : Border.all(color: edge),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(kind.icon, size: 28, color: ink),
              const SizedBox(height: AppSpacing.xs),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(kind.label,
                    maxLines: 1,
                    style: AppTypography.callout
                        .copyWith(color: ink, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// My last signal, in a line over the six buttons: "Fuel stop · 2 min ago"
/// and who has it.
class _LastSent extends StatelessWidget {
  const _LastSent({required this.signal, required this.now});

  final RideSignal signal;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final head = 'You sent ${signal.kind.label} · ${signalAgo(signal.at, now)}';
    final line = signalAckLine(signal);
    return Semantics(
      container: true,
      label: '$head. $line',
      child: ExcludeSemantics(
        child: Container(
          key: const Key('signal-last-sent'),
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
          decoration: BoxDecoration(
            color: c.surfaceSunken,
            borderRadius: AppRadius.cardR,
          ),
          child: Row(
            children: [
              Icon(signal.kind.icon, size: 20, color: c.ink2),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(head,
                        style: AppTypography.footnote.copyWith(
                            color: c.ink, fontWeight: FontWeight.w700)),
                    Text(line,
                        style: AppTypography.footnote.copyWith(color: c.ink2)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A full-width button in the sheet: an outline, or the lime fill for the
/// one that finishes.
class _SheetButton extends StatelessWidget {
  const _SheetButton(
      {super.key, required this.label, required this.onTap, this.filled = false});

  final String label;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ink = filled ? c.onHighlight : c.ink;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            // The outline one sits on the sheet's own ground.
            color: filled ? c.highlight : c.surfaceRaised,
            borderRadius: AppRadius.pillR,
            border: filled ? null : Border.all(color: c.rule),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label,
                maxLines: 1,
                style: AppTypography.callout
                    .copyWith(color: ink, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }
}
