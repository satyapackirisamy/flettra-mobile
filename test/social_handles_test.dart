import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/utils/social_handles.dart';

void main() {
  group('cleanInstagram', () {
    const cases = {
      'kaala.rides': 'kaala.rides',
      '  kaala.rides  ': 'kaala.rides',
      '@kaala_rides': 'kaala_rides',
      'https://www.instagram.com/kaala.rides/': 'kaala.rides',
      'https://instagram.com/kaala.rides?igsh=abc123': 'kaala.rides',
      'http://instagram.com/kaala.rides/?hl=en': 'kaala.rides',
      'www.instagram.com/kaala.rides': 'kaala.rides',
      'instagram.com/kaala.rides/#top': 'kaala.rides',
      'm.instagram.com/kaala.rides': 'kaala.rides',
      'instagram.com/@kaala.rides': 'kaala.rides',
      'INSTAGRAM.COM/Kaala.Rides': 'Kaala.Rides',
      '': '',
    };
    cases.forEach((input, expected) {
      test('"$input" -> "$expected"',
          () => expect(cleanInstagram(input), expected));
    });

    test('a post link is left alone so it fails the check', () {
      expect(
          checkInstagram('https://instagram.com/p/Cxyz123/'), instagramError);
      expect(checkInstagram('instagram.com/reel/abc'), instagramError);
    });
  });

  group('cleanYoutube', () {
    const cases = {
      'KaalaRides': 'KaalaRides',
      '@KaalaRides': 'KaalaRides',
      ' @kaala-rides ': 'kaala-rides',
      'https://www.youtube.com/@KaalaRides': 'KaalaRides',
      'https://youtube.com/@KaalaRides/videos?si=x1': 'KaalaRides',
      'youtube.com/@KaalaRides/': 'KaalaRides',
      'm.youtube.com/@kaala.rides': 'kaala.rides',
      '': '',
    };
    cases.forEach((input, expected) {
      test('"$input" -> "$expected"',
          () => expect(cleanYoutube(input), expected));
    });

    test('links that are not a handle fail the check', () {
      expect(checkYoutube('https://youtube.com/channel/UCabc'), youtubeError);
      expect(checkYoutube('https://youtu.be/dQw4w9WgXcQ'), youtubeError);
      expect(checkYoutube('youtube.com/watch?v=abc'), youtubeError);
    });
  });

  group('validation', () {
    test('Instagram', () {
      expect(checkInstagram(''), isNull);
      expect(checkInstagram('   '), isNull);
      expect(checkInstagram('a'), isNull);
      expect(checkInstagram('kaala.rides_2'), isNull);
      expect(checkInstagram('kaala rides'), instagramError);
      expect(checkInstagram('kaala-rides'), instagramError);
      expect(checkInstagram('kaala!'), instagramError);
      expect(checkInstagram('a' * 31), instagramError);
      expect(checkInstagram('a' * 30), isNull);
    });

    test('YouTube', () {
      expect(checkYoutube(''), isNull);
      expect(checkYoutube('abc'), isNull);
      expect(checkYoutube('ab'), youtubeError);
      expect(checkYoutube('kaala-rides.2'), isNull);
      expect(checkYoutube('kaala rides'), youtubeError);
      expect(checkYoutube('kaala/rides'), youtubeError);
      expect(checkYoutube('a' * 31), youtubeError);
    });
  });

  test('links are built from handles', () {
    expect(instagramUri('kaala.rides').toString(),
        'https://instagram.com/kaala.rides');
    expect(
        youtubeUri('KaalaRides').toString(), 'https://youtube.com/@KaalaRides');
  });

  group('ProfileLinks.fromUser', () {
    test('missing fields show nothing', () {
      expect(ProfileLinks.fromUser({'bio': 'hi'}).isEmpty, isTrue);
      expect(ProfileLinks.fromUser(null).isEmpty, isTrue);
      expect(ProfileLinks.fromUser({'instagram': null, 'youtube': ''}).isEmpty,
          isTrue);
    });

    test('a malformed value is not shown', () {
      final links = ProfileLinks.fromUser(
          {'instagram': 'not ok', 'youtube': 'KaalaRides'});
      expect(links.instagram, isNull);
      expect(links.youtube, 'KaalaRides');
    });
  });

  group('checkLinkEdits', () {
    test('unchanged links send nothing', () {
      final r = checkLinkEdits(
          instagram: 'kaala',
          youtube: '',
          savedInstagram: 'kaala',
          savedYoutube: null);
      expect(r.ok, isTrue);
      expect(r.changes, isEmpty);
    });

    test('a pasted link saves the handle; emptying clears', () {
      final r = checkLinkEdits(
          instagram: 'https://instagram.com/new.one/',
          youtube: '',
          savedInstagram: 'old',
          savedYoutube: 'KaalaRides');
      expect(r.changes, {'instagram': 'new.one', 'youtube': null});
    });

    test('invalid input reports both errors and sends nothing', () {
      final r = checkLinkEdits(instagram: 'bad name', youtube: 'x');
      expect(r.ok, isFalse);
      expect(r.instagramError, instagramError);
      expect(r.youtubeError, youtubeError);
      expect(r.changes, isEmpty);
    });
  });
}
