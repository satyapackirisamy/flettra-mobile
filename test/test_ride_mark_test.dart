import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/widgets/ride_row.dart';
import 'package:flettra_mobile/src/widgets/test_ride_mark.dart';
import 'package:flettra_mobile/src/widgets/you_page_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The small "TEST" word beside the name of a ride Flettra marked as a test
/// ride from the admin portal.
void main() {
  final ride = <String, dynamic>{
    'id': 'r1',
    'name': 'Coast road loop',
    'origin': 'Chennai',
    'destination': 'Pondicherry',
    'status': 'scheduled',
    'departureDate': DateTime.now().add(const Duration(days: 2)).toIso8601String(),
    'host': {'id': 'h1', 'name': 'Vikram S'},
  };

  Future<void> show(WidgetTester tester, Widget child,
          {bool dark = false, double width = 390}) =>
      tester.pumpWidget(MaterialApp(
        theme: dark ? AppTheme.dark : AppTheme.light,
        home: Scaffold(
          body: Center(child: SizedBox(width: width, child: child)),
        ),
      ));

  Color markColor(WidgetTester tester) =>
      tester.widget<Text>(find.text('TEST')).style!.color!;

  test('only a ride the server marks is a test ride', () {
    expect(rideIsTest({'isTest': true}), isTrue);
    expect(rideIsTest({'isTest': false}), isFalse);
    expect(rideIsTest({}), isFalse);
    expect(rideIsTest({'isTest': 'true'}), isFalse);
    expect(rideIsTest(null), isFalse);
    expect(rideIsTest('nope'), isFalse);
  });

  testWidgets('a ride that is not a test ride gets the name alone', (tester) async {
    await show(tester, WithTestMark(ride: ride, child: const Text('Coast road loop')));
    expect(find.text('Coast road loop'), findsOneWidget);
    expect(find.text('TEST'), findsNothing);
    expect(find.byType(Row), findsNothing);
  });

  testWidgets('the ride row shows the mark only on a test ride', (tester) async {
    await show(tester, RideRow(ride: ride, onTap: () {}));
    expect(find.text('TEST'), findsNothing);

    await show(tester, RideRow(ride: {...ride, 'isTest': true}, onTap: () {}));
    expect(tester.takeException(), isNull);
    expect(find.text('TEST'), findsOneWidget);
    expect(find.text('Coast road loop'), findsOneWidget);
    // The mark sits after the name, on the same line.
    final name = tester.getRect(find.text('Coast road loop'));
    final mark = tester.getRect(find.text('TEST'));
    expect(mark.left, greaterThan(name.right));
    expect(mark.center.dy, closeTo(name.center.dy, 6));
  });

  testWidgets('a screen reader hears that the ride is a test ride', (tester) async {
    final handle = tester.ensureSemantics();
    await show(tester, RideRow(ride: {...ride, 'isTest': true}, onTap: () {}));
    expect(find.bySemanticsLabel(RegExp('Coast road loop, Test ride')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a long name gives way and the mark stays whole', (tester) async {
    final long = {
      ...ride,
      'isTest': true,
      'name': 'The very long monsoon ride along the whole east coast road and back',
    };
    await show(tester, RideRow(ride: long, onTap: () {}), width: 300);
    expect(tester.takeException(), isNull);
    final mark = tester.getRect(find.text('TEST'));
    final row = tester.getRect(find.byType(RideRow));
    expect(mark.right, lessThanOrEqualTo(row.right));
    expect(mark.width, greaterThan(20));
  });

  testWidgets('the You page row shows the mark too', (tester) async {
    await show(tester, YouRideRow(ride: {...ride, 'isTest': true}));
    expect(tester.takeException(), isNull);
    expect(find.text('TEST'), findsOneWidget);
    await show(tester, YouRideRow(ride: ride));
    expect(find.text('TEST'), findsNothing);
  });

  testWidgets('the mark takes the theme colour, and the night colour on dark cards',
      (tester) async {
    await show(tester, const TestRideMark());
    expect(markColor(tester), FlettraColors.light.testMark);

    await show(tester, const TestRideMark(), dark: true);
    // The app fades from one theme to the other.
    await tester.pumpAndSettle();
    expect(markColor(tester), FlettraColors.dark.testMark);

    await show(tester, const TestRideMark(onDark: true));
    await tester.pumpAndSettle();
    expect(markColor(tester), FlettraColors.dark.testMark);
  });

  test('the mark is readable as small text on each theme surface', () {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
      return (hi + 0.05) / (lo + 0.05);
    }

    const light = FlettraColors.light, dark = FlettraColors.dark;
    expect(contrast(light.testMark, light.surfaceRaised), greaterThanOrEqualTo(4.5));
    expect(contrast(light.testMark, light.surfaceSunken), greaterThanOrEqualTo(4.5));
    expect(contrast(dark.testMark, dark.surfaceRaised), greaterThanOrEqualTo(4.5));
    expect(contrast(dark.testMark, dark.strong), greaterThanOrEqualTo(4.5));
    // The best-match card is dark in Daylight as well.
    expect(contrast(dark.testMark, light.strong), greaterThanOrEqualTo(4.5));
  });
}
