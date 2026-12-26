import 'package:flettra_mobile/src/screens/onboarding_screen.dart';
import 'package:flettra_mobile/src/screens/welcome_tour.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The tour every new account lands on right after signing up.
///
/// Build 16 shipped its predecessor with each slide reading a `color` entry
/// the slide data no longer had; the null cast threw while building, and a
/// release build paints a thrown build as a flat grey box. So a brand-new
/// rider saw four grey pages and a button. Every page is drawn here, in both
/// themes, for that reason.
void main() {
  Future<int Function()> open(
    WidgetTester tester, {
    ThemeData? theme,
    Future<void> Function()? onFinish,
  }) async {
    var finished = 0;
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      home: WelcomeTour(onFinish: () async {
        finished++;
        await onFinish?.call();
      }),
    ));
    await tester.pump();
    return () => finished;
  }

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
  }

  const pages = [
    ('Your next ride', 'starts here.', 'Chennai to Munnar'),
    ('Meet your', 'riding crew.', 'Chennai Riders'),
    ('Every ride', 'leaves a mark.', 'First ride stamp'),
    ('Who had', 'your back?', 'Rate your host'),
  ];

  for (final theme in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
    testWidgets('the new-account tour draws its four pages (${theme.key})',
        (tester) async {
      await open(tester, theme: theme.value);

      for (var i = 0; i < pages.length; i++) {
        final (one, two, card) = pages[i];
        expect(tester.takeException(), isNull);
        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.text(one), findsOneWidget);
        expect(find.text(two), findsOneWidget);
        expect(find.text(card), findsOneWidget);
        expect(find.text('FLETTRA'), findsOneWidget);
        if (i < pages.length - 1) {
          expect(find.text('Skip'), findsOneWidget);
          await next(tester);
        }
      }
      // The last page: no Skip, and the button names where it goes.
      expect(find.text('Skip'), findsNothing);
      expect(find.text('Next'), findsNothing);
      expect(find.text('Explore rides'), findsOneWidget);
    });
  }

  testWidgets('the first page has no back button; later pages go back',
      (tester) async {
    await open(tester);
    expect(find.byIcon(Icons.chevron_left_rounded), findsNothing);

    await next(tester);
    expect(find.text('Meet your'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Your next ride'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_left_rounded), findsNothing);
  });

  testWidgets('the bookmark, Join and the stars answer a tap', (tester) async {
    final finished = await open(tester);

    expect(find.byIcon(Icons.bookmark_rounded), findsNothing);
    await tester.tap(find.byIcon(Icons.bookmark_border_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.bookmark_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.bookmark_border_rounded), findsOneWidget);

    await next(tester);
    await tester.tap(find.text('+ Join'));
    await tester.pump();
    expect(find.text('Joined'), findsOneWidget);
    expect(find.text('+ Join'), findsNothing);

    await next(tester);
    await next(tester);
    expect(find.byIcon(Icons.star_border_rounded), findsNWidgets(5));
    await tester.tap(find.byIcon(Icons.star_border_rounded).at(3));
    await tester.pump();
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(4));
    expect(find.byIcon(Icons.star_border_rounded), findsOneWidget);

    // Trying the samples finishes nothing.
    expect(finished(), 0);
    await tester.pumpAndSettle();
  });

  testWidgets('Skip finishes the tour', (tester) async {
    final finished = await open(tester);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(finished(), 1);
  });

  testWidgets('"Explore rides" finishes the tour', (tester) async {
    final finished = await open(tester);
    for (var i = 0; i < 3; i++) {
      await next(tester);
    }
    expect(finished(), 0);
    await tester.tap(find.text('Explore rides'));
    await tester.pumpAndSettle();
    expect(finished(), 1);
  });

  testWidgets('when finishing fails the tour stays, says so, and can retry',
      (tester) async {
    var fail = true;
    final finished = await open(tester, onFinish: () async {
      if (fail) throw Exception('offline');
    });

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text(WelcomeTour.failedMessage), findsOneWidget);
    expect(find.text('Your next ride'), findsOneWidget);
    // The raw error never reaches the rider.
    expect(find.textContaining('offline'), findsNothing);

    fail = false;
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(finished(), 2);
  });

  testWidgets('a small phone with larger text fits every page', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.3)),
        child: child!,
      ),
      home: WelcomeTour(onFinish: () async {}),
    ));
    await tester.pump();

    for (var i = 0; i < pages.length; i++) {
      expect(tester.takeException(), isNull, reason: 'page ${i + 1}');
      expect(find.text(pages[i].$1), findsOneWidget);
      if (i < pages.length - 1) await next(tester);
    }
    expect(find.text('Explore rides'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new account opens on this tour', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const OnboardingScreen(isPostAuth: true),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(WelcomeTour), findsOneWidget);
    expect(find.text('Your next ride'), findsOneWidget);
  });
}
