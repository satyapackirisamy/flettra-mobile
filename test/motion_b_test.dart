import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/photo_viewer_screen.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/chat_message_body.dart';
import 'package:flettra_mobile/src/widgets/chat_photo.dart';
import 'package:flettra_mobile/src/widgets/post_card.dart';
import 'package:flettra_mobile/src/widgets/skeleton.dart';

/// Phase 2 motion on the feed, chat and people screens (builder B).
void main() {
  Future<void> show(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ));
  }

  double opacityOf(WidgetTester tester) => tester
      .widget<Opacity>(find
          .ancestor(of: find.text('hello'), matching: find.byType(Opacity))
          .first)
      .opacity;

  group('a chat message arriving', () {
    testWidgets('rises in over 180 ms when it is new', (tester) async {
      await show(tester,
          const ChatArrival(animate: true, child: Text('hello')));
      expect(opacityOf(tester), 0);

      await tester.pump(const Duration(milliseconds: 90));
      expect(opacityOf(tester), inExclusiveRange(0, 1));

      await tester.pump(const Duration(milliseconds: 100));
      expect(opacityOf(tester), 1);
    });

    testWidgets('a message from the history shows at once', (tester) async {
      await show(tester,
          const ChatArrival(animate: false, child: Text('hello')));
      expect(opacityOf(tester), 1);
    });

    testWidgets('does not move under reduced motion', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: ChatArrival(animate: true, child: Text('hello')),
        ),
      ));
      expect(
          find.ancestor(of: find.text('hello'), matching: find.byType(Opacity)),
          findsNothing);
    });
  });

  group('the like heart', () {
    Map<String, dynamic> post(List<dynamic> likes) => {
          'id': 'p1',
          'content': 'Short ride note.',
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'likes': likes,
          'commentsCount': 0,
          'author': {'id': 'u1', 'name': 'Asha Rider'},
        };

    double heartScale(WidgetTester tester) => tester
        .widget<ScaleTransition>(find
            .ancestor(
                of: find.byIcon(Icons.favorite_rounded),
                matching: find.byType(ScaleTransition))
            .first)
        .scale
        .value;

    testWidgets('pops to about 1.2 and back in 200 ms when liked',
        (tester) async {
      await show(tester, PostCard(post: post(const []), myId: 'me', onLike: () {}));
      await show(
          tester,
          PostCard(post: post(const [
            {'userId': 'me'}
          ]), myId: 'me', onLike: () {}));

      await tester.pump(const Duration(milliseconds: 90));
      expect(heartScale(tester), greaterThan(1.15));
      expect(heartScale(tester), lessThanOrEqualTo(1.2));

      await tester.pump(const Duration(milliseconds: 120));
      expect(heartScale(tester), 1);
    });
  });

  group('a photo opening full screen', () {
    testWidgets('carries the tag it was opened from', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const PhotoViewerScreen(
          urls: ['', ''],
          heroTags: ['post-photo:p1:0', 'post-photo:p1:1'],
        ),
      ));
      final hero = tester.widget<Hero>(find.byType(Hero));
      expect(hero.tag, 'post-photo:p1:0');
    });

    testWidgets('has no Hero when nothing was passed', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const PhotoViewerScreen(urls: ['']),
      ));
      expect(find.byType(Hero), findsNothing);
    });

    testWidgets('a sent chat photo travels; one still sending does not',
        (tester) async {
      await show(
          tester,
          const ChatPhoto(
              mediaUrl: '/uploads/a.jpg', heroTag: 'chat-photo:m1'));
      expect(tester.widget<Hero>(find.byType(Hero)).tag, 'chat-photo:m1');

      await show(
          tester,
          const ChatPhoto(
              mediaUrl: '/uploads/a.jpg',
              sending: true,
              heroTag: 'chat-photo:m1'));
      expect(find.byType(Hero), findsNothing);
    });

    test('post photo tags are per post and per photo', () {
      expect(postPhotoHeroTag('p1', 0), isNot(postPhotoHeroTag('p1', 1)));
      expect(postPhotoHeroTag('p1', 0), isNot(postPhotoHeroTag('p2', 0)));
    });
  });

  testWidgets('a chat loads behind the shape of a conversation',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Scaffold(body: ChatSkeleton()),
      ),
    ));
    expect(find.byType(SkeletonBox), findsNWidgets(7));
  });
}
