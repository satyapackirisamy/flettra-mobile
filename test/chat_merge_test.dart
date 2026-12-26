import 'package:flettra_mobile/src/utils/chat_merge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> pendingPhoto({String? url, bool uploading = false}) => {
        '_pending': true,
        if (uploading) '_uploading': true,
        'messageType': 'image',
        'content': 'Fuel stop',
        if (url != null) 'mediaUrl': url,
        'sender': {'id': 'me'},
        'createdAt': '2026-12-11T10:00:00Z',
      };

  Map<String, dynamic> saved(String id, {String? url, String content = 'Fuel stop'}) => {
        'id': id,
        'messageType': url == null ? 'text' : 'image',
        'content': content,
        'mediaUrl': url,
        'senderId': 'me',
        'createdAt': '2026-12-11T10:00:05Z',
      };

  group('indexOfPendingEcho', () {
    test("the server's copy of a sent photo replaces its bubble", () {
      final messages = [pendingPhoto(url: '/u/a.jpg')];
      expect(indexOfPendingEcho(messages, saved('m1', url: '/u/a.jpg')), 0);
    });

    test('a photo still uploading is never matched', () {
      final messages = [pendingPhoto(uploading: true)];
      expect(indexOfPendingEcho(messages, saved('m1', url: '/u/a.jpg')), -1);
    });

    test('a text message with the same words does not take a photo bubble', () {
      final messages = [pendingPhoto(url: '/u/a.jpg')];
      expect(indexOfPendingEcho(messages, saved('m1')), -1);
    });
  });

  group('pendingStillWaiting', () {
    test('drops a sent photo the history already has', () {
      final current = [pendingPhoto(url: '/u/a.jpg')];
      expect(pendingStillWaiting(current, [saved('m1', url: '/u/a.jpg')]), isEmpty);
    });

    test('keeps photos uploading or failed', () {
      final uploading = pendingPhoto(uploading: true);
      final failed = pendingPhoto(url: '/u/b.jpg')..['_failed'] = true;
      expect(pendingStillWaiting([uploading, failed], const []), [uploading, failed]);
    });

    test('one saved message accounts for one pending copy only', () {
      final a = pendingPhoto(url: '/u/a.jpg');
      final b = pendingPhoto(url: '/u/a.jpg');
      expect(pendingStillWaiting([a, b], [saved('m1', url: '/u/a.jpg')]), [b]);
    });
  });

  group('previews', () {
    test('a photo with no caption previews as Photo', () {
      expect(chatPreviewText('', messageType: 'image'), 'Photo');
      expect(chatPreviewText('Fuel stop', messageType: 'image'), 'Fuel stop');
      expect(chatPreviewText(null), '');
    });

    test('a chat notification with nothing after the name says Photo', () {
      expect(chatNotificationText('Priya: '), 'Priya: Photo');
      expect(chatNotificationText('Priya: See you'), 'Priya: See you');
    });

    test('senders and photos are read from either shape', () {
      expect(chatSenderId({'sender': {'id': 'a'}}), 'a');
      expect(chatSenderId({'senderId': 'b'}), 'b');
      expect(isImageMessage({'messageType': 'image'}), isTrue);
      expect(isImageMessage({'content': 'x'}), isFalse);
      expect(chatMediaUrl({'mediaUrl': null}), '');
    });
  });
}
