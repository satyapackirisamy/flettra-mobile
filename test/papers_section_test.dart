import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/garage_screen.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/vehicle.dart';
import 'package:flettra_mobile/src/utils/vehicle_papers.dart';
import 'package:flettra_mobile/src/widgets/garage/garage_source.dart';
import 'package:flettra_mobile/src/widgets/garage/garage_tab.dart';
import 'package:flettra_mobile/src/widgets/garage/paper_editor_sheet.dart';
import 'package:flettra_mobile/src/widgets/garage/papers_section.dart';
import 'package:flettra_mobile/src/widgets/garage/papers_source.dart';
import 'package:flettra_mobile/src/widgets/motion.dart';

Future<void> _loadDmSans() async {
  final loader = FontLoader('DMSans');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/DMSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

/// 11:30 in the morning in India on 20 Dec 2026.
DateTime _now() => DateTime.utc(2026, 12, 20, 6);

const _himalayan = Vehicle(
    id: 'v1',
    type: VehicleType.bike,
    make: 'Royal Enfield',
    model: 'Himalayan 450',
    isMain: true);
const _thar =
    Vehicle(id: 'v2', type: VehicleType.car, make: 'Mahindra', model: 'Thar');

/// The mockup the owner approved, as the server would answer it.
GaragePapers _mockup() => GaragePapers(
      licence: VehiclePaper(kind: PaperKind.licence, expiresOn: d(2026, 12, 3)),
      vehicles: {
        'v1': VehiclePapers(odometerKm: 18240, papers: [
          VehiclePaper(kind: PaperKind.insurance, expiresOn: d(2027, 1, 1)),
          VehiclePaper(kind: PaperKind.puc, expiresOn: d(2027, 3, 14)),
          const VehiclePaper(kind: PaperKind.service, dueKm: 19000),
        ]),
      },
    );

DioException _status(int code) {
  final request = RequestOptions(path: '/users/me/papers');
  return DioException(
    requestOptions: request,
    type: DioExceptionType.badResponse,
    response: Response(
        requestOptions: request,
        statusCode: code,
        data: {'message': 'Enter a date between 20 Dec 2021 and 20 Dec 2032'}),
  );
}

/// Holds the papers in memory and keeps what each call was sent.
class _FakePapers {
  _FakePapers([GaragePapers? papers]) : papers = papers ?? GaragePapers.none;

  GaragePapers papers;
  int loads = 0;
  Object? loadError;
  Completer<void>? gate;
  Object? saveError;
  final List<(String?, PaperKind, Map<String, dynamic>)> sets = [];

  /// [sets] as plain lists, which `expect` compares by value.
  List<List<Object?>> get sent => [
        for (final s in sets) [s.$1, s.$2, s.$3],
      ];
  final List<(String?, PaperKind)> cleared = [];
  final List<(String, int?)> odometers = [];

  PapersSource source() => PapersSource(
        now: _now,
        load: () async {
          loads++;
          await gate?.future;
          final error = loadError;
          if (error != null) throw error;
          return papers;
        },
        setPaper: (vehicleId, kind, body) async {
          _mayFail();
          sets.add((vehicleId, kind, body));
          return VehiclePaper.fromJson({...body, 'kind': kind.wire});
        },
        clearPaper: (vehicleId, kind) async {
          _mayFail();
          cleared.add((vehicleId, kind));
        },
        setLicence: (body) async {
          _mayFail();
          sets.add((null, PaperKind.licence, body));
          return VehiclePaper.fromJson({...body, 'kind': 'licence'});
        },
        clearLicence: () async {
          _mayFail();
          cleared.add((null, PaperKind.licence));
        },
        setOdometer: (vehicleId, km) async {
          _mayFail();
          odometers.add((vehicleId, km));
        },
      );

  void _mayFail() {
    final error = saveError;
    if (error != null) {
      saveError = null;
      throw error;
    }
  }
}

GarageSource _garage(List<Vehicle> vehicles) => GarageSource(
      list: () async => List.of(vehicles),
      add: (body) async => null,
      update: (id, body) async => null,
      remove: (id) async {},
      pickPhoto: (_) async => null,
    );

Future<void> _pump(WidgetTester tester, Widget child,
    {ThemeData? theme, Size size = const Size(390, 844), double textScale = 1}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: theme ?? AppTheme.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(body: child),
  ));
  await tester.pumpAndSettle();
}

