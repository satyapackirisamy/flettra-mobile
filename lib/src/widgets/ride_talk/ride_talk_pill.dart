import 'package:flutter/material.dart';

import '../../screens/ride_talk_screen.dart';
import '../../services/ride_talk.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../motion.dart';

/// What the ride talk pill on the live map says, and whether it is lit.
({String label, bool lit}) rideTalkPillOf(RideTalk talk, String rideId) {
  if (!talk.joinedTo(rideId)) return (label: 'Ride talk', lit: false);
  if (talk.micLive) return (label: 'You are talking', lit: true);
  final playing = talk.playing;
  if (playing != null) return (label: '${playing.name} is talking', lit: true);
  final floor = talk.floor;
  if (floor != null) return (label: floor.line, lit: true);
  final missed = talk.missed.length;
  if (missed > 0) {
    return (
      label: missed == 1 ? '1 voice clip waiting' : '$missed voice clips waiting',
      lit: false,
    );
  }
  if (talk.link != TalkLink.on) return (label: 'Ride talk, no connection', lit: false);
  return (label: 'Ride talk on', lit: false);
}

/// The way into ride talk from the live map, and a glance at it: "Ride
/// talk" when it is off, "Ride talk on" once joined, and lime with a name
/// while someone is talking.
///
/// It only reads [RideTalk]. Nothing here turns ride talk on, connects, or
/// goes near the microphone; that starts on the screen it opens.
class RideTalkPill extends StatelessWidget {
  const RideTalkPill({super.key, required this.rideId, this.ride, this.talk});

  final String rideId;
  final Map<String, dynamic>? ride;

  /// For tests. The app uses [RideTalk.instance].
  final RideTalk? talk;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final talk = this.talk ?? RideTalk.instance;
    return ListenableBuilder(
      listenable: talk,
      builder: (context, _) {
        // A ride that is over has no ride talk to open.
        if (talk.overFor(rideId, ride: ride)) return const SizedBox.shrink();
        final state = rideTalkPillOf(talk, rideId);
        final on = talk.joinedTo(rideId);
        final fg = state.lit ? c.onHighlight : c.ink;
        return Semantics(
          button: true,
          label: state.label,
          hint: 'Opens ride talk',
          excludeSemantics: true,
          child: Pressable(
            key: const Key('ride-talk-pill'),
            scale: 0.95,
            onTap: () => Navigator.push(
              context,
              fadeThroughRoute(
                  RideTalkScreen(rideId: rideId, ride: ride, talk: this.talk)),
            ),
            child: AnimatedContainer(
              duration:
                  prefersReducedMotion(context) ? Duration.zero : AppDuration.base,
              height: AppTouch.min,
              padding: const EdgeInsetsDirectional.only(
                  start: AppSpacing.sm, end: AppSpacing.md),
              decoration: BoxDecoration(
                color: state.lit
                    ? c.highlight
                    : c.surfaceRaised.withValues(alpha: 0.96),
                borderRadius: AppRadius.pillR,
                border: Border.all(color: state.lit ? c.highlight : c.rule),
                boxShadow: [
                  BoxShadow(
                      color: c.scrim.withValues(alpha: 0.14), blurRadius: 10),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    state.lit
                        ? Icons.graphic_eq_rounded
                        : Icons.headset_mic_rounded,
                    size: 20,
                    color: fg,
                  ),
                  const SizedBox(width: AppSpacing.xxs + 2),
                  Flexible(
                    child: Text(
                      state.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.footnote
                          .copyWith(color: fg, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (on && !state.lit) ...[
                    const SizedBox(width: AppSpacing.xs),
                    Container(
                      key: const Key('ride-talk-pill-on'),
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: talk.link == TalkLink.on ? c.ok : c.ink3,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
