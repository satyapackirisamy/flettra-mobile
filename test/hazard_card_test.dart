import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/road_hazard.dart';
import 'package:flettra_mobile/src/widgets/live/hazard_card.dart';
import 'package:flettra_mobile/src/widgets/live/hazard_pins.dart';
import 'package:flettra_mobile/src/widgets/live/live_banners.dart';
import 'package:flettra_mobile/src/screens/ride_route_screen.dart' show RouteHazardsLine;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show BitmapDescriptor;

import 'live_fakes.dart';

void main() {
  late List<HazardVote> votes;
  late int removals;
  late int closes;

  setUp(() {
    votes = [];
    removals = 0;
    closes = 0;
  });

  Future<void> pumpCard(WidgetTester tester, RoadHazard hazard,
      {bool busy = false, bool readOnly = false, ThemeData? theme}) {
    return tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      home: Scaffold(
        body: Center(
          child: HazardCard(
            hazard: hazard,
            byline: '12 km ahead · ${hazard.mine ? 'You' : hazard.reporterName}, 20 min ago',
            busy: busy,
            onVote: readOnly ? null : votes.add,
            onRemove: readOnly ? null : () => removals++,
            onClose: () => closes++,
          ),
        ),
      ),
    ));
  }

  BoxDecoration decorationOf(WidgetTester tester, Key key) {
    final box = tester.widget<AnimatedContainer>(
        find.descendant(of: find.byKey(key), matching: find.byType(AnimatedContainer)));
    return box.decoration! as BoxDecoration;
  }

  Color labelColor(WidgetTester tester, Key key, String label) => tester
      .widget<Text>(find.descendant(of: find.byKey(key), matching: find.text(label)))
      .style!
      .color!;

  group('a report by someone else', () {
    testWidgets('says what, how far, who, when, and who else saw it', (tester) async {
      await pumpCard(
          tester, fakeHazard(note: 'One lane open', confirmations: 3));
      expect(find.text('Landslide, one lane open'), findsOneWidget);
      expect(find.text('12 km ahead · Vikram, 20 min ago'), findsOneWidget);
      expect(find.text('3 riders confirmed it'), findsOneWidget);
      expect(find.text('Still there'), findsOneWidget);
      expect(find.text('Cleared'), findsOneWidget);
      expect(find.text('Remove report'), findsNothing);
      expect(find.byIcon(Icons.landslide_rounded), findsOneWidget);
    });

    testWidgets('invites the first confirmation', (tester) async {
      await pumpCard(tester, fakeHazard());
      expect(find.text('Be the first to confirm'), findsOneWidget);
      expect(find.text('Landslide'), findsOneWidget);
    });

    testWidgets('the two answers are equal buttons, a full tap target tall',
        (tester) async {
      await pumpCard(tester, fakeHazard());
      final still = tester.getSize(find.byKey(const Key('hazard-still-there')));
      final cleared = tester.getSize(find.byKey(const Key('hazard-cleared')));
      expect(still.width, cleared.width);
      expect(still.height, greaterThanOrEqualTo(48));
      expect(cleared.height, greaterThanOrEqualTo(48));
    });

    testWidgets('each answer says which it is', (tester) async {
      await pumpCard(tester, fakeHazard());
      await tester.tap(find.byKey(const Key('hazard-still-there')));
      await tester.tap(find.byKey(const Key('hazard-cleared')));
      expect(votes, [HazardVote.confirm, HazardVote.clear]);
      await tester.tap(find.byKey(const Key('hazard-card-close')));
      expect(closes, 1);
    });

    testWidgets('my "Still there" is filled in lime, with dark words and a tick',
        (tester) async {
      const c = FlettraColors.light;
      await pumpCard(
          tester, fakeHazard(confirmations: 1, myVote: HazardVote.confirm));
      expect(decorationOf(tester, const Key('hazard-still-there')).color, c.highlight);
      expect(labelColor(tester, const Key('hazard-still-there'), 'Still there'),
          c.onHighlight);
      expect(
          find.descendant(
              of: find.byKey(const Key('hazard-still-there')),
              matching: find.byIcon(Icons.check_rounded)),
          findsOneWidget);
      // The other stays an outline with ink words: lime is never text.
      expect(decorationOf(tester, const Key('hazard-cleared')).color, c.surfaceRaised);
      expect(labelColor(tester, const Key('hazard-cleared'), 'Cleared'), c.ink);
      expect(find.text('1 rider confirmed it'), findsOneWidget);
    });

    testWidgets('my "Cleared" is filled in, and says what happens next',
        (tester) async {
      const c = FlettraColors.light;
      await pumpCard(tester, fakeHazard(confirmations: 2, myVote: HazardVote.clear));
      expect(decorationOf(tester, const Key('hazard-cleared')).color, c.highlight);
      expect(decorationOf(tester, const Key('hazard-still-there')).color,
          c.surfaceRaised);
      expect(find.text('You marked it cleared. It goes once more riders agree.'),
          findsOneWidget);
    });

    testWidgets('the answers wait while one is on its way', (tester) async {
      await pumpCard(tester, fakeHazard(), busy: true);
      await tester.tap(find.byKey(const Key('hazard-still-there')));
      await tester.tap(find.byKey(const Key('hazard-cleared')));
      expect(votes, isEmpty);
    });

    testWidgets('a closed road is drawn in red, the rest in amber', (tester) async {
      const c = FlettraColors.light;
      await pumpCard(tester, fakeHazard(kind: HazardKind.roadClosed));
      expect(tester.widget<Icon>(find.byIcon(Icons.remove_road_rounded)).color, c.bad);
      await pumpCard(tester, fakeHazard(kind: HazardKind.waterlogging));
      expect(tester.widget<Icon>(find.byIcon(Icons.flood_rounded)).color, c.warn);
    });
  });

  group('my own report', () {
    testWidgets('has "Remove report" in place of the two answers', (tester) async {
      await pumpCard(tester, fakeHazard(mine: true, reporterName: 'Me'));
      expect(find.text('Remove report'), findsOneWidget);
      expect(find.text('Still there'), findsNothing);
      expect(find.text('Cleared'), findsNothing);
      expect(find.text('12 km ahead · You, 20 min ago'), findsOneWidget);
      expect(find.text('No one has confirmed it yet'), findsOneWidget);
      await tester.tap(find.byKey(const Key('hazard-remove')));
      expect(removals, 1);
      expect(votes, isEmpty);
    });

    testWidgets('shows who confirmed it', (tester) async {
      await pumpCard(tester, fakeHazard(mine: true, confirmations: 2));
      expect(find.text('2 riders confirmed it'), findsOneWidget);
    });
  });

  testWidgets('with nothing to do it only tells', (tester) async {
    await pumpCard(tester, fakeHazard(confirmations: 1), readOnly: true);
    expect(find.text('1 rider confirmed it'), findsOneWidget);
    expect(find.text('Still there'), findsNothing);
    expect(find.text('Remove report'), findsNothing);
  });

  testWidgets('a long note and large text still fit', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
        child: Scaffold(
          body: Center(
            child: HazardCard(
              hazard: fakeHazard(
                  kind: HazardKind.animals,
                  note: 'Cattle crossing slowly near the bridge after the toll gate, '
                      'both lanes, keep to the left and go slow past the village'),
              byline: '800 m ahead · Vikramaditya, 20 min ago',
              onVote: (_) {},
              onClose: () {},
            ),
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reads as one sentence to a screen reader, with named buttons',
      (tester) async {
    final handle = tester.ensureSemantics();
    await pumpCard(tester, fakeHazard(note: 'One lane open', confirmations: 3));
    expect(
        find.bySemanticsLabel('Landslide, one lane open. '
            '12 km ahead · Vikram, 20 min ago. 3 riders confirmed it'),
        findsOneWidget);
    expect(find.bySemanticsLabel('Still there'), findsOneWidget);
    expect(find.bySemanticsLabel('Cleared'), findsOneWidget);
    expect(find.bySemanticsLabel('Close'), findsOneWidget);
    handle.dispose();
  });

  group('the heads-up banner', () {
    Future<void> pumpBanner(WidgetTester tester,
        {bool closed = false, VoidCallback? onShow, VoidCallback? onDismiss}) {
      return tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: LiveHazardBanner(
            title: closed ? 'Road closed 2 km ahead' : 'Landslide 3 km ahead',
            detail: 'One lane open',
            closed: closed,
            onShow: onShow ?? () {},
            onDismiss: onDismiss ?? () {},
          ),
        ),
      ));
    }

    testWidgets('says what is ahead in amber, and can show it or be closed',
        (tester) async {
      var shown = 0, dismissed = 0;
      await pumpBanner(tester,
          onShow: () => shown++, onDismiss: () => dismissed++);
      const c = FlettraColors.light;
      final title = tester.widget<Text>(find.text('Landslide 3 km ahead'));
      expect(title.style!.color, c.warn);
      expect(find.text('One lane open'), findsOneWidget);
      await tester.tap(find.text('Show'));
      await tester.tap(find.bySemanticsLabel('Dismiss'));
      expect(shown, 1);
      expect(dismissed, 1);
    });

    testWidgets('is red for a closed road', (tester) async {
      await pumpBanner(tester, closed: true);
      const c = FlettraColors.light;
      expect(tester.widget<Text>(find.text('Road closed 2 km ahead')).style!.color, c.bad);
      expect(find.byIcon(Icons.remove_road_rounded), findsOneWidget);
    });
  });

  testWidgets('the route page counts the hazards on the way', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const Scaffold(body: RouteHazardsLine(count: 2)),
    ));
    expect(find.text('2 hazards reported on this route'), findsOneWidget);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const Scaffold(body: RouteHazardsLine(count: 1)),
    ));
    expect(find.text('1 hazard reported on this route'), findsOneWidget);
  });

  group('markers', () {
    test('every kind has an icon of its own', () {
      expect({for (final k in HazardKind.values) hazardIcon(k)},
          hasLength(HazardKind.values.length));
    });

    test('a closed road is red and everything else amber', () {
      const c = FlettraColors.light;
      expect(hazardColors(c, closed: true), (fill: c.bad, wash: c.badWash));
      expect(hazardColors(c, closed: false), (fill: c.warn, wash: c.warnWash));
    });

    test('a report where I stand is drawn above my avatar and beside it',
        () {
      // Above every rider, my own avatar (99) included.
      expect(hazardMarkerZ, greaterThan(99));
      expect(hazardMarkerSelectedZ, greaterThan(hazardMarkerZ));

      const me = (lat: 12.83, lng: 77.40);
      const centre = Offset(0.5, 0.5);
      // Right under me: up and to the right, clear of the avatar.
      final mine = hazardPinAnchor(lat: 12.83, lng: 77.40, me: me, zoom: 15);
      expect(mine.dx, lessThan(0.5));
      expect(mine.dy, greaterThan(0.5));
      // Moved by the same points whether chosen (larger) or not.
      final chosen = hazardPinAnchor(
          lat: 12.83, lng: 77.40, me: me, zoom: 15, selected: true);
      expect((0.5 - chosen.dx) * 52, closeTo(hazardNudge, 0.001));
      expect((0.5 - mine.dx) * 44, closeTo(hazardNudge, 0.001));
      // 500 m on is its own spot at riding zoom, but would sit under me
      // with the whole route in view.
      const ahead = 12.83 + 0.5 / 111.2;
      expect(hazardPinAnchor(lat: ahead, lng: 77.40, me: me, zoom: 15), centre);
      expect(hazardPinAnchor(lat: ahead, lng: 77.40, me: me, zoom: 9),
          isNot(centre));
      // Not knowing where I am, every report sits on its spot.
      expect(hazardPinAnchor(lat: 12.83, lng: 77.40, me: null, zoom: 15),
          centre);
    });

    test('one bitmap per look, however many hazards', () async {
      debugClearHazardPins();
      const c = FlettraColors.light;
      final first = hazardPin(c, closed: false, pixelRatio: 3);
      for (var i = 0; i < 9; i++) {
        expect(identical(hazardPin(c, closed: false, pixelRatio: 3), first), isTrue);
      }
      expect(hazardPinCacheSize, 1);
      expect(await first, isA<BitmapDescriptor>());

      final pins = await HazardPinSet.load(c, pixelRatio: 3);
      // Amber and red, each plain and chosen.
      expect(hazardPinCacheSize, 4);
      final landslide = fakeHazard();
      final closed = fakeHazard(kind: HazardKind.roadClosed);
      expect(identical(pins.of(landslide), await first), isTrue);
      expect(identical(pins.of(landslide), pins.of(closed)), isFalse);
      expect(identical(pins.of(landslide), pins.of(landslide, selected: true)), isFalse);
      expect(identical(pins.of(fakeHazard(kind: HazardKind.pothole)), pins.of(landslide)),
          isTrue);
    });
  });

  group('markers come and go gently', () {
    testWidgets('a new report fades in, and a cleared one fades out before it goes',
        (tester) async {
      final fader = HazardPinFader(
          vsync: const TestVSync(), duration: const Duration(milliseconds: 300));
      addTearDown(fader.dispose);
      final a = fakeHazard(id: 'a');
      final b = fakeHazard(id: 'b');

      fader.sync([a]);
      expect(fader.drawn.single.alpha, 0);
      expect(fader.fading, isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(fader.drawn.single.alpha, inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 200));
      expect(fader.drawn.single.alpha, 1);
      expect(fader.fading, isFalse);

      // 'a' is cleared as 'b' is reported.
      fader.sync([b]);
      expect(fader.drawn, hasLength(2));
      final leaving = fader.drawn.firstWhere((d) => d.hazard.id == 'a');
      expect(leaving.leaving, isTrue);
      expect(leaving.alpha, 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(fader.drawn.firstWhere((d) => d.hazard.id == 'a').alpha,
          inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 200));
      expect([for (final d in fader.drawn) d.hazard.id], ['b']);
      expect(fader.drawn.single.alpha, 1);
      expect(fader.fading, isFalse);
    });

    testWidgets('one that comes back mid-fade stays', (tester) async {
      final fader = HazardPinFader(
          vsync: const TestVSync(), duration: const Duration(milliseconds: 300));
      addTearDown(fader.dispose);
      final a = fakeHazard(id: 'a');
      fader.sync([a], reduced: true);
      fader.sync(const []);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      fader.sync([a]);
      expect(fader.drawn.single.leaving, isFalse);
      await tester.pump(const Duration(milliseconds: 400));
      expect(fader.drawn.single.alpha, 1);
    });

    testWidgets('with reduced motion they snap', (tester) async {
      final fader = HazardPinFader(vsync: const TestVSync());
      addTearDown(fader.dispose);
      final a = fakeHazard(id: 'a');
      fader.sync([a], reduced: true);
      expect(fader.drawn.single.alpha, 1);
      expect(fader.fading, isFalse);
      fader.sync(const [], reduced: true);
      expect(fader.drawn, isEmpty);
      expect(fader.fading, isFalse);
    });

    testWidgets('a changed report keeps its place and takes its new words',
        (tester) async {
      final fader = HazardPinFader(vsync: const TestVSync());
      addTearDown(fader.dispose);
      fader.sync([fakeHazard(id: 'a')], reduced: true);
      fader.sync([fakeHazard(id: 'a', confirmations: 4)], reduced: true);
      expect(fader.drawn.single.hazard.confirmations, 4);
      expect(SchedulerBinding.instance.transientCallbackCount, 0);
    });
  });
}
