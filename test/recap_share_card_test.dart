import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/services/api_recap.dart';
import 'package:flettra_mobile/src/widgets/recap/recap_photo_picker.dart';
import 'package:flettra_mobile/src/widgets/recap/recap_share_card.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';

RideRecap _recap({Object? polyline = '_p~iF~ps|U_ulLnnqC_mqNvxq`@'}) =>
    RideRecap.fromJson({
      'rideId': 'r1',
      'origin': 'Chennai',
      'destination': 'Wayanad',
      'routeVia': 'Mysore',
      'routePolyline': polyline,
      'startDate': '2026-12-12',
      'endDate': '2026-12-14',
      'days': 3,
      'distanceKm': 612,
      'riders': [
        {'id': 'u1', 'firstName': 'Vikram', 'lastName': 'Rao', 'isHost': true},
        {'id': 'u2', 'firstName': 'Priya', 'lastName': 'Sharma'},
      ],
      'photos': [
        {'url': 'https://example.com/a.jpg', 'senderId': 'u1'},
      ],
      'photoCount': 1,
      'spend': {'total': 18450, 'myShare': 3690},
    });

List<String> _texts(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
    .toList();

void main() {
  testWidgets('the card carries the ride, never money or names',
      (tester) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Center(child: RecapShareCard(recap: _recap())));
    final texts = _texts(tester).join('\n');

    expect(texts, contains('Chennai to Wayanad'));
    expect(texts, contains('Via Mysore · 12 to 14 Dec 2026'));
    expect(texts, contains('612 km'));
    expect(texts, contains('3 days'));
    expect(texts, contains('Ride complete'));
    expect(texts, contains('flettra'));
    expect(texts, contains('flettra.com'));

    expect(texts, isNot(contains('₹')));
    expect(texts, isNot(contains('18,450')));
    for (final name in ['Vikram', 'Rao', 'Priya', 'Sharma']) {
      expect(texts, isNot(contains(name)));
    }
    expect(tester.getSize(find.byType(RecapShareCard)), RecapShareCard.size);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the card lays out with a photo and with no route',
      (tester) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final photo = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 4, 4),
          Paint()..color = const Color(0xFF808080));
      return recorder.endRecording().toImage(4, 4);
    });
    await tester.pumpWidget(Center(
        child: RecapShareCard(recap: _recap(polyline: null), photo: photo)));
    expect(find.byType(RawImage), findsOneWidget);
    expect(_texts(tester), contains('Chennai'));
    expect(tester.takeException(), isNull);
    photo!.dispose();
  });

  testWidgets('renders off screen to a PNG at three times the size',
      (tester) async {
    final view = tester.view;
    final png = await tester.runAsync(
        () => renderCardToPng(RecapShareCard(recap: _recap()), view: view));
    expect(png, isNotNull);
    // PNG signature, then the IHDR width and height.
    expect(png!.sublist(0, 4), Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]));
    final header = ByteData.sublistView(png, 16, 24);
    expect(header.getUint32(0), 360 * 3);
    expect(header.getUint32(4), 640 * 3);
  });

  testWidgets('the photo picker starts on "No photo" and returns the pick',
      (tester) async {
    final semantics = tester.ensureSemantics();
    RecapPhotoChoice? choice;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              choice = await pickRecapPhoto(context, const []),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Pick a photo for the card'), findsOneWidget);
    final none = tester.getSemantics(find.bySemanticsLabel('No photo'));
    expect(none.flagsCollection.isSelected, ui.Tristate.isTrue);

    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(choice, isNotNull);
    expect(choice!.url, isNull);
    semantics.dispose();
  });
}
