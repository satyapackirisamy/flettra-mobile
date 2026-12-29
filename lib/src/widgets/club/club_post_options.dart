import 'package:flutter/material.dart';

import '../../screens/edit_post_screen.dart';
import '../../services/api_clubs.dart';
import '../../services/api_service.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/snackbar_helper.dart';
import '../../utils/user_display.dart';
import '../moderation_sheet.dart';
import '../motion.dart';

/// The ⋯ menu on a post on a club's page.
///
/// Its writer can edit or delete it. The club's owner and admins can also
/// pin it to the top and remove anyone's post. Everyone else gets the usual
/// report, mute and block.
Future<void> showClubPostOptions(
  BuildContext context, {
  required Map<String, dynamic> post,
  required String? myId,
  required bool canManage,
  required VoidCallback onChanged,
  required VoidCallback onRemoved,
}) async {
  final author = post['author'];
  final authorId =
      (author is Map ? author['id'] : null)?.toString() ?? '${post['authorId'] ?? ''}';
  final postId = '${post['id']}';
  final mine = myId != null && myId == authorId;
  final pinned = post['pinnedAt'] != null;

  Future<void> report() => showModerationSheet(
        context,
        targetUserId: authorId,
        postId: postId,
        targetName: userName(author),
        onActionDone: onChanged,
      );

  if (!mine && !canManage) {
    await report();
    return;
  }

  final choice = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: context.c.surfaceRaised,
    shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetR),
    showDragHandle: true,
    builder: (sheet) {
      Widget row(String value, IconData icon, String label, {bool danger = false}) {
        final color = danger ? sheet.c.bad : sheet.c.ink;
        return ListTile(
          leading: Icon(icon, color: color),
          title: Text(label, style: AppTypography.bodyStrong.copyWith(color: color)),
          onTap: () => Navigator.pop(sheet, value),
        );
      }

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canManage)
              row('pin', pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                  pinned ? 'Unpin from the top' : 'Pin to the top'),
            if (mine) row('edit', Icons.edit_outlined, 'Edit post'),
            if (mine)
              row('delete', Icons.delete_outline_rounded, 'Delete post', danger: true)
            else ...[
              row('report', Icons.flag_outlined, 'Report or block'),
              row('delete', Icons.delete_outline_rounded, 'Remove from the club',
                  danger: true),
            ],
            const SizedBox(height: AppSpacing.xs),
          ],
        ),
      );
    },
  );
  if (choice == null || !context.mounted) return;

  switch (choice) {
    case 'report':
      await report();
      return;
    case 'edit':
      final saved = await Navigator.push<dynamic>(
          context, slideUpRoute(EditPostScreen(post: post)));
      if (saved == true) onChanged();
      return;
    case 'pin':
      try {
        await ApiService().pinClubPost(postId, !pinned);
        Haptic.light();
        onChanged();
      } catch (_) {
        if (context.mounted) {
          showError(context,
              pinned ? "Couldn't unpin the post. Try again." : "Couldn't pin the post. Try again.");
        }
      }
      return;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(mine ? 'Delete this post?' : 'Remove this post?'),
      content: Text(mine
          ? "Its comments and likes go with it. This can't be undone."
          : "It is deleted for everyone in the club, with its comments and likes. This can't be undone."),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: Text(mine ? 'Delete' : 'Remove', style: TextStyle(color: dialog.c.bad)),
        ),
      ],
    ),
  );
  if (confirmed != true) return;

  try {
    await ApiService().deletePost(postId);
    Haptic.warning();
    onRemoved();
  } catch (_) {
    if (context.mounted) {
      showError(context,
          mine ? "Couldn't delete the post. Try again." : "Couldn't remove the post. Try again.");
    }
  }
}
