import 'dart:io';

import 'package:flettra_mobile/src/screens/ride_list_screen.dart';
import 'package:flettra_mobile/src/theme/app_spacing.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/widgets/sliding_segments.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The sliding filter control: one track, one thumb, and the three filters
/// on Home that use it.
///
/// The real DM Sans files are loaded so widths are the widths a phone would
/// measure; the default test font is a row of squares, far wider than text.

Future<void> _loadDmSans() async {
  final loader = FontLoader('DMSans');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/DMSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

const _filters = [
  SlidingSegment(value: 'all', label: 'All', count: 13),
  SlidingSegment(value: 'mine', label: 'My rides', count: 11),
  SlidingSegment(
      value: 'ongoing', label: 'Ongoing', count: 3, dot: Color(0xFF1B7F4B)),
];

/// The control on a page of its own, holding its choice as Home does.
class _Host extends StatefulWidget {
  const _Host({required this.onChanged, this.segments = _filters});

  final ValueChanged<String> onChanged;
  final List<SlidingSegment<String>> segments;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  String _picked = 'all';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          children: [
            SlidingSegments<String>(
              segments: widget.segments,
              selected: _picked,
              onChanged: (v) {
                widget.onChanged(v);
                setState(() => _picked = v);
              },
            ),
            // What the choice filters: it must change on the tap.
            Text('showing $_picked', key: const Key('shown')),
          ],
        ),
      ),
    );
  }
}

Future<List<String>> _pump(
  WidgetTester tester, {
  ThemeData? theme,
  double width = 390,
  double textScale = 1,
  bool reduced = false,
  TextDirection direction = TextDirection.ltr,
  List<SlidingSegment<String>> segments = _filters,
}) async {
  tester.view.physicalSize = Size(width, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final picked = <String>[];
  await tester.pumpWidget(MaterialApp(
    theme: theme ?? AppTheme.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
        disableAnimations: reduced,
      ),
      child: Directionality(textDirection: direction, child: child!),
    ),
    home: _Host(onChanged: picked.add, segments: segments),
  ));
  await tester.pump();
  return picked;
}

Rect _thumb(WidgetTester tester) =>
    tester.getRect(find.byKey(SlidingSegments.thumbKey));

Rect _segment(WidgetTester tester, String value) =>
    tester.getRect(find.byKey(SlidingSegments.segmentKey(value)));

Rect _track(WidgetTester tester) => tester.getRect(find
    .ancestor(
        of: find.byKey(SlidingSegments.thumbKey),
        matching: find.byType(Container))
    .first);

/// The middle of the [index]th of [of] slots on the track, from the left:
/// inside its 1 pt border and 4 pt of padding.
double _slot(WidgetTester tester, int index, {int of = 3}) {
  final inner = _track(tester).deflate(5);
  return inner.left + (index + 0.5) * inner.width / of;
}

Color _colorOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style!.color!;

/// How much a label was scaled down to fit: 1 when it was not.
double _scaleOf(WidgetTester tester, String text) {
  final box = tester.renderObject<RenderBox>(find.text(text));
  final drawn = MatrixUtils.transformRect(
      box.getTransformTo(null), Offset.zero & box.size);
  return drawn.height / box.size.height;
}