/// The Garage page as the rider opens it: vehicles on top, papers below.
Future<void> _pumpGarage(WidgetTester tester, _FakePapers papers,
    {List<Vehicle> vehicles = const [_himalayan],
    ThemeData? theme,
    Size size = const Size(390, 844),
    double textScale = 1}) =>
    _pump(
      tester,
      GarageTab(
          source: _garage(vehicles),
          papers: papers.source(),
          inNestedScroll: false),
      theme: theme,
      size: size,
      textScale: textScale,
    );

Finder _in(Key row, String text) =>
    find.descendant(of: find.byKey(row), matching: find.text(text));

PaperChip _chip(WidgetTester tester, Key row) => tester.widget<PaperChip>(
    find.descendant(of: find.byKey(row), matching: find.byType(PaperChip)));

/// What a chip actually paints: its ground and its text colour.
(Color?, Color?) _chipColours(WidgetTester tester, Key row) {
  final chip =
      find.descendant(of: find.byKey(row), matching: find.byType(PaperChip));
  final box = tester.widget<AnimatedContainer>(
      find.descendant(of: chip, matching: find.byType(AnimatedContainer)));
  final text =
      tester.widget<Text>(find.descendant(of: chip, matching: find.byType(Text)));
  return ((box.decoration! as BoxDecoration).color, text.style?.color);
}

const _insurance = Key('paper-v1-insurance');
const _puc = Key('paper-v1-puc');
const _service = Key('paper-v1-service');
const _licence = Key('paper-licence');

