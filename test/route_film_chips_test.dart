import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/route_film_screen.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';

/// The app's own font, so labels are as wide here as on a phone. In a file
/// of its own: a font once loaded stays for every later test in the file.
Future<void> _loadDmSans() async {
  final loader = FontLoader('DMSans');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/DMSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

void main() {
  testWidgets('the format and length chips sit side by side, sized to fit',
      (tester) async {
    await tester.runAsync(_loadDmSans);
    // An iPhone 17 Pro Max, its notch and home bar included.
    const screen = Size(440, 956);
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 62, bottom: 34);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light, home: const RouteFilmScreen.sample()));
    await tester.pump(const Duration(milliseconds: 400));

    final rects = [
      for (final label in ['Story 9:16', 'Post 1:1', '15 sec'])
        tester.getRect(find.ancestor(
            of: find.text(label), matching: find.byType(AnimatedContainer))),
    ];
    for (final rect in rects) {
      expect(rect.width, lessThan(screen.width / 2));
      expect(rect.top, rects.first.top, reason: 'one row');
    }
    expect(rects[1].left, greaterThan(rects[0].right));
    expect(rects[2].left, greaterThan(rects[1].right));

    // All of it shows above the button at the foot, with no scrolling.
    final button = tester.getRect(find.ancestor(
        of: find.text('Share film'),
        matching: find.byWidgetPredicate((w) => w is FilledButton)));
    expect(rects.first.bottom, lessThan(button.top));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });
}
