import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/services/api_recap.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/recap_share.dart';
import 'package:flettra_mobile/src/widgets/recap/recap_photo_picker.dart';
import 'package:flettra_mobile/src/widgets/recap/recap_share_card.dart';

RideRecap _recap({bool estimate = false, bool photos = true}) =>
    RideRecap.fromJson({
      'rideId': 'r1',
      'origin': 'Chennai',
      'destination': 'Wayanad',
      'days': 3,
      'distanceKm': 320,
      'distanceIsEstimate': estimate,
      'riders': [
        {'id': 'u1', 'firstName': 'Vikram', 'lastName': null, 'isHost': true},
      ],
      'photos': photos
          ? [
              {'url': 'https://example.com/a.jpg', 'senderId': 'u1'},
            ]
          : const [],
      'photoCount': photos ? 1 : 0,
      'spend': {'total': 18450, 'myShare': 3690},
    });

/// Records what the flow did, with every side effect faked.
class _Run {
  RecapPhotoChoice? choice = (url: null);
  ui.Image? loaded;
  final List<String> loads = [];
  RecapShareCard? card;
  String? sharedPath;
  String? sharedText;
  int picks = 0;

  Future<void> go(WidgetTester tester, RideRecap recap, {String? token}) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })),
    ));
    await shareRideRecap(
      ctx,
      recap,
      shareToken: token,
      pickPhoto: (_, urls) async {
        picks++;
        return choice;
      },
      loadPhoto: (url) async {
        loads.add(url);
        return loaded;
      },
      render: (card, _) async {
        this.card = card as RecapShareCard;
        return Uint8List.fromList([1, 2, 3]);
      },
      writeFile: (png) async => '/tmp/recap.png',
      share: (path, text, _) async {
        sharedPath = path;
        sharedText = text;
      },
    );
    await tester.pump();
  }
}

void main() {
  testWidgets('"No photo" shares the card without one', (tester) async {
    final run = _Run();
    await run.go(tester, _recap(), token: 'tok');
    expect(run.picks, 1);
    expect(run.loads, isEmpty,
        reason: 'nothing is fetched when none is picked');
    expect(run.card?.photo, isNull);
    expect(run.sharedPath, '/tmp/recap.png');
    expect(
        run.sharedText,
        'We rode Chennai to Wayanad on Flettra: 320 km in 3 days.\n'
        'https://flettra.com/ride/tok');
  });

  testWidgets('a picked photo that fails to load falls back to no photo',
      (tester) async {
    final run = _Run()..choice = (url: 'https://example.com/a.jpg');
    await run.go(tester, _recap());
    expect(run.loads, ['https://example.com/a.jpg']);
    expect(run.card?.photo, isNull);
    expect(run.sharedPath, isNotNull, reason: 'it still shares');
    expect(find.text("That photo didn't load, so the card goes without it."),
        findsOneWidget);
  });

  testWidgets('a picked photo that loads goes on the card', (tester) async {
    final image = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 2, 2),
          Paint()..color = const Color(0xFF808080));
      return recorder.endRecording().toImage(2, 2);
    });
    final run = _Run()
      ..choice = (url: 'https://example.com/a.jpg')
      ..loaded = image;
    await run.go(tester, _recap());
    expect(run.card?.photo, same(image));
  });

  testWidgets('backing out of the picker shares nothing', (tester) async {
    final run = _Run()..choice = null;
    await run.go(tester, _recap());
    expect(run.card, isNull);
    expect(run.sharedText, isNull);
  });

  testWidgets('no chat photos skips the picker', (tester) async {
    final run = _Run();
    await run.go(tester, _recap(photos: false));
    expect(run.picks, 0);
    expect(run.sharedText, isNotNull);
  });

  testWidgets('an estimated distance is not shared as ridden', (tester) async {
    final run = _Run();
    await run.go(tester, _recap(estimate: true));
    expect(
        run.sharedText,
        'We rode Chennai to Wayanad on Flettra: a 320 km route over 3 days.\n'
        'https://flettra.com');
    expect(run.sharedText, isNot(contains('320 km in')));
    expect(run.sharedText, isNot(contains('₹')));
    expect(run.sharedText, isNot(contains('Vikram')));
  });
}
