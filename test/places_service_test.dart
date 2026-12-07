import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/services/places_service.dart';

/// The city dropdown's rows, read from the server's answer or, with no
/// connection, from the short list kept in the app.
void main() {
  group('parseCityRows', () {
    test('reads rows inside the server envelope', () {
      final rows = parseCityRows({
        'success': true,
        'data': [
          {
            'id': 'in:chennai-tn',
            'name': 'Chennai',
            'state': 'Tamil Nadu',
            'label': 'Chennai, Tamil Nadu',
          },
        ],
      });
      expect(rows, hasLength(1));
      expect(rows.first.mainText, 'Chennai');
      expect(rows.first.description, 'Chennai, Tamil Nadu');
      expect(rows.first.placeId, 'in:chennai-tn');
      expect(rows.first.secondary, 'Tamil Nadu');
    });

    test('reads a bare list too', () {
      final rows = parseCityRows([
        {'name': 'Delhi', 'label': 'Delhi'},
      ]);
      expect(rows.single.mainText, 'Delhi');
      expect(rows.single.placeId, 'Delhi');
      expect(rows.single.secondary, '');

      final goa = parseCityRows([
        {'name': 'Goa', 'state': 'Goa', 'label': 'Goa'},
      ]);
      expect(goa.single.secondary, '', reason: 'not "Goa" under "Goa"');
    });

    test('skips rows with no name and survives a broken answer', () {
      expect(
        parseCityRows({
          'data': [
            {'name': ' '},
            'x',
            null,
            {'name': 'Ooty'},
          ],
        }).map((r) => r.mainText),
        ['Ooty'],
      );
      expect(parseCityRows(null), isEmpty);
      expect(parseCityRows('oops'), isEmpty);
      expect(parseCityRows({'data': 'none'}), isEmpty);
    });
  });

  group('offlineCities', () {
    test('names that start with the text come before names that contain it',
        () {
      final names = offlineCities('pu').map((r) => r.mainText).toList();
      expect(names.first, 'Pune');
      expect(names, isNot(contains('Chennai')));
    });

    test('needs two letters', () {
      expect(offlineCities('p'), isEmpty);
    });

    test('never returns more than asked', () {
      expect(offlineCities('a', limit: 3), isEmpty);
      expect(offlineCities('an', limit: 3).length, lessThanOrEqualTo(3));
    });
  });
}
