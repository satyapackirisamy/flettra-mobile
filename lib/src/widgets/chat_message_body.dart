import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/chat_merge.dart';
import '../utils/html_entities.dart';
import '../utils/mentions.dart';
import 'chat_photo.dart';
import 'mention_text.dart';
import 'motion.dart' show prefersReducedMotion;

/// What goes inside a chat bubble: the photo, if there is one, and the text
/// with its mentions.
///
/// A photo with no caption has no text line under it. Old messages may still
/// hold HTML entities from when the server escaped them, so the text is
/// decoded first.
class ChatMessageBody extends StatelessWidget {
  const ChatMessageBody({
    super.key,
    required this.message,
    required this.isMe,
    required this.textStyle,
    this.myId,
    this.onRetry,
  });

  final Map<dynamic, dynamic> message;
  final bool isMe;
  final TextStyle textStyle;
  final String? myId;

  /// Sends a photo that failed again.
  final VoidCallback? onRetry;

  /// The inset around a photo inside its bubble.
  static const EdgeInsets photoPadding = EdgeInsets.all(AppSpacing.xxs);

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final text = decodeHtmlEntities((message['content'] ?? '').toString());
    final mentions = mentionsFrom(message['mentions']);
    final caption = text.trim().isEmpty
        ? null
        : MentionText(
            text: text,
            mentions: mentions,
            style: textStyle,
            myId: myId,
            onBrand: isMe,
          );
    if (!isImageMessage(message)) return caption ?? const SizedBox.shrink();

    final pending = message['_pending'] == true;
    final failed = message['_failed'] == true;
    final bytes = message['_bytes'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ChatPhoto(
          mediaUrl: chatMediaUrl(message),
          localBytes: bytes is Uint8List ? bytes : null,
          sending: pending && !failed,
          failed: failed,
          onRetry: onRetry,
          heroTag: message['id'] == null ? null : 'chat-photo:${message['id']}',
        ),
        if (caption != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.xs, AppSpacing.xs, AppSpacing.xs, 0),
            child: SizedBox(width: ChatPhoto.width - AppSpacing.md, child: caption),
          ),
        if (failed)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onRetry,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppTouch.iosMin),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: 1,
                  child: Text(
                    "Couldn't send. Tap to retry.",
                    style: AppTypography.footnote.copyWith(
                      color: isMe ? c.onBrand : c.bad,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A message that has just arrived (sent from here or received while the
/// chat is open) rises a few points and fades in, in 180 ms. Only that one
/// message moves: the history loads still, and a bubble rebuilt later does
/// not play it again, because [animate] is read once, when it first appears.
class ChatArrival extends StatefulWidget {
  const ChatArrival({super.key, required this.animate, required this.child});

  final bool animate;
  final Widget child;

  static const Duration duration = Duration(milliseconds: 180);

  @override
  State<ChatArrival> createState() => _ChatArrivalState();
}

class _ChatArrivalState extends State<ChatArrival>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
      vsync: this, duration: ChatArrival.duration, value: widget.animate ? 0 : 1);
  late final Animation<double> _t =
      CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);

  @override
  void initState() {
    super.initState();
    if (widget.animate) _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (prefersReducedMotion(context)) return widget.child;
    return AnimatedBuilder(
      animation: _t,
      // The same tree at every value, so the bubble is never rebuilt.
      builder: (_, child) => Opacity(
        opacity: _t.value,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - _t.value)),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}
