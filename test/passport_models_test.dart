import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flettra_mobile/src/services/api_passport.dart';
import 'package:flettra_mobile/src/services/api_service.dart';

import 'passport_fakes.dart';

Passport _passport([Map<String, dynamic>? json]) =>
    Passport.fromJson(json ?? passportJson())!;

StampView _place(Passport passport, String key) =>
    StampView.place(passport.catalog.place(key)!);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('reading the passport', () {
    test('the catalogue, the totals and the stamps come through', () {
      final passport = _passport();
      expect(passport.catalog.version, catalogVersion);
      expect(passport.catalog.places, hasLength(8));
      expect(passport.catalog.milestones, hasLength(6));
      expect(passport.catalog.total, 14);
      expect(passport.totals.stamps, 4);
      expect(passport.totals.places, 2);
      expect(passport.totals.milestones, 2);
      expect(passport.totals.kmRidden, 3240);
      expect(passport.totals.rides, 6);

      final pass = passport.catalog.place('khardung_la')!;
      expect(pass.name, 'Khardung La');
      expect(pass.region, 'Ladakh');
      expect(pass.zone, PassportZone.north);
      expect(pass.kind, 'pass');
      expect(pass.crosses, isTrue);
      expect(pass.elevationM, 5359);
      expect(pass.permit, isFalse);
      expect(passport.catalog.place('madikeri')!.crosses, isFalse);
      expect(passport.catalog.place('pangong_tso')!.permit, isTrue);
      expect(passport.catalog.place('gokarna')!.elevationM, isNull);
      expect(passport.catalog.place('gokarna')!.elevationNote, isNull);
    });

    test('earned stamps are newest first whatever order they arrive in', () {
      final shuffled = passportJson(earned: [
        earnedJson('first_ride', '2026-08-01T06:30:00.000Z'),
        earnedJson('khardung_la', '2026-12-14T06:30:00.000Z'),
        earnedJson('madikeri', '2026-10-05T06:30:00.000Z'),
      ]);
      expect(_passport(shuffled).earned.map((s) => s.key),
          ['khardung_la', 'madikeri', 'first_ride']);
    });

    test('a stamp keeps its ride only while the ride is there', () {
      final passport = _passport();
      final pass = passport.earned.first;
      expect(pass.rideId, 'ride-1');
      expect(pass.rideTitle, 'Ride to Leh');
      expect(pass.verified, isTrue);
      final madikeri = passport.earned.firstWhere((s) => s.key == 'madikeri');
      expect(madikeri.rideId, isNull);
      expect(madikeri.rideTitle, isNull);
      expect(madikeri.verified, isFalse);
    });

    test('broken rows are dropped, not shown half-read', () {
      // Through JSON and back, so the lists take anything, as off the wire.
      final json = jsonDecode(jsonEncode(passportJson(earned: [
        earnedJson('khardung_la', 'not a date'),
        {'earnedAt': '2026-12-14T06:30:00.000Z'},
        earnedJson('madikeri', '2026-10-05T06:30:00.000Z'),
      ]))) as Map<String, dynamic>;
      (json['catalog']['places'] as List)
        ..add({'key': '', 'name': 'Nameless'})
        ..add('nonsense');
      (json['progress'] as Map)['km_5000'] = {'value': 10, 'target': 0};
      final passport = _passport(json);
      expect(passport.earned.map((s) => s.key), ['madikeri']);
      expect(passport.catalog.places, hasLength(8));
      expect(passport.progress.containsKey('km_5000'), isFalse);
    });

    test('nothing readable is no passport at all', () {
      expect(Passport.fromJson(null), isNull);
      expect(Passport.fromJson('nope'), isNull);
      expect(Passport.fromJson(passportJson(withCatalog: false)), isNull);
      expect(PassportCatalog.fromJson('', catalogJson()), isNull);
      expect(PassportCatalog.fromJson('v1', {'places': [], 'milestones': []}),
          isNull);
    });

    test('the kept catalogue is used only for the version it is', () {
      final kept = PassportCatalog.fromJson(catalogVersion, catalogJson());
      final held = Passport.fromJson(passportJson(withCatalog: false),
          cached: kept);
      expect(held, isNotNull);
      expect(held!.catalog, same(kept));

      final moved = Passport.fromJson(
          passportJson(withCatalog: false, version: '2027-01-01.1'),
          cached: kept);
      expect(moved, isNull);
    });

    test('another rider\'s passport is stamps only', () {
      final theirs = RiderPassport.fromJson({
        'totals': {'stamps': 7, 'places': 5, 'milestones': 2},
        'earned': [
          {
            'key': 'first_ride',
            'name': 'First ride',
            'kind': 'milestone',
            'region': null,
            'elevationM': null,
            'earnedAt': '2026-08-01T06:30:00.000Z',
            'verified': false,
          },
          {
            'key': 'khardung_la',
            'name': 'Khardung La',
            'kind': 'pass',
            'region': 'Ladakh',
            'elevationM': 5359,
            'earnedAt': '2026-12-14T06:30:00.000Z',
            'verified': true,
          },
          {'key': 'x'},
        ],
      });
      expect(theirs.stamps, 7);
      expect(theirs.earned.map((s) => s.name), ['Khardung La', 'First ride']);
      final view = theirs.earned.first.view;
      expect(view.isEarned, isTrue);
      expect(view.earned!.rideId, isNull);
      expect(stampQuietLine(view), '5,359 m');
      expect(RiderPassport.fromJson(null).earned, isEmpty);
      expect(RiderPassport.fromJson({'earned': []}).stamps, 0);
    });
  });

  group('what the page shows', () {
    test('earned: places and milestones together, newest first', () {
      final stamps = earnedStamps(_passport());
      expect(stamps.map((s) => s.name),
          ['Khardung La', '1,000 km', 'Madikeri, Coorg', 'First ride']);
      expect(stamps.map((s) => s.isMilestone), [false, true, false, true]);
      expect(stamps.every((s) => s.isEarned), isTrue);
    });

    test('a stamp the catalogue no longer lists is left out', () {
      final json = passportJson(earned: [
        earnedJson('retired_place', '2026-12-14T06:30:00.000Z'),
        earnedJson('madikeri', '2026-10-05T06:30:00.000Z'),
      ]);
      expect(earnedStamps(_passport(json)).map((s) => s.key), ['madikeri']);
    });

    test('still to ride: every place not held, by name', () {
      final left = placesToRide(_passport());
      expect(left.map((s) => s.name), [
        'Gokarna',
        'Jaisalmer',
        'Konark',
        'Pachmarhi',
        'Pangong Tso',
        'Tawang',
      ]);
      expect(left.any((s) => s.isEarned), isFalse);
    });

    test('still to ride, by zone', () {
      final passport = _passport();
      List<String> names(PassportZone zone) =>
          placesToRide(passport, zone: zone).map((s) => s.name).toList();
      expect(names(PassportZone.north), ['Pangong Tso']);
      expect(names(PassportZone.south), ['Gokarna']);
      expect(names(PassportZone.west), ['Jaisalmer']);
      expect(names(PassportZone.east), ['Konark']);
      expect(names(PassportZone.northeast), ['Tawang']);
      expect(names(PassportZone.central), ['Pachmarhi']);
      expect(placesToRideByZone(passport), {
        PassportZone.north: 1,
        PassportZone.south: 1,
        PassportZone.west: 1,
        PassportZone.east: 1,
        PassportZone.northeast: 1,
        PassportZone.central: 1,
      });
    });

    test('a zone with everything earned has nothing left', () {
      final json = passportJson(earned: [
        earnedJson('khardung_la', '2026-12-14T06:30:00.000Z'),
        earnedJson('pangong_tso', '2026-12-15T06:30:00.000Z'),
      ]);
      final passport = _passport(json);
      expect(placesToRide(passport, zone: PassportZone.north), isEmpty);
      expect(placesToRideByZone(passport).containsKey(PassportZone.north),
          isFalse);
    });

    test('milestones to reach keep the catalogue\'s order and their progress',
        () {
      final left = milestonesToReach(_passport());
      expect(left.map((s) => s.key),
          ['km_5000', 'five_states', 'host_five', 'monsoon_rider']);
      expect(left[0].progress!.value, 3240);
      expect(left[0].progress!.target, 5000);
      expect(left[0].progress!.fraction, closeTo(0.648, 0.0001));
      expect(left[3].progress, isNull);
    });

    test('an earned milestone carries no progress', () {
      final earned = earnedStamps(_passport());
      expect(earned.firstWhere((s) => s.key == 'km_1000').progress, isNull);
    });

    test('the six zones, in the order of the chips', () {
      expect(PassportZone.values.map((z) => z.label),
          ['North', 'South', 'West', 'East', 'Northeast', 'Central']);
      expect(PassportZone.parse('NORTHEAST'), PassportZone.northeast);
      expect(PassportZone.parse('moon'), isNull);
      expect(PassportZone.parse(null), isNull);
    });
  });

  group('new since the passport was last opened', () {
    test('never opened: every stamp is new', () {
      expect(newStampKeys(['a', 'b'], null), {'a', 'b'});
      expect(newStampKeys([], null), isEmpty);
    });

    test('only what was not there last time', () {
      expect(newStampKeys(['a', 'b', 'c'], {'a', 'b'}), {'c'});
      expect(newStampKeys(['a', 'b'], {'a', 'b'}), isEmpty);
      expect(newStampKeys(['a'], <String>{}), {'a'});
    });

    test('a stamp that was seen and is gone does not come back as new', () {
      expect(newStampKeys(['a'], {'a', 'old'}), isEmpty);
    });
  });

  group('words', () {
    test('dates are day, short month and year', () {
      final at = DateTime(2026, 12, 4);
      expect(stampMonth(at), 'Dec 2026');
      expect(stampDay(at), '4 Dec 2026');
      expect(stampMonth(DateTime(2027, 1, 31)), 'Jan 2027');
    });

    test('numbers are grouped the Indian way, in metres and kilometres', () {
      expect(elevationLabel(5359), '5,359 m');
      expect(elevationLabel(920), '920 m');
      expect(kmLabel(8420), '8,420 km');
      expect(kmLabel(124800), '1,24,800 km');
      expect(kmLabel(0), '0 km');
      expect(stampCountLabel(0), '0 stamps');
      expect(stampCountLabel(1), '1 stamp');
      expect(stampCountLabel(12), '12 stamps');
    });

    test('the line under a stamp', () {
      final earned = earnedStamps(_passport());
      // A pass says how high it is.
      expect(stampQuietLine(earned[0]), '5,359 m');
      // Anything else says the month it came.
      expect(stampQuietLine(earned[1]), 'Nov 2026');
      // A hill station has an elevation too, and still shows the month.
      expect(stampQuietLine(earned[2]), 'Oct 2026');
      expect(stampQuietLine(_place(_passport(), 'gokarna')), 'Not yet');
    });

    test('progress in its own unit, never past the target', () {
      StampProgress p(int value, int target, String unit) =>
          StampProgress(value: value, target: target, unit: unit);
      expect(progressLabel(p(3240, 5000, 'km')), '3,240 of 5,000 km');
      expect(progressLabel(p(3, 5, 'states')), '3 of 5 states');
      expect(progressLabel(p(2, 5, 'rides')), '2 of 5 rides hosted');
      expect(progressLabel(p(7000, 5000, 'km')), '5,000 of 5,000 km');
      expect(progressLabel(p(1, 2, 'laps')), '1 of 2');
      expect(p(7000, 5000, 'km').fraction, 1);
      expect(p(0, 5000, 'km').fraction, 0);
    });

    test('where it was earned, with the ride when there is one', () {
      final at = DateTime(2026, 12, 14);
      expect(
          earnedLine(EarnedStamp(
              key: 'k', earnedAt: at, rideId: 'r', rideTitle: 'Ride to Leh')),
          'Earned on 14 Dec 2026 · Ride to Leh');
      expect(earnedLine(EarnedStamp(key: 'k', earnedAt: at)),
          'Earned on 14 Dec 2026');
    });

    test('how a locked stamp is earned, by its rule', () {
      final passport = _passport();
      // Riding across it is enough for a pass and a lake.
      for (final key in ['khardung_la', 'pangong_tso']) {
        expect(lockedLine(_place(passport, key)),
            'Complete a ride that crosses it to earn it',
            reason: key);
      }
      // The rest are places a ride ends at.
      for (final key in [
        'madikeri',
        'gokarna',
        'jaisalmer',
        'konark',
        'tawang',
        'pachmarhi',
      ]) {
        expect(lockedLine(_place(passport, key)),
            'Complete a ride that ends here to earn it',
            reason: key);
      }
      expect(lockedLine(milestonesToReach(passport).first), 'Not earned yet');
    });

    test('every kind has a name, and an unknown one is still a place', () {
      const names = {
        'pass': 'Mountain pass',
        'ghat': 'Ghat road',
        'hill_station': 'Hill station',
        'valley': 'Valley',
        'coast': 'Coast',
        'heritage': 'Heritage site',
        'desert': 'Desert',
        'mountain': 'Mountain',
        'island': 'Island',
        'lake': 'Lake',
        'landmark': 'Landmark',
        'milestone': 'Milestone',
        'crater': 'Place',
      };
      names.forEach((kind, name) => expect(stampKindLabel(kind), name));
      final passport = _passport();
      expect(stampWhereLine(_place(passport, 'khardung_la')),
          'Ladakh · Mountain pass');
      expect(stampWhereLine(milestonesToReach(passport).first), 'Milestone');
    });

    test('the fixed lines claim only what is true', () {
      expect(passportSourceLine, 'From rides you completed on Flettra');
      expect(stampVerifiedLine, 'Location confirmed during the ride');
      expect(stampPermitLine, 'Permit needed to ride here');
    });

    test('what a screen reader says for a stamp', () {
      final passport = _passport();
      final earned = earnedStamps(passport);
      expect(stampSemantics(earned[0]), 'Khardung La, earned Dec 2026');
      expect(stampSemantics(earned[0], isNew: true),
          'Khardung La, earned Dec 2026. New');
      expect(stampSemantics(_place(passport, 'gokarna')),
          'Gokarna, not earned yet');
      expect(stampSemantics(milestonesToReach(passport).first),
          '5,000 km, not earned yet. 3,240 of 5,000 km');
    });
  });

  group('asking the server', () {
    late PassportServer server;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({'user_id': 'u1'});
      SharedPreferences.setMockInitialValues({});
      ApiService.wakeRetryPause = Duration.zero;
      server = PassportServer();
      ApiService.debugAdapter = server;
    });

    tearDown(() {
      ApiService.debugAdapter = null;
      ApiService.wakeRetryPause = const Duration(seconds: 2);
    });

    test('the first visit downloads the catalogue and keeps it', () async {
      final passport = await ApiService().getMyPassport();
      expect(passport.catalog.places, hasLength(8));
      expect(server.askedWithVersion, [null]);
      final kept = await PassportCache.catalog();
      expect(kept!.version, catalogVersion);
      expect(kept.places, hasLength(8));
    });

    test('later visits say which catalogue they hold and reuse it', () async {
      await ApiService().getMyPassport();
      final again = await ApiService().getMyPassport();
      expect(server.askedWithVersion, [null, catalogVersion]);
      expect(server.passportCalls, 2);
      expect(again.catalog.places, hasLength(8));
      expect(earnedStamps(again), hasLength(4));
    });

    test('a catalogue the server has moved on from is fetched afresh',
        () async {
      await ApiService().getMyPassport();
      final next = passportJson(version: '2027-01-05.1');
      (next['catalog']['places'] as List).removeLast();
      server.passport = next;

      final passport = await ApiService().getMyPassport();
      expect(passport.catalog.version, '2027-01-05.1');
      expect(passport.catalog.places, hasLength(7));
      expect((await PassportCache.catalog())!.version, '2027-01-05.1');
    });

    test('a kept catalogue that cannot be read costs one more request',
        () async {
      SharedPreferences.setMockInitialValues(
          {'flettra.passport.catalog': '{not json'});
      final passport = await ApiService().getMyPassport();
      expect(passport.catalog.places, hasLength(8));
      expect(server.askedWithVersion, [null]);
    });

    test('an answer with no catalogue to read it against is asked for again',
        () async {
      // The phone holds the version the server names, but the server leaves
      // the catalogue out and the kept copy is of something else.
      SharedPreferences.setMockInitialValues({
        'flettra.passport.catalog':
            jsonEncode({'version': 'old', 'catalog': catalogJson()}),
      });
      final passport = await ApiService().getMyPassport();
      expect(passport.catalog.version, catalogVersion);
      expect(server.askedWithVersion, ['old']);
    });

    test('an unreadable answer is an error, not an empty passport', () async {
      server.passport = {'catalogVersion': catalogVersion, 'catalog': null};
      await expectLater(ApiService().getMyPassport(), throwsFormatException);
    });

    test('another rider\'s stamps come from their own route', () async {
      server.riderPassport = {
        'totals': {'stamps': 1, 'places': 1, 'milestones': 0},
        'earned': [
          {
            'key': 'khardung_la',
            'name': 'Khardung La',
            'kind': 'pass',
            'region': 'Ladakh',
            'elevationM': 5359,
            'earnedAt': '2026-12-14T06:30:00.000Z',
            'verified': false,
          },
        ],
      };
      final theirs = await ApiService().getRiderPassport('u2');
      expect(theirs.earned.single.name, 'Khardung La');
      expect(server.calls, ['GET /users/u2/passport']);

      server.riderPassport = null;
      await expectLater(
          ApiService().getRiderPassport('u3'), throwsA(anything));
    });

    test('the seen stamps are kept per rider', () async {
      expect(await PassportCache.seen(), isNull);
      await PassportCache.markSeen(['b', 'a', 'a']);
      expect(await PassportCache.seen(), {'a', 'b'});
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(seenKey('u1')), ['a', 'b']);

      // Someone else signs in on the same phone.
      FlutterSecureStorage.setMockInitialValues({'user_id': 'u2'});
      expect(await PassportCache.seen(), isNull);
      await PassportCache.markSeen(['z']);
      expect(prefs.getStringList(seenKey('u1')), ['a', 'b']);
      expect(prefs.getStringList(seenKey('u2')), ['z']);
    });
  });

  // The strict rule of this feature: a stamp comes from a completed ride's
  // plan, and the passport never asks for, reads or sends where the phone is.
  test('the passport files never touch the phone\'s location', () {
    const files = [
      'lib/src/services/api_passport.dart',
      'lib/src/utils/passport_models.dart',
      'lib/src/utils/passport_share.dart',
      'lib/src/screens/passport_screen.dart',
      'lib/src/widgets/passport/stamp_badge.dart',
      'lib/src/widgets/passport/stamp_sheet.dart',
      'lib/src/widgets/passport/passport_share_card.dart',
      'lib/src/widgets/passport/passport_entry.dart',
    ];
    final banned = RegExp(
        r'geolocator|geocoding|ride_locator|location_service|live_ride_session|'
        r'live_socket|Geolocator|getCurrentPosition|getLastKnownPosition|'
        r'requestPermission|permission_handler|Position\b|latitude|longitude|'
        r"\['lat'\]|\['lng'\]",
        caseSensitive: true);
    for (final path in files) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: '$path is missing');
      final code = file
          .readAsLinesSync()
          // Comments may say "location" to state the rule itself.
          .where((line) => !line.trimLeft().startsWith('//'))
          .join('\n');
      final hit = banned.firstMatch(code);
      expect(hit, isNull,
          reason: '$path mentions "${hit?.group(0)}": the passport works '
              'from completed rides only');
      for (final line in code.split('\n')) {
        if (!line.trimLeft().startsWith('import ')) continue;
        expect(line, isNot(contains('location')),
            reason: '$path imports a location file');
      }
    }
  });
}
