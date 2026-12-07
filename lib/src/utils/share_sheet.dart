import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'post_format.dart';
import 'snackbar_helper.dart';
import 'user_display.dart';

/// Where [context]'s widget sits on screen, for the system share sheet.
///
/// iOS anchors the sheet to the control that opened it. On iPad that was always
/// so; since iOS 26 it holds on iPhone too, and a share without it builds the
/// sheet and never shows it. Pass the context of the button itself.
Rect? shareOriginOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Opens the share sheet for a post, anchored at [origin].
///
/// Where no sheet can open (desktop, web) the text goes to the clipboard and
/// the rider is told, so the button never does nothing.
Future<void> sharePost(BuildContext context, Object? post, Rect? origin) async {
  final author = post is Map ? post['author'] : null;
  final text = postShareText(post, userName(author));
  try {
    await Share.share(text, sharePositionOrigin: origin);
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) showSuccess(context, 'Post copied');
  }
}
