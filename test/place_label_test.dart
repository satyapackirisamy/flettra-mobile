import 'package:flettra_mobile/src/utils/place_label.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('placeLabel', () {
    test('is the town and the state', () {
      expect(
          placeLabel(
              town: 'Valparai', district: 'Coimbatore', state: 'Tamil Nadu'),
          'Valparai, Tamil Nadu');
    });

    test('falls back to the district when the phone gives no town', () {
      expect(placeLabel(town: ' ', district: 'Kodagu', state: 'Karnataka'),
          'Kodagu, Karnataka');
    });

    test('does not repeat a name that is both town and state', () {
      expect(placeLabel(town: 'Delhi', state: 'Delhi'), 'Delhi');
    });

    test('is null when nothing is known, never a made-up place', () {
      expect(placeLabel(), isNull);
      expect(placeLabel(town: '', state: ''), isNull);
      expect(placeLabel(state: 'Kerala'), 'Kerala');
    });
  });

  test('a search result loses the country, and only the country', () {
    expect(shortPlaceDescription('Valparai, Tamil Nadu, India'),
        'Valparai, Tamil Nadu');
    expect(shortPlaceDescription('Madikeri, Karnataka'), 'Madikeri, Karnataka');
    expect(shortPlaceDescription('India'), 'India');
  });

  test('typed text is tidied, and too little is refused', () {
    expect(typedPlace('  Athirappilly   Falls '), 'Athirappilly Falls');
    expect(typedPlace('a'), isNull);
    expect(typedPlace('x' * 300)!.length, maxPlaceLength);
  });

  test('a state code from an iPhone is spelled out, in India only', () {
    expect(placeLabel(town: 'Valparai', state: 'TN', countryCode: 'IN'),
        'Valparai, Tamil Nadu');
    expect(placeLabel(town: 'Munnar', state: 'kl', countryCode: 'in'),
        'Munnar, Kerala');
    // Already a full name: left alone.
    expect(placeLabel(town: 'Coorg', state: 'Karnataka', countryCode: 'IN'),
        'Coorg, Karnataka');
    // "GA" outside India is Georgia, not Goa.
    expect(placeLabel(town: 'Atlanta', state: 'GA', countryCode: 'US'),
        'Atlanta, GA');
    expect(placeLabel(town: 'Atlanta', state: 'GA'), 'Atlanta, GA');
    // Delhi the city in Delhi the territory still reads once.
    expect(placeLabel(town: 'Delhi', state: 'DL', countryCode: 'IN'), 'Delhi');
  });
}
