import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/user_display.dart';
import 'avatar.dart';
import 'motion.dart';

/// One pending buddy request: who it is from, Accept, and decline.
///
/// Kept short on purpose. The row used to be about 130px tall with a ringed
/// avatar and "Wants to connect with you" under every name — the same words on
/// every row — so a long list of requests buried everything beneath it. The
/// second line now says where the person is, which is what tells requests
/// apart.
class BuddyRequestRow extends StatelessWidget {
  const BuddyRequestRow({
    super.key,
    required this.request,
    required this.onAccept,
    required this.onDecline,
    this.onOpenProfile,
  });

  final dynamic request;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  final VoidCallback? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final sender = request['sender'] ?? const <String, dynamic>{};
    final name = userName(sender);
    final city = (sender['location'] ?? '').toString().trim();

    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.sm, AppSpacing.xs, AppSpacing.xxs, AppSpacing.xs),
      child: Row(
        children: [
          Avatar(
            imageUrl: userPicture(sender),
            name: name,
            size: 40,
            onTap: onOpenProfile,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                Text(city.isNotEmpty ? city : 'Wants to connect',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.footnote.copyWith(color: c.ink3)),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Pressable(
            onTap: onAccept,
            child: Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md, vertical: AppSpacing.xs),
              decoration:
                  BoxDecoration(color: c.solid, borderRadius: AppRadius.pillR),
              child: Text('Accept',
                  style: AppTypography.footnote.copyWith(
                      color: c.onSolid, fontWeight: FontWeight.w700)),
            ),
          ),
          IconButton(
            onPressed: onDecline,
            tooltip: 'Decline',
            iconSize: 18,
            color: c.ink3,
            constraints: const BoxConstraints(
                minWidth: AppTouch.iosMin, minHeight: AppTouch.iosMin),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}
