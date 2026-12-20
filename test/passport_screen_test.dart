import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flettra_mobile/src/screens/passport_screen.dart';
import 'package:flettra_mobile/src/services/api_passport.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/rides_changed.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/widgets/passport/stamp_badge.dart';
import 'package:flettra_mobile/src/widgets/passport/stamp_sheet.dart';
import 'package:flettra_mobile/src/widgets/skeleton.dart';

import 'passport_fakes.dart';

/// Tall enough that the whole page is built, so a test can look for anything
/// on it without scrolling.
const _tall = Size(390, 2800);

/// Every earned stamp of the default rider, as already seen on this phone.
const _allSeen = ['first_ride', 'khardung_la', 'km_1000', 'madikeri'];

Future<void> _pump(
  WidgetTester tester, {
  Size size = _tall,
  double textScale = 1,
  bool reduceMotion = false,
  String? firstName,
  PassportShare? share,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
        disableAnimations: reduceMotion,
      ),
      child: child!,
    ),
    home: PassportScreen(firstName: firstName, share: share),
  ));
}

/// The stamp tile that shows [name].
Finder _tile(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(StampTile));

StampBadge _badgeOf(WidgetTester tester, String name) => tester.widget(
    find.descendant(of: _tile(name), matching: find.byType(StampBadge)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late PassportServer server;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'user_id': 'u1'});
    SharedPreferences.setMockInitialValues({seenKey(): _allSeen});
    ApiService.wakeRetryPause = Duration.zero;
    server = PassportServer();
    ApiService.debugAdapter = server;
  });

  tearDown(() {
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
  });

  group('the page', () {
    testWidgets('while it loads it is its own skeleton, with nothing to share',
        (tester) async {
      server.hold = Completer<void>();
      await _pump(tester);
      await tester.pump();

      expect(find.text('Ride passport'), findsOneWidget);
      expect(find.byType(SkeletonGroup), findsOneWidget);
      expect(find.bySemanticsLabel('Loading your passport'), findsOneWidget);
      expect(find.text('Share passport'), findsNothing);
      expect(find.text('Earn a stamp to share'), findsNothing);

      server.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(SkeletonGroup), findsNothing);
      expect(find.text('Stamps'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the totals, the stamps, the milestones and what is left',
        (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();

      // Two tiles.
      expect(find.text('Stamps'), findsOneWidget);
      expect(find.text('4'), findsWidgets);
      expect(find.text('of 14'), findsOneWidget);
      expect(find.text('Ridden'), findsOneWidget);
      expect(find.text('3,240 km'), findsOneWidget);
      expect(find.text('route length of 6 completed rides'), findsOneWidget);

      // Earned, and what the stamps rest on.
      expect(find.text('Earned'), findsOneWidget);
      expect(find.text('From rides you completed on Flettra'), findsOneWidget);
      for (final name in ['Khardung La', '1,000 km', 'Madikeri, Coorg', 'First ride']) {
        expect(_tile(name), findsOneWidget, reason: name);
        expect(_badgeOf(tester, name).earned, isTrue, reason: name);
      }
      expect(find.text('5,359 m'), findsOneWidget);
      expect(find.text('Nov 2026'), findsOneWidget);
      expect(find.text('Oct 2026'), findsOneWidget);
      expect(find.text('Aug 2026'), findsOneWidget);

      // Milestones still to reach, with progress where it can be counted.
      expect(find.text('Milestones'), findsOneWidget);
      expect(find.text('2 of 6'), findsOneWidget);
      expect(find.text('5,000 km'), findsOneWidget);
      expect(find.text('3,240 of 5,000 km'), findsOneWidget);
      expect(find.text('2 of 5 states'), findsOneWidget);
      expect(find.text('1 of 5 rides hosted'), findsOneWidget);
      expect(find.text('Completed a ride in the monsoon'), findsOneWidget);
      expect(find.byType(StampProgressBar), findsNWidgets(3));

      // Still to ride.
      expect(find.text('Still to ride'), findsOneWidget);
      expect(find.text('6 places'), findsOneWidget);
      for (final chip in ['All', 'North', 'South', 'West', 'East', 'Northeast', 'Central']) {
        expect(find.text(chip), findsOneWidget, reason: chip);
      }
      for (final name in ['Gokarna', 'Jaisalmer', 'Konark', 'Pachmarhi', 'Pangong Tso', 'Tawang']) {
        expect(_badgeOf(tester, name).earned, isFalse, reason: name);
      }
      expect(find.text('Not yet'), findsNWidgets(6));
      expect(find.byIcon(Icons.lock_outline_rounded), findsNWidgets(10));

      expect(find.text('Share passport'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('earned stamps run newest first, three to a row',
        (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();

      final pass = tester.getCenter(_tile('Khardung La'));
      final km = tester.getCenter(_tile('1,000 km'));
      final hill = tester.getCenter(_tile('Madikeri, Coorg'));
      final first = tester.getCenter(_tile('First ride'));
      expect(pass.dx < km.dx && km.dx < hill.dx, isTrue);
      expect(tester.getTopLeft(_tile('Khardung La')).dy,
          tester.getTopLeft(_tile('Madikeri, Coorg')).dy);
      expect(first.dy, greaterThan(pass.dy));
      expect(first.dx, closeTo(pass.dx, 0.5));
    });

    testWidgets('each kind of stamp carries its own picture', (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();
      Finder icon(String name, IconData data) =>
          find.descendant(of: _tile(name), matching: find.byIcon(data));

      expect(icon('Khardung La', Icons.terrain_rounded), findsOneWidget);
      expect(icon('Madikeri, Coorg', Icons.forest_rounded), findsOneWidget);
      expect(icon('1,000 km', Icons.route_rounded), findsOneWidget);
      expect(icon('First ride', Icons.flag_rounded), findsOneWidget);
      expect(stampIcon('coast', 'gokarna'), Icons.beach_access_rounded);
      expect(stampIcon('pass', 'x'), Icons.terrain_rounded);
      expect(stampIcon('hill_station', 'x'), Icons.forest_rounded);
      expect(stampIcon('milestone', 'km_25000'), Icons.route_rounded);
      // Something this app has never heard of still gets a picture.
      expect(stampIcon('crater', 'x'), Icons.place_rounded);
      expect(stampIcon('milestone', 'something_new'), Icons.verified_rounded);
    });

    testWidgets('the lime is the fill of an earned stamp, never its ink',
        (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();
      const c = FlettraColors.light;

      final earnedIcon = tester.widget<Icon>(find.descendant(
          of: _tile('Khardung La'), matching: find.byIcon(Icons.terrain_rounded)));
      expect(earnedIcon.color, c.onHighlight);
      final lockedIcon = tester.widget<Icon>(find.descendant(
          of: _tile('Gokarna'), matching: find.byIcon(Icons.lock_outline_rounded)));
      expect(lockedIcon.color, c.ink3);

      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        expect(text.style?.color, isNot(c.highlight),
            reason: '"${text.data}" is written in lime');
      }
      // The button is the lime fill with dark words.
      final label = tester.widget<Text>(find.text('Share passport'));
      expect(label.style?.color, c.onHighlight);
    });

    testWidgets('with no stamps it says how to start, and sharing is off',
        (tester) async {
      server.passport = passportJson(earned: [], kmRidden: 0, rides: 0);
      var shared = 0;
      await _pump(tester, share: (_, __, ___, ____) async => shared++);
      await tester.pumpAndSettle();

      expect(find.text('Complete your first ride to start your passport'),
          findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('0 km'), findsOneWidget);
      expect(find.text('no completed rides yet'), findsOneWidget);
      expect(find.text('From rides you completed on Flettra'), findsNothing);
      // Everything is still there to look through.
      expect(find.text('Still to ride'), findsOneWidget);
      expect(find.text('8 places'), findsOneWidget);
      expect(find.text('0 of 6'), findsOneWidget);

      expect(find.text('Share passport'), findsNothing);
      expect(find.text('Earn a stamp to share'), findsOneWidget);
      await tester.tap(find.text('Earn a stamp to share'));
      await tester.pumpAndSettle();
      expect(shared, 0);
      expect(server.calls, isNot(contains('GET /users/profile')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('one completed ride is said in the singular', (tester) async {
      server.passport = passportJson(
        earned: [earnedJson('first_ride', '2026-08-01T06:30:00.000Z')],
        kmRidden: 155,
        rides: 1,
      );
      SharedPreferences.setMockInitialValues({seenKey(): ['first_ride']});
      await _pump(tester);
      await tester.pumpAndSettle();
      expect(find.text('155 km'), findsOneWidget);
      expect(find.text('route length of 1 completed ride'), findsOneWidget);
    });

    testWidgets('a failed load says so, and "Try again" loads it',
        (tester) async {
      server.failures = 1;
      await _pump(tester);
      await tester.pumpAndSettle();

      expect(find.text("Couldn't load your passport"), findsOneWidget);
      expect(find.text('Check your connection and try again.'), findsOneWidget);
      expect(find.text('Share passport'), findsNothing);
      expect(find.text('Stamps'), findsNothing);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't load your passport"), findsNothing);
      expect(find.text('Khardung La'), findsOneWidget);
      expect(find.text('Share passport'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a refresh that fails leaves the stamps where they are',
        (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();
      server.failures = 1;
      notifyRidesChanged();
      await tester.pumpAndSettle();

      expect(server.passportCalls, 2);
      expect(find.text("Couldn't load your passport"), findsNothing);
      expect(find.text('Khardung La'), findsOneWidget);
    });

    testWidgets('pulling down asks the server again', (tester) async {
      await _pump(tester, size: const Size(390, 844));
      await tester.pumpAndSettle();
      expect(server.passportCalls, 1);

      await tester.drag(find.text('Stamps'), const Offset(0, 320));
      await tester.pumpAndSettle();
      expect(server.passportCalls, 2);
      // The second request names the catalogue the phone already holds.
      expect(server.askedWithVersion.last, catalogVersion);
      expect(find.text('Khardung La'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('filtering by zone', () {
    testWidgets('a chip narrows "Still to ride" and "All" brings it back',
        (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.text('North'));
      await tester.pumpAndSettle();
      expect(_tile('Pangong Tso'), findsOneWidget);
      for (final name in ['Gokarna', 'Jaisalmer', 'Konark', 'Pachmarhi', 'Tawang']) {
        expect(find.text(name), findsNothing, reason: name);
      }
      // The earned stamps are not part of the filter.
      expect(_tile('Madikeri, Coorg'), findsOneWidget);
      // The count in the heading is of everything left, not of the filter.
      expect(find.text('6 places'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      // The chips run off the side of a phone and scroll sideways.
      await tester.ensureVisible(find.text('Northeast'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Northeast'));
      await tester.pumpAndSettle();
      expect(_tile('Tawang'), findsOneWidget);
      expect(find.text('Pangong Tso'), findsNothing);

      await tester.ensureVisible(find.text('All'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(find.text('Not yet'), findsNWidgets(6));
    });

    testWidgets('a zone with every stamp earned says so', (tester) async {
      server.passport = passportJson(earned: [
        earnedJson('khardung_la', '2026-12-14T06:30:00.000Z'),
        earnedJson('pangong_tso', '2026-12-15T06:30:00.000Z'),
      ]);
      await _pump(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('North'));
      await tester.pumpAndSettle();

      expect(
          find.text('Nothing left to ride here. You hold every place stamp '
              'in the North.'),
          findsOneWidget);
      expect(find.text('Not yet'), findsNothing);
    });

    testWidgets('each chip is a button that says what is left there',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('North, 1 place to ride'), findsOneWidget);
      expect(find.bySemanticsLabel('All'), findsOneWidget);
      expect(
          tester.getSize(find.bySemanticsLabel('North, 1 place to ride')).height,
          greaterThanOrEqualTo(44));
      handle.dispose();
    });
  });

  group('new stamps', () {
    testWidgets('a passport never opened before marks every stamp new, once',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      await _pump(tester);
      await tester.pumpAndSettle();
      expect(find.text('New'), findsNWidgets(4));
      expect(find.byType(StampPress), findsNWidgets(4));

      // It remembers them as seen.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(seenKey()), _allSeen);

      // Opened again: nothing is new.
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester);
      await tester.pumpAndSettle();
      expect(find.text('New'), findsNothing);
      expect(find.byType(StampPress), findsNothing);
    });

    testWidgets('only the stamp earned since the last visit is marked',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        seenKey(): ['first_ride', 'km_1000', 'madikeri'],
      });
      await _pump(tester);
      await tester.pumpAndSettle();

      expect(find.text('New'), findsOneWidget);
      expect(
          find.descendant(of: _tile('Khardung La'), matching: find.text('New')),
          findsOneWidget);
      expect(
          find.descendant(
              of: _tile('Khardung La'), matching: find.byType(StampPress)),
          findsOneWidget);
      // A locked stamp is never new.
      expect(
          find.descendant(of: _tile('Gokarna'), matching: find.text('New')),
          findsNothing);
    });

    testWidgets('the press plays once: it starts large and settles at rest',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        seenKey(): ['first_ride', 'km_1000', 'madikeri'],
      });
      await _pump(tester);
      // The page arrives; the press has not started yet.
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final press = find.descendant(
          of: _tile('Khardung La'), matching: find.byType(StampPress));
      expect(press, findsOneWidget);
      Opacity fade() => tester.widget(
          find.descendant(of: press, matching: find.byType(Opacity)).first);
      expect(fade().opacity, 0);

      await tester.pump(StampPress.lead + const Duration(milliseconds: 120));
      expect(fade().opacity, greaterThan(0));
      final mid = tester.getSize(
          find.descendant(of: press, matching: find.byType(StampBadge)));
      expect(mid, const Size.square(StampTile.badgeSize));

      await tester.pumpAndSettle();
      expect(fade().opacity, 1);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('with reduced motion the stamp is simply there, still marked',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        seenKey(): ['first_ride', 'km_1000', 'madikeri'],
      });
      await _pump(tester, reduceMotion: true);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final press = find.descendant(
          of: _tile('Khardung La'), matching: find.byType(StampPress));
      expect(press, findsOneWidget);
      expect(find.descendant(of: press, matching: find.byType(Opacity)),
          findsNothing);
      expect(find.descendant(of: press, matching: find.byType(Transform)),
          findsNothing);
      expect(find.text('New'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a stamp that arrives while the page is open is marked too',
        (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();
      expect(find.text('New'), findsNothing);

      server.passport = passportJson(earned: [
        earnedJson('gokarna', '2026-12-19T06:30:00.000Z',
            rideId: 'ride-9', rideTitle: 'Coast run'),
        ...(passportJson()['earned'] as List).cast<Map<String, dynamic>>(),
      ]);
      notifyRidesChanged();
      await tester.pumpAndSettle();

      expect(find.text('New'), findsOneWidget);
      expect(find.descendant(of: _tile('Gokarna'), matching: find.text('New')),
          findsOneWidget);
      expect(_badgeOf(tester, 'Gokarna').earned, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(seenKey()), contains('gokarna'));
    });
  });

  group('the stamp sheet', () {
    testWidgets('an earned pass: where, how high, when and on which ride',
        (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();
      await tester.tap(_tile('Khardung La'));
      await tester.pumpAndSettle();

      final sheet = find.byType(StampSheet);
      Finder inSheet(String text) =>
          find.descendant(of: sheet, matching: find.text(text));
      expect(sheet, findsOneWidget);
      expect(inSheet('Khardung La'), findsOneWidget);
      expect(inSheet('Ladakh · Mountain pass'), findsOneWidget);
      expect(inSheet('The pass above Leh on the road to Nubra.'), findsOneWidget);
      expect(inSheet('5,359 m'), findsOneWidget);
      expect(inSheet('Signposted 5,602 m; surveys give about 5,359 m.'),
          findsOneWidget);
      expect(inSheet('Earned on 14 Dec 2026 · Ride to Leh'), findsOneWidget);
      expect(inSheet('Location confirmed during the ride'), findsOneWidget);
      expect(inSheet('From rides you completed on Flettra'), findsOneWidget);
      expect(inSheet('Permit needed to ride here'), findsNothing);
      expect(find.descendant(of: sheet, matching: find.byIcon(Icons.chevron_right_rounded)),
          findsOneWidget);
      final badge = tester.widget<StampBadge>(
          find.descendant(of: sheet, matching: find.byType(StampBadge)));
      expect(badge.size, 96);
      expect(badge.earned, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an earned stamp whose ride is gone has no ride to open',
        (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();
      await tester.tap(_tile('Madikeri, Coorg'));
      await tester.pumpAndSettle();

      final sheet = find.byType(StampSheet);
      expect(find.descendant(of: sheet, matching: find.text('Earned on 5 Oct 2026')),
          findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.byIcon(Icons.chevron_right_rounded)),
          findsNothing);
      // Not confirmed on the live map, so it does not say it was.
      expect(find.text('Location confirmed during the ride'), findsNothing);
      expect(find.descendant(of: sheet, matching: find.text('Karnataka · Hill station')),
          findsOneWidget);
    });

    testWidgets('a locked place that a ride only has to cross, with a permit',
        (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();
      await tester.tap(_tile('Pangong Tso'));
      await tester.pumpAndSettle();

      expect(find.text('Complete a ride that crosses it to earn it'),
          findsOneWidget);
      expect(find.text('Permit needed to ride here'), findsOneWidget);
      expect(find.text('4,225 m'), findsOneWidget);
      expect(find.text('Elevation is the lake surface.'), findsOneWidget);
      expect(find.text('Ladakh · Lake'), findsOneWidget);
      expect(find.textContaining('Earned on'), findsNothing);
      final badge = tester.widget<StampBadge>(find.descendant(
          of: find.byType(StampSheet), matching: find.byType(StampBadge)));
      expect(badge.earned, isFalse);
    });

    testWidgets('a locked place a ride has to end at, with no elevation',
        (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();
      await tester.tap(_tile('Gokarna'));
      await tester.pumpAndSettle();

      expect(find.text('Complete a ride that ends here to earn it'),
          findsOneWidget);
      expect(find.text('Karnataka · Coast'), findsOneWidget);
      expect(find.text('Permit needed to ride here'), findsNothing);
      expect(
          find.descendant(
              of: find.byType(StampSheet),
              matching: find.byIcon(Icons.height_rounded)),
          findsNothing);
    });

    testWidgets('a milestone still to reach shows its rule and its progress',
        (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('5,000 km'));
      await tester.pumpAndSettle();

      final sheet = find.byType(StampSheet);
      Finder inSheet(String text) =>
          find.descendant(of: sheet, matching: find.text(text));
      expect(inSheet('5,000 km'), findsOneWidget);
      expect(inSheet('Milestone'), findsOneWidget);
      expect(inSheet('5,000 km of completed rides'), findsOneWidget);
      expect(inSheet('Not earned yet'), findsOneWidget);
      expect(inSheet('3,240 of 5,000 km'), findsOneWidget);
      final bar = tester.widget<StampProgressBar>(
          find.descendant(of: sheet, matching: find.byType(StampProgressBar)));
      expect(bar.fraction, closeTo(0.648, 0.0001));
    });

    testWidgets('a new stamp is marked in its sheet as well', (tester) async {
      SharedPreferences.setMockInitialValues({
        seenKey(): ['first_ride', 'km_1000', 'madikeri'],
      });
      await _pump(tester);
      await tester.pumpAndSettle();
      await tester.tap(_tile('Khardung La'));
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: find.byType(StampSheet), matching: find.text('New')),
          findsOneWidget);
    });

    testWidgets('tapping the "Earned on" line closes the sheet and opens the ride',
        (tester) async {
      final opened = <String>[];
      final stamp = earnedStamps(Passport.fromJson(passportJson())!).first;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showStampSheet(context, stamp: stamp, onOpenRide: opened.add),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Earned on 14 Dec 2026 · Ride to Leh'));
      await tester.pumpAndSettle();

      expect(opened, ['ride-1']);
      expect(find.byType(StampSheet), findsNothing);
    });

    testWidgets('where the ride is not the reader\'s to open, the line is plain',
        (tester) async {
      final stamp = earnedStamps(Passport.fromJson(passportJson())!).first;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: StampSheet(stamp: stamp)),
      ));
      expect(find.text('Earned on 14 Dec 2026 · Ride to Leh'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
      await tester.tap(find.text('Earned on 14 Dec 2026 · Ride to Leh'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('sharing', () {
    testWidgets('"Share passport" hands over the passport and the first name',
        (tester) async {
      final shared = <(Passport, String?, Rect?)>[];
      await _pump(tester,
          share: (_, passport, name, origin) async =>
              shared.add((passport, name, origin)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Share passport'));
      await tester.pumpAndSettle();

      expect(shared, hasLength(1));
      expect(shared.single.$1.totals.stamps, 4);
      // The page was not told the name, so it read the profile.
      expect(shared.single.$2, 'Asha');
      expect(server.calls, contains('GET /users/profile'));
      // The share sheet is anchored to the button.
      expect(shared.single.$3, isNotNull);
      expect(shared.single.$3!.width, greaterThan(200));
    });

    testWidgets('a name the page was given is used as it is', (tester) async {
      String? name;
      await _pump(tester,
          firstName: 'Vikram', share: (_, __, given, ___) async => name = given);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share passport'));
      await tester.pumpAndSettle();

      expect(name, 'Vikram');
      expect(server.calls, isNot(contains('GET /users/profile')));
    });

    testWidgets('with no name to be had it still shares', (tester) async {
      server.profile = {'id': 'u1'};
      var shared = 0;
      String? name = 'unset';
      await _pump(tester, share: (_, __, given, ___) async {
        shared++;
        name = given;
      });
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share passport'));
      await tester.pumpAndSettle();
      expect(shared, 1);
      expect(name, isNull);
    });

    testWidgets('a second tap while the picture is being made does nothing',
        (tester) async {
      final gate = Completer<void>();
      var shared = 0;
      await _pump(tester, firstName: 'Asha', share: (_, __, ___, ____) {
        shared++;
        return gate.future;
      });
      await tester.pumpAndSettle();

      await tester.tap(find.text('Share passport'));
      await tester.pump();
      await tester.tap(find.text('Share passport'));
      await tester.pump();
      expect(shared, 1);

      gate.complete();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share passport'));
      await tester.pumpAndSettle();
      expect(shared, 2);
    });
  });

  group('at every text size', () {
    for (final scale in [0.85, 1.0, 1.3, 2.0, 3.0]) {
      testWidgets('nothing overflows on a small phone at $scale',
          (tester) async {
        SharedPreferences.setMockInitialValues({});
        await _pump(tester, size: const Size(320, 568), textScale: scale);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Down through the whole page, a screen at a time.
        final list = find.byType(ListView);
        for (var i = 0; i < 40; i++) {
          await tester.drag(list, const Offset(0, -380));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'screen $i');
        }
        expect(find.textContaining('Tawang'), findsOneWidget);
      });
    }

    testWidgets('large text moves the grid to two across', (tester) async {
      await _pump(tester, textScale: 2.0);
      await tester.pumpAndSettle();
      final pass = tester.getCenter(_tile('Khardung La'));
      final km = tester.getCenter(_tile('1,000 km'));
      final hill = tester.getCenter(_tile('Madikeri, Coorg'));
      expect(km.dx, greaterThan(pass.dx));
      expect(hill.dy, greaterThan(pass.dy));
      expect(hill.dx, closeTo(pass.dx, 0.5));
    });

    for (final scale in [0.85, 2.0, 3.0]) {
      testWidgets('the sheets fit at $scale', (tester) async {
        await _pump(tester, size: const Size(320, 900), textScale: scale);
        await tester.pumpAndSettle();
        for (final name in ['Khardung La', 'Pangong Tso']) {
          await tester.scrollUntilVisible(_tile(name), 200,
              scrollable: find.byType(Scrollable).first);
          await tester.pumpAndSettle();
          await tester.tap(_tile(name));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: name);
          await tester.tapAt(const Offset(160, 10));
          await tester.pumpAndSettle();
          expect(find.byType(StampSheet), findsNothing, reason: name);
        }
      });
    }

    testWidgets('the share button and the disabled one fit at 3.0',
        (tester) async {
      await _pump(tester, size: const Size(320, 568), textScale: 3.0);
      await tester.pumpAndSettle();
      expect(find.text('Share passport'), findsOneWidget);
      expect(tester.takeException(), isNull);

      server.passport = passportJson(earned: [], kmRidden: 0, rides: 0);
      notifyRidesChanged();
      await tester.pumpAndSettle();
      expect(find.text('Earn a stamp to share'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('for a screen reader', () {
    testWidgets('tiles, stamps and the button say what they are',
        (tester) async {
      final handle = tester.ensureSemantics();
      SharedPreferences.setMockInitialValues({
        seenKey(): ['first_ride', 'km_1000', 'madikeri'],
      });
      await _pump(tester);
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('4 stamps of 14'), findsOneWidget);
      expect(
          find.bySemanticsLabel(
              '3,240 km ridden, route length of 6 completed rides'),
          findsOneWidget);
      expect(find.bySemanticsLabel('Khardung La, earned Dec 2026. New'),
          findsOneWidget);
      expect(find.bySemanticsLabel('Gokarna, not earned yet'), findsOneWidget);
      expect(
          find.bySemanticsLabel(RegExp(
              r'^5,000 km, not earned yet\. 5,000 km of completed rides\. '
              r'3,240 of 5,000 km$')),
          findsOneWidget);
      expect(
          tester.getSemantics(find.bySemanticsLabel('Share passport')),
          matchesSemantics(
            label: 'Share passport',
            isButton: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true,
          ));
      handle.dispose();
    });
  });
}
