import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/ride_search_screen.dart';
import 'package:flettra_mobile/src/services/rides_changed.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/ride_row.dart';

String _inDays(int days) =>
    DateTime.now().add(Duration(days: days)).toIso8601String().substring(0, 10);

Map<String, dynamic> _ride(String id, String origin, String destination,
        {String? name, int leavesIn = 3}) =>
    {
      'id': id,
      'name': name,
      'origin': origin,
      'destination': destination,
      'departureDate': _inDays(leavesIn),
      'duration': 2,
      'seatsAvailable': 3,
      'pricePerSeat': '4200.00',
      'transportMode': 'bike',
      'status': 'scheduled',
      'coverImage': '',
      'driverId': 'h',
      'driver': {'id': 'h', 'name': 'Aravind Kumar'},
      'passengers': const [],
    };

final _rides = [
  _ride('to-goa', 'Mumbai', 'Goa', name: 'Konkan coast loop', leavesIn: 9),
  _ride('from-goa', 'Goa', 'Gokarna', leavesIn: 2),
  _ride('to-goa-2', 'Pune', 'Goa', leavesIn: 12),
  _ride('other', 'Chennai', 'Pondicherry'),
];

const _places = [
  {'id': 'd1', 'name': 'Goa', 'tag': 'Coastal Paradise', 'image': ''},
  {'id': 'd2', 'name': 'Coorg', 'tag': 'Karnataka', 'image': ''},
];

Future<void> _loadDmSans() async {
  final loader = FontLoader('DMSans');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/DMSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

Future<void> _pump(WidgetTester tester, ThemeData theme) async {
  tester.view.physicalSize = const Size(390, 844) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: theme,
    home: RideSearchScreen(
      rides: _rides,
      places: _places,
      distances: const {'from-goa': 12.4, 'to-goa': 588},
    ),
  ));
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  setUpAll(_loadDmSans);

  testWidgets('before a search it offers the places rides are going to',
      (tester) async {
    await _pump(tester, AppTheme.light);

    expect(find.text('Where riders are going'), findsOneWidget);
    expect(find.text('Leaving from'), findsOneWidget);
    // Goa has two rides going to it, so it leads.
    expect(find.text('Goa'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  for (final entry in {'Daylight': AppTheme.light, 'Nightshift': AppTheme.dark}.entries) {
    testWidgets('a search groups what it found in ${entry.key}', (tester) async {
      await _pump(tester, entry.value);
      await _type(tester, 'goa');

      // The ride leaving soonest from Goa is the best match.
      expect(find.text('Best match · Leaving from'), findsOneWidget);
      expect(find.text('12 km away'), findsOneWidget);
      // The two rides going there are grouped under their own heading.
      expect(find.text('Going to Goa'), findsOneWidget);
      expect(find.byType(RideRow), findsNWidgets(2));
      // And the place itself.
      await tester.scrollUntilVisible(find.text('Coastal Paradise'), 200,
          scrollable: find.byType(Scrollable).last);
      expect(find.text('Coastal Paradise'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a tab narrows the results to one meaning', (tester) async {
    await _pump(tester, AppTheme.light);
    await _type(tester, 'goa');

    await tester.tap(find.text('Going to'));
    await _type(tester, 'goa');

    expect(find.text('Best match · Leaving from'), findsNothing);
    expect(find.byType(RideRow), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a ride deleted while the search is open leaves the results',
      (tester) async {
    await _pump(tester, AppTheme.light);
    await _type(tester, 'pondicherry');
    expect(find.textContaining('Pondicherry'), findsWidgets);

    // Its own page deleted it, or the server said it is gone.
    notifyRideGone('other');
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Nothing for “pondicherry”'), findsOneWidget);
    expect(rideIsGone('other'), isTrue);
    // The rides that are still there are untouched.
    await _type(tester, 'gokarna');
    expect(find.textContaining('Gokarna'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a search that finds nothing says so', (tester) async {
    await _pump(tester, AppTheme.light);
    await _type(tester, 'zanzibar');

    expect(find.text('Nothing for “zanzibar”'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
