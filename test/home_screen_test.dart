import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/ride_list_screen.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';

/// Renders the Home screen from fixed rides and checks the cases that are easy
/// to get wrong and were asked about when the design was reviewed: very long
/// place names, a ride with fourteen people on it, a ride with no seats left,
/// and the difference between a rider's budget and an agency's price.
///
/// The real DM Sans files are loaded so widths are the widths a phone would
/// measure — the default test font is a row of squares, far wider than text.

String _inDays(int days) =>
    DateTime.now().add(Duration(days: days)).toIso8601String().substring(0, 10);

Map<String, dynamic> _person(String id, String name, {String? role}) => {
      'id': id,
      'name': name,
      'profilePicture': null,
      if (role != null) 'role': role,
    };

final _me = _person('me', 'Satya Prakash');

List<Map<String, dynamic>> _rides() => [
      {
        'id': 'r1',
        'name': 'Kanniyakumari to Uttarakhand',
        'origin': 'Kanniyakumari',
        'destination': 'Uttarakhand',
        'departureDate': _inDays(3),
        'seatsAvailable': 2,
        'pricePerSeat': '38000.00',
        'transportMode': 'bike',
        'status': 'scheduled',
        'coverImage': '',
        'driverId': 'h1',
        'driver': _person('h1', 'Aravind Kumar'),
        'passengers': [
          for (var i = 0; i < 13; i++) _person('p$i', 'Rider Number$i'),
        ],
      },
      {
        'id': 'r2',
        'name': 'Thiruvananthapuram to Lahaul and Spiti winter expedition',
        'origin': 'Thiruvananthapuram',
        'destination': 'Lahaul and Spiti',
        'departureDate': _inDays(9),
        'seatsAvailable': 0,
        'pricePerSeat': '124000.00',
        'transportMode': 'car',
        'status': 'scheduled',
        'coverImage': '',
        'driverId': 'h2',
        'driver': _person('h2', 'Trailhead Co', role: 'vendor'),
        'passengers': [_person('p20', 'Meera Nair')],
      },
      {
        'id': 'r3',
        'name': 'Konkan coast loop',
        'origin': 'Mumbai',
        'destination': 'Goa',
        'departureDate': _inDays(13),
        'seatsAvailable': 4,
        'pricePerSeat': '6200.00',
        'transportMode': 'car',
        'status': 'scheduled',
        'coverImage': '',
        'driverId': 'h3',
        'driver': _person('h3', 'Meera Nair'),
        'passengers': [_me, _person('p30', 'Kabir Khan')],
      },
    ];

Future<void> _loadDmSans() async {
  final loader = FontLoader('DMSans');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/DMSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

Future<void> _pumpHome(WidgetTester tester, ThemeData theme) async {
  tester.view.physicalSize = const Size(390, 844) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(MaterialApp(
    theme: theme,
    home: RideListScreen(previewRides: _rides(), previewUser: _me),
  ));
  await _settle(tester);
}

/// Lets the staggered section entrances finish. Each one starts on a short
/// timer, and a section scrolled into range starts a new one, so this is
/// called again after every scroll.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

bool _isCutOff(WidgetTester tester, Finder finder) {
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  return paragraph.didExceedMaxLines;
}

void main() {
  setUpAll(_loadDmSans);

  for (final entry in {'Daylight': AppTheme.light, 'Nightshift': AppTheme.dark}
      .entries) {
    testWidgets('Home lays out without overflow in ${entry.key}',
        (tester) async {
      await _pumpHome(tester, entry.value);

      expect(tester.takeException(), isNull);
      expect(find.text('Leaving soon'), findsOneWidget);
      expect(find.text('Your next ride'), findsOneWidget);
      expect(find.text('Where to'), findsOneWidget);
    });
  }

  testWidgets('long place names both show in full on the photo card',
      (tester) async {
    await _pumpHome(tester, AppTheme.light);

    final hero = find.byType(PageView);
    final origin =
        find.descendant(of: hero, matching: find.text('Kanniyakumari'));
    final dest = find.descendant(of: hero, matching: find.text('Uttarakhand'));
    expect(origin, findsOneWidget);
    expect(dest, findsOneWidget);
    expect(_isCutOff(tester, origin), isFalse,
        reason: 'Kanniyakumari was shortened on the route line');
    expect(_isCutOff(tester, dest), isFalse,
        reason: 'Uttarakhand was shortened on the route line');

    // The title is the same phrase and must not lose its end either.
    final title = find.descendant(
        of: hero, matching: find.text('Kanniyakumari to Uttarakhand'));
    expect(_isCutOff(tester, title), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fourteen riders show as three faces, +11 and the full count',
      (tester) async {
    await _pumpHome(tester, AppTheme.light);

    final hero = find.byType(PageView);
    expect(find.descendant(of: hero, matching: find.text('14 riding')),
        findsOneWidget);
    expect(find.descendant(of: hero, matching: find.text('+11')),
        findsOneWidget);
  });

  testWidgets('a rider posts a budget, an agency sells a seat', (tester) async {
    await _pumpHome(tester, AppTheme.light);

    // Nearby lists the same three rides: two posted by riders, one by a vendor.
    await tester.scrollUntilVisible(find.text('Nearby'), 200,
        scrollable: find.byType(Scrollable).first);
    await _settle(tester);

    expect(find.text('est. budget'), findsNWidgets(2));
    expect(find.text('per seat'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the ticket counts down to the ride you have joined',
      (tester) async {
    await _pumpHome(tester, AppTheme.light);

    await tester.scrollUntilVisible(find.text('Your next ride'), 200,
        scrollable: find.byType(Scrollable).first);
    await _settle(tester);

    expect(find.text('LEAVES IN 13 DAYS'), findsOneWidget);
    expect(find.text('You + 2 riding'), findsOneWidget);
  });
}
