import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';

/// The count on a row or tab with something unread: a lime pill, so it reads
/// as "new" at a glance and never as a button.
class UnreadBadge extends StatelessWidget {
  const UnreadBadge({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration:
          BoxDecoration(color: c.highlight, borderRadius: AppRadius.pillR),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: AppTypography.caption
            .copyWith(color: c.onHighlight, fontWeight: FontWeight.w800),
      ),
    );
  }
}
