import 'package:flutter_test/flutter_test.dart';
import 'package:flettra_mobile/src/utils/deep_links.dart';

/// "Share ride copies the link, and when I open the copied link it shows the
/// page with the ride details instead of opening in the app."
///
/// The old link was `https://api.flettra.com/rides/share/<token>` — the REST
/// endpoint, which renders JSON and can never deep link. These tests pin the
/// new link format and the parser that receives it back.
void main() {
  group('rideShareUrl', () {
    test('points at the web landing page, not the API', () {
      final url = rideShareUrl('0746aaab00bebe3a3bd27cb15a655ba6');
      expect(url, 'https://flettra.com/ride/0746aaab00bebe3a3bd27cb15a655ba6');
      expect(url, isNot(contains('api.')));
      expect(url, isNot(contains('/rides/share/')));
    });

    test('round-trips through the parser', () {
      const token = 'abc123';
      final link = parseDeepLink(Uri.parse(rideShareUrl(token)));
      expect(link?.kind, DeepLinkKind.ride);
      expect(link?.value, token);
    });
  });

  group('parseDeepLink', () {
    void expectsRide(String uri, String token) {
      final link = parseDeepLink(Uri.parse(uri));
      expect(link, isNotNull, reason: '$uri should parse');
      expect(link!.kind, DeepLinkKind.ride);
      expect(link.value, token, reason: uri);
    }

    test('accepts the custom scheme', () {
      expectsRide('flettra://ride/tok1', 'tok1');
    });

    test('accepts the https link on both hosts', () {
      expectsRide('https://flettra.com/ride/tok2', 'tok2');
      expectsRide('https://www.flettra.com/ride/tok3', 'tok3');
    });

    test('accepts the older /ride/share/ web route', () {
      // Links shared before the URL was shortened are still in chat threads.
      expectsRide('https://flettra.com/ride/share/tok4', 'tok4');
    });

    test('accepts the short /r/ form', () {
      expectsRide('https://flettra.com/r/tok5', 'tok5');
      expectsRide('flettra://r/tok6', 'tok6');
    });

    test('ignores a trailing slash and query string', () {
      expectsRide('https://flettra.com/ride/tok7?utm_source=whatsapp', 'tok7');
    });

    test('rejects links for other hosts', () {
      expect(parseDeepLink(Uri.parse('https://evil.example/ride/tok')), isNull);
      // Notably the old API link: it must not be mistaken for a deep link.
      expect(
        parseDeepLink(Uri.parse('https://api.flettra.com/rides/share/tok')),
        isNull,
      );
    });

    test('rejects paths the app does not handle', () {
      expect(parseDeepLink(Uri.parse('https://flettra.com/')), isNull);
      expect(parseDeepLink(Uri.parse('https://flettra.com/privacy')), isNull);
      expect(parseDeepLink(Uri.parse('flettra://ride')), isNull);
      expect(parseDeepLink(Uri.parse('flettra://')), isNull);
    });

    test('rejects null', () {
      expect(parseDeepLink(null), isNull);
    });
  });

  group('links to a post, a rider and a place', () {
    const id = '3f2b8c1e-7a44-4d0b-9c55-0a1b2c3d4e5f';

    DeepLink parsed(String uri) {
      final link = parseDeepLink(Uri.parse(uri));
      expect(link, isNotNull, reason: '$uri should parse');
      return link!;
    }

    test('each kind has its own address on the site', () {
      expect(postShareUrl(id), 'https://flettra.com/post/$id');
      expect(riderShareUrl(id), 'https://flettra.com/rider/$id');
      expect(placeShareUrl(' Leh Ladakh '),
          'https://flettra.com/place/Leh%20Ladakh');
    });

    test('each address comes back as what it names', () {
      final post = parsed(postShareUrl(id));
      expect(post.kind, DeepLinkKind.post);
      expect(post.value, id);

      final rider = parsed(riderShareUrl(id));
      expect(rider.kind, DeepLinkKind.rider);
      expect(rider.value, id);

      for (final name in ['Kashmir', 'Leh Ladakh', "Cox's Bazar", 'Spiti/Kaza']) {
        final place = parsed(placeShareUrl(name));
        expect(place.kind, DeepLinkKind.place);
        expect(place.value, name);
      }
    });

    test('the custom scheme and the www host work too', () {
      expect(parsed('flettra://post/$id').kind, DeepLinkKind.post);
      expect(parsed('flettra://rider/$id').value, id);
      expect(parsed('flettra://place/Munnar').value, 'Munnar');
      expect(parsed('https://www.flettra.com/place/Munnar?utm=wa').value,
          'Munnar');
      expect(parsed('https://flettra.com/post/${id.toUpperCase()}').value, id);
    });

    test('a rider link is not mistaken for the short ride form', () {
      expect(parsed('https://flettra.com/rider/$id').kind, DeepLinkKind.rider);
      expect(parsed('https://flettra.com/r/tok').kind, DeepLinkKind.ride);
    });

    test('an id that is not an id, or a name that is no name, is ignored', () {
      expect(parseDeepLink(Uri.parse('https://flettra.com/post/123')), isNull);
      expect(parseDeepLink(Uri.parse('https://flettra.com/rider/me')), isNull);
      expect(parseDeepLink(Uri.parse('https://flettra.com/post')), isNull);
      expect(parseDeepLink(Uri.parse('https://flettra.com/place/x')), isNull);
      expect(
          parseDeepLink(Uri.parse('https://flettra.com/place/${'a' * 81}')),
          isNull);
      expect(parseDeepLink(Uri.parse('https://evil.example/post/$id')), isNull);
    });
  });
}
