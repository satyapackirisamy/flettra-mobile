import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/services/api_hazards.dart';
import 'package:flettra_mobile/src/services/live_ride_session.dart' show LivePoint;
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/road_hazard.dart';
import 'package:flettra_mobile/src/widgets/live/hazard_report_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'live_fakes.dart';

typedef _Sent = ({HazardKind kind, double lat, double lng, String? note});

void main() {
  const here = (lat: 12.4244, lng: 75.7382);
  late List<_Sent> sent;
  late LivePoint? position;
  late Future<HazardReported> Function(_Sent)? answer;
  HazardSheetResult? result;
  late bool closed;

  setUp(() {
    sent = [];
    position = here;
    answer = null;
    result = null;
    closed = false;
  });

  Future<HazardReported> send(
      {required HazardKind kind,
      required double lat,
      required double lng,
      String? note}) {
    final s = (kind: kind, lat: lat, lng: lng, note: note);
    sent.add(s);
    final custom = answer;
    if (custom != null) return custom(s);
    return Future.value((
      hazard: fakeHazard(id: 'new-1', kind: kind, lat: lat, lng: lng, note: note, mine: true),
      merged: false,
    ));
  }

  Future<void> open(WidgetTester tester,
      {HazardDraft draft = const HazardDraft(), Size size = const Size(390, 844)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                result = await showHazardReportSheet(context,
                    position: () => position, onReport: send, draft: draft);
                closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder kind(HazardKind k) => find.byKey(Key('hazard-kind-${k.wire}'));
  final submit = find.byKey(const Key('hazard-submit'));
  String whereLine(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('hazard-where'))).data!;

  group('what it shows', () {
    testWidgets('the seven kinds, a note with its count, where, and one action',
        (tester) async {
      await open(tester);
      expect(find.text('Report a hazard'), findsOneWidget);
      for (final label in const [
        'Bad stretch',
        'Landslide',
        'Road closed',
        'Waterlogging',
        'Accident',
        'Animals on road',
        'Something else',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.textContaining(RegExp('olice|peed')), findsNothing);
      expect(find.text('0/140'), findsOneWidget);
      expect(whereLine(tester), 'Reporting at your position');
      expect(find.text('Pick on map'), findsOneWidget);
      expect(find.text('Report hazard'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('nothing is chosen at first, and it cannot be sent', (tester) async {
      await open(tester);
      expect(find.text('Choose what it is to report it'), findsOneWidget);
      await tester.tap(submit);
      await tester.pump();
      expect(sent, isEmpty);
      expect(closed, isFalse);
    });

    testWidgets('the chosen kind is filled in lime with dark words', (tester) async {
      const c = FlettraColors.light;
      await open(tester);
      await tester.tap(kind(HazardKind.landslide));
      await tester.pumpAndSettle();
      final box = tester.widget<AnimatedContainer>(find.descendant(
          of: kind(HazardKind.landslide), matching: find.byType(AnimatedContainer)));
      expect((box.decoration! as BoxDecoration).color, c.highlight);
      expect(tester.widget<Text>(find.text('Landslide')).style!.color, c.onHighlight);
      // The others stay outlines with ink words.
      final other = tester.widget<AnimatedContainer>(find.descendant(
          of: kind(HazardKind.accident), matching: find.byType(AnimatedContainer)));
      expect((other.decoration! as BoxDecoration).color, c.surfaceRaised);
      expect(tester.widget<Text>(find.text('Accident')).style!.color, c.ink);
      expect(find.text('Choose what it is to report it'), findsNothing);
    });

    testWidgets('fits a small phone with large text, and scrolls', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showHazardReportSheet(context,
                  position: () => position, onReport: send),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('the note', () {
    testWidgets('counts as it is typed', (tester) async {
      await open(tester);
      await tester.enterText(find.byKey(const Key('hazard-note')), 'One lane open');
      await tester.pump();
      expect(find.text('13/140'), findsOneWidget);
    });

    testWidgets('stops at 140', (tester) async {
      await open(tester);
      await tester.enterText(find.byKey(const Key('hazard-note')), 'x' * 200);
      await tester.pump();
      expect(find.text('140/140'), findsOneWidget);
      final field = tester.widget<TextField>(find.byKey(const Key('hazard-note')));
      expect(field.controller!.text, hasLength(140));
    });

    test('never cuts a character in half, counted as the server counts', () {
      // Each of these is one letter to the eye and two units to the server.
      final kannada = 'ಮಾ' * 80;
      final clipped = HazardNoteLimit.clip(kannada);
      expect(clipped.length, lessThanOrEqualTo(hazardNoteMax));
      expect(clipped.length.isEven, isTrue);
      expect(clipped, 'ಮಾ' * 70);

      final bikes = '🏍️' * 60;
      final some = HazardNoteLimit.clip(bikes);
      expect(some.length, lessThanOrEqualTo(hazardNoteMax));
      expect(some.characters.every((ch) => ch == '🏍️'), isTrue);

      expect(HazardNoteLimit.clip('Short'), 'Short');
      const formatter = HazardNoteLimit();
      final out = formatter.formatEditUpdate(
        TextEditingValue.empty,
        TextEditingValue(
            text: 'y' * 150, selection: const TextSelection.collapsed(offset: 150)),
      );
      expect(out.text, hasLength(140));
      expect(out.selection.baseOffset, 140);
    });
  });

  group('reporting from my position', () {
    testWidgets('sends the kind, the note and where I am, and closes with the report',
        (tester) async {
      await open(tester);
      await tester.tap(kind(HazardKind.landslide));
      await tester.enterText(find.byKey(const Key('hazard-note')), '  One lane open ');
      await tester.pump();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(sent.single,
          (kind: HazardKind.landslide, lat: here.lat, lng: here.lng, note: 'One lane open'));
      expect(closed, isTrue);
      expect(result!.reported!.hazard.id, 'new-1');
      expect(result!.reported!.merged, isFalse);
      expect(result!.placePin, isNull);
    });

    testWidgets('answers the tap with a success haptic once it is sent', (tester) async {
      final haptics = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') haptics.add('${call.arguments}');
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await open(tester);
      await tester.tap(kind(HazardKind.accident));
      await tester.pump();
      haptics.clear();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      // The tap's own light touch, then the success.
      expect(haptics.last, 'HapticFeedbackType.mediumImpact');
    });

    testWidgets('shows it is sending, and takes no second tap', (tester) async {
      final gate = Completer<HazardReported>();
      answer = (_) => gate.future;
      await open(tester);
      await tester.tap(kind(HazardKind.pothole));
      await tester.pump();
      await tester.tap(submit);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Report hazard'), findsNothing);
      await tester.tap(submit, warnIfMissed: false);
      await tester.pump();
      expect(sent, hasLength(1));
      gate.complete((hazard: fakeHazard(id: 'new-1', mine: true), merged: true));
      await tester.pumpAndSettle();
      expect(result!.reported!.merged, isTrue);
    });

    testWidgets("says the server's reason and stays open to try again",
        (tester) async {
      answer = (_) => Future.error(DioException(
            requestOptions: RequestOptions(path: '/road-hazards'),
            type: DioExceptionType.badResponse,
            response: Response(
              requestOptions: RequestOptions(path: '/road-hazards'),
              statusCode: 429,
              data: {
                'message':
                    "You've reported 6 hazards in the last hour. Try again a little later."
              },
            ),
          ));
      await open(tester);
      await tester.tap(kind(HazardKind.pothole));
      await tester.pump();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(
          find.text("You've reported 6 hazards in the last hour. Try again a little later."),
          findsOneWidget);
      expect(closed, isFalse);
      expect(find.text('Report hazard'), findsOneWidget);

      // The second try goes through.
      answer = null;
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(sent, hasLength(2));
      expect(closed, isTrue);
    });

    testWidgets('says so when the server cannot be reached', (tester) async {
      answer = (_) => Future.error(DioException(
          requestOptions: RequestOptions(path: '/road-hazards'),
          type: DioExceptionType.connectionError));
      await open(tester);
      await tester.tap(kind(HazardKind.pothole));
      await tester.pump();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(
          find.text("Couldn't send the report. Check your connection and try again."),
          findsOneWidget);
    });
  });

  group('placing the pin by hand', () {
    testWidgets('with no position, the one action is to place the pin',
        (tester) async {
      position = null;
      await open(tester);
      expect(whereLine(tester), "Your position isn't known. Place the pin on the map.");
      expect(find.text('Pick on map'), findsNothing);
      expect(find.text('Place pin on the map'), findsOneWidget);
      expect(find.text('Report hazard'), findsNothing);

      // What was filled in comes along, to come back to.
      await tester.tap(kind(HazardKind.waterlogging));
      await tester.enterText(find.byKey(const Key('hazard-note')), 'Knee deep');
      await tester.pump();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      expect(result!.reported, isNull);
      expect(result!.placePin!.kind, HazardKind.waterlogging);
      expect(result!.placePin!.note, 'Knee deep');
      expect(result!.placePin!.spot, isNull);
    });

    testWidgets('"Pick on map" is there even when my position is known',
        (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('hazard-pick-on-map')));
      await tester.pumpAndSettle();
      expect(result!.placePin, isNotNull);
      expect(sent, isEmpty);
    });

    testWidgets('back with a spot: it reports there, not where I am', (tester) async {
      const spot = (lat: 12.5, lng: 75.9);
      await open(tester,
          draft: const HazardDraft(
              kind: HazardKind.roadClosed, note: 'Bridge work', spot: spot));
      expect(whereLine(tester), 'Reporting at the spot you picked');
      expect(find.text('Change'), findsOneWidget);
      expect(find.text('3/140'), findsNothing);
      expect(find.text('11/140'), findsOneWidget);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(sent.single,
          (kind: HazardKind.roadClosed, lat: spot.lat, lng: spot.lng, note: 'Bridge work'));
    });

    testWidgets('"Change" goes back to the map with the spot kept', (tester) async {
      const spot = (lat: 12.5, lng: 75.9);
      await open(tester, draft: const HazardDraft(spot: spot));
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      expect(result!.placePin!.spot, spot);
    });

    testWidgets('a spot outside India is refused before it is sent', (tester) async {
      await open(tester,
          draft: const HazardDraft(
              kind: HazardKind.pothole, spot: (lat: 51.5, lng: -0.12)));
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Hazard reports are for roads in India.'), findsOneWidget);
      expect(sent, isEmpty);
      expect(closed, isFalse);
    });

    testWidgets('a position that went stale while the sheet was open is not used',
        (tester) async {
      await open(tester);
      await tester.tap(kind(HazardKind.pothole));
      await tester.pump();
      position = null;
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      expect(find.byKey(const Key('hazard-error')), findsOneWidget);
      expect(find.text('Place pin on the map'), findsOneWidget);
    });
  });

  testWidgets('closing it sends nothing', (tester) async {
    await open(tester);
    await tester.tap(kind(HazardKind.pothole));
    await tester.pump();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(result, isNull);
    expect(sent, isEmpty);
  });

  testWidgets('names its choices and its button for a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    expect(find.bySemanticsLabel('Landslide'), findsOneWidget);
    expect(find.bySemanticsLabel('Something else'), findsOneWidget);
    expect(find.bySemanticsLabel('Report hazard'), findsOneWidget);
    expect(find.bySemanticsLabel('Pick the spot on the map'), findsOneWidget);
    handle.dispose();
  });
}
