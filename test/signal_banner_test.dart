import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/signal_models.dart';
import 'package:flettra_mobile/src/widgets/live/signal_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'signal_fakes.dart';

void main() {
  final now = DateTime(2026, 12, 26, 12);

  Future<void> show(
    WidgetTester tester,
    RideSignal signal, {
    String? where = '2 km ahead of you',
    VoidCallback? onGotIt,
    VoidCallback? onShow,
    bool showButton = true,
    ThemeData? theme,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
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
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SignalBanner(
                  signal: signal,
                  where: where,
                  now: now,
                  onGotIt: onGotIt ?? () {},
                  onShow: showButton ? (onShow ?? () {}) : null,
                ),
              ],
            ),
          ),
        ),
      ),
    ));
  }

  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data!;

  testWidgets('says who, what, where they are from me and how long ago',
      (tester) async {
    await show(tester,
        fakeSignal(at: now.subtract(const Duration(minutes: 2))));
    expect(text(tester, 'signal-banner-title'), 'Arjun: Fuel stop');
    expect(text(tester, 'signal-banner-detail'), '2 km ahead of you · 2 min ago');
    expect(find.byIcon(Icons.local_gas_station_rounded), findsOneWidget);
    expect(find.text('Got it'), findsOneWidget);
    expect(find.text('Show on map'), findsOneWidget);
  });

  testWidgets('says "behind you" for a rider behind', (tester) async {
    await show(tester, fakeSignal(kind: SignalKind.needHelp, senderName: 'Priya', at: now),
        where: '1.5 km behind you');
    expect(text(tester, 'signal-banner-title'), 'Priya: Need help');
    expect(text(tester, 'signal-banner-detail'), '1.5 km behind you · Just now');
  });

  testWidgets('leaves the distance out when it is not known', (tester) async {
    await show(tester, fakeSignal(at: now), where: null);
    expect(text(tester, 'signal-banner-detail'), 'Just now');
  });

  testWidgets('has no "Show on map" when there is nowhere to show',
      (tester) async {
    await show(tester, fakeSignal(at: now), where: null, showButton: false);
    expect(find.text('Show on map'), findsNothing);
    expect(find.text('Got it'), findsOneWidget);
  });

  testWidgets('"Got it" and "Show on map" each do their own thing',
      (tester) async {
    var got = 0, shown = 0;
    await show(tester, fakeSignal(at: now),
        onGotIt: () => got++, onShow: () => shown++);
    await tester.tap(find.byKey(const Key('signal-got-it')));
    await tester.pump(const Duration(milliseconds: 300));
    expect((got, shown), (1, 0));
    await tester.tap(find.byKey(const Key('signal-show-on-map')));
    await tester.pump(const Duration(milliseconds: 300));
    expect((got, shown), (1, 1));
  });

  testWidgets('a newer signal takes the place of the one showing', (tester) async {
    await show(tester, fakeSignal(at: now));
    expect(text(tester, 'signal-banner-title'), 'Arjun: Fuel stop');
    await show(
        tester,
        fakeSignal(
            id: 's-2', kind: SignalKind.regroup, senderName: 'Priya', at: now),
        where: '800 m behind you');
    expect(find.byKey(const Key('signal-banner')), findsOneWidget);
    expect(text(tester, 'signal-banner-title'), 'Priya: Regroup');
    expect(text(tester, 'signal-banner-detail'), '800 m behind you · Just now');
    expect(find.text('Arjun: Fuel stop'), findsNothing);
  });

  for (final (name, theme, c) in [
    ('light', AppTheme.light, FlettraColors.light),
    ('dark', AppTheme.dark, FlettraColors.dark),
  ]) {
    testWidgets('is the dark card with a lime disc in the $name theme',
        (tester) async {
      await show(tester, fakeSignal(at: now), theme: theme);
      final card = tester.widget<Container>(find.byKey(const Key('signal-banner')));
      expect((card.decoration! as BoxDecoration).color, c.strong);
      expect(
          tester.widget<Text>(find.byKey(const Key('signal-banner-title'))).style!.color,
          c.onStrong);
      final icon = tester.widget<Icon>(find.byIcon(Icons.local_gas_station_rounded));
      expect(icon.color, c.onHighlight);
      final disc = tester.widget<Container>(find
          .ancestor(of: find.byIcon(Icons.local_gas_station_rounded),
              matching: find.byType(Container))
          .first);
      expect((disc.decoration! as BoxDecoration).color, c.highlight);
      // "Got it" is the lime fill with dark words: never lime words.
      expect(tester.widget<Text>(find.text('Got it')).style!.color, c.onHighlight);
      expect(tester.widget<Text>(find.text('Show on map')).style!.color, c.onStrong);
      expect(tester.takeException(), isNull);
    });

    testWidgets('fits a 320 by 568 phone at 1.3 text size in the $name theme',
        (tester) async {
      await show(
          tester,
          fakeSignal(
              kind: SignalKind.slowDown, senderName: 'Karthikeyan', at: now),
          where: '12 km behind you',
          theme: theme,
          size: const Size(320, 568),
          textScale: 1.3);
      expect(tester.takeException(), isNull);
      final card = tester.getRect(find.byKey(const Key('signal-banner')));
      expect(card.right, lessThanOrEqualTo(320));
      for (final key in const ['signal-got-it', 'signal-show-on-map']) {
        final button = tester.getRect(find.byKey(Key(key)));
        expect(button.height, greaterThanOrEqualTo(48));
        expect(card.contains(button.topLeft) && card.contains(button.bottomRight),
            isTrue);
      }
    });
  }

  testWidgets('is announced to a screen reader as one line, with two buttons',
      (tester) async {
    final handle = tester.ensureSemantics();
    await show(tester, fakeSignal(at: now));
    expect(
        find.bySemanticsLabel('Arjun: Fuel stop. 2 km ahead of you. Just now'),
        findsOneWidget);
    final node = tester.getSemantics(
        find.bySemanticsLabel('Arjun: Fuel stop. 2 km ahead of you. Just now'));
    expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
    expect(find.bySemanticsLabel('Got it'), findsOneWidget);
    expect(find.bySemanticsLabel('Show on map'), findsOneWidget);
    handle.dispose();
  });
}
