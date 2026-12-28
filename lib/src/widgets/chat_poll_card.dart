import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/chat_poll.dart';
import 'avatar.dart';
import 'motion.dart' show prefersReducedMotion;

/// A poll as it sits in a chat: the question, each answer as a bar that
/// fills with its share of the votes, the faces of who picked it, and how
/// many have answered.
///
/// Tapping an answer picks it; tapping your own takes it back. Your answer
/// is the lime bar with a tick. A closed poll shows the result and takes no
/// taps.
class ChatPollCard extends StatelessWidget {
  const ChatPollCard({
    super.key,
    required this.poll,
    required this.onVote,
    required this.onSeeVoters,
  });

  final ChatPoll poll;

  /// The rider tapped the answer with this id.
  final ValueChanged<String> onVote;
  final VoidCallback onSeeVoters;

  static const String seeVoters = 'See who voted';
  static const String pickSeveral = 'Pick one or more';

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      key: Key('poll-${poll.id}'),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.sm, AppSpacing.sm, AppSpacing.sm, AppSpacing.xxs),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        border: Border.all(color: c.rule),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.poll_outlined, size: 14, color: c.ink3),
              const SizedBox(width: AppSpacing.xxs),
              Text(poll.closed ? 'Poll · Closed' : 'Poll',
                  style: AppTypography.caption.copyWith(color: c.ink3)),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(poll.question,
              style: AppTypography.bodyStrong.copyWith(color: c.ink, height: 1.3)),
          if (poll.multiple && !poll.closed) ...[
            const SizedBox(height: 2),
            Text(pickSeveral, style: AppTypography.footnote.copyWith(color: c.ink3)),
          ],
          const SizedBox(height: AppSpacing.xxs),
          for (final option in poll.options) ...[
            const SizedBox(height: AppSpacing.xxs + 2),
            _PollAnswer(
              option: option,
              share: poll.shareOf(option),
              mine: poll.myOptionIds.contains(option.id),
              onTap: poll.closed ? null : () => onVote(option.id),
            ),
            if (option.voters.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xxs + 1, left: AppSpacing.xxs),
                child: _Faces(option: option),
              ),
          ],
          const SizedBox(height: AppSpacing.xxs),
          // Side by side when they fit; at large text the link moves below.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.xs,
            children: [
              Text(poll.tally, style: AppTypography.footnote.copyWith(color: c.ink3)),
              TextButton(
                key: Key('poll-voters-${poll.id}'),
                onPressed: onSeeVoters,
                style: TextButton.styleFrom(
                  foregroundColor: c.ink,
                  minimumSize: const Size(AppTouch.iosMin, AppTouch.iosMin),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                child: Text(seeVoters,
                    style: AppTypography.footnote
                        .copyWith(color: c.ink, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One answer: its words and count on a bar that fills from the left.
///
/// The words are drawn twice, once on the bar's ground and once on its fill,
/// and the fill's copy is cut off where the fill ends. So each part of a word
/// has the right colour for what is under it, in both themes, however far
/// the bar reaches.
class _PollAnswer extends StatelessWidget {
  const _PollAnswer({
    required this.option,
    required this.share,
    required this.mine,
    required this.onTap,
  });

  final PollOption option;
  final double share;
  final bool mine;

  /// Null when the poll is closed.
  final VoidCallback? onTap;

  static const _radius = BorderRadius.all(Radius.circular(10));

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final votes = option.count == 1 ? '1 vote' : '${option.count} votes';
    final fill = mine ? c.highlight : c.ink.withValues(alpha: 0.10);
    // Your own answer always shows some lime, even as one vote of many.
    final target = mine ? share.clamp(0.08, 1.0) : share;

    Widget layer(Color ink) => Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm, vertical: AppSpacing.xs + 2),
          child: Row(
            children: [
              if (mine) ...[
                Icon(Icons.check_rounded, size: 16, color: ink),
                const SizedBox(width: AppSpacing.xxs),
              ],
              Expanded(
                child: Text(option.text,
                    style: AppTypography.callout.copyWith(
                        color: ink,
                        fontWeight: mine ? FontWeight.w700 : FontWeight.w500)),
              ),
              const SizedBox(width: AppSpacing.xs),
              Text('${option.count}',
                  style: AppTypography.callout
                      .copyWith(color: ink, fontWeight: FontWeight.w700)),
            ],
          ),
        );

    return Semantics(
      key: Key('poll-answer-${option.id}'),
      button: onTap != null,
      selected: mine,
      label: '${option.text}, $votes${mine ? ', your answer' : ''}',
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: c.surfaceSunken,
          borderRadius: _radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppTouch.iosMin),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: target),
                duration: prefersReducedMotion(context) ? Duration.zero : AppDuration.slow,
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    layer(c.ink),
                    Positioned.fill(
                      child: ClipRect(
                        clipper: _LeftShare(value),
                        child: ColoredBox(
                          color: fill,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: layer(mine ? c.onHighlight : c.ink),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps the left [share] of what it clips.
class _LeftShare extends CustomClipper<Rect> {
  const _LeftShare(this.share);

  final double share;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * share.clamp(0.0, 1.0), size.height);

  @override
  bool shouldReclip(_LeftShare old) => old.share != share;
}

/// The faces of who picked an answer, overlapping, then "+2" for the rest.
class _Faces extends StatelessWidget {
  const _Faces({required this.option});

  final PollOption option;

  static const double _size = 20;
  static const double _step = 14;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final shown = option.voters;
    final extra = option.count - shown.length;
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: _step * (shown.length - 1) + _size,
            height: _size,
            child: Stack(
              children: [
                for (var i = 0; i < shown.length; i++)
                  Positioned(
                    left: _step * i,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: c.surfaceRaised, width: 1.5),
                      ),
                      child: Avatar(
                        imageUrl: shown[i].picture,
                        name: shown[i].name,
                        size: _size - 3,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (extra > 0) ...[
            const SizedBox(width: AppSpacing.xxs),
            Text('+$extra', style: AppTypography.caption.copyWith(color: c.ink3)),
          ],
        ],
      ),
    );
  }
}
