import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/blocked_riders_screen.dart';
import 'package:flettra_mobile/src/services/moderation_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/blocked_riders.dart';
import 'package:flettra_mobile/src/widgets/moderation_sheet.dart';

/// Blocked riders: the wording, the list, and taking a block back.
class _FakeBlocks {
  _FakeBlocks(this.riders);

  List<BlockedRider> riders;
  bool failLoad = false;
  bool failUnblock = false;
  int loads = 0;
  final unblocked = <String>[];
  final blockedAgain = <String>[];

  BlockedRidersSource get source => BlockedRidersSource(
        load: () async {
          loads++;
          if (failLoad) throw Exception('offline');
          return List.of(riders);
        },
        unblock: (id) async {
          if (failUnblock) throw Exception('offline');
          unblocked.add(id);
        },
        block: (id) async => blockedAgain.add(id),
      );
}

final _thisYear = DateTime(DateTime.now().year, 3, 9);

List<BlockedRider> _two() => [
      BlockedRider(id: 'u1', name: 'Rohan Iyer', blockedAt: _thisYear),
      BlockedRider(id: 'u2', name: 'Divya Nair', blockedAt: DateTime(2021, 12, 12)),
    ];

void main() {
  Future<void> show(WidgetTester tester, _FakeBlocks blocks,
      {ThemeData? theme}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      home: BlockedRidersScreen(source: blocks.source),
    ));
    await tester.pumpAndSettle();
  }

  group('wording', () {
    test('how many are blocked', () {
      expect(blockedCountLabel(0), 'Nobody blocked');
      expect(blockedCountLabel(1), '1 rider');
      expect(blockedCountLabel(2), '2 riders');
      expect(blockedCountLabel(14), '14 riders');
    });

    test('when: the year only when it is not this one', () {
      final now = DateTime(2026, 12, 24);
      expect(blockedOnLabel(DateTime(2026, 12, 12), now: now), 'Blocked 12 Dec');
      expect(blockedOnLabel(DateTime(2026, 1, 3), now: now), 'Blocked 3 Jan');
      expect(blockedOnLabel(DateTime(2025, 12, 12), now: now),
          'Blocked 12 Dec 2025');
      expect(blockedOnLabel(null, now: now), 'Blocked');
    });

    test('the list is read as the server sends it, bad rows dropped', () {
      final riders = BlockedRider.listFrom([
        {
          'id': 'u1',
          'name': 'Rohan Iyer',
          'profilePicture': null,
          'blockedAt': '2026-12-12T08:30:00.000Z',
        },
        {'name': 'No id'},
        'not a rider',
        {'id': 'u3'},
      ]);
      expect(riders.map((r) => r.id), ['u1', 'u3']);
      expect(riders.first.name, 'Rohan Iyer');
      expect(riders.first.blockedAt, isNotNull);
      expect(riders.last.name, 'Rider');
      expect(riders.last.blockedAt, isNull);
      expect(BlockedRider.listFrom(null), isEmpty);
    });

    test('what blocking says before you confirm', () {
      expect(
          blockConfirmBody('Rohan'),
          "Rohan won't be able to message you, send you a buddy request or "
          'ask to join your rides. They are not told. You can unblock them in '
          'Profile, Account, Blocked riders.');
    });
  });

  for (final entry in {'Daylight': AppTheme.light, 'Nightshift': AppTheme.dark}.entries) {
    testWidgets('lists who is blocked, newest first (${entry.key})',
        (tester) async {
      await show(tester, _FakeBlocks(_two()), theme: entry.value);
      expect(tester.takeException(), isNull);
      expect(find.text('Blocked riders'), findsOneWidget);
      expect(find.text('Rohan Iyer'), findsOneWidget);
      expect(find.text('Blocked 9 Mar'), findsOneWidget);
      expect(find.text('Blocked 12 Dec 2021'), findsOneWidget);
      expect(find.text('Unblock'), findsNWidgets(2));
      expect(find.text(BlockedRidersScreen.note), findsOneWidget);
      expect(
          tester.getCenter(find.text('Rohan Iyer')).dy,
          lessThan(tester.getCenter(find.text('Divya Nair')).dy));
    });
  }

  test('the note says what a block does', () {
    expect(BlockedRidersScreen.note,
        "A blocked rider can't message you, send you a buddy request or ask to join your rides. They are not told.");
  });

  testWidgets('nobody blocked says how to block', (tester) async {
    await show(tester, _FakeBlocks([]));
    expect(find.text("You haven't blocked anyone."), findsOneWidget);
    expect(
        find.text(
            'If someone bothers you, open their profile or a post and choose Block.'),
        findsOneWidget);
    expect(find.text('Unblock'), findsNothing);
  });

  testWidgets('a failed load says so and tries again', (tester) async {
    final blocks = _FakeBlocks(_two())..failLoad = true;
    await show(tester, blocks);
    expect(find.text("Couldn't load blocked riders"), findsOneWidget);
    expect(find.text('Rohan Iyer'), findsNothing);

    blocks.failLoad = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(blocks.loads, 2);
    expect(find.text('Rohan Iyer'), findsOneWidget);
  });

  testWidgets('pulling down reads the list again', (tester) async {
    final blocks = _FakeBlocks(_two());
    await show(tester, blocks);
    blocks.riders = [blocks.riders.last];
    await tester.fling(find.text('Rohan Iyer'), const Offset(0, 400), 1200);
    await tester.pumpAndSettle();
    expect(blocks.loads, 2);
    expect(find.text('Rohan Iyer'), findsNothing);
    expect(find.text('Divya Nair'), findsOneWidget);
  });

  testWidgets('Unblock takes the row away at once, and Undo brings it back',
      (tester) async {
    final blocks = _FakeBlocks(_two());
    await show(tester, blocks);
    await tester.tap(find.text('Unblock').first);
    await tester.pump();
    expect(find.text('Rohan Iyer'), findsNothing);
    await tester.pumpAndSettle();
    expect(blocks.unblocked, ['u1']);
    expect(find.text('Rohan Iyer unblocked'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(blocks.blockedAgain, ['u1']);
    expect(find.text('Rohan Iyer'), findsOneWidget);
    // Back where it was: first.
    expect(
        tester.getCenter(find.text('Rohan Iyer')).dy,
        lessThan(tester.getCenter(find.text('Divya Nair')).dy));
  });

  testWidgets('unblocking the last one shows the empty state', (tester) async {
    final blocks = _FakeBlocks([_two().first]);
    await show(tester, blocks);
    await tester.tap(find.text('Unblock'));
    await tester.pumpAndSettle();
    expect(find.text("You haven't blocked anyone."), findsOneWidget);
  });

  testWidgets('a failed unblock puts the row back and says so',
      (tester) async {
    final blocks = _FakeBlocks(_two())..failUnblock = true;
    await show(tester, blocks);
    await tester.tap(find.text('Unblock').first);
    await tester.pumpAndSettle();
    expect(find.text('Rohan Iyer'), findsOneWidget);
    expect(find.text("Couldn't unblock Rohan Iyer. Try again."), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('a second tap while the first is running does nothing',
      (tester) async {
    final gate = Completer<void>();
    var calls = 0;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: BlockedRidersScreen(
        source: BlockedRidersSource(
          load: () async => _two(),
          unblock: (_) {
            calls++;
            return gate.future;
          },
          block: (_) async {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unblock').first);
    await tester.pump();
    // The first row is gone; the one left is the other rider's.
    expect(find.text('Unblock'), findsOneWidget);
    expect(calls, 1);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Rohan Iyer unblocked'), findsOneWidget);
  });
}
