import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flettra_mobile/src/services/my_gender.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/rider_gender.dart';
import 'package:flettra_mobile/src/widgets/gender_ask_card.dart';
import 'package:flettra_mobile/src/widgets/gender_question_sheet.dart';

/// The one question behind women-only and men-only rides, and the card on a
/// rides list that asks it.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(forgetMyGender);

  /// The options whose tick shows.
  List<String> ticked(WidgetTester tester) => [
        for (final g in RiderGender.values)
          if (tester
                  .widget<AnimatedOpacity>(find
                      .ancestor(
                          of: find.descendant(
                              of: find.byKey(Key('gender-option-${g.apiValue}')),
                              matching: find.byIcon(Icons.check_rounded)),
                          matching: find.byType(AnimatedOpacity))
                      .first)
                  .opacity ==
              1)
            g.apiValue,
      ];

  group('the question sheet', () {
    /// Opens the sheet from a button; [result] gets what it returned.
    Future<void> open(
      WidgetTester tester, {
      required Future<RiderGender> Function(RiderGender) save,
      void Function(RiderGender?)? result,
      RiderGender? current,
      ThemeData? theme,
      double textScale = 1,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: theme ?? AppTheme.light,
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: app!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final answer = await showGenderQuestionSheet(context,
                    current: current, save: save);
                result?.call(answer);
              },
              child: const Text('ask'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('ask'));
      await tester.pumpAndSettle();
    }

    for (final entry
        in {'Daylight': AppTheme.light, 'Nightshift': AppTheme.dark}.entries) {
      testWidgets('says what it is for, in the words agreed (${entry.key})',
          (tester) async {
        await open(tester, save: (g) async => g, theme: entry.value);
        expect(tester.takeException(), isNull);
        expect(find.text('One question first'), findsOneWidget);
        expect(
            find.text(
                'Some rides are for women only or men only. Tell us which fits you so we can show the right rides.'),
            findsOneWidget);
        expect(find.text('Woman'), findsOneWidget);
        expect(find.text('Man'), findsOneWidget);
        expect(find.text("I'd rather not say"), findsOneWidget);
        expect(
            find.text('Never shown on your profile. Used only for these rides.'),
            findsOneWidget);
        expect(find.text('Save'), findsOneWidget);
        expect(ticked(tester), isEmpty);
      });

      testWidgets('opens on the answer already given (${entry.key})',
          (tester) async {
        await open(tester,
            save: (g) async => g,
            theme: entry.value,
            current: RiderGender.undisclosed);
        expect(ticked(tester), ['undisclosed']);
      });
    }

    testWidgets('Save does nothing until one is chosen', (tester) async {
      final saved = <RiderGender>[];
      RiderGender? result;
      var closed = false;
      await open(tester, save: (g) async {
        saved.add(g);
        return g;
      }, result: (r) {
        result = r;
        closed = true;
      });
      await tester.tap(find.byKey(const Key('gender-save')));
      await tester.pumpAndSettle();
      expect(saved, isEmpty);
      expect(closed, isFalse);

      await tester.tap(find.text('Man'));
      await tester.pump();
      await tester.tap(find.text('Woman'));
      await tester.pump();
      // One choice at a time.
      expect(ticked(tester), ['female']);
      await tester.tap(find.byKey(const Key('gender-save')));
      await tester.pumpAndSettle();
      expect(saved, [RiderGender.female]);
      expect(result, RiderGender.female);
    });

    testWidgets('a save that fails says so in the sheet and can be tried again',
        (tester) async {
      var fail = true;
      RiderGender? result;
      await open(tester, save: (g) async {
        if (fail) throw Exception('offline');
        return g;
      }, result: (r) => result = r);
      await tester.tap(find.text('Man'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('gender-save')));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't save that. Try again."), findsOneWidget);
      expect(find.text('One question first'), findsOneWidget);

      fail = false;
      await tester.tap(find.byKey(const Key('gender-save')));
      await tester.pumpAndSettle();
      expect(result, RiderGender.male);
    });

    testWidgets('a second tap on Save while saving sends nothing more',
        (tester) async {
      final gate = Completer<RiderGender>();
      var calls = 0;
      await open(tester, save: (g) {
        calls++;
        return gate.future;
      });
      await tester.tap(find.text('Woman'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('gender-save')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('gender-save')));
      await tester.pump();
      expect(calls, 1);
      gate.complete(RiderGender.female);
      await tester.pumpAndSettle();
    });

    testWidgets('closing it without an answer returns nothing', (tester) async {
      RiderGender? result = RiderGender.male;
      await open(tester, save: (g) async => g, result: (r) => result = r);
      await tester.tapAt(const Offset(195, 40));
      await tester.pumpAndSettle();
      expect(result, isNull);
    });

    testWidgets('fits a small phone at a large text size', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      await open(tester, save: (g) async => g, textScale: 1.3);
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('the card on a rides list', () {
    Future<void> show(WidgetTester tester, {VoidCallback? onAnswered}) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ListView(children: [
            GenderAskCard(key: UniqueKey(), onAnswered: onAnswered),
            const Text('rides'),
          ]),
        ),
      ));
      await tester.pumpAndSettle();
    }

    final card = find.byKey(const Key('gender-ask-card'));

    testWidgets('shows only for a rider who was never asked', (tester) async {
      // Profile not read yet, or a server that does not send the field.
      await show(tester);
      expect(card, findsNothing);

      noteMyProfile({'gender': null});
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
      expect(find.text('Some rides are women-only or men-only.'),
          findsOneWidget);
      expect(find.text('Tell us which fits you'), findsOneWidget);

      for (final answer in ['female', 'male', 'undisclosed']) {
        noteMyProfile({'gender': answer});
        await tester.pumpAndSettle();
        expect(card, findsNothing, reason: answer);
      }
    });

    testWidgets('closing it hides it for good on this phone', (tester) async {
      noteMyProfile({'gender': null});
      await show(tester);
      expect(card, findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      expect(await genderAskDismissed(), isTrue);

      // A fresh list, the same phone.
      await show(tester);
      expect(card, findsNothing);
    });

    testWidgets('its button opens the question', (tester) async {
      noteMyProfile({'gender': null});
      await show(tester);
      await tester.tap(find.text('Tell us which fits you'));
      await tester.pumpAndSettle();
      expect(find.text('One question first'), findsOneWidget);
    });

    testWidgets('once answered it is gone', (tester) async {
      noteMyProfile({'gender': null});
      await show(tester);
      expect(card, findsOneWidget);
      // What a saved answer does.
      myGender.value = const MyGender(RiderGender.male);
      await tester.pumpAndSettle();
      expect(card, findsNothing);
    });
  });

  group('may this host post it', () {
    Future<({bool allowed, String? message})> ask(
        WidgetTester tester, RiderGender only) async {
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Builder(builder: (context) {
          ctx = context;
          return const Scaffold();
        }),
      ));
      return askHostMayPick(ctx, only);
    }

    testWidgets('yes when it fits, no with the reason when it does not',
        (tester) async {
      noteMyProfile({'gender': 'female'});
      expect(await ask(tester, RiderGender.female),
          (allowed: true, message: null));
      expect(await ask(tester, RiderGender.male),
          (allowed: false, message: 'Only a man can host a men-only ride.'));

      noteMyProfile({'gender': 'undisclosed'});
      expect(await ask(tester, RiderGender.female), (
        allowed: false,
        message: 'Only a woman can host a women-only ride.'
      ));
    });
  });
}
