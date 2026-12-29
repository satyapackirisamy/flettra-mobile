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
    testWidgets('has six pages: an opening and one for each new thing',
        (tester) async {
      await _open(tester);
      expect(FeaturesTour.pageCount, 6);
      expect(find.text('Six new things'), findsOneWidget);
      expect(find.text('to ride with.'), findsOneWidget);
      expect(find.text('Clubs'), findsOneWidget);
      expect(find.text('Offline rides'), findsOneWidget);
      expect(find.text('Messages and groups'), findsOneWidget);
      expect(find.text('Polls in chat'), findsOneWidget);
      expect(find.text('Change password'), findsOneWidget);
      expect(find.text('Update reminders'), findsOneWidget);

      await _next(tester);
      expect(find.text('Circles are now'), findsOneWidget);
      expect(find.text('Clubs.'), findsOneWidget);
      expect(find.text('Nilgiri Riders'), findsOneWidget);

      await _next(tester);
      expect(find.text('No signal?'), findsOneWidget);
      expect(find.text('Your ride still opens.'), findsOneWidget);
      expect(find.text('Saved for offline'), findsOneWidget);

      await _next(tester);
      expect(find.text('All your chats,'), findsOneWidget);
      expect(find.text('one tap away.'), findsOneWidget);

      await _next(tester);
      expect(find.text('Ask the group,'), findsOneWidget);
      expect(find.text('Anybody up for the Yelagiri ride?'), findsOneWidget);

      await _next(tester);
      expect(find.text('Your password,'), findsOneWidget);
      expect(find.text('in your hands.'), findsOneWidget);
      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Got it'), findsOneWidget);
      expect(find.text('Next'), findsNothing);
    });

    testWidgets('names nothing from the tour before it', (tester) async {
      await _open(tester);
      for (var i = 0; i < FeaturesTour.pageCount; i++) {
        for (final old in ['Car trips', 'Quick signals', 'Packing list']) {
          expect(find.text(old), findsNothing, reason: 'page ${i + 1}');
        }
        if (i < FeaturesTour.pageCount - 1) await _next(tester);
      }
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
          tester.widget<Text>(find.text('Six new things')).style!.color;
      expect(lightWords, FlettraColors.light.ink);

      await _open(tester, mode: ThemeMode.dark);
      expect(_ground(tester), FlettraColors.dark.surfaceSunken);
      final darkWords =
          tester.widget<Text>(find.text('Six new things')).style!.color;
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
        final marked = find.text('to ride with.');
        expect(tester.widget<Text>(marked).style!.color, c.onHighlight);
        final stroke = tester.widget<DecoratedBox>(find
            .ancestor(of: marked, matching: find.byType(DecoratedBox))
            .first);
        expect((stroke.decoration as BoxDecoration).color, c.highlight);
      });
    }

    testWidgets('the club sample opens on Posts and answers its tabs',
        (tester) async {
      await _open(tester);
      await _goTo(tester, 'Circles are now');
      expect(find.text('Kotagiri this Sunday?'), findsOneWidget);
      expect(find.text('Meera · Admin, pinned'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tour-tab-Rides')));
      await tester.pumpAndSettle();
      expect(find.text('Kotagiri loop'), findsOneWidget);
      expect(find.text('Kotagiri this Sunday?'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('tour-tab-Chat')));
      await tester.pumpAndSettle();
      expect(find.text('Parking is behind the bakery'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tour-tab-Members')));
      await tester.pumpAndSettle();
      expect(find.text('Arjun · Owner'), findsOneWidget);
    });

    testWidgets('liking the sample post counts it, and keeps it on a swipe',
        (tester) async {
      await _open(tester);
      await _goTo(tester, 'Circles are now');
      expect(find.text('6'), findsOneWidget);
      await tester.tap(find.text('Kotagiri this Sunday?'));
      await tester.pumpAndSettle();
      expect(find.text('7'), findsOneWidget);
      expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);

      // It keeps its answer when the rider swipes away and back.
      await _next(tester);
      await tester.drag(find.byType(PageView), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(find.text('7'), findsOneWidget);
    });

    testWidgets('with signal back, the waiting message is sent',
        (tester) async {
      await _open(tester);
      await _goTo(tester, 'No signal?');
      expect(find.text('Waiting to send'), findsOneWidget);
      expect(find.text('Sent'), findsNothing);

      await tester.tap(find.text('No signal'));
      await tester.pumpAndSettle();
      expect(find.text('Sent'), findsOneWidget);
      expect(find.text('Waiting to send'), findsNothing);

      await tester.tap(find.text('No signal'));
      await tester.pumpAndSettle();
      expect(find.text('Waiting to send'), findsOneWidget);
    });

    testWidgets('the messages sample opens on Groups and shows both lists',
        (tester) async {
      await _open(tester);
      await _goTo(tester, 'All your chats,');
      expect(find.text('Sunday breakfast gang'), findsOneWidget);
      expect(find.text('Arjun'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('tour-tab-Messages')));
      await tester.pumpAndSettle();
      expect(find.text('Arjun'), findsOneWidget);
      expect(find.text('Sunday breakfast gang'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('tour-tab-Groups')));
      await tester.pumpAndSettle();
      expect(find.text('Sunday breakfast gang'), findsOneWidget);
    });

    testWidgets('a vote in the sample poll is counted, moved and taken back',
        (tester) async {
      await _open(tester);
      await _goTo(tester, 'Ask the group,');
      expect(find.text('3'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);

      await tester.tap(find.text("I'm in"));
      await tester.pumpAndSettle();
      expect(find.text('4'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);

      await tester.tap(find.text('I have other plans'));
      await tester.pumpAndSettle();
      expect(find.text('3'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);

      await tester.tap(find.text('I have other plans'));
      await tester.pumpAndSettle();
      expect(find.text('3'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('the last page says where the password and the update are',
        (tester) async {
      await _open(tester);
      await _goTo(tester, 'Your password,');
      expect(find.text('You, Settings'), findsOneWidget);
      expect(find.text('Change password'), findsOneWidget);
      expect(find.textContaining('"Forgot password?" on the sign-in page'),
          findsOneWidget);
      expect(find.text('On the Rides page'), findsOneWidget);
      expect(find.text('A newer Flettra is in the store'), findsOneWidget);
    });

    testWidgets('a screen reader gets Skip and each feature as its own item',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester);
      expect(find.bySemanticsLabel('Skip'), findsOneWidget);
      expect(find.bySemanticsLabel('Clubs. Posts, rides and chat'),
          findsOneWidget);
      expect(find.bySemanticsLabel('Offline rides. Open with no signal'),
          findsOneWidget);
      expect(
          find.bySemanticsLabel(
              'Update reminders. Know when a new version is out'),
          findsOneWidget);
      expect(find.bySemanticsLabel('Six new things to ride with.'),
          findsOneWidget);
      handle.dispose();
    });

    testWidgets('each sample that answers a tap is its own item, not the page',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester);
      await _goTo(tester, 'Circles are now');
      final like =
          find.bySemanticsLabel('Kabir: Kotagiri this Sunday? 6 likes. Like');
      expect(like, findsOneWidget);
      expect(tester.getSemantics(like).rect.height, lessThan(120));
      for (final tab in ['Posts', 'Rides', 'Chat', 'Members']) {
        expect(find.bySemanticsLabel(tab), findsOneWidget);
      }

      await _goTo(tester, 'No signal?');
      final signal = find.bySemanticsLabel('No signal');
      expect(signal, findsOneWidget);
      expect(tester.getSemantics(signal).rect.height, lessThan(120));
      expect(
          find.bySemanticsLabel(
              'Your message: Fuel at Udumalpet, last pump. Waiting to send'),
          findsOneWidget);

      await _goTo(tester, 'All your chats,');
      expect(find.bySemanticsLabel('Groups, 1 unread'), findsOneWidget);
      expect(find.bySemanticsLabel('Messages, 1 unread'), findsOneWidget);

      await _goTo(tester, 'Ask the group,');
      final vote = find.bySemanticsLabel("I'm in, 3 votes");
      expect(vote, findsOneWidget);
      expect(tester.getSemantics(vote).rect.height, lessThan(120));
      expect(find.bySemanticsLabel('I have other plans, 1 vote'),
          findsOneWidget);
      handle.dispose();
    });

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('every tappable sample is at least 40 high (${mode.name})',
          (tester) async {
        await _open(tester, mode: mode);
        await _goTo(tester, 'Circles are now');
        for (final tab in ['Posts', 'Rides', 'Chat', 'Members']) {
          expect(
              tester.getSize(find.byKey(ValueKey('tour-tab-$tab'))).height,
              greaterThanOrEqualTo(40));
        }
        expect(tester.takeException(), isNull);
      });
    }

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
      await _goTo(tester, 'Your password,');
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
