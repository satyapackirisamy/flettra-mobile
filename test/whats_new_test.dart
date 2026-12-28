import 'package:flettra_mobile/src/screens/features_tour.dart';
import 'package:flettra_mobile/src/screens/profile_screen.dart';
import 'package:flettra_mobile/src/screens/whats_new_screen.dart';
import 'package:flettra_mobile/src/services/whats_new.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/theme/theme_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A phone tall enough that nothing scrolls.
Future<void> _phone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<ThemeController> _pumpGuide(
  WidgetTester tester, {
  ThemeMode start = ThemeMode.light,
  bool pickerOnly = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  await _phone(tester);
  final controller = ThemeController();
  await controller.set(start);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => WhatsNewScreen(
                    pickerOnly: pickerOnly, controller: controller))),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return controller;
}

/// The colours the guide is drawn in right now.
FlettraColors _guideColors(WidgetTester tester) =>
    tester.element(find.byType(PageView).first).c;

void main() {
  group('the guide', () {
    testWidgets('opens on the headline with Try it out and Skip',
        (tester) async {
      await _pumpGuide(tester);

      expect(find.text("WHAT'S NEW"), findsOneWidget);
      expect(find.text('Light or dark?'), findsOneWidget);
      expect(find.text('Your call.'), findsOneWidget);
      expect(find.text('Try it out'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Skip leaves without changing the theme', (tester) async {
      final controller = await _pumpGuide(tester);

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      expect(find.byType(WhatsNewScreen), findsNothing);
      expect(controller.value, ThemeMode.light);
    });

    testWidgets('tapping a theme previews it and saves nothing',
        (tester) async {
      final controller = await _pumpGuide(tester);
      await tester.tap(find.text('Try it out'));
      await tester.pumpAndSettle();

      expect(find.text('Pick your theme'), findsOneWidget);
      expect(find.text(WhatsNewScreen.hintFor(ThemeMode.light)), findsOneWidget);
      expect(_guideColors(tester).surfaceSunken,
          FlettraColors.light.surfaceSunken);

      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();

      expect(find.text(WhatsNewScreen.hintFor(ThemeMode.dark)), findsOneWidget);
      expect(_guideColors(tester).surfaceSunken,
          FlettraColors.dark.surfaceSunken);
      expect(controller.value, ThemeMode.light,
          reason: 'a preview must not change the app');
    });

    testWidgets('Skip after a preview leaves the app as it was',
        (tester) async {
      final controller = await _pumpGuide(tester);
      await tester.tap(find.text('Try it out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      expect(controller.value, ThemeMode.light);
    });

    testWidgets('Apply theme saves the choice and shows where it lives',
        (tester) async {
      final controller = await _pumpGuide(tester);
      await tester.tap(find.text('Try it out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Apply theme'));
      await tester.pumpAndSettle();

      expect(controller.value, ThemeMode.dark);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('appearance_mode'), 'dark');
      expect(find.text('THEME APPLIED'), findsOneWidget);
      expect(find.text('Change it anytime'), findsOneWidget);
      // The picture of Settings says which theme is on.
      expect(find.text('Appearance'), findsOneWidget);
      expect(find.text('Dark'), findsOneWidget);
      expect(find.text('Got it'), findsOneWidget);

      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.byType(WhatsNewScreen), findsNothing);
    });

    testWidgets('System follows the phone', (tester) async {
      await _pumpGuide(tester);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.tap(find.text('Try it out'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('System'));
      await tester.pumpAndSettle();

      expect(find.text(WhatsNewScreen.hintFor(ThemeMode.system)), findsOneWidget);
      expect(_guideColors(tester).surfaceSunken,
          FlettraColors.dark.surfaceSunken);
    });

    testWidgets('back from the picker returns to the opening page',
        (tester) async {
      await _pumpGuide(tester);
      await tester.tap(find.text('Try it out'));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Try it out'), findsOneWidget);
      expect(find.byType(WhatsNewScreen), findsOneWidget);
    });

    testWidgets('fits a small phone at the largest text size', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = ThemeController();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(
              size: Size(320, 568), textScaler: TextScaler.linear(1.3)),
          child: WhatsNewScreen(controller: controller),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Try it out'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Apply theme'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('Settings > Appearance', () {
    testWidgets('is the picker alone: no Skip, no page dots', (tester) async {
      final controller = await _pumpGuide(tester, pickerOnly: true);

      expect(find.text('Pick your theme'), findsOneWidget);
      expect(find.text('Skip'), findsNothing);
      expect(find.bySemanticsLabel(RegExp(r'^Page \d of \d$')), findsNothing);

      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply theme'));
      await tester.pumpAndSettle();

      expect(controller.value, ThemeMode.dark);
      expect(find.byType(WhatsNewScreen), findsNothing);
    });

    testWidgets('the Settings sheet has Appearance and What\'s new rows',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      var appearance = 0;
      var whatsNew = 0;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: YouSettingsSheet(
            onHelp: () {},
            onPlans: () {},
            onAccount: () {},
            onSignOut: () {},
            onAppearance: () => appearance++,
            onWhatsNew: () => whatsNew++,
            plans: false,
            version: Future.value('1.0.19'),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Appearance'));
      await tester.tap(find.text("What's new"));
      expect(appearance, 1);
      expect(whatsNew, 1);
    });
  });

  group('when the guide opens by itself', () {
    test('is due until it has been seen', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await WhatsNew.isDue(), isTrue);

      await WhatsNew.markSeen();
      expect(await WhatsNew.isDue(), isFalse);
    });

    test('a guide seen under an older name is due again', () async {
      SharedPreferences.setMockInitialValues({'whats_new_seen': 'older-guide'});
      expect(await WhatsNew.isDue(), isTrue);
    });

    test('a rider who saw the theme guide gets the features tour', () async {
      SharedPreferences.setMockInitialValues(
          {'whats_new_seen': 'theme-2026-12'});
      expect(await WhatsNew.isDue(), isTrue);
    });

    test('a rider who saw the tour as a popup, before car trips, gets it again',
        () async {
      SharedPreferences.setMockInitialValues(
          {'whats_new_seen': 'ride-tools-2026-12'});
      expect(await WhatsNew.isDue(), isTrue);
    });

    testWidgets('opens once, then never again', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await _phone(tester);
      late BuildContext home;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Builder(builder: (context) {
          home = context;
          return const Scaffold(body: Text('home'));
        }),
      ));

      WhatsNew.showIfDue(home);
      await tester.pumpAndSettle();
      expect(find.byType(FeaturesTour), findsOneWidget);

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      WhatsNew.showIfDue(home);
      await tester.pumpAndSettle();
      expect(find.byType(FeaturesTour), findsNothing);
    });
  });
}
