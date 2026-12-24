import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/my_rides_screen.dart';
import 'package:flettra_mobile/src/services/my_gender.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/ride_status.dart';
import 'package:flettra_mobile/src/utils/rider_gender.dart';
import 'package:flettra_mobile/src/widgets/ride/ride_bar_kind.dart';
import 'package:flettra_mobile/src/widgets/ride_row.dart';

/// The wording and the rules for women-only and men-only rides, and for a
/// ride the rider left or was removed from.
void main() {
  tearDown(forgetMyGender);

  group('the rider\'s own answer', () {
    test('reads what the server stores, and nothing else', () {
      expect(RiderGender.fromApi('female'), RiderGender.female);
      expect(RiderGender.fromApi(' Male '), RiderGender.male);
      expect(RiderGender.fromApi('undisclosed'), RiderGender.undisclosed);
      expect(RiderGender.fromApi(null), isNull);
      expect(RiderGender.fromApi(''), isNull);
      expect(RiderGender.fromApi('other'), isNull);
      for (final g in RiderGender.values) {
        expect(RiderGender.fromApi(g.apiValue), g);
      }
    });

    test('the sheet options and the Edit profile value', () {
      expect(riderGenderOption(RiderGender.female), 'Woman');
      expect(riderGenderOption(RiderGender.male), 'Man');
      expect(riderGenderOption(RiderGender.undisclosed), "I'd rather not say");
      expect(riderGenderLabel(RiderGender.female), 'Woman');
      expect(riderGenderLabel(RiderGender.male), 'Man');
      expect(riderGenderLabel(RiderGender.undisclosed), 'Rather not say');
      expect(riderGenderLabel(null), 'Not set');
    });

    test('a server that does not send the field leaves it unknown', () {
      noteMyProfile({'id': 'u1', 'name': 'Asha'});
      expect(myGender.value.known, isFalse);
      expect(myGender.value.neverAsked, isFalse);

      noteMyProfile({'id': 'u1', 'gender': null});
      expect(myGender.value.known, isTrue);
      expect(myGender.value.neverAsked, isTrue);

      noteMyProfile({'id': 'u1', 'gender': 'undisclosed'});
      expect(myGender.value.gender, RiderGender.undisclosed);
      expect(myGender.value.neverAsked, isFalse);

      // A later answer without the field does not wipe what is known.
      noteMyProfile({'id': 'u1'});
      expect(myGender.value.gender, RiderGender.undisclosed);

      forgetMyGender();
      expect(myGender.value.known, isFalse);
    });
  });

  group('who a ride is for', () {
    test('only the two restricted values count', () {
      expect(rideOnlyFor('female_only'), RiderGender.female);
      expect(rideOnlyFor('male_only'), RiderGender.male);
      expect(rideOnlyFor('any'), isNull);
      expect(rideOnlyFor(null), isNull);
      expect(rideOnlyForOf({'genderPreference': 'female_only'}),
          RiderGender.female);
      expect(rideOnlyForOf({}), isNull);
      expect(rideOnlyForOf(null), isNull);
    });

    test('the chip, the bar line and the notes', () {
      expect(rideOnlyChipLabel(RiderGender.female), 'Women only');
      expect(rideOnlyChipLabel(RiderGender.male), 'Men only');
      expect(rideForRidersLine(RiderGender.female),
          'This ride is for women riders');
      expect(
          rideForRidersLine(RiderGender.male), 'This ride is for men riders');
      expect(restrictedRideNote(RiderGender.female),
          'Only women riders will see this ride and be able to ask to join. Riders tell us this themselves. Flettra does not check ID.');
      expect(restrictedRideNote(RiderGender.male),
          'Only men riders will see this ride and be able to ask to join. Riders tell us this themselves. Flettra does not check ID.');
      expect(ridersAskThemselvesHint(RiderGender.female),
          'Riders ask to join a women-only ride themselves.');
      expect(ridersAskThemselvesHint(RiderGender.male),
          'Riders ask to join a men-only ride themselves.');
    });

    test('only a host it fits may post one', () {
      expect(mayHostRideFor(RiderGender.female, RiderGender.female), isTrue);
      expect(mayHostRideFor(RiderGender.male, RiderGender.male), isTrue);
      expect(mayHostRideFor(RiderGender.female, RiderGender.male), isFalse);
      expect(
          mayHostRideFor(RiderGender.female, RiderGender.undisclosed), isFalse);
      expect(mayHostRideFor(RiderGender.male, null), isFalse);
      expect(hostMustMatchLine(RiderGender.female),
          'Only a woman can host a women-only ride.');
      expect(hostMustMatchLine(RiderGender.male),
          'Only a man can host a men-only ride.');
    });
  });

  group('the join gate', () {
    test('reads the two gates; anything else is none', () {
      expect(rideJoinGateOf({'joinGate': 'ask_gender'}), RideJoinGate.askGender);
      expect(
          rideJoinGateOf({'joinGate': 'not_for_you'}), RideJoinGate.notForYou);
      expect(rideJoinGateOf({'joinGate': null}), isNull);
      expect(rideJoinGateOf({'joinGate': 'something_new'}), isNull);
      // An older server sends no such field.
      expect(rideJoinGateOf({'id': 'r1'}), isNull);
      expect(rideJoinGateOf(null), isNull);
    });

    test('each gate has its own bar', () {
      RideBarKind bar(Map ride) =>
          rideBarKind(ride, isHost: false, isMember: false);
      final open = {'status': 'scheduled', 'seatsAvailable': 3};
      expect(bar({...open, 'joinGate': 'ask_gender'}), RideBarKind.askGender);
      expect(bar({...open, 'joinGate': 'not_for_you'}), RideBarKind.notForYou);
      expect(bar({...open, 'joinGate': null}), RideBarKind.request);
      expect(bar({...open, 'removedFromRide': true}), RideBarKind.removed);
      // A gate beats "full" and a request already sent.
      expect(
          bar({
            'status': 'scheduled',
            'seatsAvailable': 0,
            'joinGate': 'not_for_you',
            'myRequestStatus': 'pending',
          }),
          RideBarKind.notForYou);
    });
  });

  group('left or removed', () {
    test('missing fields count as no', () {
      expect(rideYouLeft({'youLeft': true}), isTrue);
      expect(rideYouLeft({'youLeft': false}), isFalse);
      expect(rideYouLeft({}), isFalse);
      expect(rideYouLeft(null), isFalse);
      expect(rideRemovedMe({'removedFromRide': true}), isTrue);
      expect(rideRemovedMe({}), isFalse);
      expect(rideRemovedMe('nope'), isFalse);
    });

    test('a ride the rider left is past for them, even on the road', () {
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final upcoming = {
        'status': 'scheduled',
        'departureDate': tomorrow.toIso8601String(),
      };
      expect(myRidesTabOf(upcoming), MyRidesTab.upcoming);
      expect(myRidesTabOf({...upcoming, 'youLeft': true}), MyRidesTab.past);
      expect(myRidesTabOf({'status': 'ongoing'}), MyRidesTab.onRoad);
      expect(
          myRidesTabOf({'status': 'ongoing', 'youLeft': true}), MyRidesTab.past);
    });

    testWidgets('the row carries a quiet "You left" chip', (tester) async {
      Future<void> show(Map ride) => tester.pumpWidget(MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(body: RideRow(ride: ride, onTap: () {})),
          ));
      final ride = {
        'id': 'r1',
        'name': 'Coast road loop',
        'origin': 'Chennai',
        'destination': 'Pondicherry',
        'status': 'ongoing',
        'departureDate': DateTime.now().toIso8601String(),
        'host': {'id': 'h1', 'name': 'Vikram S'},
      };
      await show({...ride, 'youLeft': true});
      expect(tester.takeException(), isNull);
      expect(find.text('You left'), findsOneWidget);

      await show(ride);
      expect(find.text('You left'), findsNothing);
    });
  });
}
