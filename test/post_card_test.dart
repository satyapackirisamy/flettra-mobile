import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/post_card.dart';

/// The post row is the one widget the feed, the opened post and the You page
/// all share, so what it promises is checked here once.
void main() {
  Map<String, dynamic> post({String? place, String? content}) => {
        'id': 'p1',
        'content': content ?? 'Short ride note.',
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'locationName': place,
        'likes': <dynamic>[],
        'commentsCount': 0,
        'author': {'id': 'u1', 'name': 'Asha Rider'},
      };

  Future<void> show(WidgetTester tester, Widget card) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(body: SingleChildScrollView(child: card)),
    ));
    await tester.pump();
  }

  final longText = List.filled(
          40, 'Forty hairpin bends before breakfast and tea on both sides.')
      .join(' ');

  testWidgets('a place shows as a pill, and only when the post has one',
      (tester) async {
    await show(tester, PostCard(post: post(place: 'Valparai, Tamil Nadu')));
    expect(find.byType(LocationPill), findsOneWidget);
    expect(find.text('Valparai, Tamil Nadu'), findsOneWidget);

    await show(tester, PostCard(post: post()));
    expect(find.byType(LocationPill), findsNothing);
  });

  testWidgets('long text is cut in the feed and opens in place',
      (tester) async {
    await show(tester, PostCard(post: post(content: longText)));
    expect(find.text('Show more'), findsOneWidget);

    await tester.tap(find.text('Show more'));
    await tester.pumpAndSettle();
    expect(find.text('Show more'), findsNothing,
        reason: 'the whole text is on screen, there is no more to show');
  });

  testWidgets('short text and an opened post carry no "Show more"',
      (tester) async {
    await show(tester, PostCard(post: post()));
    expect(find.text('Show more'), findsNothing);

    await show(tester, PostCard(post: post(content: longText), expanded: true));
    expect(find.text('Show more'), findsNothing);
  });

  testWidgets('share reports where its button is', (tester) async {
    // iOS anchors the share sheet to the button; without a real rectangle the
    // sheet is built and never shown.
    Rect? origin;
    var shared = 0;
    await show(
      tester,
      PostCard(
        post: post(),
        onShare: (rect) {
          shared++;
          origin = rect;
        },
      ),
    );

    await tester.tap(find.bySemanticsLabel('Share'));
    expect(shared, 1);
    expect(origin, isNotNull);
    expect(origin!.width, greaterThan(0));
    expect(origin!.height, greaterThan(0));
  });

  testWidgets('like and comment taps reach the screen', (tester) async {
    var liked = 0;
    var commented = 0;
    await show(
      tester,
      PostCard(
        post: post(),
        onLike: () => liked++,
        onComment: () => commented++,
      ),
    );

    await tester.tap(find.bySemanticsLabel('Like. 0 likes'));
    await tester.tap(find.bySemanticsLabel('0 comments'));
    expect(liked, 1);
    expect(commented, 1);
  });
}
