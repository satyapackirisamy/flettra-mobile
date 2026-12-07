import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/ride_rules.dart';

Future<void> _show(WidgetTester tester, List<String> rules,
    {double width = 390, double scale = 1}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: RideRulesCard(rules: rules),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('rideRules', () {
    test('reads one rule a line and drops the blanks', () {
      expect(
        rideRules('Full riding gear\n\n  No overtaking the lead  \n'),
        ['Full riding gear', 'No overtaking the lead'],
      );
    });

    test("drops the host's own bullets and numbers, keeps the words", () {
      expect(
        rideRules('- Helmets on\n• Fuel up first\n1. Be on time\n2) Carry ID\n-'),
        ['Helmets on', 'Fuel up first', 'Be on time', 'Carry ID'],
      );
      // A number that is part of the rule stays.
      expect(rideRules('80 km/h on the highway'), ['80 km/h on the highway']);
    });

    test('a ride with no rules has none', () {
      expect(rideRules(null), isEmpty);
      expect(rideRules(''), isEmpty);
      expect(rideRules(' \n '), isEmpty);
      expect(rideRules(7), isEmpty);
    });
  });

  group('RideRulesCard', () {
    final seven = [for (var i = 1; i <= 7; i++) 'Rule number $i'];

    testWidgets('shows a short list whole, with nothing to open',
        (tester) async {
      await _show(tester, seven.take(4).toList());

      for (final rule in seven.take(4)) {
        expect(find.text(rule), findsOneWidget);
      }
      expect(find.textContaining('Show all'), findsNothing);
    });

    testWidgets('folds a long list to three, and opens and closes in place',
        (tester) async {
      await _show(tester, seven);

      expect(find.text('Rule number 3'), findsOneWidget);
      expect(find.text('Rule number 4'), findsNothing);

      await tester.tap(find.text('Show all 7'));
      await tester.pumpAndSettle();
      expect(find.text('Rule number 7'), findsOneWidget);

      await tester.tap(find.text('Show fewer'));
      await tester.pumpAndSettle();
      expect(find.text('Rule number 4'), findsNothing);
      expect(find.text('Show all 7'), findsOneWidget);
    });

    testWidgets('the button is a full-size touch target', (tester) async {
      await _show(tester, seven);
      final size = tester.getSize(
          find.ancestor(of: find.text('Show all 7'), matching: find.byType(InkWell)));
      expect(size.height, greaterThanOrEqualTo(48));
    });

    testWidgets('long rules wrap on a small phone with large text',
        (tester) async {
      await _show(
        tester,
        [
          'The Chinnamanur ghat bends are sharp, ride low beam and never overtake on a blind corner',
          ...seven,
        ],
        width: 320,
        scale: 1.6,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
