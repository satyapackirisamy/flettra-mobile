import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/notification_groups.dart';
import '../utils/notification_target.dart';
import 'motion.dart';
import 'ride_cover.dart';

/// The card at the top of the notifications page: the ride that leaves next.
///
/// Drawn over the ride's own cover photo when it has one. A ride without a
/// photo gets a plain brand-wash card with the app's drawn cover beside the
/// words, never a stock picture standing in for the place.
class RideReminderCard extends StatelessWidget {
  const RideReminderCard({
    super.key,
    required this.reminder,
    required this.onTap,
  });

  final RideReminder reminder;
  final VoidCallback onTap;

  static const Key cardKey = ValueKey('ride-reminder-card');

  /// The start time as the reminder words it ("5:30 am"), or null when the
  /// message does not carry one.
  static String? startTimeIn(String message) {
    final match =
        RegExp(r'\b(\d{1,2}:\d{2}(?:\s?[ap]m)?)', caseSensitive: false)
            .firstMatch(message);
    return match?.group(1)?.trim();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final n = reminder.notification;
    final message = notificationBody(n);
    final time = startTimeIn(message);
    final when = time == null ? reminder.when : '${reminder.when} · $time';
    final unread = isUnreadNotification(n);
    final hasPhoto = rideCoverUrl(n['ride']).isNotEmpty;

    // Over a photograph the words are white whatever the theme; on the plain
    // card they follow it.
    final title = hasPhoto ? Colors.white : c.ink;
    final body = hasPhoto ? Colors.white.withValues(alpha: 0.86) : c.ink2;
    final eyebrow = hasPhoto ? Colors.white : c.brand;

    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration:
                  BoxDecoration(color: c.highlight, shape: BoxShape.circle),
              child: Icon(Icons.notifications_rounded,
                  size: 13, color: c.onHighlight),
            ),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(
                'RIDE REMINDER',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.caption.copyWith(
                    color: eyebrow,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1),
              ),
            ),
            if (unread) const SizedBox(width: AppSpacing.xs),
            if (unread)
              Container(
                width: 8,
                height: 8,
                decoration:
                    BoxDecoration(color: c.highlight, shape: BoxShape.circle),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          reminder.rideName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.heading
              .copyWith(color: title, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text(
          when,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.footnote.copyWith(
              color: title, fontSize: 13, fontWeight: FontWeight.w700),
        ),
        if (message.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text(
            message,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.footnote.copyWith(color: body, height: 1.35),
          ),
        ],
      ],
    );

    final Widget card = hasPhoto
        ? Stack(
            children: [
              Positioned.fill(child: RideCover(ride: n['ride'])),
              // Darkens the photo under the words, most where they sit.
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: [
                        Colors.black.withValues(alpha: 0.55),
                        Colors.black.withValues(alpha: 0.84),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(padding: const EdgeInsets.all(AppSpacing.md), child: words),
            ],
          )
        : Container(
            color: c.brandWash,
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: words),
                const SizedBox(width: AppSpacing.sm),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: const SizedBox(
                      width: 64, height: 64, child: RideCoverPlaceholder()),
                ),
              ],
            ),
          );

    return Semantics(
      container: true,
      button: true,
      label: 'Ride reminder. ${reminder.rideName}. $when. $message',
      hint: 'Opens the ride',
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        key: cardKey,
        onTap: onTap,
        scale: 0.985,
        child: ClipRRect(borderRadius: AppRadius.panelR, child: card),
      ),
    );
  }
}
