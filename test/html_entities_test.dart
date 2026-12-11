import 'package:flettra_mobile/src/utils/html_entities.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('decodeHtmlEntities', () {
    test('leaves plain text alone', () {
      expect(decodeHtmlEntities('See you at the toll'), 'See you at the toll');
      expect(decodeHtmlEntities(''), '');
    });

    test('decodes the apostrophe in all its spellings', () {
      expect(decodeHtmlEntities('it&#039;s'), "it's");
      expect(decodeHtmlEntities('it&#39;s'), "it's");
      expect(decodeHtmlEntities('it&#x27;s'), "it's");
    });

    test('decodes quotes, angle brackets and ampersands', () {
      expect(decodeHtmlEntities('&quot;hi&quot;'), '"hi"');
      expect(decodeHtmlEntities('a &lt; b &gt; c'), 'a < b > c');
      expect(decodeHtmlEntities('Tom &amp; Jerry'), 'Tom & Jerry');
    });

    test('decodes only one level, so escaped entities stay as written', () {
      expect(decodeHtmlEntities('&amp;lt;'), '&lt;');
      expect(decodeHtmlEntities('&amp;#039;'), '&#039;');
    });

    test('leaves unknown entities and bare ampersands as they are', () {
      expect(decodeHtmlEntities('&nbsp; & co'), '&nbsp; & co');
    });
  });
}
