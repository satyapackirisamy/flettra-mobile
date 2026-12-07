import 'package:flettra_mobile/src/screens/onboarding_screen.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Every new account lands here right after signing up. Build 16 shipped it
  // with each slide reading a `color` entry the slide data no longer had; the
  // null cast threw while building, and a release build paints a thrown build
  // as a flat grey box. So a brand-new user saw four grey pages and a button.
  for (final theme in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
    testWidgets('the new-account tutorial draws its slides (${theme.key})',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: theme.value,
        home: const OnboardingScreen(isPostAuth: true),
      ));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(find.text('Create & Join Rides'), findsOneWidget);
      expect(find.byIcon(Icons.directions_car_rounded), findsOneWidget);

      // And the rest of the pages, not just the first.
      for (final title in [
        'Join Travel Circles',
        'Track Your Impact',
        'Rate & Review',
      ]) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('Get Started'), findsOneWidget);
    });
  }
}
