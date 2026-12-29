import 'package:flutter/material.dart';

import '../screens/messages_screen.dart';
import '../services/chat_unread.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import 'motion.dart';

/// The words a screen reader says for the message button.
String messagesButtonLabel(int unread) => switch (unread) {
      <= 0 => 'Messages',
      1 => 'Messages, 1 unread chat',
      _ => 'Messages, $unread unread chats',
    };

/// The button at the top of Rides, Feed and Clubs that opens Messages, the
/// rider's chats with their buddies.
///
/// It carries how many chats have something unread, as a small lime pill, so
/// a new message shows on every main page and not only on the page the chats
/// used to live on.
class MessagesButton extends StatelessWidget {
  const MessagesButton({super.key, this.raised = false});

  /// True on Rides, whose top buttons sit on a raised disc with a rule
  /// around it. Feed and Clubs use plain icon buttons.
  final bool raised;

  Future<void> _open(BuildContext context) async {
    await Navigator.push(context, fadeThroughRoute(const MessagesScreen()));
    // Reading a chat there changed the count.
    ChatUnread.instance.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ValueListenableBuilder<int>(
      valueListenable: ChatUnread.instance.count,
      builder: (context, unread, _) {
        final button = IconButton(
          onPressed: () => _open(context),
          tooltip: messagesButtonLabel(unread),
          iconSize: 22,
          color: c.ink,
          constraints: const BoxConstraints(
              minWidth: AppTouch.iosMin, minHeight: AppTouch.iosMin),
          icon: const Icon(Icons.chat_bubble_outline_rounded),
        );
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (raised)
              Material(
                color: c.surfaceRaised,
                shape: CircleBorder(side: BorderSide(color: c.rule)),
                clipBehavior: Clip.antiAlias,
                child: button,
              )
            else
              button,
            if (unread > 0)
              Positioned(
                right: raised ? -2 : 2,
                top: raised ? -2 : 4,
                child: IgnorePointer(
                  child: ExcludeSemantics(child: _Count(unread)),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The count on the button: lime as a fill, with the ground's colour around
/// it so it stands clear of the icon.
class _Count extends StatelessWidget {
  const _Count(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      constraints: const BoxConstraints(minWidth: 18),
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.highlight,
        borderRadius: AppRadius.pillR,
        border: Border.all(color: c.surface, width: 1.5),
      ),
      child: Text(
        count > 9 ? '9+' : '$count',
        textScaler: TextScaler.noScaling,
        style: AppTypography.caption.copyWith(
          color: c.onHighlight,
          fontWeight: FontWeight.w800,
          fontSize: 11,
          height: 1,
        ),
      ),
    );
  }
}
