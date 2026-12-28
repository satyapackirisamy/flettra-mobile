import 'package:flettra_mobile/src/screens/features_tour.dart';
import 'package:flettra_mobile/src/screens/welcome_tour.dart';
import 'package:flettra_mobile/src/screens/whats_new_screen.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/theme/theme_controller.dart';
import 'package:flettra_mobile/src/widgets/brand_wordmark.dart';
import 'package:flettra_mobile/src/widgets/motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _phone(WidgetTester tester,
    {Size size = const Size(390, 844)}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

/// Opens the tour over a home page, the way the app does.
Future<void> _open(WidgetTester tester,
    {ThemeMode mode = ThemeMode.light,
    Size size = const Size(390, 844),
    double textScale = 1}) async {
  await _phone(tester, size: size);
  await tester.pumpWidget(MaterialApp(
    // A fresh app each time, so a second open in one test starts at home.
    key: UniqueKey(),
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: mode,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => showFeaturesTour(context),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _next(WidgetTester tester) async {
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle();
}

Color _ground(WidgetTester tester) => tester
    .widget<Scaffold>(find.byKey(const ValueKey('features-tour-page')))
    .backgroundColor!;

/// Goes forward to the page whose headline starts with [line].
Future<void> _goTo(WidgetTester tester, String line) async {
  for (var i = 0; i < FeaturesTour.pageCount; i++) {
    if (find.text(line).evaluate().isNotEmpty) return;
    await _next(tester);
  }
  expect(find.text(line), findsOneWidget);
}

void main() {
  group('the features tour', () {
    testWidgets('has five pages: an opening and one for each new thing',
        (tester) async {
      await _open(tester);
      expect(find.text('Four new things'), findsOneWidget);
      expect(find.text('for your next trip.'), findsOneWidget);
      expect(find.text('Car trips'), findsOneWidget);
      expect(find.text('Quick signals'), findsOneWidget);
      expect(find.text('Medical card'), findsOneWidget);
      expect(find.text('Packing list'), findsOneWidget);

      await _next(tester);
      expect(find.text('Going by car?'), findsOneWidget);
      expect(find.text('Plan it here.'), findsOneWidget);
      expect(find.text('Chennai to Munnar'), findsOneWidget);

      await _next(tester);
      expect(find.text('Say it with'), findsOneWidget);
      expect(find.text('Arjun: Fuel stop'), findsOneWidget);

      await _next(tester);
      expect(find.text('Your medical card,'), findsOneWidget);
      expect(find.text('Show to riders on my rides'), findsOneWidget);

      await _next(tester);
      expect(find.text('Who brings the'), findsOneWidget);
      expect(find.text('puncture kit?'), findsOneWidget);
      expect(find.text('Got it'), findsOneWidget);
      expect(find.text('Next'), findsNothing);
    });

    testWidgets('is a page of its own that fills the screen', (tester) async {
      await _open(tester);
      // The screen it opened from is covered, not dimmed.
      expect(find.text('open').hitTestable(), findsNothing);
      expect(tester.getSize(find.byKey(const ValueKey('features-tour-page'))),
          const Size(390, 844));
      expect(ModalRoute.of(tester.element(find.byType(FeaturesTour))),
          isA<TaskPageRoute<void>>());
    });

    testWidgets('on a tablet the pages stay a column, not a stretched phone',
        (tester) async {
      await _open(tester, size: const Size(1024, 1366));
      expect(tester.getSize(find.byType(PageView)).width,
          FeaturesTour.maxWidth);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is light for a rider on Light and dark for one on Dark',
        (tester) async {
      await _open(tester, mode: ThemeMode.light);
      expect(_ground(tester), FlettraColors.light.surfaceSunken);
      final lightWords =
          tester.widget<Text>(find.text('Four new things')).style!.color;
      expect(lightWords, FlettraColors.light.ink);

      await _open(tester, mode: ThemeMode.dark);
      expect(_ground(tester), FlettraColors.dark.surfaceSunken);
      final darkWords =
          tester.widget<Text>(find.text('Four new things')).style!.color;
      expect(darkWords, FlettraColors.dark.ink);
      expect(darkWords, isNot(lightWords));
    });

    testWidgets('System follows the phone', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await _open(tester, mode: ThemeMode.system);
      expect(_ground(tester), FlettraColors.dark.surfaceSunken);
    });

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('the lime line is dark words on lime (${mode.name})',
          (tester) async {
        await _open(tester, mode: mode);
        final c = mode == ThemeMode.dark
            ? FlettraColors.dark
            : FlettraColors.light;
        final marked = find.text('for your next trip.');
        expect(tester.widget<Text>(marked).style!.color, c.onHighlight);
        final stroke = tester.widget<DecoratedBox>(find
            .ancestor(of: marked, matching: find.byType(DecoratedBox))
            .first);
        expect((stroke.decoration as BoxDecoration).color, c.highlight);
      });
    }

    testWidgets('accepting the group fills the sample car trip',
        (tester) async {
      await _open(tester);
      await _goTo(tester, 'Going by car?');
      expect(find.text('9 going'), findsOneWidget);
      expect(find.text('3 open seats'), findsOneWidget);
      expect(find.text('Needs 3 seats'), findsOneWidget);

      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();
      expect(find.text('12 going'), findsOneWidget);
      expect(find.text('Full'), findsOneWidget);
      expect(find.text('Joined'), findsOneWidget);
      expect(find.text('3 open seats'), findsNothing);

      // It keeps its answer when the rider swipes away and back.
      await _next(tester);
      await tester.drag(find.byType(PageView), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(find.text('12 going'), findsOneWidget);
    });

    testWidgets('tapping a signal shows it in the sample banner',
        (tester) async {
      await _open(tester);
      await _goTo(tester, 'Say it with');
      await tester.tap(find.text('Regroup'));
      await tester.pumpAndSettle();
      expect(find.text('Arjun: Regroup'), findsOneWidget);
      expect(find.text('Arjun: Fuel stop'), findsNothing);
    });

    testWidgets('the packing sample answers a claim and a tick',
        (tester) async {
      await _open(tester);
      await _goTo(tester, 'Who brings the');
      expect(find.text('4 of 6'), findsOneWidget);
      expect(find.text('2 of 6'), findsOneWidget);

      await tester.tap(find.text("I'll bring it"));
      await tester.pumpAndSettle();
      expect(find.text('You bring it'), findsOneWidget);

      await tester.tap(find.text('Rain gear'));
      await tester.pumpAndSettle();
      expect(find.text('3 of 6'), findsOneWidget);
    });

    testWidgets('a screen reader gets Skip and each feature as its own item',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester);
      expect(find.bySemanticsLabel('Skip'), findsOneWidget);
      expect(find.bySemanticsLabel('Car trips. Cars, people and open seats'),
          findsOneWidget);
      expect(find.bySemanticsLabel('Quick signals. One tap on the live map'),
          findsOneWidget);
      expect(find.bySemanticsLabel('Four new things for your next trip.'),
          findsOneWidget);
      handle.dispose();
    });

    testWidgets('each sample that answers a tap is its own item, not the page',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester);
      await _goTo(tester, 'Going by car?');
      final accept =
          find.bySemanticsLabel('Priya and 2 more need 3 seats. Accept');
      expect(accept, findsOneWidget);
      expect(tester.getSemantics(accept).rect.height, lessThan(120));

      await _goTo(tester, 'Your medical card,');
      final share = find.bySemanticsLabel('Show to riders on my rides');
      expect(tester.getSemantics(share).rect.height, lessThan(120));

      await _goTo(tester, 'Who brings the');
      final claim = find.bySemanticsLabel("First aid kit. I'll bring it");
      expect(tester.getSemantics(claim).rect.height, lessThan(120));
      handle.dispose();
    });

    testWidgets('Skip leaves from any page', (tester) async {
      await _open(tester);
      await _next(tester);
      await _next(tester);
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(find.byType(FeaturesTour), findsNothing);
    });

    testWidgets('Got it on the last page closes it', (tester) async {
      await _open(tester);
      await _goTo(tester, 'Who brings the');
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.byType(FeaturesTour), findsNothing);
    });

    testWidgets('back closes it', (tester) async {
      await _open(tester);
      await _next(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(FeaturesTour), findsNothing);
    });

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('fits a small phone at large text (${mode.name})',
          (tester) async {
        await _open(tester,
            mode: mode, size: const Size(320, 568), textScale: 1.3);
        for (var i = 0; i < FeaturesTour.pageCount; i++) {
          expect(tester.takeException(), isNull, reason: 'page ${i + 1}');
          if (i < FeaturesTour.pageCount - 1) await _next(tester);
        }
        expect(find.text('Got it'), findsOneWidget);
      });
    }
  });

  group('the Flettra name beside the logo', () {
    void expectLogoLettering(WidgetTester tester) {
      final name = tester.widget<Text>(find.text('FLETTRA').first);
      expect(name.style!.fontStyle, isNot(FontStyle.italic),
          reason: 'the logo is upright');
      expect(name.style!.fontWeight, FontWeight.w800);
      expect(name.style!.letterSpacing,
          closeTo(name.style!.fontSize! * BrandWordmark.spacing, 0.01),
          reason: 'the logo is widely spaced');
      expect(
          find.descendant(
              of: find.byType(BrandWordmark), matching: find.byType(Image)),
          findsWidgets,
          reason: 'the real mark, not a drawn letter');
    }

    testWidgets('is the logo lettering on the features tour', (tester) async {
      await _open(tester);
      expectLogoLettering(tester);
    });

    testWidgets('is the logo lettering on the welcome tour', (tester) async {
      await _phone(tester);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: WelcomeTour(onFinish: () async {}),
      ));
      await tester.pump();
      expectLogoLettering(tester);
    });

    testWidgets('is the logo lettering on the theme guide', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await _phone(tester);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: WhatsNewScreen(controller: ThemeController()),
      ));
      await tester.pump();
      expectLogoLettering(tester);
    });
  });
}
