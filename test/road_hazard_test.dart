import 'package:flettra_mobile/src/utils/live_route.dart';
import 'package:flettra_mobile/src/utils/road_hazard.dart';
import 'package:flutter_test/flutter_test.dart';

import 'live_fakes.dart';

/// A straight road north from Mysore: a kilometre is 1/111.2 of a degree.
const _start = (lat: 12.30, lng: 76.60);
({double lat, double lng}) _at(double km, {double eastKm = 0}) =>
    (lat: _start.lat + km / 111.2, lng: _start.lng + eastKm / 108.6);

final _road = RouteLine.of([_at(0), _at(50), _at(100)])!;
final _now = DateTime(2026, 12, 20, 9, 30);

RoadHazard _hazard(double km,
        {String id = 'hz-1',
        HazardKind kind = HazardKind.landslide,
        double eastKm = 0,
        String? note,
        bool mine = false,
        int confirmations = 0,
        HazardVote? myVote,
        Duration age = const Duration(minutes: 20),
        Duration left = const Duration(hours: 24)}) =>
    fakeHazard(
      id: id,
      kind: kind,
      lat: _at(km, eastKm: eastKm).lat,
      lng: _at(km, eastKm: eastKm).lng,
      note: note,
      mine: mine,
      confirmations: confirmations,
      myVote: myVote,
      now: _now,
      age: age,
      left: left,
    );

