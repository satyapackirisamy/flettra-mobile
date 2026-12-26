import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../services/route_film_encoder.dart';

/// Opens the share sheet for the film at [path], anchored at [origin].
typedef RouteFilmShare = Future<void> Function(String path, Rect? origin);

/// Shares the finished film through the system share sheet.
///
/// The film goes out on its own, with no text beside it: Instagram only
/// offers itself for a single video, and a caption would hide it.
///
/// On iPhone the sheet is opened by Flettra's own bridge rather than by
/// `share_plus`, for one reason: "Save Video" needs a line in Info.plist the
/// app does not have (`NSPhotoLibraryAddUsageDescription`), and tapping it
/// without that line can end the app. `share_plus` 10 cannot leave an action
/// off the sheet; the bridge can, and does until the line is added. Where the
/// bridge is missing, and everywhere else, `share_plus` shares it.
Future<void> shareRouteFilm(String path, Rect? origin) async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
    try {
      await const MethodChannel(MethodChannelRouteFilmEncoder.channelName)
          .invokeMethod<Object?>('share', {
        'path': path,
        if (origin != null) ...{
          'x': origin.left,
          'y': origin.top,
          'width': origin.width,
          'height': origin.height,
        },
      });
      return;
    } on MissingPluginException {
      // No bridge on this build: fall through to share_plus.
    }
  }
  await Share.shareXFiles(
    [XFile(path, mimeType: 'video/mp4')],
    sharePositionOrigin: origin,
  );
}
