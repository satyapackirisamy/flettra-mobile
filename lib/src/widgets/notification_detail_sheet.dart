import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/chat_time.dart';
import '../utils/notification_target.dart';

/// The icon of a notification and the colours of the tile it sits on.
class NotificationIconStyle {
  const NotificationIconStyle(this.icon, this.iconColor, this.bgColor);

  final IconData icon;
  final Color iconColor;
  final Color bgColor;

  /// The icon tile's colour when it sits on [fill]. A wash that is the same
  /// colour as the row would leave a floating icon with no tile, so there the
  /// tile turns white.
  Color bgOn(Color fill, FlettraColors c) => bgColor == fill ? c.surface : bgColor;
}

/// The icon for notification [n], by type.
NotificationIconStyle notificationIconStyle(FlettraColors c, Map<dynamic, dynamic> n) {
  final type = n['type'] ?? '';
  final title = (n['title'] ?? '').toString().toLowerCase();

  if (type == 'post_comment') {
    return NotificationIconStyle(Icons.mode_comment_rounded, c.brand, c.brandWash);
  }
  if (type == 'chat_message') {
    return NotificationIconStyle(Icons.chat_bubble_rounded, c.brand, c.brandWash);
  }
  // A paper reminder, before the guesses below get to read a bike's name.
  if (type == 'paper_reminder') {
    return NotificationIconStyle(Icons.event_note_rounded, c.warn, c.warnWash);
  }
  // New passport stamps, before the guesses below get to read a ride's name.
  if (type == 'passport_stamp') {
    return NotificationIconStyle(Icons.approval_rounded, c.brand, c.brandWash);
  }
  // A message from Flettra itself, sent from the admin console.
  if (isFlettraBroadcast(n)) {
    return NotificationIconStyle(Icons.campaign_rounded, c.brand, c.brandWash);
  }

  // Group notifications. A ride update is never one, even when the ride's
  // name in its title says "group".
  final rideUpdate = type is String && type.startsWith('ride_') && type != 'ride_request';
  if (!rideUpdate &&
      (title.contains('group') || title.contains('join') && !title.contains('ride'))) {
    return NotificationIconStyle(Icons.groups_rounded, const Color(0xFF7C3AED), c.routeWash);
  }

  switch (type) {
    case 'ride_sos':
      return NotificationIconStyle(Icons.sos_rounded, c.bad, c.badWash);
    case 'ride_hazard':
      return NotificationIconStyle(Icons.warning_amber_rounded, c.warn, c.warnWash);
    case 'settlement':
      return NotificationIconStyle(Icons.account_balance_wallet_outlined, c.brand, c.brandWash);
    case 'buddy_request':
      return NotificationIconStyle(Icons.person_add_rounded, const Color(0xFF2563EB), c.routeWash);
    case 'buddy_accepted':
      return NotificationIconStyle(Icons.people_rounded, c.ok, c.okWash);
    case 'ride_request':
      return NotificationIconStyle(Icons.front_hand_rounded, c.brand, c.warnWash);
    case 'ride_joined':
      return NotificationIconStyle(Icons.person_add_alt_1_rounded, c.ok, c.okWash);
    case 'ride_accepted':
      return NotificationIconStyle(Icons.check_circle_rounded, c.ok, c.okWash);
    case 'ride_cancelled':
      return NotificationIconStyle(Icons.cancel_rounded, c.bad, c.badWash);
    case 'ride_completed':
      return NotificationIconStyle(Icons.flag_rounded, c.brand, c.warnWash);
    case 'ride_started':
    case 'ride_day_start':
      return NotificationIconStyle(Icons.play_circle_rounded, c.ok, c.okWash);
    case 'ride_rest':
      return NotificationIconStyle(Icons.bedtime_rounded, c.warn, c.warnWash);
    case 'ride_rest_reminder':
      return NotificationIconStyle(Icons.notifications_rounded, c.brand, c.warnWash);
    case 'ride_finish_prompt':
      return NotificationIconStyle(Icons.flag_rounded, c.brand, c.warnWash);
    case 'rating_received':
      return NotificationIconStyle(Icons.star_rounded, const Color(0xFFFBBF24), c.warnWash);
    case 'payment':
      return NotificationIconStyle(Icons.payment_rounded, const Color(0xFF2563EB), c.routeWash);
    default:
      return NotificationIconStyle(Icons.notifications_rounded, c.ink3, c.surfaceSunken);
  }
}

/// Splits [text] into paragraphs at its blank lines. Single line breaks stay
/// inside their paragraph.
List<String> notificationParagraphs(String text) => text
    .replaceAll('\r\n', '\n')
    .split(RegExp(r'\n[ \t]*\n'))
    .map((p) => p.trim())
    .where((p) => p.isNotEmpty)
    .toList();

/// Opens the whole of notification [n] in a sheet.
///
/// [target] is where the row goes, if anywhere: the button then names it,
/// and [onOpen] runs after the sheet has closed. Without one the button is
/// "Got it" and only closes the sheet.
Future<void> showNotificationDetailSheet(
  BuildContext context, {
  required Map<dynamic, dynamic> notification,
  NotificationTarget? target,
  VoidCallback? onOpen,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => NotificationDetailSheet(
      notification: notification,
      target: target,
      onOpen: onOpen,
    ),
  );
}

class NotificationDetailSheet extends StatelessWidget {
  const NotificationDetailSheet({
    super.key,
    required this.notification,
    this.target,
    this.onOpen,
    this.now,
  });

  final Map<dynamic, dynamic> notification;
  final NotificationTarget? target;
  final VoidCallback? onOpen;

  /// For tests: the moment the date is worded against.
  final DateTime? now;

  void _done(BuildContext context) {
    Navigator.of(context).pop();
    if (target != null) onOpen?.call();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final n = notification;
    final style = notificationIconStyle(c, n);
    final createdAt = notificationCreatedAt(n);
    final when = createdAt == null ? null : notificationDateTime(createdAt, now: now);
    final meta = isFlettraBroadcast(n)
        ? (when == null ? 'From Flettra' : 'From Flettra · $when')
        : when;
    final paragraphs = notificationParagraphs(notificationBody(n));
    final label = target?.label ?? 'Got it';

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: style.bgOn(c.surfaceRaised, c),
                  borderRadius: AppRadius.cardR,
                ),
                child: Icon(style.icon, color: style.iconColor, size: 24),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Semantics(
              header: true,
              child: Text('${n['title'] ?? ''}',
                  style: AppTypography.title.copyWith(color: c.ink)),
            ),
            if (meta != null) ...[
              const SizedBox(height: AppSpacing.xxs),
              Text(meta, style: AppTypography.footnote.copyWith(color: c.ink3)),
            ],
            for (var i = 0; i < paragraphs.length; i++) ...[
              SizedBox(height: i == 0 ? AppSpacing.sm : AppSpacing.xs),
              Text(paragraphs[i],
                  style: AppTypography.body.copyWith(color: c.ink2)),
            ],
            const SizedBox(height: AppSpacing.lg),
            Semantics(
              container: true,
              button: true,
              label: label,
              hint: target == null ? 'Closes this notification' : null,
              excludeSemantics: true,
              onTap: () => _done(context),
              child: FilledButton(
                onPressed: () => _done(context),
                child: Text(label),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
