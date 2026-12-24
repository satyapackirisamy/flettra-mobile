import 'package:flutter/material.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';

/// [actionLabel] and [onAction] add one way back, as in "Undo".
void showSuccess(BuildContext context, String message,
    {String? actionLabel, VoidCallback? onAction}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Row(children: [
      Icon(Icons.check_circle_rounded, color: context.c.ok, size: 20),
      const SizedBox(width: 10),
      Expanded(child: Text(message, style: AppTypography.dmSans(fontWeight: FontWeight.w700, color: context.c.ok))),
    ]),
    backgroundColor: context.c.okWash,
    behavior: SnackBarBehavior.floating,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    elevation: 0,
    // A message with an action stays up until tapped unless told otherwise;
    // this one leaves on its own like the rest, so it never sits over a button.
    persist: false,
    action: actionLabel == null || onAction == null
        ? null
        : SnackBarAction(label: actionLabel, textColor: context.c.ink, onPressed: onAction),
  ));
}

void showError(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Row(children: [
      Icon(Icons.error_rounded, color: context.c.bad, size: 20),
      const SizedBox(width: 10),
      Expanded(child: Text(message, style: AppTypography.dmSans(fontWeight: FontWeight.w700, color: context.c.bad))),
    ]),
    backgroundColor: context.c.badWash,
    behavior: SnackBarBehavior.floating,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    elevation: 0,
  ));
}
