import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/common_fab.dart';
import 'package:flettra_mobile/src/widgets/main_dock.dart';

/// The menu bar: four tabs split two and two around a raised create button.
/// Real DM Sans is loaded so the fit checks measure what a phone would.
Future<void> _loadDmSans() async {
  final loader = FontLoader('DMSans');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/DMSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

void main() {
  setUpAll(_loadDmSans);

  final taps = <int>[];

  Future<void> pump(
    WidgetTester tester, {
    int current = 0,
    Size size = const Size(390, 844),
    double textScale = 1,
    ThemeData? theme,
    bool floating = false,
    Widget? body,
  }) async {
    taps.clear();
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(bottom: 34 * 2);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        extendBody: floating,
        body: body ?? const SizedBox.expand(),
        bottomNavigationBar: MainDock(
          currentIndex: current,
          floating: floating,
          onTab: taps.add,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the four tabs and Create, and reports the selected tab',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, current: 3);

    for (final label in ['Rides', 'Feed', 'Community', 'You']) {
      expect(find.text(label), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        matchesSemantics(
          label: label,
          isButton: true,
          hasTapAction: true,
          hasSelectedState: true,
          isSelected: label == 'You',
          isInMutuallyExclusiveGroup: true,
        ),
      );
    }
    expect(
      tester.getSemantics(find.bySemanticsLabel('Create')),
      matchesSemantics(label: 'Create', isButton: true, hasTapAction: true),
    );

    // Rides and Feed left of Create, Community and You right of it.
    final create = tester.getCenter(find.byType(CommonFab)).dx;
    expect(tester.getCenter(find.text('Feed')).dx, lessThan(create));
    expect(tester.getCenter(find.text('Community')).dx, greaterThan(create));

    await tester.tap(find.text('Feed'));
    expect(taps, [1]);
    semantics.dispose();
  });

  testWidgets('Create opens the Create sheet', (tester) async {
    await pump(tester);
    await tester.tap(find.byType(CommonFab));
    await tester.pumpAndSettle();
    expect(find.text('Create'), findsOneWidget);
    for (final option in ['Post', 'Ride', 'Buddy', 'Group']) {
      expect(find.text(option), findsOneWidget);
    }
  });

  testWidgets('the raised button is whole, tappable and inside the dock',
      (tester) async {
    await pump(tester);
    final dock = tester.getRect(find.byType(MainDock));
    final create = tester.getRect(find.byType(CommonFab));
    expect(create.width, greaterThanOrEqualTo(48));
    expect(create.height, greaterThanOrEqualTo(48));
    // Inside the dock's own box, so nothing clips it and the Scaffold counts
    // it when it pads a list or places a snackbar.
    expect(create.top, greaterThanOrEqualTo(dock.top));
    // Raised: it starts above the pill.
    final pill = tester.getRect(find.byType(Row).first);
    expect(create.top, lessThan(pill.top));
    // The home indicator still has its room below the pill.
    expect(dock.bottom - pill.bottom, greaterThanOrEqualTo(34));
  });

  testWidgets('fits a 360-wide phone at text scale 1.3, light and dark',
      (tester) async {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      for (final current in [0, 2]) {
        await pump(tester,
            current: current,
            size: const Size(360, 740),
            textScale: 1.3,
            theme: theme);
        expect(tester.takeException(), isNull);
        // "Community" is drawn at full size, not scaled down to fit.
        final community = tester.getSize(find.text('Community'));
        expect(community.width, greaterThan(80));
        expect(tester.getRect(find.text('Community')).width,
            closeTo(community.width, 0.5));
        // And it stays inside the screen.
        final rect = tester.getRect(find.text('Community'));
        expect(rect.right, lessThanOrEqualTo(360));
      }
    }
  });

  test('tabs share space evenly when every label fits', () {
    final fit = DockFit.solve(width: 390, labelWidths: [30, 27, 64, 20]);
    expect(fit.widths[0], fit.widths[1]);
    expect(fit.widths[2], fit.widths[3]);
    expect(fit.widths[0], fit.widths[2]);
  });

  test('a long label takes its own width before the gaps shrink', () {
    final roomy = DockFit.solve(width: 390, labelWidths: [39, 35, 83, 26]);
    expect(roomy.widths[2], greaterThanOrEqualTo(83));
    final tight = DockFit.solve(width: 360, labelWidths: [39, 35, 83, 26]);
    expect(tight.widths[2], greaterThanOrEqualTo(83));
    expect(tight.margin, lessThanOrEqualTo(roomy.margin));
  });

  testWidgets('a floating snackbar sits above the create button',
      (tester) async {
    late BuildContext ctx;
    await pump(
      tester,
      floating: true,
      body: Builder(builder: (context) {
        ctx = context;
        return const SizedBox.expand();
      }),
    );
    ScaffoldMessenger.of(ctx)
        .showSnackBar(const SnackBar(content: Text('Saved')));
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byType(SnackBar));
    final create = tester.getRect(find.byType(CommonFab));
    expect(bar.bottom, lessThanOrEqualTo(create.top));
  });
}
