import 'package:flettra_mobile/src/utils/ride_price.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the stored type wins', () {
    expect(ridePriceType({'priceType': 'cost'}), RidePriceType.cost);
    expect(ridePriceType({'priceType': 'budget'}), RidePriceType.budget);
    // Even on a vendor's ride: the organiser chose Budget.
    expect(
      ridePriceType({
        'priceType': 'budget',
        'driver': {'role': 'vendor'},
      }),
      RidePriceType.budget,
    );
  });

  test('older rides fall back to who posted them', () {
    expect(ridePriceType({'driver': {'role': 'vendor'}}), RidePriceType.cost);
    expect(ridePriceType({'creator': {'isAgency': true}}), RidePriceType.cost);
    expect(ridePriceType({'driver': {'role': 'user'}}), RidePriceType.budget);
    expect(ridePriceType({}), RidePriceType.budget);
    expect(ridePriceType(null), RidePriceType.budget);
  });

  test('wording', () {
    expect(RidePriceType.budget.tag, 'budget');
    expect(RidePriceType.cost.tag, 'cost');
    expect(RidePriceType.cost.apiValue, 'cost');
  });
}
