import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/api_recap.dart';
import '../services/api_service.dart';
import '../widgets/network_image_widget.dart';
import '../widgets/recap/recap_photo_picker.dart';
import '../widgets/recap/recap_share_card.dart';
import 'deep_links.dart';
import 'recap_format.dart';
import 'snackbar_helper.dart';

/// An absolute URL for a chat photo path, or null when there is none.
String? recapPhotoUrl(String raw) {
  final path = raw.trim();
  if (path.isEmpty) return null;
  if (path.startsWith('http')) return path;
  return ApiService.getFullImageUrl(path);
}

/// Downloads and decodes [url], or null when it cannot be had in [timeout].
///
/// The caller owns the image and must dispose it.
Future<ui.Image?> loadRecapPhoto(String url,
    {Duration timeout = const Duration(seconds: 20)}) async {
  final done = Completer<ui.Image?>();
  final stream = networkImageProvider(url).resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      if (!done.isCompleted) done.complete(info.image.clone());
      info.dispose();
    },
    onError: (_, __) {
      if (!done.isCompleted) done.complete(null);
    },
  );
  stream.addListener(listener);
  try {
    return await done.future.timeout(timeout, onTimeout: () => null);
  } finally {
    stream.removeListener(listener);
  }
}

/// Asks which photo goes on the card; null when the rider backs out.
typedef RecapPhotoPick = Future<RecapPhotoChoice?> Function(
    BuildContext context, List<String> urls);

/// Turns the card into PNG bytes.
typedef RecapCardRender = Future<Uint8List> Function(
    Widget card, ui.FlutterView view);

/// Saves the PNG and returns the file's path.
typedef RecapFileWrite = Future<String> Function(Uint8List png);

/// Opens the share sheet with the picture and the text.
typedef RecapShareSend = Future<void> Function(
    String path, String text, Rect? origin);

Future<Uint8List> _render(Widget card, ui.FlutterView view) =>
    renderCardToPng(card, view: view);

Future<String> _writeTemp(Uint8List png) async {
  final folder = await getTemporaryDirectory();
  final file = File('${folder.path}/flettra-ride-recap.png');
  await file.writeAsBytes(png, flush: true);
  return file.path;
}

Future<void> _send(String path, String text, Rect? origin) async {
  await Share.shareXFiles(
    [XFile(path, mimeType: 'image/png')],
    text: text,
    sharePositionOrigin: origin,
  );
}

/// Shares the ride recap as a picture.
///
/// When the ride chat has photos the rider first picks one for the card, or
/// none. A photo that will not load is left off rather than shared as a blank
/// box. [shareToken], when known, adds the ride's public link to the text.
///
/// The remaining parameters are seams for tests; the defaults are the real
/// sheet, network, renderer, temp folder and share sheet.
Future<void> shareRideRecap(
  BuildContext context,
  RideRecap recap, {
  Rect? origin,
  String? shareToken,
  @visibleForTesting RecapPhotoPick pickPhoto = pickRecapPhoto,
  @visibleForTesting
  Future<ui.Image?> Function(String url) loadPhoto = loadRecapPhoto,
  @visibleForTesting RecapCardRender render = _render,
  @visibleForTesting RecapFileWrite writeFile = _writeTemp,
  @visibleForTesting RecapShareSend share = _send,
}) async {
  final urls = recap.photos
      .map((p) => recapPhotoUrl(p.url))
      .whereType<String>()
      .toList();

  String? picked;
  if (urls.isNotEmpty) {
    final choice = await pickPhoto(context, urls);
    if (choice == null || !context.mounted) return;
    picked = choice.url;
  }

  final view = View.of(context);
  ui.Image? photo;
  try {
    if (picked != null) {
      photo = await loadPhoto(picked);
      if (photo == null && context.mounted) {
        showError(
            context, "That photo didn't load, so the card goes without it.");
      }
    }
    final png = await render(RecapShareCard(recap: recap, photo: photo), view);
    final path = await writeFile(png);

    final token = shareToken?.trim() ?? '';
    final link = token.isEmpty ? webOrigin : rideShareUrl(token);
    await share(path, recapShareText(recap, link: link), origin);
  } catch (_) {
    if (context.mounted) {
      showError(context, "Couldn't make the picture. Try again.");
    }
  } finally {
    photo?.dispose();
  }
}
