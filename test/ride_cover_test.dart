import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/ride_cover.dart';

void main() {
  group('rideCoverUrl', () {
    test('a ride with no cover has none', () {
      expect(rideCoverUrl({'coverImage': ''}), '');
      expect(rideCoverUrl({'coverImage': null}), '');
      expect(rideCoverUrl({}), '');
      expect(rideCoverUrl(null), '');
    });

    test('the stock photo old rides were saved with is not a cover', () {
      expect(rideCoverUrl({'coverImage': oldDefaultRideCover}), '');
    });

    test('the same photo picked on purpose is', () {
      const chosen = '$oldDefaultRideCover&chosen=1';
      expect(rideCoverUrl({'coverImage': chosen}), chosen);
    });

    test('a rider\'s own photo is kept as it is', () {
      const own = 'https://res.cloudinary.com/demo/image/upload/ride.jpg';
      expect(rideCoverUrl({'coverImage': own}), own);
      expect(rideCoverUrl({'imageUrl': own}), own);
    });
  });

  for (final entry in {'Daylight': AppTheme.light, 'Nightshift': AppTheme.dark}.entries) {
    testWidgets('the placeholder draws at any size in ${entry.key}', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: entry.value,
        home: const Scaffold(
          body: Column(
            children: [
              // A card, a header and a thumbnail: the three shapes it is used in.
              RideCover(ride: {'coverImage': ''}, width: 340, height: 316),
              RideCover(ride: {'coverImage': ''}, width: 390, height: 200),
              RideCover(ride: {'coverImage': ''}, width: 58, height: 58),
            ],
          ),
        ),
      ));

      expect(tester.takeException(), isNull);
      expect(find.byType(RideCoverPlaceholder), findsNWidgets(3));
      // A drawing only: nothing is fetched for a ride without a photo.
      expect(find.byType(Image), findsNothing);
    });
  }
}
