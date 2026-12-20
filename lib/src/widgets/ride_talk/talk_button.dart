import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/ride_talk.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/ride_talk_models.dart';
import '../motion.dart';

/// The two lines under the talk button.
class TalkPrompt {
  const TalkPrompt(this.title, [this.detail]);

  final String title;
  final String? detail;
}

/// On and connected, with no one else on ride talk to hear: the button rests,
/// and a press does nothing, the microphone included. Never while this rider
/// is mid-clip: a rider leaving does not cut them off.
bool talkAlone(RideTalk talk) =>
    talk.others.isEmpty &&
    (talk.mine == TalkMine.idle || talk.mine == TalkMine.failed);

/// What the talk button says it will do right now.
TalkPrompt talkPromptOf(RideTalk talk) {
  switch (talk.mine) {
    case TalkMine.recording:
      final since = talk.recordingSince;
      final elapsed = since == null ? Duration.zero : talk.now.difference(since);
      return TalkPrompt(
        talk.latched ? 'Tap to send' : 'Release to send',
        '${talkClock(elapsed)} of ${talkClock(TalkLimits.maxClip)}',
      );
    case TalkMine.waiting:
      final who = talk.floor?.name ?? 'the other rider';
      return TalkPrompt(
        'Waiting for $who to finish',
        talk.latched
            ? 'Tap to cancel'
            : 'Keep holding. You talk when they finish.',
      );
    case TalkMine.sending:
      return const TalkPrompt('Sending');
    case TalkMine.idle:
    case TalkMine.askingMic:
    case TalkMine.failed:
      break;
  }
  final notice = talk.notice;
  if (talk.link == TalkLink.connecting) return TalkPrompt('Connecting', notice);
  if (talk.link != TalkLink.on) {
    return TalkPrompt(
        'No connection', notice ?? 'You can talk again once you are back online.');
  }
  if (talkAlone(talk)) {
    return TalkPrompt('Waiting for another rider',
        notice ?? 'The button turns on when someone else joins ride talk');
  }
  if (talk.mic == TalkMic.denied) {
    return TalkPrompt('The microphone is off',
        notice ?? 'Turn it on in Settings, then hold to talk');
  }
  return TalkPrompt(
      'Hold to talk', notice ?? 'Double-tap to keep talking, tap to send');
}

/// The talk button with its recording line above and its two lines of words
/// below.
///
/// Finger down is [RideTalk.press], finger up is [RideTalk.release], and a
/// press the system takes away is [RideTalk.cancelPress]: the three calls are
/// made from raw pointer events, so letting go is heard wherever the thumb
/// has slid to, and nothing waits on a gesture being recognised.
///
/// While the microphone is live this always shows it: a "Recording" line with
/// the time, a ring that fills toward the longest clip, and a halo that moves
/// with the voice.
class TalkControl extends StatefulWidget {
  const TalkControl({super.key, required this.talk, this.size = 104});

  final RideTalk talk;

  /// The lime disc's diameter. Big enough for a gloved thumb.
  final double size;

  @override
  State<TalkControl> createState() => _TalkControlState();
}

