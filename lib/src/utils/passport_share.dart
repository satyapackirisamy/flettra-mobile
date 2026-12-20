import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../widgets/passport/passport_share_card.dart';
import '../widgets/recap/recap_share_card.dart' show renderCardToPng;
import 'deep_links.dart';
import 'passport_models.dart';
import 'snackbar_helper.dart';
import 'user_display.dart' show looksEncrypted;

/// Turns the card into PNG bytes.
typedef PassportCardRender = Future<Uint8List> Function(
    Widget card, ui.FlutterView view);

/// Saves the PNG and returns the file's path.
typedef PassportFileWrite = Future<String> Function(Uint8List png);

/// Opens the share sheet with the picture and the text.
typedef PassportShareSend = Future<void> Function(
    String path, String text, Rect? origin);

/// The first name to put on the card, from a profile as the server sends it.
/// Null when there is none worth printing.
String? passportFirstName(Object? user) {
  if (user is! Map) return null;
  final raw = '${user['firstName'] ?? ''}'.trim();
  if (raw.isEmpty || raw == 'null' || looksEncrypted(raw)) return null;
  final first = raw.split(RegExp(r'\s+')).first;
  return first.length > 24 ? first.substring(0, 24) : first;
}

/// The words that go out with the picture: the count, and what it rests on.
String passportShareText(PassportTotals totals) =>
    'My ride passport on Flettra: ${stampCountLabel(totals.stamps)} '
    'from rides I completed.\n$webOrigin';

Future<Uint8List> _render(Widget card, ui.FlutterView view) =>
    renderCardToPng(card, view: view, logicalSize: PassportShareCard.size);

Future<String> _writeTemp(Uint8List png) async {
  final folder = await getTemporaryDirectory();
  final file = File('${folder.path}/flettra-ride-passport.png');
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

/// Shares the passport as a picture, through the same share sheet as a ride
/// recap. It asks for no permission: the picture is drawn in memory and
/// written to the app's own temporary folder.
///
/// Does nothing for a passport with no stamps. The last three parameters are
/// seams for tests; the defaults are the real renderer, temp folder and
/// share sheet.
Future<void> sharePassport(
  BuildContext context,
  Passport passport, {
  String? firstName,
  Rect? origin,
  @visibleForTesting PassportCardRender render = _render,
  @visibleForTesting PassportFileWrite writeFile = _writeTemp,
  @visibleForTesting PassportShareSend share = _send,
}) async {
  final stamps = earnedStamps(passport);
  if (stamps.isEmpty) return;
  final view = View.of(context);
  try {
    final png = await render(
      PassportShareCard(
        stamps: stamps,
        totals: passport.totals,
        firstName: firstName,
      ),
      view,
    );
    final path = await writeFile(png);
    await share(path, passportShareText(passport.totals), origin);
  } catch (_) {
    if (context.mounted) {
      showError(context, "Couldn't make the picture. Try again.");
    }
  }
}
