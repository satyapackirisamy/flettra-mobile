import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../screens/photo_viewer_screen.dart';
import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/snackbar_helper.dart';
import 'motion.dart';
import 'network_image_widget.dart';

/// The largest photo the server takes.
const int chatPhotoMaxBytes = 5 * 1024 * 1024;

/// The poll row of a chat's "+" sheet.
const String chatAskPollLabel = 'Ask a poll';

/// What the "+" sheet answers with when the poll row was picked.
const Object _askPoll = 'ask-poll';

/// A photo picked for a chat, read and ready to upload.
class PickedChatPhoto {
  const PickedChatPhoto(this.file, this.bytes);

  final XFile file;
  final Uint8List bytes;
}

/// Asks where the photo comes from, then picks it.
///
/// The picker is asked for a reduced copy, which keeps nearly every phone
/// photo under the upload limit; one that is still too large is turned away
/// here with a message rather than failing at the server. Null when nothing
/// was picked, including when access was refused (which says so).
///
/// With [onAskPoll], as in a ride's or a circle's chat, the same sheet also
/// offers "Ask a poll"; picking it closes the sheet, calls [onAskPoll] and
/// answers null here, as no photo was picked.
Future<PickedChatPhoto?> pickChatPhoto(BuildContext context,
    {ImagePicker? picker, VoidCallback? onAskPoll}) async {
  // An [ImageSource], or [_askPoll] for the poll row.
  final choice = await showModalBottomSheet<Object>(
    context: context,
    builder: (sheet) {
      final c = sheet.c;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.photo_library_outlined, color: c.ink2),
              title: Text('Photo library',
                  style: AppTypography.body.copyWith(color: c.ink)),
              onTap: () => Navigator.pop(sheet, ImageSource.gallery),
            ),
            ListTile(
              leading: Icon(Icons.photo_camera_outlined, color: c.ink2),
              title: Text('Camera',
                  style: AppTypography.body.copyWith(color: c.ink)),
              onTap: () => Navigator.pop(sheet, ImageSource.camera),
            ),
            if (onAskPoll != null)
              ListTile(
                key: const Key('chat-add-poll'),
                leading: Icon(Icons.poll_outlined, color: c.ink2),
                title: Text(chatAskPollLabel,
                    style: AppTypography.body.copyWith(color: c.ink)),
                trailing: ExcludeSemantics(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs, vertical: 2),
                    decoration: BoxDecoration(
                        color: c.highlight, borderRadius: AppRadius.pillR),
                    child: Text('New',
                        style: AppTypography.caption.copyWith(
                            color: c.onHighlight, fontWeight: FontWeight.w700)),
                  ),
                ),
                onTap: () => Navigator.pop(sheet, _askPoll),
              ),
          ],
        ),
      );
    },
  );
  if (choice == _askPoll) {
    onAskPoll?.call();
    return null;
  }
  final source = choice is ImageSource ? choice : null;
  if (source == null || !context.mounted) return null;

  XFile? file;
  try {
    file = await (picker ?? ImagePicker()).pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 80,
    );
  } catch (_) {
    // Refused access, or no camera on this device.
    if (context.mounted) {
      showError(
        context,
        source == ImageSource.camera
            ? "Flettra can't use the camera. You can allow it in Settings."
            : "Flettra can't open your photos. You can allow it in Settings.",
      );
    }
    return null;
  }
  if (file == null) return null;

  final bytes = await file.readAsBytes();
  if (bytes.length > chatPhotoMaxBytes) {
    if (context.mounted) showError(context, 'That photo is too large to send.');
    return null;
  }
  return PickedChatPhoto(file, bytes);
}

/// The photo inside a chat bubble.
///
/// Shows the picked bytes while the photo is still on this phone, and the
/// uploaded copy once it is on the server. Tapping it opens the photo full
/// screen; while sending it does nothing, and after a failed send it retries.
class ChatPhoto extends StatelessWidget {
  const ChatPhoto({
    super.key,
    this.mediaUrl = '',
    this.localBytes,
    this.sending = false,
    this.failed = false,
    this.onRetry,
    this.heroTag,
  });

  final String mediaUrl;
  final Uint8List? localBytes;
  final bool sending;
  final bool failed;
  final VoidCallback? onRetry;

  /// Lets the photo grow out of the bubble into the full-screen viewer and
  /// shrink back. Unique within the chat (the message's id).
  final Object? heroTag;

  /// The width of a photo in a bubble; its height follows at 4:3.
  static const double width = 220;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final bytes = localBytes;
    final Widget picture = bytes != null
        ? Image.memory(bytes,
            width: width,
            height: width * 3 / 4,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => _broken(c))
        : SafeNetworkImage(
            url: mediaUrl.isEmpty ? '' : ApiService.getFullImageUrl(mediaUrl),
            width: width,
            height: width * 3 / 4,
            errorWidget: _broken(c),
          );
    // Only a sent photo opens full screen, so only it travels there.
    final tag = heroTag;
    final Widget image = tag != null && !sending && !failed && mediaUrl.isNotEmpty
        ? Hero(tag: tag, child: picture)
        : picture;

    final VoidCallback? onTap = failed
        ? onRetry
        : (sending || mediaUrl.isEmpty)
            ? null
            : () => Navigator.push(
                  context,
                  fadeThroughRoute(PhotoViewerScreen(
                      urls: [ApiService.getFullImageUrl(mediaUrl)],
                      heroTags: tag == null ? null : [tag])),
                );

    return Semantics(
      image: true,
      button: onTap != null,
      label: failed
          ? "Photo, couldn't send. Tap to retry."
          : sending
              ? 'Photo, sending'
              : 'Photo, opens full screen',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ClipRRect(
          borderRadius: AppRadius.cardR,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Opacity(opacity: sending || failed ? 0.6 : 1, child: image),
              // A disc of the page colour reads on any photo, light or dark.
              if (sending || failed)
                Container(
                  width: AppSpacing.xxxl,
                  height: AppSpacing.xxxl,
                  decoration: BoxDecoration(
                      color: c.surfaceRaised, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: sending
                      ? SizedBox(
                          width: AppSpacing.lg,
                          height: AppSpacing.lg,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: c.brand),
                        )
                      : Icon(Icons.refresh_rounded, color: c.bad, size: 22),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _broken(FlettraColors c) => Container(
        width: width,
        height: width * 3 / 4,
        color: c.surfaceSunken,
        alignment: Alignment.center,
        child: Icon(Icons.broken_image_outlined, color: c.ink3, size: 28),
      );
}
