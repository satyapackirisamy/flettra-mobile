import 'package:flutter/material.dart';

import '../screens/edit_post_screen.dart';
import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/snackbar_helper.dart';
import '../utils/user_display.dart';
import 'moderation_sheet.dart';
import 'motion.dart';

/// The ⋯ menu on a post.
///
/// Your own post: edit or delete. Someone else's: report, mute or block. One
/// menu for the feed, the opened post and the You page, so the choices are the
/// same wherever the post is met.
Future<void> showPostOptions(
  BuildContext context, {
  required Map<String, dynamic> post,
  required String? myId,
  VoidCallback? onEdited,
  VoidCallback? onDeleted,
  VoidCallback? onModerated,
}) async {
  final author = post['author'];
  final authorId =
      (author is Map ? author['id'] : null)?.toString() ?? '${post['authorId'] ?? ''}';
  final postId = '${post['id']}';

  if (myId == null || myId != authorId) {
    await showModerationSheet(
      context,
      targetUserId: authorId,
      postId: postId,
      targetName: userName(author),
      onActionDone: onModerated,
    );
    return;
  }

  final choice = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: context.c.surfaceRaised,
    shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetR),
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Icon(Icons.edit_outlined, color: sheet.c.ink),
            title: Text('Edit post',
                style: AppTypography.bodyStrong.copyWith(color: sheet.c.ink)),
            onTap: () => Navigator.pop(sheet, 'edit'),
          ),
          ListTile(
            leading: Icon(Icons.delete_outline_rounded, color: sheet.c.bad),
            title: Text('Delete post',
                style: AppTypography.bodyStrong.copyWith(color: sheet.c.bad)),
            onTap: () => Navigator.pop(sheet, 'delete'),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;

  if (choice == 'edit') {
    final saved = await Navigator.push<dynamic>(
        context, slideUpRoute(EditPostScreen(post: post)));
    if (saved == true) onEdited?.call();
    return;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Delete this post?'),
      content: const Text("Its comments and likes go with it. This can't be undone."),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: Text('Delete', style: TextStyle(color: dialog.c.bad)),
        ),
      ],
    ),
  );
  if (confirmed != true) return;

  try {
    await ApiService().deletePost(postId);
    Haptic.warning();
    onDeleted?.call();
  } catch (_) {
    // The old menu swallowed this, so a failed delete looked like nothing
    // had been tapped.
    if (context.mounted) showError(context, "Couldn't delete the post. Try again.");
  }
}