void main() {
  setUpAll(_loadDmSans);

  group('the thumb', () {
    testWidgets('sits under the chosen segment, inside the track',
        (tester) async {
      await _pump(tester);
      final thumb = _thumb(tester);
      expect(thumb.center.dx, closeTo(_slot(tester, 0), 0.01));
      // It fills its slot of the track, top to bottom.
      expect(thumb.height, _track(tester).height - 10);
      // One track across the page, three equal segments on it.
      final widths = [
        for (final v in ['all', 'mine', 'ongoing']) _segment(tester, v).width,
      ];
      expect(widths[0], closeTo(widths[1], 0.01));
      expect(widths[1], closeTo(widths[2], 0.01));
      expect(widths.reduce((a, b) => a + b), closeTo(390 - 2 * 16, 0.01));
      // The labels keep their order.
      expect(tester.getCenter(find.text('All')).dx,
          lessThan(tester.getCenter(find.text('My rides')).dx));
      expect(tester.getCenter(find.text('My rides')).dx,
          lessThan(tester.getCenter(find.text('Ongoing')).dx));
    });

    testWidgets('a tap calls back at once, and the thumb slides after it',
        (tester) async {
      final picked = await _pump(tester);
      final from = _thumb(tester).left;

      await tester.tap(find.byKey(SlidingSegments.segmentKey('ongoing')));
      // Before a single frame: the choice has already been handed over.
      expect(picked, ['ongoing']);
      await tester.pump();
      // What it filters has changed while the thumb has not left yet.
      expect(find.text('showing ongoing'), findsOneWidget);
      expect(_thumb(tester).left, closeTo(from, 0.5));

      await tester.pump(const Duration(milliseconds: 90));
      final mid = _thumb(tester);
      expect(mid.left, greaterThan(from + 10));
      expect(mid.center.dx, lessThan(_segment(tester, 'ongoing').center.dx));

      await tester.pumpAndSettle();
      expect(_thumb(tester).center.dx, closeTo(_slot(tester, 2), 0.01));
    });

    testWidgets('settles like a spring: a little past, then back, in about '
        '400 ms', (tester) async {
      await _pump(tester);
      await tester.tap(find.byKey(SlidingSegments.segmentKey('mine')));
      await tester.pump();
      final target = _slot(tester, 1);
      final travel = target - _slot(tester, 0);

      var furthest = double.negativeInfinity;
      var at400 = double.nan;
      for (var ms = 0; ms < 900; ms += 10) {
        await tester.pump(const Duration(milliseconds: 10));
        final x = _thumb(tester).center.dx;
        if (x > furthest) furthest = x;
        if (ms + 10 == 400) at400 = x;
      }
      // Past the mark, but only slightly.
      expect(furthest, greaterThan(target + 1));
      expect(furthest, lessThan(target + travel * 0.1));
      // At rest, to the eye, by 400 ms, and exactly there in the end.
      expect(at400, closeTo(target, 1));
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(_thumb(tester).center.dx, closeTo(target, 0.01));
    });

    testWidgets('never leaves the track when it overshoots at the end',
        (tester) async {
      await _pump(tester);
      await tester.tap(find.byKey(SlidingSegments.segmentKey('ongoing')));
      await tester.pump();
      final inner = _track(tester).deflate(5);
      var pressed = false;
      for (var ms = 0; ms < 700; ms += 10) {
        await tester.pump(const Duration(milliseconds: 10));
        final thumb = _thumb(tester);
        expect(thumb.right, lessThanOrEqualTo(inner.right + 0.001));
        expect(thumb.left, greaterThanOrEqualTo(inner.left - 0.001));
        // Where it would have gone past, it is pressed a little narrower.
        if (thumb.width < inner.width / 3 - 0.5) pressed = true;
      }
      expect(pressed, isTrue);
      expect(_thumb(tester).width, closeTo(inner.width / 3, 0.01));
    });

    testWidgets('a second tap mid-slide turns it round', (tester) async {
      final picked = await _pump(tester);
      await tester.tap(find.byKey(SlidingSegments.segmentKey('ongoing')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.byKey(SlidingSegments.segmentKey('all')));
      await tester.pump();
      expect(picked, ['ongoing', 'all']);
      expect(find.text('showing all'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(_thumb(tester).center.dx, closeTo(_slot(tester, 0), 0.01));
    });

    testWidgets('tapping the chosen segment changes nothing', (tester) async {
      final picked = await _pump(tester);
      await tester.tap(find.byKey(SlidingSegments.segmentKey('all')));
      await tester.pump();
      expect(picked, isEmpty);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('with reduced motion it jumps', (tester) async {
      final picked = await _pump(tester, reduced: true);
      await tester.tap(find.byKey(SlidingSegments.segmentKey('ongoing')));
      expect(picked, ['ongoing']);
      await tester.pump();
      // One frame, no animation left running.
      expect(_thumb(tester).center.dx, closeTo(_slot(tester, 2), 0.01));
      expect(_colorOf(tester, 'Ongoing'), FlettraColors.light.onSolid);
      expect(_colorOf(tester, 'All'), FlettraColors.light.ink2);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('right to left, it is still under the chosen segment',
        (tester) async {
      await _pump(tester, direction: TextDirection.rtl);
      // The first segment is the rightmost one.
      expect(_thumb(tester).center.dx, closeTo(_slot(tester, 2), 0.01));
      expect(tester.getCenter(find.text('All')).dx,
          closeTo(_slot(tester, 2), 12));
      await tester.tap(find.byKey(SlidingSegments.segmentKey('ongoing')));
      await tester.pumpAndSettle();
      expect(_thumb(tester).center.dx, closeTo(_slot(tester, 0), 0.01));
      expect(_segment(tester, 'ongoing').center.dx,
          lessThan(_segment(tester, 'all').center.dx));
    });
  });

  group('labels', () {
    for (final entry in {
      'Daylight': (AppTheme.light, FlettraColors.light),
      'Nightshift': (AppTheme.dark, FlettraColors.dark),
    }.entries) {
      final (theme, c) = entry.value;

      testWidgets('${entry.key}: track, thumb and label colours are tokens',
          (tester) async {
        await _pump(tester, theme: theme);
        final track = tester.widget<Container>(find
            .ancestor(
                of: find.byKey(SlidingSegments.thumbKey),
                matching: find.byType(Container))
            .first);
        expect(_track(tester).width, 390 - 2 * AppSpacing.md);
        final look = track.decoration! as BoxDecoration;
        expect(look.color, c.surfaceRaised);
        expect(look.borderRadius, AppRadius.pillR);
        expect((look.border! as Border).top.color, c.rule);
        expect((look.border! as Border).top.width, 1);
        final thumb = tester
            .widget<DecoratedBox>(find.byKey(SlidingSegments.thumbKey))
            .decoration as BoxDecoration;
        expect(thumb.color, c.solid);

        // On the thumb: its on-colour. Off it: the second ink. Lime is never text.
        expect(_colorOf(tester, 'All'), c.onSolid);
        expect(_colorOf(tester, 'My rides'), c.ink2);
        expect(_colorOf(tester, 'Ongoing'), c.ink2);
        // Counts are quieter than their labels.
        expect(_colorOf(tester, '13'), c.onSolid.withValues(alpha: 0.7));
        expect(_colorOf(tester, '11'), c.ink3);
        for (final text in ['All', 'My rides', 'Ongoing', '13', '11', '3']) {
          expect(_colorOf(tester, text), isNot(c.highlight));
        }
      });

      for (final (width, scale) in [(320.0, 1.0), (320.0, 1.6), (390.0, 1.6)]) {
        testWidgets(
            '${entry.key}: nothing overflows at $width pt wide, text x$scale',
            (tester) async {
          await _pump(tester, theme: theme, width: width, textScale: scale);
          expect(tester.takeException(), isNull);

          final scales = <double>[];
          for (final (value, label, count) in [
            ('all', 'All', '13'),
            ('mine', 'My rides', '11'),
            ('ongoing', 'Ongoing', '3'),
          ]) {
            final segment = _segment(tester, value);
            for (final text in [label, count]) {
              final box = tester.renderObject<RenderParagraph>(find.text(text));
              expect(box.didExceedMaxLines, isFalse, reason: text);
              final drawn = MatrixUtils.transformRect(
                  box.getTransformTo(null), Offset.zero & box.size);
              expect(drawn.left, greaterThanOrEqualTo(segment.left),
                  reason: '$text starts inside its segment');
              expect(drawn.right, lessThanOrEqualTo(segment.right),
                  reason: '$text ends inside its segment');
              expect(drawn.top, greaterThanOrEqualTo(segment.top));
              expect(drawn.bottom, lessThanOrEqualTo(segment.bottom));
            }
            scales.add(_scaleOf(tester, label));
            // Still a full touch target, however slim the track is drawn.
            expect(segment.height, greaterThanOrEqualTo(AppTouch.min));
          }
          // Scaled down together: no label ends up smaller than the others.
          expect(scales[0], closeTo(scales[1], 0.001));
          expect(scales[1], closeTo(scales[2], 0.001));
          expect(scales[0], lessThanOrEqualTo(1.0));
        });
      }
    }

    testWidgets('the colours cross-fade in about 200 ms', (tester) async {
      await _pump(tester);
      const c = FlettraColors.light;
      await tester.tap(find.byKey(SlidingSegments.segmentKey('mine')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final mid = _colorOf(tester, 'My rides');
      expect(mid, isNot(c.ink2));
      expect(mid, isNot(c.onSolid));
      await tester.pump(const Duration(milliseconds: 110));
      expect(_colorOf(tester, 'My rides'), c.onSolid);
      expect(_colorOf(tester, 'All'), c.ink2);
      await tester.pumpAndSettle();
    });

    testWidgets('no count and no dot when there is none', (tester) async {
      await _pump(tester, segments: const [
        SlidingSegment(value: 'all', label: 'All'),
        SlidingSegment(value: 'mine', label: 'My rides'),
        SlidingSegment(value: 'ongoing', label: 'Ongoing'),
      ]);
      expect(find.text('0'), findsNothing);
      expect(
          find.descendant(
              of: find.byType(SlidingSegments<String>),
              matching: find.byWidgetPredicate((w) =>
                  w is Container &&
                  (w.decoration as BoxDecoration?)?.shape == BoxShape.circle)),
          findsNothing);
    });
  });

  group('screen reader', () {
    testWidgets('each segment is a button that says its label and count',
        (tester) async {
      final handle = tester.ensureSemantics();
      final picked = await _pump(tester);

      expect(
        tester.getSemantics(find.byKey(SlidingSegments.segmentKey('mine'))),
        matchesSemantics(
          label: 'My rides, 11',
          isButton: true,
          isInMutuallyExclusiveGroup: true,
          hasSelectedState: true,
          isSelected: false,
          hasTapAction: true,
        ),
      );
      expect(
        tester.getSemantics(find.byKey(SlidingSegments.segmentKey('all'))),
        matchesSemantics(
          label: 'All, 13',
          isButton: true,
          isInMutuallyExclusiveGroup: true,
          hasSelectedState: true,
          isSelected: true,
          hasTapAction: true,
        ),
      );
      // The drawn labels are not read a second time.
      expect(find.bySemanticsLabel('My rides'), findsNothing);

      tester.semantics
          .tap(find.semantics.byLabel('Ongoing, 3'));
      await tester.pumpAndSettle();
      expect(picked, ['ongoing']);
      expect(
        tester.getSemantics(find.byKey(SlidingSegments.segmentKey('ongoing'))),
        matchesSemantics(
          label: 'Ongoing, 3',
          isButton: true,
          isInMutuallyExclusiveGroup: true,
          hasSelectedState: true,
          isSelected: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('a segment with no count says only its label', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, segments: const [
        SlidingSegment(value: 'all', label: 'All'),
        SlidingSegment(value: 'mine', label: 'My rides'),
      ]);
      expect(find.bySemanticsLabel('My rides'), findsOneWidget);
      handle.dispose();
    });
  });

  group('on Home', () {
    String inDays(int days) => DateTime.now()
        .add(Duration(days: days))
        .toIso8601String()
        .substring(0, 10);

    Map<String, dynamic> person(String id, String name) =>
        {'id': id, 'name': name, 'profilePicture': null};

    final me = person('me', 'Arjun Rao');

    Map<String, dynamic> ride(String id, String name,
            {required String status,
            required int days,
            List<Map<String, dynamic>> riders = const []}) =>
        {
          'id': id,
          'name': name,
          'origin': 'Bengaluru',
          'destination': 'Coorg',
          'departureDate': inDays(days),
          'seatsAvailable': 3,
          'pricePerSeat': '1500.00',
          'transportMode': 'bike',
          'status': status,
          'coverImage': '',
          'driverId': 'h-$id',
          'driver': person('h-$id', 'Meera Nair'),
          'passengers': riders,
        };

    Future<void> pumpHome(WidgetTester tester,
        {required List<Map<String, dynamic>> rides}) async {
      tester.view.physicalSize = const Size(390, 844) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: RideListScreen(previewRides: rides, previewUser: me),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    testWidgets('one track with All, My rides and Ongoing, and their counts',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpHome(tester, rides: [
        ride('r1', 'Coorg coffee loop', status: 'scheduled', days: 3),
        ride('r2', 'Nandi sunrise', status: 'scheduled', days: 5, riders: [me]),
        ride('r3', 'Kabini backwaters',
            status: 'ongoing', days: 0, riders: [me, person('p1', 'Kabir Khan')]),
      ]);
      expect(tester.takeException(), isNull);
      expect(find.byType(SlidingSegments<String>), findsOneWidget);
      expect(find.byKey(SlidingSegments.thumbKey), findsOneWidget);
      expect(find.bySemanticsLabel('All, 3'), findsOneWidget);
      expect(find.bySemanticsLabel('My rides, 2'), findsOneWidget);
      expect(find.bySemanticsLabel('Ongoing, 1'), findsOneWidget);
      // The green dot: lit because a ride is on the road.
      final dots = tester.widgetList<Container>(find.descendant(
          of: find.byType(SlidingSegments<String>),
          matching: find.byWidgetPredicate((w) =>
              w is Container &&
              (w.decoration as BoxDecoration?)?.shape == BoxShape.circle)));
      expect(dots.map((d) => (d.decoration! as BoxDecoration).color),
          [FlettraColors.light.ok]);
      handle.dispose();
    });

    testWidgets('the list changes on the tap, before the thumb arrives',
        (tester) async {
      await pumpHome(tester, rides: [
        ride('r1', 'Coorg coffee loop', status: 'scheduled', days: 3),
        ride('r2', 'Nandi sunrise', status: 'scheduled', days: 5, riders: [me]),
      ]);
      expect(find.text('Coorg coffee loop'), findsWidgets);
      final from = _thumb(tester).left;

      await tester.tap(find.byKey(SlidingSegments.segmentKey('My Rides')));
      await tester.pump();
      // One frame on: the ride that is not mine has gone, the thumb has not
      // moved yet.
      expect(find.text('Coorg coffee loop'), findsNothing);
      expect(find.text('Nandi sunrise'), findsWidgets);
      expect(_thumb(tester).left, closeTo(from, 0.5));

      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(_thumb(tester).center.dx, closeTo(_slot(tester, 1), 0.01));
    });

    testWidgets('a filter with nothing in it shows no count and no dot',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpHome(tester, rides: [
        ride('r1', 'Coorg coffee loop', status: 'scheduled', days: 3),
      ]);
      expect(find.bySemanticsLabel('All, 1'), findsOneWidget);
      expect(find.bySemanticsLabel('My rides'), findsOneWidget);
      expect(find.bySemanticsLabel('Ongoing'), findsOneWidget);
      expect(
          find.descendant(
              of: find.byType(SlidingSegments<String>),
              matching: find.byWidgetPredicate((w) =>
                  w is Container &&
                  (w.decoration as BoxDecoration?)?.shape == BoxShape.circle)),
          findsNothing);
      handle.dispose();
    });
  });
}
