import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/notification_groups.dart';
import '../utils/user_display.dart';
import 'avatar.dart';
import 'motion.dart';
import 'notification_detail_sheet.dart';
import 'notification_tile_text.dart';

/// What leads a notification row: the photo of the rider it is about with a
/// small badge saying what happened, or, when it is not about a rider, the
/// icon on its coloured tile.
class NotificationLeading extends StatelessWidget {
  const NotificationLeading({super.key, required this.notification});

  final Map<dynamic, dynamic> notification;

  static const double size = 44;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final style = notificationIconStyle(c, notification);
    final actor = notification['actor'];

    if (actor is! Map) {
      return ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: style.bgColor,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(style.icon, color: style.iconColor, size: 22),
        ),
      );
    }

    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Avatar(
              imageUrl: userPicture(actor),
              name: userName(actor, fallback: ''),
              size: size,
            ),
            Positioned(
              right: -3,
              bottom: -3,
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: style.bgColor,
                  shape: BoxShape.circle,
                  // Lifts the badge off the photo.
                  border: Border.all(color: c.surface, width: 2),
                ),
                child: Icon(style.icon, color: style.iconColor, size: 11),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One row of the notifications list.
///
/// A row that carries a request still waiting for an answer shows Accept and
/// Decline under its words; once answered, by anyone, it says how.
class NotificationRow extends StatelessWidget {
  const NotificationRow({
    super.key,
    required this.notification,
    required this.onTap,
    required this.onReadMore,
    this.onAnswer,
    this.answering,
    this.now,
  });

  final Map<dynamic, dynamic> notification;
  final VoidCallback onTap;
  final VoidCallback onReadMore;

  /// Accepts (true) or declines (false) the request on this row.
  final ValueChanged<bool>? onAnswer;

  /// The answer being sent right now, or null when none is.
  final bool? answering;

  /// For tests: the moment the time is worded against.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final request = notificationRequest(n);

    return Pressable(
      onTap: onTap,
      scale: 0.99,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: NotificationLeading(notification: n),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NotificationTileText(
                    notification: n,
                    isUnread: isUnreadNotification(n),
                    onReadMore: onReadMore,
                    now: now,
                  ),
                  if (request != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: request.isPending && onAnswer != null
                          ? _AnswerButtons(
                              answering: answering, onAnswer: onAnswer!)
                          : _Answered(request: request),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnswerButtons extends StatelessWidget {
  const _AnswerButtons({required this.answering, required this.onAnswer});

  final bool? answering;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final busy = answering != null;
    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xxs,
      children: [
        _AnswerButton(
          label: 'Accept',
          fill: c.brand,
          text: c.onBrand,
          busy: answering == true,
          onTap: busy ? null : () => onAnswer(true),
        ),
        _AnswerButton(
          label: 'Decline',
          fill: c.surfaceSunken,
          text: c.ink,
          busy: answering == false,
          onTap: busy ? null : () => onAnswer(false),
        ),
      ],
    );
  }
}

class _AnswerButton extends StatelessWidget {
  const _AnswerButton({
    required this.label,
    required this.fill,
    required this.text,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final Color fill;
  final Color text;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      label: busy ? '$label, sending' : label,
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        // The pill is 36 tall; the padding around it makes the target 44.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: AnimatedOpacity(
            duration: AppDuration.fast,
            opacity: onTap == null && !busy ? 0.45 : 1,
            child: Container(
              height: 36,
              constraints: const BoxConstraints(minWidth: 96),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              decoration:
                  BoxDecoration(color: fill, borderRadius: AppRadius.pillR),
              // As wide as its label, not the row: the two sit side by side.
              child: Center(
                widthFactor: 1,
                child: busy
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: text),
                      )
                    : Text(
                        label,
                        style: AppTypography.footnote.copyWith(
                            color: text,
                            fontSize: 13,
                            fontWeight: FontWeight.w700),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How a request was answered, in place of its buttons.
class _Answered extends StatelessWidget {
  const _Answered({required this.request});

  final NotificationRequest request;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final label = request.answeredLabel;
    if (label == null) return const SizedBox.shrink();
    final accepted = request.status == 'accepted';
    final color = accepted ? c.ok : c.ink3;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(accepted ? Icons.check_circle_rounded : Icons.cancel_rounded,
            size: 16, color: color),
        const SizedBox(width: AppSpacing.xxs),
        Text(
          label,
          style: AppTypography.footnote
              .copyWith(color: color, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
