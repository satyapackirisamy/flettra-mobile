import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/passport_models.dart';
import 'package:flettra_mobile/src/utils/passport_share.dart';
import 'package:flettra_mobile/src/widgets/passport/passport_share_card.dart';
import 'package:flettra_mobile/src/widgets/passport/stamp_badge.dart';
import 'package:flettra_mobile/src/widgets/recap/recap_share_card.dart'
    show renderCardToPng;

import 'passport_fakes.dart';

Passport _passport([Map<String, dynamic>? json]) =>
    Passport.fromJson(json ?? passportJson())!;

/// [count] earned stamps, newest first, with names of every length.
List<StampView> _stamps(int count) => [
      for (var i = 0; i < count; i++)
        StampView(
          key: 'stamp_$i',
          name: i.isEven ? 'Hunder, Nubra Valley $i' : 'Ooty $i',
          kind: const ['pass', 'hill_station', 'coast', 'milestone'][i % 4],
          region: 'Ladakh',
          earned: EarnedStamp(
              key: 'stamp_$i', earnedAt: DateTime(2026, 12, 20 - (i % 19))),
        ),
    ];

List<String> _texts(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
    .toList();

Future<void> _pumpCard(
  WidgetTester tester,
  PassportShareCard card, {
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(400, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(
      size: const Size(400, 700),
      textScaler: TextScaler.linear(textScale),
    ),
    child: Center(child: card),
  ));
}

void main() {
  group('the picture', () {
    testWidgets('carries the name, the totals, the stamps and the wordmark',
        (tester) async {
      final passport = _passport();
      await _pumpCard(
          tester,
          PassportShareCard(
            stamps: earnedStamps(passport),
            totals: passport.totals,
            firstName: 'Asha',
          ));
      final texts = _texts(tester);

      expect(texts, contains('Ride passport'));
      expect(texts, contains("Asha's stamps"));
      expect(texts, contains('2 places · 2 milestones'));
      for (final name in ['Khardung La', '1,000 km', 'Madikeri, Coorg', 'First ride']) {
        expect(texts, contains(name));
      }
      expect(texts, containsAllInOrder(['4', 'stamps']));
      expect(texts, containsAllInOrder(['3,240 km', 'on completed rides']));
      expect(texts, contains('flettra'));
      expect(texts, contains('Ride with us · flettra.com'));

      // Never a ride, a date, or how a stamp was confirmed.
      final all = texts.join('\n');
      for (final secret in ['Ride to Leh', 'Bengaluru', '2026', 'confirmed', 'Rao']) {
        expect(all, isNot(contains(secret)), reason: secret);
      }
      expect(find.byType(StampBadge), findsNWidgets(4));
      expect(tester.getSize(find.byType(PassportShareCard)),
          PassportShareCard.size);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is drawn on the dark palette with lime as the fill only',
        (tester) async {
      final passport = _passport();
      await _pumpCard(
          tester,
          PassportShareCard(
              stamps: earnedStamps(passport), totals: passport.totals));
      const dark = FlettraColors.dark;
      for (final badge in tester.widgetList<StampBadge>(find.byType(StampBadge))) {
        expect(badge.colors, dark);
        expect(badge.earned, isTrue);
      }
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        expect(text.style?.color, isNot(dark.highlight),
            reason: '"${text.data}" is written in lime');
      }
      final chip = tester.widget<Text>(find.text('Ride passport'));
      expect(chip.style?.color, dark.onHighlight);
    });

    testWidgets('without a name it is "My stamps"', (tester) async {
      final passport = _passport();
      await _pumpCard(
          tester,
          PassportShareCard(
              stamps: earnedStamps(passport), totals: passport.totals));
      expect(find.text('My stamps'), findsOneWidget);
    });

    for (final count in [1, 2, 3, 4, 6, 7, 9, 10, 12]) {
      testWidgets('$count stamps are all drawn', (tester) async {
        await _pumpCard(
            tester,
            PassportShareCard(
              stamps: _stamps(count),
              totals: PassportTotals(stamps: count, places: count, kmRidden: 8420),
              firstName: 'Asha',
            ));
        expect(find.byType(StampBadge), findsNWidgets(count));
        expect(find.textContaining('more'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    for (final count in [13, 14, 40, 94]) {
      testWidgets('$count stamps: eleven are drawn and the rest are counted',
          (tester) async {
        await _pumpCard(
            tester,
            PassportShareCard(
              stamps: _stamps(count),
              totals: PassportTotals(stamps: count, places: count, kmRidden: 124800),
              firstName: 'Asha',
            ));
        expect(find.byType(StampBadge), findsNWidgets(11));
        expect(find.text('+${count - 11}'), findsOneWidget);
        expect(find.text('more'), findsOneWidget);
        // The newest eleven, in order.
        expect(find.text('Hunder, Nubra Valley 0'), findsOneWidget);
        expect(find.text('Hunder, Nubra Valley 10'), findsOneWidget);
        expect(find.text('Ooty 11'), findsNothing);
        expect(find.text('1,24,800 km'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    for (final scale in [0.85, 1.3, 3.0]) {
      testWidgets('the phone\'s text size ($scale) does not change it',
          (tester) async {
        await _pumpCard(
          tester,
          PassportShareCard(
            stamps: _stamps(30),
            totals: const PassportTotals(
                stamps: 30, places: 24, milestones: 6, kmRidden: 25000),
            firstName: 'Venkataraghavan',
          ),
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(PassportShareCard)),
            PassportShareCard.size);
        final title = tester.getSize(find.text("Venkataraghavan's stamps"));
        expect(title.width, lessThanOrEqualTo(320));
      });
    }

    testWidgets('with no distance to state, it states none', (tester) async {
      await _pumpCard(
          tester,
          PassportShareCard(
            stamps: _stamps(1),
            totals: const PassportTotals(stamps: 1, milestones: 1),
          ));
      expect(find.text('1'), findsOneWidget);
      expect(find.text('stamp'), findsOneWidget);
      expect(find.text('1 milestone'), findsOneWidget);
      expect(find.textContaining('km'), findsNothing);
      expect(find.text('on completed rides'), findsNothing);
    });

    testWidgets('renders off screen to a PNG at three times the size',
        (tester) async {
      final view = tester.view;
      final passport = _passport();
      final png = await tester.runAsync(() => renderCardToPng(
            PassportShareCard(
              stamps: earnedStamps(passport),
              totals: passport.totals,
              firstName: 'Asha',
            ),
            view: view,
            logicalSize: PassportShareCard.size,
          ));
      expect(png, isNotNull);
      expect(png!.sublist(0, 4), Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]));
      final header = ByteData.sublistView(png, 16, 24);
      expect(header.getUint32(0), 360 * 3);
      expect(header.getUint32(4), 640 * 3);
    });
  });

  group('the words around it', () {
    test('how many stamps are drawn and how many only counted', () {
      expect(passportCardCells(0), (shown: 0, more: 0));
      expect(passportCardCells(9), (shown: 9, more: 0));
      expect(passportCardCells(12), (shown: 12, more: 0));
      expect(passportCardCells(13), (shown: 11, more: 2));
      expect(passportCardCells(94), (shown: 11, more: 83));
    });

    test('the title takes the first name, with the right apostrophe', () {
      expect(passportCardTitle('Asha'), "Asha's stamps");
      expect(passportCardTitle('Das'), "Das' stamps");
      expect(passportCardTitle('  '), 'My stamps');
      expect(passportCardTitle(null), 'My stamps');
    });

    test('the first name comes from the profile, or not at all', () {
      expect(passportFirstName({'firstName': ' Asha '}), 'Asha');
      expect(passportFirstName({'firstName': 'Asha Devi'}), 'Asha');
      expect(passportFirstName({'firstName': ''}), isNull);
      expect(passportFirstName({'firstName': null}), isNull);
      expect(passportFirstName({'firstName': 'null'}), isNull);
      expect(passportFirstName({'lastName': 'Rao'}), isNull);
      expect(passportFirstName(null), isNull);
      expect(passportFirstName('Asha'), isNull);
      // A name that reached the app still encrypted is never printed.
      expect(
          passportFirstName(
              {'firstName': '0123456789abcdef:0123456789abcdef:0123456789abcdef'}),
          isNull);
      expect(passportFirstName({'firstName': 'A' * 40}), 'A' * 24);
    });

    test('the text that goes with the picture says what it rests on', () {
      expect(
          passportShareText(const PassportTotals(stamps: 12, kmRidden: 8420)),
          'My ride passport on Flettra: 12 stamps from rides I completed.\n'
          'https://flettra.com');
      expect(passportShareText(const PassportTotals(stamps: 1)),
          startsWith('My ride passport on Flettra: 1 stamp from'));
      // The route length of completed rides is not claimed as distance ridden.
      expect(passportShareText(const PassportTotals(stamps: 3, kmRidden: 900)),
          isNot(contains('km')));
    });
  });

  group('sharing', () {
    Future<BuildContext> host(WidgetTester tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: Builder(builder: (c) {
          ctx = c;
          return const SizedBox();
        })),
      ));
      return ctx;
    }

    testWidgets('draws the card, saves it and opens the share sheet',
        (tester) async {
      final ctx = await host(tester);
      PassportShareCard? card;
      final saved = <int>[];
      String? path;
      String? text;
      Rect? origin;
      await sharePassport(
        ctx,
        _passport(),
        firstName: 'Asha',
        origin: const Rect.fromLTWH(16, 700, 358, 52),
        render: (widget, _) async {
          card = widget as PassportShareCard;
          return Uint8List.fromList([1, 2, 3]);
        },
        writeFile: (png) async {
          saved.addAll(png);
          return '/tmp/passport.png';
        },
        share: (p, t, o) async {
          path = p;
          text = t;
          origin = o;
        },
      );

      expect(card!.firstName, 'Asha');
      expect(card!.stamps.map((s) => s.key),
          ['khardung_la', 'km_1000', 'madikeri', 'first_ride']);
      expect(card!.totals.stamps, 4);
      expect(saved, [1, 2, 3]);
      expect(path, '/tmp/passport.png');
      expect(text,
          'My ride passport on Flettra: 4 stamps from rides I completed.\n'
          'https://flettra.com');
      expect(origin, const Rect.fromLTWH(16, 700, 358, 52));
    });

    testWidgets('a passport with no stamps shares nothing', (tester) async {
      final ctx = await host(tester);
      var steps = 0;
      await sharePassport(
        ctx,
        _passport(passportJson(earned: [], kmRidden: 0, rides: 0)),
        render: (_, __) async {
          steps++;
          return Uint8List(0);
        },
        writeFile: (_) async {
          steps++;
          return '';
        },
        share: (_, __, ___) async => steps++,
      );
      expect(steps, 0);
    });

    testWidgets('a picture that cannot be made says so and shares nothing',
        (tester) async {
      final ctx = await host(tester);
      var shared = 0;
      await sharePassport(
        ctx,
        _passport(),
        render: (_, __) async => throw StateError('no surface'),
        writeFile: (_) async => '/tmp/passport.png',
        share: (_, __, ___) async => shared++,
      );
      await tester.pump();
      expect(shared, 0);
      expect(find.text("Couldn't make the picture. Try again."), findsOneWidget);
    });
  });
}
