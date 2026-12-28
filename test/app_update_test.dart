import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flettra_mobile/src/screens/must_update_screen.dart';
import 'package:flettra_mobile/src/services/app_update.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/app_version.dart';
import 'package:flettra_mobile/src/widgets/update_card.dart';

void main() {
  group('versions', () {
    test('are compared by number, not by letter', () {
      expect(compareAppVersions('1.0.9', '1.0.10'), lessThan(0));
      expect(compareAppVersions('1.0.23', '1.0.23'), 0);
      expect(compareAppVersions('2.0.0', '1.9.99'), greaterThan(0));
      expect(compareAppVersions('1.0.23+34', '1.0.23'), 0);
    });

    test('are not guessed at', () {
      expect(compareAppVersions('1.0', '1.0.1'), isNull);
      expect(compareAppVersions(null, '1.0.1'), isNull);
      expect(compareAppVersions('1.0.1', 'newest'), isNull);
    });

    test('from the server are dropped when they are not versions', () {
      final store = StoreVersion.fromJson(
          {'latest': '1.0.23', 'minimum': 'soon', 'note': '  '});
      expect(store.latest, '1.0.23');
      expect(store.minimum, isNull);
      expect(store.note, isNull);
      expect(StoreVersion.fromJson('nonsense').latest, isNull);
      expect(StoreVersion.fromJson(null).minimum, isNull);
    });
  });

  group('what a rider is told', () {
    const store = StoreVersion(latest: '1.0.23', minimum: '1.0.20');

    test('nothing when up to date or ahead', () {
      expect(updateNeed('1.0.23', store), UpdateNeed.none);
      expect(updateNeed('1.0.24', store), UpdateNeed.none);
    });

    test('an update is available when behind the newest', () {
      expect(updateNeed('1.0.22', store), UpdateNeed.available);
      expect(updateNeed('1.0.20', store), UpdateNeed.available);
    });

    test('they must update when below the oldest that still works', () {
      expect(updateNeed('1.0.19', store), UpdateNeed.required);
    });

    test('nothing when the server has set nothing', () {
      expect(updateNeed('1.0.19', const StoreVersion()), UpdateNeed.none);
    });

    test('never blocked when unsure', () {
      // The install's own version cannot be read.
      expect(updateNeed(null, store), UpdateNeed.none);
      expect(updateNeed('dev', store), UpdateNeed.none);
      // A minimum with nothing in the store to update to.
      expect(updateNeed('1.0.19', const StoreVersion(minimum: '1.0.20')),
          UpdateNeed.none);
      // A minimum above the newest version: the card, not the wall.
      expect(
          updateNeed('1.0.19',
              const StoreVersion(latest: '1.0.23', minimum: '1.0.30')),
          UpdateNeed.available);
    });
  });

  group('"Not now"', () {
    final tapped = DateTime(2026, 12, 29, 9);

    bool snoozed(String latest, DateTime now, {String version = '1.0.23'}) =>
        updateCardSnoozed(
            latest: latest,
            dismissedVersion: version,
            dismissedAt: tapped,
            now: now);

    test('keeps the card away for three days', () {
      expect(snoozed('1.0.23', tapped.add(const Duration(hours: 1))), isTrue);
      expect(snoozed('1.0.23', tapped.add(const Duration(days: 2, hours: 23))),
          isTrue);
      expect(snoozed('1.0.23', tapped.add(const Duration(days: 3))), isFalse);
    });

    test('does not hold for a newer version', () {
      expect(snoozed('1.0.24', tapped.add(const Duration(hours: 1))), isFalse);
    });

    test('does not hide the card for ever after the clock is set back', () {
      expect(snoozed('1.0.23', tapped.subtract(const Duration(days: 30))),
          isFalse);
    });

    test('was never tapped', () {
      expect(
          updateCardSnoozed(
              latest: '1.0.23',
              dismissedVersion: null,
              dismissedAt: null,
              now: tapped),
          isFalse);
    });
  });

  test('the card says which version is ready, and the line if there is one',
      () {
    expect(updateCardWords('1.0.23', null), 'Flettra 1.0.23 is ready.');
    expect(updateCardWords('1.0.23', 'Polls in chat.'),
        'Flettra 1.0.23 is ready. Polls in chat.');
  });

  group('AppUpdate', () {
    late DateTime now;
    late Object? answer;
    late int asked;
    late List<Uri> opened;
    var installed = '1.0.22';
    var storeOpens = true;
    String? store = 'android';

    AppUpdate make() => AppUpdate(
          fetch: (platform) async {
            asked++;
            expect(platform, 'android');
            final a = answer;
            if (a is Exception) throw a;
            return a;
          },
          installedVersion: () async => installed,
          open: (uri) async {
            opened.add(uri);
            return storeOpens;
          },
          clock: () => now,
          store: () => store,
        );

    setUp(() {
      store = 'android';
      SharedPreferences.setMockInitialValues({});
      now = DateTime(2026, 12, 29, 9);
      answer = {'latest': '1.0.23', 'minimum': null, 'note': 'Polls in chat.'};
      asked = 0;
      opened = [];
      installed = '1.0.22';
      storeOpens = true;
    });

    test('shows the card when the store holds a newer version', () async {
      final update = make();
      await update.check();
      expect(update.state.value.showCard, isTrue);
      expect(update.state.value.mustUpdate, isFalse);
      expect(update.state.value.latest, '1.0.23');
      expect(update.state.value.note, 'Polls in chat.');
      expect(update.state.value.installed, '1.0.22');
    });

    test('says nothing when up to date', () async {
      installed = '1.0.23';
      final update = make();
      await update.check();
      expect(update.state.value, const AppUpdateState(installed: '1.0.23'));
    });

    test('says nothing, and does not throw, when the server cannot be reached',
        () async {
      answer = Exception('offline');
      final update = make();
      await update.check();
      expect(update.state.value.need, UpdateNeed.none);
    });

    test('"Not now" hides the card, and it is still hidden on the next launch',
        () async {
      final update = make();
      await update.check();
      await update.notNow();
      expect(update.state.value.showCard, isFalse);

      now = now.add(const Duration(days: 1));
      final next = make();
      await next.check();
      expect(next.state.value.need, UpdateNeed.available);
      expect(next.state.value.showCard, isFalse);
    });

    test('the card comes back after three days, or for a newer version',
        () async {
      final update = make();
      await update.check();
      await update.notNow();

      now = now.add(const Duration(days: 1));
      answer = {'latest': '1.0.24'};
      final newer = make();
      await newer.check();
      expect(newer.state.value.showCard, isTrue);

      answer = {'latest': '1.0.23'};
      now = now.add(const Duration(days: 3));
      final later = make();
      await later.check();
      expect(later.state.value.showCard, isTrue);
    });

    test('a version that must be updated is stopped, online or not', () async {
      installed = '1.0.19';
      answer = {'latest': '1.0.23', 'minimum': '1.0.20'};
      final update = make();
      await update.check();
      expect(update.state.value.mustUpdate, isTrue);
      expect(update.state.value.showCard, isFalse);

      // The next launch has no signal: the kept answer still stops it.
      answer = Exception('offline');
      final offline = make();
      await offline.check();
      expect(offline.state.value.mustUpdate, isTrue);

      // Once updated, the kept answer no longer applies.
      installed = '1.0.23';
      final updated = make();
      await updated.check();
      expect(updated.state.value.need, UpdateNeed.none);
    });

    test('an admin lifting the rule lets the rider back in', () async {
      installed = '1.0.19';
      answer = {'latest': '1.0.23', 'minimum': '1.0.20'};
      final update = make();
      await update.check();
      expect(update.state.value.mustUpdate, isTrue);

      answer = {'latest': '1.0.23', 'minimum': null};
      await update.check();
      expect(update.state.value.mustUpdate, isFalse);
      expect(update.state.value.showCard, isTrue);
    });

    test('coming back to the app asks again only after half an hour',
        () async {
      final update = make();
      await update.check();
      expect(asked, 1);

      now = now.add(const Duration(minutes: 10));
      await update.check(force: false);
      expect(asked, 1);

      now = now.add(const Duration(minutes: 25));
      await update.check(force: false);
      expect(asked, 2);
    });

    test('a rider held at the must-update screen is asked about every time',
        () async {
      answer = {'latest': '1.0.23', 'minimum': '1.0.23'};
      final update = make();
      await update.check();
      expect(update.state.value.mustUpdate, isTrue);

      // The rule is lifted a minute later: coming back lets them in.
      answer = {'latest': '1.0.23'};
      now = now.add(const Duration(minutes: 1));
      await update.check(force: false);
      expect(asked, 2);
      expect(update.state.value.mustUpdate, isFalse);
      expect(update.state.value.showCard, isTrue);
    });

    test('a failed try does not count as having asked', () async {
      answer = Exception('offline');
      final update = make();
      await update.check();
      answer = {'latest': '1.0.23'};
      now = now.add(const Duration(minutes: 1));
      await update.check(force: false);
      expect(asked, 2);
      expect(update.state.value.showCard, isTrue);
    });

    test('opens the Play Store on Android and the App Store on iPhone',
        () async {
      final update = make();
      expect(await update.openStore(), isTrue);
      expect(opened.single.toString(),
          'https://play.google.com/store/apps/details?id=com.flettra.app');

      store = 'ios';
      await update.openStore();
      expect(opened.last.toString(), 'https://apps.apple.com/app/id6803868977');
    });

    test('knows which store this phone uses', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(AppUpdate.platform, 'android');
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(AppUpdate.platform, 'ios');
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      expect(AppUpdate.platform, isNull);
      debugDefaultTargetPlatformOverride = null;
    });

    test('does nothing on a platform with no store', () async {
      store = null;
      final update = make();
      await update.check();
      expect(asked, 0);
      expect(await update.openStore(), isFalse);
    });

    Widget host(UpdateCard card) => MaterialApp(
          theme: AppTheme.light,
          builder: (context, app) =>
              UpdateGate(update: card.update, child: app!),
          home: Scaffold(body: Column(children: [card])),
        );

    testWidgets('the card: Update opens the store, Not now closes it',
        (tester) async {
      final update = make();
      await tester.runAsync(update.check);
      await tester.pumpWidget(host(UpdateCard(update: update)));
      await tester.pumpAndSettle();

      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Flettra 1.0.23 is ready. Polls in chat.'),
          findsOneWidget);
      expect(find.byKey(const Key('must-update-screen')), findsNothing);

      await tester.tap(find.byKey(const Key('update-card-update')));
      await tester.pumpAndSettle();
      expect(opened, hasLength(1));

      await tester.tap(find.byKey(const Key('update-card-not-now')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update-card')), findsNothing);
    });

    testWidgets('the card says so when the store does not open',
        (tester) async {
      storeOpens = false;
      final update = make();
      await tester.runAsync(update.check);
      await tester.pumpWidget(host(UpdateCard(update: update)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('update-card-update')));
      await tester.pumpAndSettle();
      expect(find.text(MustUpdateWords.storeDidNotOpen), findsOneWidget);
    });

    testWidgets('the card takes no room when there is nothing to say',
        (tester) async {
      installed = '1.0.23';
      final update = make();
      await tester.runAsync(update.check);
      await tester.pumpWidget(host(UpdateCard(update: update)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update-card')), findsNothing);
      expect(tester.getSize(find.byType(UpdateCard)).height, 0);
    });

    for (final theme in [AppTheme.light, AppTheme.dark]) {
      testWidgets(
          'must update covers the app and only leads to the store '
          '(${theme.brightness.name})', (tester) async {
        installed = '1.0.19';
        answer = {'latest': '1.0.23', 'minimum': '1.0.20'};
        final update = make();
        await tester.runAsync(update.check);
        var tappedBehind = 0;
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          builder: (context, app) => UpdateGate(update: update, child: app!),
          home: Scaffold(
            body: Center(
              child: TextButton(
                  onPressed: () => tappedBehind++,
                  child: const Text('Behind')),
            ),
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Time to update'), findsOneWidget);
        expect(find.text('You have 1.0.19 · newest is 1.0.23'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // What is underneath cannot be reached.
        await tester.tapAt(tester.getCenter(find.text('Behind')));
        await tester.pump();
        expect(tappedBehind, 0);

        await tester.tap(find.byKey(const Key('must-update-button')));
        await tester.pumpAndSettle();
        expect(opened, hasLength(1));
        expect(find.text('Time to update'), findsOneWidget);
      });
    }

    testWidgets('must update says so when the store does not open',
        (tester) async {
      installed = '1.0.19';
      storeOpens = false;
      answer = {'latest': '1.0.23', 'minimum': '1.0.20'};
      final update = make();
      await tester.runAsync(update.check);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        builder: (context, app) => UpdateGate(update: update, child: app!),
        home: const Scaffold(),
      ));
      await tester.tap(find.byKey(const Key('must-update-button')));
      await tester.pumpAndSettle();
      expect(find.text(MustUpdateWords.storeDidNotOpen), findsOneWidget);
    });
  });
}
