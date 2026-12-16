import 'package:flutter/material.dart';

import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/chat_time.dart';
import '../utils/notification_target.dart';

/// The words of a row in the notifications list: the title, two lines of the
/// body, and a line with when it came, plus "Read more" when the body does
/// not fit in its two lines.
///
/// Carries the row's top, bottom and right padding itself so that "Read
/// more" can take a full-size tap target out of it without making the row
/// any taller.
class NotificationTileText extends StatelessWidget {
  const NotificationTileText({
    super.key,
    required this.notification,
    required this.isUnread,
    required this.onReadMore,
    this.now,
  });

  final Map<dynamic, dynamic> notification;
  final bool isUnread;
  final VoidCallback onReadMore;

  /// For tests: the moment the time is worded against.
  final DateTime? now;

  static const int bodyLines = 2;
  static const double _pad = 16;

  /// Finds the link in tests.
  static const Key readMoreKey = ValueKey('notification-read-more');

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final n = notification;
    final body = notificationBody(n);
    final bodyStyle = AppTypography.dmSans(color: c.ink2, fontSize: 12, height: 1.3);
    final metaStyle = AppTypography.footnote.copyWith(color: c.ink3);
    final linkStyle = AppTypography.footnote.copyWith(color: c.brand, fontWeight: FontWeight.w700);

    final createdAt = notificationCreatedAt(n);
    final time = createdAt == null ? '' : notificationTime(createdAt, now: now);
    final meta = isFlettraBroadcast(n)
        ? (time.isEmpty ? 'From Flettra' : 'From Flettra · $time')
        : time;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Measure rather than count characters: whether two lines is enough
        // depends on the width of the phone and the reader's text size.
        final painter = TextPainter(
          text: TextSpan(text: body, style: bodyStyle),
          maxLines: bodyLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final cut = painter.didExceedMaxLines;
        painter.dispose();

        final words = Padding(
          padding: const EdgeInsets.symmetric(vertical: _pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${n['title'] ?? ''}',
                style: AppTypography.dmSans(
                  fontWeight: isUnread ? FontWeight.w800 : FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                body,
                style: bodyStyle,
                maxLines: bodyLines,
                overflow: TextOverflow.ellipsis,
              ),
              if (meta.isNotEmpty || cut) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(meta,
                          style: metaStyle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                    // Keeps the room the link below sits in.
                    if (cut)
                      ExcludeSemantics(
                        child: Visibility(
                          visible: false,
                          maintainSize: true,
                          maintainAnimation: true,
                          maintainState: true,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 12),
                            child: Text('Read more', style: linkStyle),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
        if (!cut) return words;

        return Stack(
          children: [
            words,
            // Sits over the meta line's right end and takes in the row's
            // bottom padding and a little above, so the target is 44 tall.
            Positioned(
              right: 0,
              bottom: 0,
              child: Semantics(
                container: true,
                button: true,
                label: 'Read more',
                hint: 'Shows the whole notification',
                excludeSemantics: true,
                onTap: onReadMore,
                child: GestureDetector(
                  key: readMoreKey,
                  behavior: HitTestBehavior.opaque,
                  onTap: onReadMore,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 0, _pad),
                    child: Text('Read more', style: linkStyle),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