void main() {
  setUpAll(_loadDmSans);

  group('the papers card', () {
    testWidgets('draws the approved mockup', (tester) async {
      await _pumpGarage(tester, _FakePapers(_mockup()));

      expect(find.text('Papers'), findsOneWidget);
      expect(find.text('Only you can see these.'), findsOneWidget);
      expect(
          find.descendant(
              of: find.byType(VehiclePapersCard),
              matching: find.text('Royal Enfield Himalayan 450')),
          findsOneWidget);
      expect(find.text('18,240 km on the clock'), findsOneWidget);

      expect(_in(_insurance, 'Insurance'), findsOneWidget);
      expect(_in(_insurance, 'Expires 1 Jan 2027'), findsOneWidget);
      expect(_in(_insurance, '12 days left'), findsOneWidget);

      expect(_in(_puc, 'Pollution certificate'), findsOneWidget);
      expect(_in(_puc, 'Valid till 14 Mar 2027'), findsOneWidget);
      expect(_in(_puc, 'Valid'), findsOneWidget);

      expect(_in(_service, 'Next service'), findsOneWidget);
      expect(_in(_service, 'At 19,000 km'), findsOneWidget);
      expect(_in(_service, '760 km to go'), findsOneWidget);

      expect(find.text('Your papers'), findsOneWidget);
      expect(_in(_licence, 'Driving licence'), findsOneWidget);
      expect(_in(_licence, 'Expired 3 Dec 2026'), findsOneWidget);
      expect(_in(_licence, 'Renew'), findsOneWidget);

      // Rows in the mockup's order, the licence last and on its own.
      final ys = [_insurance, _puc, _service, _licence]
          .map((k) => tester.getTopLeft(find.byKey(k)).dy)
          .toList();
      expect(ys, [...ys]..sort());
      expect(
          find.descendant(
              of: find.byType(VehiclePapersCard), matching: find.byKey(_licence)),
          findsNothing);

      // All three are set: nothing left to add for this bike.
      expect(find.text('Add a document'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    for (final theme
        in {'Daylight': AppTheme.light, 'Nightshift': AppTheme.dark}.entries) {
      testWidgets('chips use the wash and text tokens (${theme.key})',
          (tester) async {
        await _pumpGarage(tester, _FakePapers(_mockup()), theme: theme.value);
        final c = theme.value.extension<FlettraColors>()!;
        expect(_chip(tester, _insurance).tone, PaperTone.warn);
        expect(_chipColours(tester, _insurance), (c.warnWash, c.warn));
        expect(_chipColours(tester, _puc), (c.okWash, c.ok));
        expect(_chipColours(tester, _service), (c.surfaceSunken, c.ink2));
        expect(_chipColours(tester, _licence), (c.badWash, c.bad));
        // Lime is a fill only: never the colour of any text here.
        for (final text in tester.widgetList<Text>(find.descendant(
            of: find.byType(PapersSection), matching: find.byType(Text)))) {
          expect(text.style?.color, isNot(c.highlight), reason: '${text.data}');
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('sums up what needs a look', (tester) async {
      await _pumpGarage(tester, _FakePapers(_mockup()));
      expect(
          find.descendant(
              of: find.byKey(const Key('papers-summary')),
              matching: find.text('2 papers need attention')),
          findsOneWidget);
    });

    testWidgets('says when all is in order', (tester) async {
      await _pumpGarage(
          tester,
          _FakePapers(GaragePapers(vehicles: {
            'v1': VehiclePapers(papers: [
              VehiclePaper(kind: PaperKind.puc, expiresOn: d(2027, 3, 14)),
            ]),
          })));
      expect(find.text('All in order'), findsOneWidget);
    });

    testWidgets('a bike with no papers invites the first one', (tester) async {
      await _pumpGarage(tester, _FakePapers());
      expect(
          find.text(
              "Add your insurance date and we'll remind you before it runs out."),
          findsOneWidget);
      expect(find.text('Add a document'), findsOneWidget);
      expect(find.text('Odometer not added yet'), findsOneWidget);
      // The licence waits to be added, and nothing is summed up yet.
      expect(_in(_licence, 'Not set'), findsOneWidget);
      expect(_in(_licence, "Add its expiry date and we'll remind you"),
          findsOneWidget);
      expect(find.byKey(const Key('papers-summary')), findsNothing);
    });

    testWidgets('one card per vehicle, each with its own papers',
        (tester) async {
      final papers = _FakePapers(_mockup());
      await _pumpGarage(tester, papers, vehicles: const [_himalayan, _thar]);
      expect(find.byType(VehiclePapersCard), findsNWidgets(2));
      expect(find.byKey(const Key('paper-add-v1')), findsNothing);
      await tester.scrollUntilVisible(
          find.byKey(const Key('paper-add-v2')), 200);
      expect(find.byKey(const Key('paper-add-v2')), findsOneWidget);
      // One licence, however many vehicles.
      await tester.scrollUntilVisible(find.byKey(_licence), 200);
      expect(find.byKey(_licence), findsOneWidget);
    });

    testWidgets('with no vehicles there is still the licence', (tester) async {
      await _pumpGarage(tester, _FakePapers(), vehicles: const []);
      expect(find.text('No vehicles yet'), findsOneWidget);
      expect(find.byType(VehiclePapersCard), findsNothing);
      expect(find.byKey(_licence), findsOneWidget);
    });

    testWidgets('shows a skeleton while loading, then the rows',
        (tester) async {
      final papers = _FakePapers(_mockup())..gate = Completer<void>();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: GarageTab(
              source: _garage(const [_himalayan]),
              papers: papers.source(),
              inNestedScroll: false),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('papers-loading')), findsOneWidget);
      expect(find.byKey(_insurance), findsNothing);

      papers.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('papers-loading')), findsNothing);
      expect(find.byKey(_insurance), findsOneWidget);
    });

    testWidgets('a failed load says so and tries again', (tester) async {
      final papers = _FakePapers(_mockup())..loadError = Exception('offline');
      await _pumpGarage(tester, papers);
      expect(find.text("Couldn't load your papers"), findsOneWidget);
      // The vehicles above are not held hostage by it.
      expect(find.text('Royal Enfield Himalayan 450'), findsOneWidget);

      papers.loadError = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't load your papers"), findsNothing);
      expect(find.byKey(_insurance), findsOneWidget);
      expect(papers.loads, 2);
    });

    testWidgets('a server from before the feature draws no section at all',
        (tester) async {
      final papers = _FakePapers()..loadError = _status(404);
      await _pumpGarage(tester, papers);
      expect(find.text('Papers'), findsNothing);
      expect(find.text("Couldn't load your papers"), findsNothing);
      expect(find.text('Royal Enfield Himalayan 450'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reads again when a vehicle is added or removed',
        (tester) async {
      final papers = _FakePapers(_mockup());
      final source = papers.source();
      Widget section(List<Vehicle> vehicles) => SingleChildScrollView(
          child: PapersSection(source: source, vehicles: vehicles));
      await _pump(tester, section(const [_himalayan]));
      expect(papers.loads, 1);
      // The same vehicles, renamed: nothing to read.
      await _pump(tester, section(const [_himalayan]));
      expect(papers.loads, 1);
      await _pump(tester, section(const [_himalayan, _thar]));
      expect(papers.loads, 2);
      expect(find.byType(VehiclePapersCard), findsNWidgets(2));
    });

    testWidgets('a GarageTab without papers, and other riders, never get papers',
        (tester) async {
      await _pump(
          tester,
          GarageTab(
              source: _garage(const [_himalayan]), inNestedScroll: false));
      expect(find.text('Papers'), findsNothing);
      expect(find.byType(PapersSection), findsNothing);

      // A test's own garage on the Garage page has none unless it says so.
      await _pump(tester, GarageScreen(source: _garage(const [_himalayan])));
      expect(find.byType(PapersSection), findsNothing);
      await _pump(
          tester,
          GarageScreen(
              key: UniqueKey(),
              source: _garage(const [_himalayan]),
              papers: _FakePapers(_mockup()).source()));
      expect(find.byType(PapersSection), findsOneWidget);
    });
  });

  group('adding and changing', () {
    testWidgets('Add a document: pick a date, save, and the row appears',
        (tester) async {
      final papers = _FakePapers();
      await _pumpGarage(tester, papers);
      await tester.tap(find.text('Add a document'));
      await tester.pumpAndSettle();

      // The sheet: a picker of the three, starting on the first one missing.
      expect(find.text('Add a document'), findsWidgets);
      expect(find.text('Pollution certificate'), findsOneWidget);
      expect(find.text('Next service'), findsOneWidget);
      expect(find.text('Valid till'), findsOneWidget);
      expect(find.text('Pick a date'), findsOneWidget);
      expect(find.byKey(const Key('paper-remove')), findsNothing);

      // Nothing to save until there is a date.
      final save = find.byKey(const Key('paper-save'));
      expect(tester.widget<AnswerButton>(save).onPressed, isNull);

      await tester.tap(find.byKey(const Key('paper-date')));
      await tester.pumpAndSettle();
      expect(find.text('Insurance valid till'), findsOneWidget);
      final picker =
          tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));
      expect(picker.firstDate, DateTime(2021, 12, 20));
      expect(picker.lastDate, DateTime(2032, 12, 20));
      expect(picker.initialDate, DateTime(2026, 12, 20));
      // India writes the day first: a calendar with no typed MM/DD/YYYY
      // entry, and a header that reads the day before the month.
      expect(picker.initialEntryMode, DatePickerEntryMode.calendarOnly);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(find.text('Sun, 20 Dec'), findsOneWidget);
      expect(find.text('Sun, Dec 20'), findsNothing);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('20 Dec 2026'), findsOneWidget);

      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(papers.sent, [
        ['v1', PaperKind.insurance, {'expiresOn': '2026-12-20'}],
      ]);
      // The sheet has closed and the row is there, with no reload.
      expect(find.byKey(const Key('paper-save')), findsNothing);
      expect(_in(_insurance, 'Expires 20 Dec 2026'), findsOneWidget);
      expect(_in(_insurance, 'Today'), findsOneWidget);
      expect(papers.loads, 1);
      expect(find.text('1 paper needs attention'), findsOneWidget);
      // Two are still missing.
      expect(find.text('Add a document'), findsOneWidget);
    });

    testWidgets('a day picked on the calendar reads day first: 15 Jun 2027',
        (tester) async {
      final papers = _FakePapers();
      await _pumpGarage(tester, papers);
      await tester.tap(find.text('Add a document'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('paper-date')));
      await tester.pumpAndSettle();
      for (var i = 0; i < 6; i++) {
        await tester.tap(find.byTooltip('Next month'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('15'));
      await tester.pumpAndSettle();
      expect(find.text('Tue, 15 Jun'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('15 Jun 2027'), findsOneWidget);
      expect(find.text('Jun 15, 2027'), findsNothing);
    });

    test('day-first dates for the picker', () {
      const l = DayFirstMaterialLocalizations();
      expect(l.formatMediumDate(DateTime(2027, 6, 15)), 'Tue, 15 Jun');
      expect(l.formatFullDate(DateTime(2027, 6, 15)), 'Tuesday, 15 June 2027');
    });

    testWidgets(
        'a service by reading, then the odometer: numeric keyboards, and the chip counts down',
        (tester) async {
      final papers = _FakePapers();
      await _pumpGarage(tester, papers);
      await tester.tap(find.text('Add a document'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next service'));
      await tester.pumpAndSettle();

      final due = find.byKey(const Key('paper-due-km'));
      expect(tester.widget<TextField>(due).keyboardType, TextInputType.number);
      expect(find.text('Or due by'), findsOneWidget);

      // Letters never get in, and a reading out of range is refused in place.
      await tester.enterText(due, '19000km');
      await tester.pump();
      expect(tester.widget<TextField>(due).controller!.text, '19000');
      await tester.enterText(due, '9999999');
      await tester.pump();
      expect(find.text('Enter a reading up to 20,00,000 km'), findsOneWidget);
      expect(
          tester
              .widget<AnswerButton>(find.byKey(const Key('paper-save')))
              .onPressed,
          isNull);

      await tester.enterText(due, '19000');
      await tester.pump();
      await tester.tap(find.byKey(const Key('paper-save')));
      await tester.pumpAndSettle();
      expect(papers.sent, [
        ['v1', PaperKind.service, {'expiresOn': null, 'dueKm': 19000}],
      ]);
      expect(_in(_service, 'At 19,000 km'), findsOneWidget);
      expect(_in(_service, 'Add odometer'), findsOneWidget);

      // Now the odometer.
      await tester.tap(find.byKey(const Key('odometer-v1')));
      await tester.pumpAndSettle();
      expect(find.text('Odometer'), findsOneWidget);
      final odo = find.byKey(const Key('odometer-km'));
      expect(tester.widget<TextField>(odo).keyboardType, TextInputType.number);
      await tester.enterText(odo, '18240');
      await tester.pump();
      await tester.tap(find.byKey(const Key('odometer-save')));
      await tester.pumpAndSettle();
      expect(papers.odometers, [('v1', 18240)]);
      expect(find.text('18,240 km on the clock'), findsOneWidget);
      expect(_in(_service, '760 km to go'), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
    });

    testWidgets('a service takes a date too, and the date can be cleared',
        (tester) async {
      final papers = _FakePapers(GaragePapers(vehicles: {
        'v1': VehiclePapers(odometerKm: 18240, papers: [
          VehiclePaper(
              kind: PaperKind.service, dueKm: 19000, expiresOn: d(2027, 3, 14)),
        ]),
      }));
      await _pumpGarage(tester, papers);
      expect(_in(_service, 'At 19,000 km or by 14 Mar 2027'), findsOneWidget);

      await tester.tap(find.byKey(_service));
      await tester.pumpAndSettle();
      // Opened on what is saved, with the odometer for reference.
      expect(find.text('Next service'), findsWidgets);
      expect(
          tester
              .widget<TextField>(find.byKey(const Key('paper-due-km')))
              .controller!
              .text,
          '19000');
      expect(find.text('14 Mar 2027'), findsOneWidget);
      expect(find.text('18,240 km on the clock'), findsNWidgets(2));

      await tester.tap(find.byKey(const Key('paper-date-clear')));
      await tester.pump();
      expect(find.text('Pick a date'), findsOneWidget);
      await tester.tap(find.byKey(const Key('paper-save')));
      await tester.pumpAndSettle();
      expect(papers.sets.single.$3, {'expiresOn': null, 'dueKm': 19000});
      expect(_in(_service, 'At 19,000 km'), findsOneWidget);
    });

    testWidgets('tap a row to change it; Remove asks first', (tester) async {
      final papers = _FakePapers(_mockup());
      await _pumpGarage(tester, papers);
      await tester.tap(find.byKey(_insurance));
      await tester.pumpAndSettle();

      // Editing one paper: its name, its date, no picker.
      expect(find.text('1 Jan 2027'), findsOneWidget);
      expect(find.text('Add a document'), findsNothing);
      await tester.tap(find.byKey(const Key('paper-remove')));
      await tester.pump();
      expect(find.text('Remove this reminder?'), findsOneWidget);
      await tester.tap(find.text('Keep'));
      await tester.pump();
      expect(papers.cleared, isEmpty);

      await tester.tap(find.byKey(const Key('paper-remove')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('paper-remove-confirm')));
      await tester.pumpAndSettle();
      expect(papers.cleared, [('v1', PaperKind.insurance)]);
      expect(find.byKey(_insurance), findsNothing);
      expect(find.byKey(_puc), findsOneWidget);
      // There is something to add again.
      expect(find.text('Add a document'), findsOneWidget);
      expect(find.text('1 paper needs attention'), findsOneWidget);
    });

    testWidgets('Add a document opens a paper that is already set for editing',
        (tester) async {
      final papers = _FakePapers(GaragePapers(vehicles: {
        'v1': VehiclePapers(papers: [
          VehiclePaper(kind: PaperKind.insurance, expiresOn: d(2027, 1, 1)),
        ]),
      }));
      await _pumpGarage(tester, papers);
      await tester.tap(find.text('Add a document'));
      await tester.pumpAndSettle();
      // Starts on the first one missing: the pollution certificate.
      expect(find.text('Pick a date'), findsOneWidget);
      expect(find.byKey(const Key('paper-remove')), findsNothing);
      // Picking the one that is set shows its date rather than starting over.
      await tester.tap(find.descendant(
          of: find.byType(BottomSheet), matching: find.text('Insurance')));
      await tester.pumpAndSettle();
      expect(find.text('1 Jan 2027'), findsOneWidget);
      expect(find.byKey(const Key('paper-remove')), findsOneWidget);
    });

    testWidgets('the driving licence: add, then renew', (tester) async {
      final papers = _FakePapers();
      await _pumpGarage(tester, papers);
      await tester.tap(find.byKey(_licence));
      await tester.pumpAndSettle();
      expect(find.text("Yours, whichever vehicle you're on"), findsOneWidget);
      await tester.tap(find.byKey(const Key('paper-date')));
      await tester.pumpAndSettle();
      expect(find.text('Driving licence valid till'), findsOneWidget);
      expect(
          tester
              .widget<DatePickerDialog>(find.byType(DatePickerDialog))
              .lastDate,
          DateTime(2051, 12, 20));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('paper-save')));
      await tester.pumpAndSettle();
      expect(papers.sent, [
        [null, PaperKind.licence, {'expiresOn': '2026-12-20'}],
      ]);
      expect(_in(_licence, 'Today'), findsOneWidget);

      await tester.tap(find.byKey(_licence));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('paper-remove')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('paper-remove-confirm')));
      await tester.pumpAndSettle();
      expect(papers.cleared, [(null, PaperKind.licence)]);
      expect(_in(_licence, 'Not set'), findsOneWidget);
    });

    testWidgets(
        'a save that fails says why in the sheet, keeps it open, and changes nothing',
        (tester) async {
      final papers = _FakePapers(_mockup());
      await _pumpGarage(tester, papers);
      await tester.tap(find.byKey(_puc));
      await tester.pumpAndSettle();

      papers.saveError = Exception('offline');
      await tester.tap(find.byKey(const Key('paper-save')));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't save. Try again."), findsOneWidget);
      expect(find.byKey(const Key('paper-save')), findsOneWidget);
      expect(papers.sets, isEmpty);

      // The server's own words when it gave some.
      papers.saveError = _status(400);
      await tester.tap(find.byKey(const Key('paper-save')));
      await tester.pumpAndSettle();
      expect(find.text('Enter a date between 20 Dec 2021 and 20 Dec 2032'),
          findsOneWidget);

      // Removing can fail too.
      papers.saveError = Exception('offline');
      await tester.tap(find.byKey(const Key('paper-remove')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('paper-remove-confirm')));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't remove it. Try again."), findsOneWidget);
      expect(papers.cleared, isEmpty);

      // Third time lucky: saved, closed, and the row is as it was.
      await tester.tap(find.byKey(const Key('paper-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('paper-save')), findsNothing);
      expect(papers.sets.single.$3, {'expiresOn': '2027-03-14'});
      expect(_in(_puc, 'Valid till 14 Mar 2027'), findsOneWidget);
    });

    testWidgets('closing the sheet without saving changes nothing',
        (tester) async {
      final papers = _FakePapers(_mockup());
      await _pumpGarage(tester, papers);
      await tester.tap(find.byKey(const Key('odometer-v1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('odometer-km')), '20000');
      await tester.tapAt(const Offset(195, 40)); // the scrim
      await tester.pumpAndSettle();
      expect(papers.odometers, isEmpty);
      expect(find.text('18,240 km on the clock'), findsOneWidget);
    });

    testWidgets('the odometer can be cleared by emptying it', (tester) async {
      final papers = _FakePapers(_mockup());
      await _pumpGarage(tester, papers);
      await tester.tap(find.byKey(const Key('odometer-v1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('odometer-km')), '');
      await tester.pump();
      expect(find.text('Clear reading'), findsOneWidget);
      await tester.tap(find.byKey(const Key('odometer-save')));
      await tester.pumpAndSettle();
      expect(papers.odometers, [('v1', null)]);
      expect(find.text('Odometer not added yet'), findsOneWidget);
      expect(_in(_service, 'Add odometer'), findsOneWidget);
    });
  });

  group('reach and reading aloud', () {
    testWidgets('every row and button is a full-size tap target',
        (tester) async {
      await _pumpGarage(
          tester,
          _FakePapers(GaragePapers(vehicles: {
            'v1': VehiclePapers(papers: [
              VehiclePaper(kind: PaperKind.insurance, expiresOn: d(2027, 1, 1)),
            ]),
          })));
      for (final target in [
        find.byKey(_insurance),
        find.byKey(_licence),
        find.byKey(const Key('odometer-v1')),
        find.byKey(const Key('paper-add-v1')),
      ]) {
        expect(tester.getSize(target).height, greaterThanOrEqualTo(48),
            reason: '$target');
      }
      await tester.tap(find.text('Add a document'));
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      for (final target in [
        find.byKey(const Key('paper-date')),
        find.byKey(const Key('paper-save')),
        find.descendant(of: sheet, matching: find.text('Next service')),
      ]) {
        expect(
            tester
                .getSize(find
                    .ancestor(of: target, matching: find.byType(Semantics))
                    .first)
                .height,
            greaterThanOrEqualTo(48),
            reason: '$target');
      }
    });

    testWidgets('a row reads as one button: name, date, status',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpGarage(tester, _FakePapers(_mockup()));
      expect(
          tester.getSemantics(find.byKey(_insurance)),
          matchesSemantics(
            label: 'Insurance, Expires 1 Jan 2027, 12 days left',
            hint: 'Opens to change or remove',
            isButton: true,
            hasTapAction: true,
          ));
      expect(
          find.bySemanticsLabel(
              'Update the odometer reading for Royal Enfield Himalayan 450'),
          findsOneWidget);
      expect(find.bySemanticsLabel('Driving licence, Expired 3 Dec 2026, Renew'),
          findsOneWidget);
      handle.dispose();
    });

    for (final theme
        in {'Daylight': AppTheme.light, 'Nightshift': AppTheme.dark}.entries) {
      testWidgets(
          'fits a 320 wide phone at 1.3x text with nothing cut off (${theme.key})',
          (tester) async {
        final papers = _FakePapers(GaragePapers(
          licence: VehiclePaper(kind: PaperKind.licence, expiresOn: d(2026, 12, 3)),
          vehicles: {
            'v1': VehiclePapers(odometerKm: 118240, papers: [
              VehiclePaper(kind: PaperKind.insurance, expiresOn: d(2027, 1, 1)),
              VehiclePaper(kind: PaperKind.puc, expiresOn: d(2027, 3, 14)),
              VehiclePaper(
                  kind: PaperKind.service,
                  dueKm: 120000,
                  expiresOn: d(2027, 9, 30)),
            ]),
          },
        ));
        await _pumpGarage(tester, papers,
            theme: theme.value, size: const Size(320, 568), textScale: 1.3);
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(find.byKey(_licence), 200);
        expect(tester.takeException(), isNull);
        // Chips keep their words whole.
        for (final chip in tester.widgetList<PaperChip>(find.byType(PaperChip))) {
          final paragraph = tester.renderObject<RenderParagraph>(find.descendant(
              of: find.byWidget(chip), matching: find.byType(Text)));
          expect(paragraph.didExceedMaxLines, isFalse, reason: chip.label);
        }

        await tester.scrollUntilVisible(find.byKey(_service), -200);
        await tester.tap(find.byKey(_service));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('paper-save')), findsOneWidget);
      });
    }

    testWidgets('the sheet stays usable above the keyboard', (tester) async {
      await _pumpGarage(tester, _FakePapers(_mockup()),
          size: const Size(320, 568));
      await tester.tap(find.byKey(const Key('odometer-v1')));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const Key('odometer-save')));
      final button = tester.getRect(find.byKey(const Key('odometer-save')));
      expect(button.bottom, lessThanOrEqualTo(568 - 280));
    });
  });

  test('each kind has its own icon', () {
    final icons = PaperKind.values.map(paperIcon).toSet();
    expect(icons, hasLength(PaperKind.values.length));
  });
}
