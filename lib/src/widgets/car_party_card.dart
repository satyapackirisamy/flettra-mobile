import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/car_ride.dart';
import 'ride_form_parts.dart';

/// What a car trip asks instead of a single "Seats": how many cars, how many
/// people are coming, how many seats are open to others, and whether people
/// who join take a seat, bring a car, or either.
///
/// The new-ride form and the edit form both use it. On the edit form the
/// counts are the trip's totals, joiners included, so its lines say so.
class CarPartyCard extends StatelessWidget {
  const CarPartyCard({
    super.key,
    required this.cars,
    required this.people,
    required this.seats,
    required this.joinMode,
    required this.onCars,
    required this.onPeople,
    required this.onSeats,
    required this.onJoinMode,
    this.minPeople = 1,
    this.totals = false,
  });

  final int cars;
  final int people;
  final int seats;
  final CarJoinMode joinMode;
  final ValueChanged<int> onCars;
  final ValueChanged<int> onPeople;
  final ValueChanged<int> onSeats;
  final ValueChanged<CarJoinMode> onJoinMode;

  /// The fewest people there can be: the host and the riders already picked.
  final int minPeople;

  /// The edit form: the counts include everyone who has joined.
  final bool totals;

  /// What an empty "seats open" means, by how people may join.
  static String seatsHint(CarJoinMode mode, int seats) {
    if (seats > 0) return 'In the cars already going';
    return mode == CarJoinMode.seat
        ? '0 keeps it to your group'
        : '0 means others bring their own car';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormCard(
          padding: const EdgeInsets.only(left: AppSpacing.sm),
          child: Column(
            children: [
              CountStepperRow(
                key: const ValueKey('car-count'),
                label: 'Cars',
                hint: totals ? 'On this trip, joiners included' : 'Going on this trip',
                value: cars,
                max: carCountMax,
                onChanged: onCars,
                fewerLabel: 'One car fewer',
                moreLabel: 'One more car',
              ),
              const FormRule(),
              CountStepperRow(
                key: const ValueKey('people-count'),
                label: totals ? 'People coming' : 'People already coming',
                hint: totals ? 'Everyone, joiners included' : 'You and anyone with you',
                value: people,
                min: minPeople,
                max: peopleCountMax,
                onChanged: onPeople,
                fewerLabel: 'One person fewer',
                moreLabel: 'One more person',
              ),
              // Nobody takes a seat when joiners must bring a car.
              if (joinMode.takesSeats) ...[
                const FormRule(),
                CountStepperRow(
                  key: const ValueKey('open-seats'),
                  label: 'Seats open to others',
                  hint: seatsHint(joinMode, seats),
                  value: seats,
                  min: 0,
                  max: carSeatsMax,
                  onChanged: onSeats,
                  fewerLabel: 'One seat fewer',
                  moreLabel: 'One more seat',
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm - 2),
        Padding(
          padding: const EdgeInsets.only(left: AppSpacing.xxs, bottom: AppSpacing.xxs + 2),
          child: Text(
            'People who join can',
            style: AppTypography.footnote.copyWith(color: c.ink3),
          ),
        ),
        SegmentedChoice<CarJoinMode>(
          key: const ValueKey('car-join-mode'),
          value: joinMode,
          onChanged: onJoinMode,
          options: [
            for (final mode in CarJoinMode.values)
              SegmentOption(value: mode, label: mode.label),
          ],
        ),
      ],
    );
  }
}
