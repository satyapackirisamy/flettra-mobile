import 'package:flettra_mobile/src/utils/post_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('postTimeAgo', () {
    final now = DateTime.utc(2026, 12, 7, 12, 0);

    test('reads a time with no zone marker as UTC, not as local time', () {
      // 11:30 UTC is 30 minutes ago wherever the phone is. Read as local time
      // in India it would be 5½ hours in the future.
      expect(postTimeAgo('2026-12-07T11:30:00.000', now: now), '30m');
      expect(postTimeAgo('2026-12-07T11:30:00.000Z', now: now), '30m');
      expect(postTimeAgo('2026-12-07T17:00:00.000+05:30', now: now), '30m');
    });

    test('steps from now to minutes, hours, days and then a date', () {
      expect(postTimeAgo('2026-12-07T11:59:40Z', now: now), 'now');
      expect(postTimeAgo('2026-12-07T11:55:00Z', now: now), '5m');
      expect(postTimeAgo('2026-12-07T10:00:00Z', now: now), '2h');
      expect(postTimeAgo('2026-12-04T12:00:00Z', now: now), '3d');
      expect(postTimeAgo('2026-11-20T12:00:00Z', now: now), '20 Nov');
      expect(postTimeAgo('2025-11-20T12:00:00Z', now: now), '20 Nov 25');
    });

    test('never shows a negative age when the phone clock runs behind', () {
      expect(postTimeAgo('2026-12-07T12:02:00Z', now: now), 'now');
    });

    test('is empty for a missing or unreadable time', () {
      expect(postTimeAgo(null, now: now), '');
      expect(postTimeAgo('yesterday', now: now), '');
    });
  });

  group('postImagePaths', () {
    test('reads the list the server sends', () {
      expect(
        postImagePaths({
          'imageUrls': ['/uploads/a.jpg', '', null, '/uploads/b.jpg']
        }),
        ['/uploads/a.jpg', '/uploads/b.jpg'],
      );
    });

    test('still accepts the older single field, without repeating it', () {
      expect(postImagePaths({'imageUrl': '/uploads/a.jpg'}), ['/uploads/a.jpg']);
      expect(
        postImagePaths({
          'imageUrl': '/uploads/a.jpg',
          'imageUrls': ['/uploads/a.jpg', '/uploads/b.jpg'],
        }),
        ['/uploads/a.jpg', '/uploads/b.jpg'],
      );
    });

    test('is empty for a post with no photos', () {
      expect(postImagePaths({'content': 'Hello'}), isEmpty);
      expect(postImagePaths(null), isEmpty);
    });
  });

  group('postLocation', () {
    test('gives the place the author named', () {
      expect(postLocation({'locationName': ' Valparai, Tamil Nadu '}),
          'Valparai, Tamil Nadu');
    });

    test('is null when no place was named, never a made-up one', () {
      expect(postLocation({'content': 'Hello'}), isNull);
      expect(postLocation({'locationName': '  '}), isNull);
      expect(postLocation({'locationName': null}), isNull);
    });
  });

  group('likes', () {
    final post = {
      'id': 'p1',
      'likes': [
        {'postId': 'p1', 'userId': 'someone'}
      ],
    };

    test('a like is added, then taken back, without touching the original', () {
      final liked = postWithLikeToggled(post, 'me');
      expect(postLikedBy(liked, 'me'), isTrue);
      expect(postLikeCount(liked), 2);

      final unliked = postWithLikeToggled(liked, 'me');
      expect(postLikedBy(unliked, 'me'), isFalse);
      expect(postLikeCount(unliked), 1);

      expect(postLikeCount(post), 1);
    });

    test('nobody is signed in: nothing reads as liked', () {
      expect(postLikedBy(post, null), isFalse);
    });
  });

  test('comment count reads a number or a numeric string', () {
    expect(postCommentCount({'commentsCount': 6}), 6);
    expect(postCommentCount({'commentsCount': '6'}), 6);
    expect(postCommentCount({}), 0);
  });

  test('compactCount keeps counts short without rounding up', () {
    expect(compactCount(0), '0');
    expect(compactCount(950), '950');
    expect(compactCount(1000), '1k');
    expect(compactCount(1250), '1.2k');
    expect(compactCount(1999), '1.9k');
    expect(compactCount(15400), '15k');
    expect(compactCount(2400000), '2.4m');
  });

  test('shared text names the author and the place, and links to the post',
      () {
    const id = '3f2b8c1e-7a44-4d0b-9c55-0a1b2c3d4e5f';
    expect(
      postShareText({
        'id': id,
        'content': 'Tea estates all the way up.',
        'locationName': 'Valparai',
      }, 'Anil Kumar'),
      'Tea estates all the way up.\n\nAnil Kumar in Valparai on Flettra\n'
      'https://flettra.com/post/$id',
    );
    // A post with no id still goes out with a link, to the site.
    expect(postShareText({'content': 'Hello'}, 'Anil'),
        'Hello\n\nAnil on Flettra\nhttps://flettra.com');
  });
}