class _TalkControlState extends State<TalkControl>
    with SingleTickerProviderStateMixin {
  /// Runs while the button is doing something, to move the ring and the
  /// clock.
  late final AnimationController _tick = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1200));

  int? _pointer;
  bool _down = false;

  RideTalk get _talk => widget.talk;

  @override
  void initState() {
    super.initState();
    _talk.addListener(_sync);
    _sync();
  }

  @override
  void didUpdateWidget(TalkControl old) {
    super.didUpdateWidget(old);
    if (!identical(old.talk, widget.talk)) {
      old.talk.removeListener(_sync);
      widget.talk.addListener(_sync);
      _sync();
    }
  }

  @override
  void dispose() {
    _talk.removeListener(_sync);
    // Taken off the screen with the thumb still down (the ride ended, the
    // rider left): that press is over.
    if (_pointer != null) _talk.cancelPress();
    _tick.dispose();
    super.dispose();
  }

  bool get _busy =>
      _talk.mine == TalkMine.recording ||
      _talk.mine == TalkMine.waiting ||
      _talk.mine == TalkMine.sending;

  void _sync() {
    if (_busy && !_tick.isAnimating) {
      _tick.repeat();
    } else if (!_busy && _tick.isAnimating) {
      _tick.stop();
    }
  }

  bool get _usable =>
      _talk.canTalk && _talk.mine != TalkMine.sending && !talkAlone(_talk);

  void _onDown(PointerDownEvent event) {
    if (_pointer != null) return; // a second finger changes nothing
    // Alone: nobody would hear it. No press, so no microphone prompt either.
    if (talkAlone(_talk)) return;
    _pointer = event.pointer;
    setState(() => _down = true);
    if (_usable) Haptic.light();
    _talk.press();
  }

  void _onUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    // The screen may have closed under the thumb; it has stopped the
    // microphone itself by then.
    if (!mounted) return;
    setState(() => _down = false);
    _talk.release();
  }

  void _onCancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    if (!mounted) return;
    setState(() => _down = false);
    _talk.cancelPress();
  }

  ({String label, String? hint}) _spoken() {
    switch (_talk.mine) {
      case TalkMine.recording:
        return (label: 'Recording', hint: 'Double tap to send');
      case TalkMine.waiting:
        return (label: 'Waiting to talk', hint: 'Double tap to cancel');
      case TalkMine.sending:
        return (label: 'Sending your clip', hint: null);
      case TalkMine.idle:
      case TalkMine.askingMic:
      case TalkMine.failed:
        break;
    }
    if (!_talk.canTalk) return (label: 'Talk', hint: 'Not connected');
    if (talkAlone(_talk)) {
      return (
        label: 'Waiting for another rider',
        hint: 'Turns on when someone else joins ride talk',
      );
    }
    return (
      label: 'Talk',
      hint: 'Double tap to start talking, then double tap to send',
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final reduced = prefersReducedMotion(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_talk, _tick]),
      builder: (context, _) {
        final talk = _talk;
        final mine = talk.mine;
        final live = talk.micLive;
        final usable = _usable;
        // Lime when a press will talk; resting grey when it cannot.
        final lit = live ||
            mine == TalkMine.sending ||
            (usable && talk.mic != TalkMic.denied);
        final prompt = talkPromptOf(talk);
        final spoken = _spoken();
        final since = talk.recordingSince;
        final elapsed = !live || since == null
            ? Duration.zero
            : talk.now.difference(since);
        final part = (elapsed.inMilliseconds / TalkLimits.maxClip.inMilliseconds)
            .clamp(0.0, 1.0);

        final IconData icon;
        if (mine == TalkMine.waiting) {
          icon = Icons.hourglass_top_rounded;
        } else if (live && talk.latched) {
          icon = Icons.arrow_upward_rounded;
        } else if (talk.mic == TalkMic.denied && !live) {
          icon = Icons.mic_off_rounded;
        } else {
          icon = Icons.mic_rounded;
        }

        final outer = widget.size + 12;
        final box = widget.size + 56;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The recording line keeps its room when it is not there, so the
            // button never jumps under the thumb.
            SizedBox(
              height: 32,
              child: AnimatedSwitcher(
                duration: reduced ? Duration.zero : AppDuration.fast,
                child: live
                    ? _RecordingLine(
                        key: const Key('talk-recording'),
                        clock: talkClock(elapsed),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Semantics(
              container: true,
              button: true,
              enabled: usable || live || mine == TalkMine.waiting,
              label: spoken.label,
              hint: spoken.hint,
              onTap: usable || live || mine == TalkMine.waiting
                  ? talk.toggleForAccessibility
                  : null,
              excludeSemantics: true,
              child: Listener(
                key: const Key('talk-button'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: _onDown,
                onPointerUp: _onUp,
                onPointerCancel: _onCancel,
                child: SizedBox(
                  width: box,
                  height: box,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // The voice, as a halo behind the button.
                      if (live)
                        ValueListenableBuilder<double>(
                          valueListenable: talk.micLevel,
                          builder: (context, level, _) => AnimatedContainer(
                            duration: reduced
                                ? Duration.zero
                                : const Duration(milliseconds: 110),
                            width: outer + (box - outer) * (0.25 + 0.75 * level),
                            height: outer + (box - outer) * (0.25 + 0.75 * level),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: c.highlight.withValues(alpha: 0.38),
                            ),
                          ),
                        ),
                      AnimatedScale(
                        scale: _down && usable && !reduced ? 0.95 : 1,
                        duration: AppDuration.fast,
                        curve: Curves.easeOut,
                        child: Container(
                          width: outer,
                          height: outer,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: c.surfaceRaised,
                            boxShadow: [
                              BoxShadow(
                                color: c.scrim.withValues(alpha: 0.18),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: CustomPaint(
                            painter: _RingPainter(
                              progress: live ? part : null,
                              progressColor: c.bad,
                              spin: mine == TalkMine.waiting ||
                                      mine == TalkMine.sending
                                  ? (reduced ? 0.0 : _tick.value)
                                  : null,
                              spinColor: c.ink,
                              width: 6,
                            ),
                            child: Center(
                              child: AnimatedContainer(
                                duration:
                                    reduced ? Duration.zero : AppDuration.base,
                                width: widget.size,
                                height: widget.size,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: lit ? c.highlight : c.surfaceSunken,
                                ),
                                child: Icon(
                                  icon,
                                  size: 44,
                                  color: lit ? c.onHighlight : c.ink2,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              prompt.title,
              key: const Key('talk-prompt'),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.heading.copyWith(color: c.ink),
            ),
            const SizedBox(height: 2),
            // Two lines of room, always, for the same reason as above.
            SizedBox(
              height: MediaQuery.textScalerOf(context).scale(36),
              child: Text(
                prompt.detail ?? '',
                key: const Key('talk-prompt-detail'),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.footnote.copyWith(
                    color: talk.notice != null && !live ? c.ink : c.ink2),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// "Recording 0:07": there for exactly as long as the microphone is live.
class _RecordingLine extends StatelessWidget {
  const _RecordingLine({super.key, required this.clock});

  final String clock;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      liveRegion: true,
      label: 'Recording',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        decoration: BoxDecoration(
          color: c.badWash,
          borderRadius: AppRadius.pillR,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(shape: BoxShape.circle, color: c.bad),
            ),
            const SizedBox(width: AppSpacing.xs),
            Text('Recording',
                style: AppTypography.footnote
                    .copyWith(color: c.ink, fontWeight: FontWeight.w700)),
            const SizedBox(width: AppSpacing.xs),
            Text(clock,
                style: AppTypography.footnote.copyWith(
                  color: c.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                )),
          ],
        ),
      ),
    );
  }
}

/// The ring round the talk button: how much of the longest clip is used, or
/// a turning arc while the button waits.
class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.progressColor,
    required this.spin,
    required this.spinColor,
    required this.width,
  });

  final double? progress;
  final Color progressColor;
  final double? spin;
  final Color spinColor;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    final p = progress;
    if (p != null && p > 0) {
      paint.color = progressColor;
      canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * p, false, paint);
    }
    final s = spin;
    if (s != null) {
      paint.color = spinColor;
      canvas.drawArc(
          rect, -math.pi / 2 + 2 * math.pi * s, math.pi / 2, false, paint);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress ||
      old.spin != spin ||
      old.progressColor != progressColor ||
      old.spinColor != spinColor;
}