void main() {
  group('kinds', () {
    test('are the seven the server takes, each with words of its own', () {
      expect([for (final k in HazardKind.values) k.wire], [
        'pothole',
        'landslide',
        'road_closed',
        'waterlogging',
        'accident',
        'animals',
        'other',
      ]);
      expect({for (final k in HazardKind.values) k.label}, hasLength(7));
      expect(HazardKind.pothole.label, 'Bad stretch');
      expect(HazardKind.roadClosed.label, 'Road closed');
      expect(HazardKind.animals.label, 'Animals on road');
      // In a sentence it is a "Hazard"; as a choice it is "Something else".
      expect(HazardKind.other.label, 'Hazard');
      expect(HazardKind.other.choice, 'Something else');
      expect(HazardKind.landslide.choice, 'Landslide');
    });

    test('nothing about police or speed checks', () {
      for (final k in HazardKind.values) {
        final words = '${k.wire} ${k.label} ${k.choice}'.toLowerCase();
        expect(words, isNot(matches(RegExp('police|speed|trap|check'))));
      }
    });

    test('a kind or a vote this version does not know is not read', () {
      expect(HazardKind.parse('landslide'), HazardKind.landslide);
      expect(HazardKind.parse('police'), isNull);
      expect(HazardKind.parse(null), isNull);
      expect(HazardVote.parse('confirm'), HazardVote.confirm);
      expect(HazardVote.parse('clear'), HazardVote.clear);
      expect(HazardVote.parse('maybe'), isNull);
      expect(HazardVote.parse(null), isNull);
    });
  });

  group('reading a report', () {
    final json = {
      'id': 'hz-9',
      'kind': 'landslide',
      'note': ' One lane open ',
      'lat': 12.4244,
      'lng': 75.7382,
      'reporterName': 'Vikram',
      'mine': false,
      'createdAt': '2026-12-20T04:00:00.000Z',
      'expiresAt': '2026-12-21T04:00:00.000Z',
      'confirmations': 3,
      'myVote': 'confirm',
    };

    test('takes every field as the server sends it', () {
      final h = RoadHazard.fromJson(json)!;
      expect(h.id, 'hz-9');
      expect(h.kind, HazardKind.landslide);
      expect(h.note, 'One lane open');
      expect(h.lat, 12.4244);
      expect(h.lng, 75.7382);
      expect(h.reporterName, 'Vikram');
      expect(h.mine, isFalse);
      expect(h.createdAt.toUtc(), DateTime.utc(2026, 12, 20, 4));
      expect(h.expiresAt.toUtc(), DateTime.utc(2026, 12, 21, 4));
      expect(h.confirmations, 3);
      expect(h.myVote, HazardVote.confirm);
    });

    test('fills in what may be missing', () {
      final h = RoadHazard.fromJson({
        ...json,
        'note': null,
        'reporterName': '',
        'confirmations': null,
        'myVote': null,
        'mine': true,
        'lat': '12.4244',
        'lng': '75.7382',
      })!;
      expect(h.note, isNull);
      expect(h.reporterName, 'A rider');
      expect(h.confirmations, 0);
      expect(h.myVote, isNull);
      expect(h.mine, isTrue);
      expect(h.lat, 12.4244);
    });

    test('is nothing without an id, a known kind, a position or its times', () {
      expect(RoadHazard.fromJson(null), isNull);
      expect(RoadHazard.fromJson('hz-9'), isNull);
      expect(RoadHazard.fromJson({...json, 'id': ''}), isNull);
      expect(RoadHazard.fromJson({...json, 'kind': 'police'}), isNull);
      expect(RoadHazard.fromJson({...json, 'lat': null}), isNull);
      expect(RoadHazard.fromJson({...json, 'lng': 'east'}), isNull);
      expect(RoadHazard.fromJson({...json, 'lat': 120}), isNull);
      expect(RoadHazard.fromJson({...json, 'createdAt': null}), isNull);
      expect(RoadHazard.fromJson({...json, 'expiresAt': 'soon'}), isNull);
    });

    test('a list keeps the whole reports and drops the rest', () {
      final list = RoadHazard.listFromJson([
        json,
        {...json, 'id': 'hz-10', 'kind': 'something_new'},
        'noise',
        {...json, 'id': 'hz-11'},
      ]);
      expect([for (final h in list) h.id], ['hz-9', 'hz-11']);
      expect(RoadHazard.listFromJson({'not': 'a list'}), isEmpty);
      expect(RoadHazard.listFromJson(null), isEmpty);
    });

    test('goes through its own JSON unchanged', () {
      final h = _hazard(10, note: 'Rocks', confirmations: 2, myVote: HazardVote.clear);
      expect(RoadHazard.fromJson(hazardJson(h)), h);
    });
  });

  group('the card', () {
    test('titles a report with its kind and its note', () {
      expect(_hazard(1).title, 'Landslide');
      expect(_hazard(1, note: 'One lane open').title, 'Landslide, one lane open');
      expect(_hazard(1, kind: HazardKind.other, note: 'Oil on the road').title,
          'Hazard, oil on the road');
      // A word written in capitals stays that way.
      expect(_hazard(1, kind: HazardKind.roadClosed, note: 'NH 275 blocked').title,
          'Road closed, NH 275 blocked');
      expect(_hazard(1, note: 'A').title, 'Landslide, a');
    });

    test('says how far and on which side, along the route', () {
      String? place(double hazardKm, double myKm, {double eastKm = 0}) {
        final p = hazardPlace(_hazard(hazardKm, eastKm: eastKm), _at(myKm), _road);
        return p == null ? null : hazardPlaceText(p);
      }

      expect(place(50, 38), '12 km ahead');
      expect(place(20.8, 20), '800 m ahead');
      expect(place(20, 23), '3 km behind');
      expect(place(20, 20), 'Right here');
      // Off the route, it is only so far away.
      expect(place(40, 38, eastKm: 3), matches(RegExp(r'^4 km away$')));
    });

    test('measures in a straight line with no route, or from off the route', () {
      final h = _hazard(30);
      expect(hazardPlaceText(hazardPlace(h, _at(27), null)!), '3 km away');
      final offRoute = _at(27, eastKm: 4);
      expect(hazardPlaceText(hazardPlace(h, offRoute, _road)!), '5 km away');
      expect(hazardPlaceText(hazardPlace(h, _at(30), null)!), 'Right here');
    });

    test('says nothing about distance without a position', () {
      expect(hazardPlace(_hazard(30), null, _road), isNull);
      expect(hazardPlace(_hazard(30), null, null), isNull);
    });

    test('says who reported it and how long ago', () {
      final h = _hazard(50);
      expect(hazardByline(h, me: _at(38), line: _road, now: _now),
          '12 km ahead · Vikram, 20 min ago');
      expect(hazardByline(h, me: null, line: _road, now: _now), 'Vikram, 20 min ago');
      expect(
          hazardByline(_hazard(50, mine: true), me: _at(38), line: _road, now: _now),
          '12 km ahead · You, 20 min ago');
    });

    test('words the age as the notifications do, mid-sentence', () {
      String age(Duration d) => hazardAge(_now.subtract(d), _now);
      expect(age(const Duration(seconds: 20)), 'just now');
      expect(age(const Duration(minutes: 20)), '20 min ago');
      expect(age(const Duration(hours: 2)), '2 h ago');
      expect(age(const Duration(hours: 20)), 'yesterday');
      expect(age(const Duration(days: 3)), 'Thu');
    });

    test('says who else has seen it', () {
      expect(hazardConfirmLine(_hazard(1)), 'Be the first to confirm');
      expect(hazardConfirmLine(_hazard(1, confirmations: 1)), '1 rider confirmed it');
      expect(hazardConfirmLine(_hazard(1, confirmations: 3)), '3 riders confirmed it');
      expect(hazardConfirmLine(_hazard(1, mine: true)), 'No one has confirmed it yet');
      expect(hazardConfirmLine(_hazard(1, mine: true, confirmations: 2)),
          '2 riders confirmed it');
      expect(hazardConfirmLine(_hazard(1, confirmations: 3, myVote: HazardVote.clear)),
          'You marked it cleared. It goes once more riders agree.');
    });
  });

  group('my own answer, before the server replies', () {
    test('"Still there" counts me in', () {
      final after = _hazard(1, confirmations: 2).withVote(HazardVote.confirm);
      expect(after.myVote, HazardVote.confirm);
      expect(after.confirmations, 3);
    });

    test('"Cleared" takes my confirmation back', () {
      final after = _hazard(1, confirmations: 3, myVote: HazardVote.confirm)
          .withVote(HazardVote.clear);
      expect(after.myVote, HazardVote.clear);
      expect(after.confirmations, 2);
      // From no answer, the count others see does not move.
      expect(_hazard(1, confirmations: 3).withVote(HazardVote.clear).confirmations, 3);
    });

    test('back to "Still there" counts me in again', () {
      final after = _hazard(1, confirmations: 2, myVote: HazardVote.clear)
          .withVote(HazardVote.confirm);
      expect(after.confirmations, 3);
    });

    test('the same answer twice, or any answer on my own report, changes nothing', () {
      final confirmed = _hazard(1, confirmations: 3, myVote: HazardVote.confirm);
      expect(identical(confirmed.withVote(HazardVote.confirm), confirmed), isTrue);
      final own = _hazard(1, mine: true);
      expect(identical(own.withVote(HazardVote.clear), own), isTrue);
    });

    test('never counts below nothing', () {
      final odd = _hazard(1, confirmations: 0, myVote: HazardVote.confirm);
      expect(odd.withVote(HazardVote.clear).confirmations, 0);
    });
  });

  group('the heads-up', () {
    HazardAhead? ahead(List<RoadHazard> hazards,
            {double myKm = 20, double myEastKm = 0, Set<String> dismissed = const {}}) =>
        nearestHazardAhead(hazards,
            me: _at(myKm, eastKm: myEastKm),
            line: _road,
            now: _now,
            dismissed: dismissed);

    test('is for a hazard within 5 km ahead on the route', () {
      final found = ahead([_hazard(23)])!;
      expect(found.hazard.id, 'hz-1');
      expect(found.km, closeTo(3, 0.05));
      expect(hazardHeadsUp(found), 'Landslide 3 km ahead');
      expect(ahead([_hazard(24.9)]), isNotNull);
      expect(ahead([_hazard(25.2)]), isNull);
    });

    test('words a near one in metres, and a closed road as it is', () {
      expect(hazardHeadsUp(ahead([_hazard(20.6)])!), 'Landslide 600 m ahead');
      expect(hazardHeadsUp(ahead([_hazard(22, kind: HazardKind.roadClosed)])!),
          'Road closed 2 km ahead');
      expect(hazardHeadsUp(ahead([_hazard(22, kind: HazardKind.other)])!),
          'Hazard 2 km ahead');
    });

    test('is the nearest one only', () {
      final found = ahead([
        _hazard(24, id: 'far'),
        _hazard(21, id: 'near'),
        _hazard(23, id: 'middle'),
      ])!;
      expect(found.hazard.id, 'near');
    });

    test('leaves out what is behind me or right where I am', () {
      expect(ahead([_hazard(19)]), isNull);
      expect(ahead([_hazard(20.02)]), isNull);
    });

    test('leaves out my own, the ones I marked cleared, and the ones I closed', () {
      expect(ahead([_hazard(22, mine: true)]), isNull);
      expect(ahead([_hazard(22, myVote: HazardVote.clear)]), isNull);
      expect(ahead([_hazard(22)], dismissed: {'hz-1'}), isNull);
      // One I confirmed still warns me.
      expect(ahead([_hazard(22, myVote: HazardVote.confirm)]), isNotNull);
      // With the nearest closed, the next one takes its place.
      final next = ahead([_hazard(21, id: 'a'), _hazard(23, id: 'b')], dismissed: {'a'});
      expect(next!.hazard.id, 'b');
    });

    test('leaves out a report that ran out, or that is off the route', () {
      expect(ahead([_hazard(22, left: const Duration(minutes: -1))]), isNull);
      expect(ahead([_hazard(22, eastKm: 0.8)]), isNull);
      expect(ahead([_hazard(22, eastKm: 0.3)]), isNotNull);
    });

    test('cannot be known without a route or a position, or from off the route', () {
      final h = [_hazard(22)];
      expect(nearestHazardAhead(h, me: null, line: _road, now: _now), isNull);
      expect(nearestHazardAhead(h, me: _at(20), line: null, now: _now), isNull);
      expect(ahead(h, myEastKm: 5), isNull);
    });
  });

  group('the route page', () {
    test('counts in plain words', () {
      expect(hazardCountLine(1), '1 hazard reported on this route');
      expect(hazardCountLine(2), '2 hazards reported on this route');
    });

    test('keeps the reports on the route that are still up', () {
      final all = [
        _hazard(10, id: 'on'),
        _hazard(30, id: 'off', eastKm: 2),
        _hazard(40, id: 'old', left: const Duration(seconds: -5)),
      ];
      expect([for (final h in hazardsAlong(all, _road, _now)) h.id], ['on']);
      // With no line to measure against, all that are still up are kept.
      expect([for (final h in hazardsAlong(all, null, _now)) h.id], ['on', 'off']);
    });
  });

  test('reports are for India, its islands, and just over the border', () {
    expect(hazardInIndia(12.97, 77.59), isTrue); // Bengaluru
    expect(hazardInIndia(34.16, 77.58), isTrue); // Leh
    expect(hazardInIndia(11.62, 92.73), isTrue); // Port Blair
    expect(hazardInIndia(27.70, 85.32), isTrue); // Kathmandu
    expect(hazardInIndia(51.5, -0.12), isFalse); // London
    expect(hazardInIndia(1.35, 103.8), isFalse); // Singapore
    expect(hazardInIndia(0, 0), isFalse);
  });

  test('a report is on the map until it runs out', () {
    final h = _hazard(1, left: const Duration(hours: 2));
    expect(h.activeAt(_now), isTrue);
    expect(h.activeAt(_now.add(const Duration(hours: 2))), isFalse);
    expect(_hazard(1, kind: HazardKind.roadClosed).closesRoad, isTrue);
    expect(h.closesRoad, isFalse);
  });
}
