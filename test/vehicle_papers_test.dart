import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/utils/vehicle_papers.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

final today = d(2026, 12, 20);

PaperStatus dated(PaperKind kind, DateTime expiresOn) =>
    paperStatus(VehiclePaper(kind: kind, expiresOn: expiresOn), today: today);

PaperStatus service({int? dueKm, DateTime? by, int? odometer}) => paperStatus(
    VehiclePaper(kind: PaperKind.service, dueKm: dueKm, expiresOn: by),
    today: today,
    odometerKm: odometer);

void main() {
  group('the approved mockup', () {
    test('insurance with 12 days left is amber', () {
      expect(dated(PaperKind.insurance, d(2027, 1, 1)),
          const PaperStatus(PaperTone.warn, '12 days left', 'Expires 1 Jan 2027'));
    });

    test('a pollution certificate with months to run is green', () {
      expect(dated(PaperKind.puc, d(2027, 3, 14)),
          const PaperStatus(PaperTone.ok, 'Valid', 'Valid till 14 Mar 2027'));
    });

    test('a service 760 km away is neutral', () {
      expect(service(dueKm: 19000, odometer: 18240),
          const PaperStatus(PaperTone.neutral, '760 km to go', 'At 19,000 km'));
    });

    test('an expired licence is red and says Renew', () {
      expect(dated(PaperKind.licence, d(2026, 12, 3)),
          const PaperStatus(PaperTone.bad, 'Renew', 'Expired 3 Dec 2026'));
    });

    test('the odometer line', () {
      expect(odometerLine(18240), '18,240 km on the clock');
      expect(odometerLine(0), '0 km on the clock');
      expect(odometerLine(null), isNull);
    });
  });

  group('a dated paper', () {
    PaperStatus inDays(int days) =>
        dated(PaperKind.insurance, today.add(Duration(days: days)));

    test('is valid with more than 30 days', () {
      expect(inDays(31).tone, PaperTone.ok);
      expect(inDays(31).chip, 'Valid');
      expect(inDays(365).chip, 'Valid');
      expect(inDays(31).needsAttention, isFalse);
    });

    test('is due soon from 30 days down to its last day', () {
      expect(inDays(30), const PaperStatus(PaperTone.warn, '30 days left', 'Expires 19 Jan 2027'));
      expect(inDays(7).chip, '7 days left');
      expect(inDays(2).chip, '2 days left');
      expect(inDays(1), const PaperStatus(PaperTone.warn, 'Tomorrow', 'Expires 21 Dec 2026'));
      expect(inDays(0), const PaperStatus(PaperTone.warn, 'Today', 'Expires 20 Dec 2026'));
      for (final days in [30, 7, 1, 0]) {
        expect(inDays(days).needsAttention, isTrue, reason: '$days');
      }
    });

    test('is expired from the day after', () {
      expect(inDays(-1), const PaperStatus(PaperTone.bad, 'Renew', 'Expired 19 Dec 2026'));
      expect(inDays(-400).chip, 'Renew');
      expect(inDays(-1).needsAttention, isTrue);
    });

    test('reads the same for every dated kind', () {
      for (final kind in [PaperKind.insurance, PaperKind.puc, PaperKind.licence]) {
        expect(dated(kind, d(2026, 12, 27)).chip, '7 days left', reason: kind.name);
        expect(dated(kind, d(2026, 12, 19)).chip, 'Renew', reason: kind.name);
      }
    });

    test('ignores the odometer', () {
      expect(
          paperStatus(VehiclePaper(kind: PaperKind.puc, expiresOn: d(2027, 3, 14)),
              today: today, odometerKm: 5),
          dated(PaperKind.puc, d(2027, 3, 14)));
    });

    test('counts by the calendar across a month end and a leap day', () {
      final feb28 = d(2028, 2, 28);
      expect(
          paperStatus(VehiclePaper(kind: PaperKind.puc, expiresOn: d(2028, 3, 1)),
                  today: feb28)
              .chip,
          '2 days left');
      expect(
          paperStatus(VehiclePaper(kind: PaperKind.puc, expiresOn: d(2027, 1, 1)),
                  today: d(2026, 12, 31))
              .chip,
          'Tomorrow');
    });

    test('without a date it is not set', () {
      expect(paperStatus(const VehiclePaper(kind: PaperKind.insurance), today: today),
          paperNotSet(PaperKind.insurance));
      expect(paperNotSet(PaperKind.insurance).chip, 'Not set');
      expect(paperNotSet(PaperKind.insurance).needsAttention, isFalse);
      expect(paperNotSet(PaperKind.service).line, 'Add when it is due');
    });
  });

  group('a service', () {
    test('by reading: some way off, due soon within 500 km, then due', () {
      expect(service(dueKm: 19000, odometer: 18499),
          const PaperStatus(PaperTone.neutral, '501 km to go', 'At 19,000 km'));
      expect(service(dueKm: 19000, odometer: 18500),
          const PaperStatus(PaperTone.warn, '500 km to go', 'At 19,000 km'));
      expect(service(dueKm: 19000, odometer: 18999).chip, '1 km to go');
      expect(service(dueKm: 19000, odometer: 19000),
          const PaperStatus(PaperTone.bad, 'Service due', 'At 19,000 km'));
      expect(service(dueKm: 19000, odometer: 21500).chip, 'Service due');
      expect(service(dueKm: 120000, odometer: 118240).chip, '1,760 km to go');
    });

    test('by reading with no odometer yet asks for it, quietly', () {
      final status = service(dueKm: 19000);
      expect(status, const PaperStatus(PaperTone.neutral, 'Add odometer', 'At 19,000 km'));
      expect(status.needsAttention, isFalse);
    });

    test('by date: days to go, due soon within 30 days, then due', () {
      expect(service(by: d(2027, 3, 14)),
          const PaperStatus(PaperTone.neutral, '84 days to go', 'By 14 Mar 2027'));
      expect(service(by: d(2027, 1, 19)),
          const PaperStatus(PaperTone.warn, '30 days left', 'By 19 Jan 2027'));
      expect(service(by: d(2026, 12, 21)).chip, 'Tomorrow');
      expect(service(by: d(2026, 12, 20)).chip, 'Today');
      expect(service(by: d(2026, 12, 19)),
          const PaperStatus(PaperTone.bad, 'Service due', 'By 19 Dec 2026'));
    });

    test('by both: shows whichever is nearer to due, and both on its line', () {
      // Plenty of km left, but the date is close.
      expect(service(dueKm: 19000, by: d(2026, 12, 27), odometer: 18240),
          const PaperStatus(PaperTone.warn, '7 days left', 'At 19,000 km or by 27 Dec 2026'));
      // Plenty of days left, but the reading is close.
      expect(service(dueKm: 19000, by: d(2027, 3, 14), odometer: 18800).chip,
          '200 km to go');
      // Either one overdue is overdue.
      expect(service(dueKm: 19000, by: d(2027, 3, 14), odometer: 19001).tone,
          PaperTone.bad);
      expect(service(dueKm: 19000, by: d(2026, 12, 1), odometer: 100).chip,
          'Service due');
      // Level: km speaks.
      expect(service(dueKm: 19000, by: d(2027, 3, 14), odometer: 18240).chip,
          '760 km to go');
      expect(service(dueKm: 19000, by: d(2026, 12, 27), odometer: 18800).chip,
          '200 km to go');
      // No odometer: the date is all there is to go on.
      expect(service(dueKm: 19000, by: d(2027, 3, 14)).chip, '84 days to go');
    });

    test('with neither it is not set', () {
      expect(service(), paperNotSet(PaperKind.service));
    });
  });

  group('the summary line', () {
    GaragePapers garage({VehiclePaper? licence, List<VehiclePaper> v1 = const [], int? odometer}) =>
        GaragePapers(
          licence: licence,
          vehicles: {'v1': VehiclePapers(odometerKm: odometer, papers: v1)},
        );

    test('says nothing until a paper is added', () {
      expect(papersSummary(GaragePapers.none, vehicleIds: const ['v1'], today: today), isNull);
      expect(papersSummary(garage(), vehicleIds: const ['v1'], today: today), isNull);
    });

    test('all in order', () {
      final s = papersSummary(
          garage(v1: [VehiclePaper(kind: PaperKind.puc, expiresOn: d(2027, 3, 14))]),
          vehicleIds: const ['v1'],
          today: today)!;
      expect(s.text, 'All in order');
      expect(s.tone, PaperTone.ok);
    });

    test('counts what is due soon or overdue, the licence included', () {
      final papers = garage(
        licence: VehiclePaper(kind: PaperKind.licence, expiresOn: d(2026, 12, 3)),
        odometer: 18240,
        v1: [
          VehiclePaper(kind: PaperKind.insurance, expiresOn: d(2027, 1, 1)),
          VehiclePaper(kind: PaperKind.puc, expiresOn: d(2027, 3, 14)),
          const VehiclePaper(kind: PaperKind.service, dueKm: 19000),
        ],
      );
      final s = papersSummary(papers, vehicleIds: const ['v1'], today: today)!;
      expect(s.text, '2 papers need attention');
      expect(s.tone, PaperTone.bad);

      final one = papersSummary(papers.withLicence(null), vehicleIds: const ['v1'], today: today)!;
      expect(one.text, '1 paper needs attention');
      expect(one.tone, PaperTone.warn);
    });

    test('leaves out a vehicle that is no longer in the garage', () {
      final papers = garage(v1: [VehiclePaper(kind: PaperKind.insurance, expiresOn: d(2026, 1, 1))]);
      expect(papersSummary(papers, vehicleIds: const [], today: today), isNull);
    });
  });

  group('reading the server', () {
    final body = {
      'licence': {'kind': 'licence', 'expiresOn': '2026-12-03', 'dueKm': null, 'updatedAt': '2026-12-01T10:00:00.000Z'},
      'vehicles': [
        {
          'vehicleId': 'v1',
          'odometerKm': 18240,
          'papers': [
            {'kind': 'service', 'expiresOn': null, 'dueKm': 19000},
            {'kind': 'insurance', 'expiresOn': '2027-01-01', 'dueKm': null},
            {'kind': 'puc', 'expiresOn': '2027-03-14', 'dueKm': null},
          ],
        },
        {'vehicleId': 'v2', 'odometerKm': null, 'papers': []},
      ],
    };

    test('maps the licence, each vehicle, its odometer and its papers in card order', () {
      final papers = GaragePapers.fromJson(body);
      expect(papers.licence, VehiclePaper(kind: PaperKind.licence, expiresOn: d(2026, 12, 3)));
      expect(papers.vehicles.keys, ['v1', 'v2']);
      expect(papers.of('v1').odometerKm, 18240);
      expect(papers.of('v1').papers, [
        VehiclePaper(kind: PaperKind.insurance, expiresOn: d(2027, 1, 1)),
        VehiclePaper(kind: PaperKind.puc, expiresOn: d(2027, 3, 14)),
        const VehiclePaper(kind: PaperKind.service, dueKm: 19000),
      ]);
      expect(papers.of('v2').papers, isEmpty);
      expect(papers.of('v2').odometerKm, isNull);
      expect(papers.of('v2').missing, PaperKind.vehicleKinds);
      expect(papers.of('v1').missing, isEmpty);
    });

    test('a vehicle the server did not mention has no papers', () {
      final papers = GaragePapers.fromJson(body);
      expect(papers.of('just-added').papers, isEmpty);
      expect(papers.of('just-added').missing, PaperKind.vehicleKinds);
    });

    test('reads through the {data} envelope too', () {
      expect(GaragePapers.fromJson({'success': true, 'data': body}).of('v1').odometerKm, 18240);
    });

    test('tolerates anything missing, null or of the wrong type', () {
      for (final junk in [null, 'nope', 42, [], {}, {'vehicles': 'x'}, {'licence': 7, 'vehicles': [1, null, {}, {'vehicleId': ''}]}]) {
        final papers = GaragePapers.fromJson(junk);
        expect(papers.licence, isNull, reason: '$junk');
        expect(papers.vehicles, isEmpty, reason: '$junk');
      }
      final odd = GaragePapers.fromJson({
        'licence': {'kind': 'insurance', 'expiresOn': '2027-01-01'}, // not a licence
        'vehicles': [
          {
            'vehicleId': 7,
            'odometerKm': '18240',
            'papers': [
              {'kind': 'rc', 'expiresOn': '2027-01-01'}, // a kind this app does not know
              {'kind': 'licence', 'expiresOn': '2027-01-01'}, // not a vehicle's
              {'kind': 'insurance', 'expiresOn': '2027-02-30'}, // not a date
              {'kind': 'insurance'}, // nothing due
              {'kind': 'puc', 'expiresOn': '2027-03-14T00:00:00Z'}, // a time, refused
              {'kind': 'PUC', 'expiresOn': '2027-03-14', 'dueKm': 5},
              {'kind': 'service', 'dueKm': 19000.0},
              'junk',
            ],
          },
          {'vehicleId': 'v3', 'odometerKm': -5, 'papers': null},
          {'vehicleId': 'v4', 'odometerKm': 0},
          {'vehicleId': 'v5', 'odometerKm': 99999999},
        ],
      });
      expect(odd.licence, isNull);
      expect(odd.of('7').odometerKm, 18240);
      expect(odd.of('7').papers, [
        VehiclePaper(kind: PaperKind.puc, expiresOn: d(2027, 3, 14)),
        const VehiclePaper(kind: PaperKind.service, dueKm: 19000),
      ]);
      expect(odd.of('v3').odometerKm, isNull);
      expect(odd.of('v4').odometerKm, 0);
      expect(odd.of('v5').odometerKm, isNull);
    });

    test('one paper: a date, a reading, or nothing usable', () {
      expect(VehiclePaper.fromJson({'kind': 'service', 'expiresOn': '2027-03-14', 'dueKm': 19000}),
          VehiclePaper(kind: PaperKind.service, expiresOn: d(2027, 3, 14), dueKm: 19000));
      // Only a service has a reading.
      expect(VehiclePaper.fromJson({'kind': 'insurance', 'expiresOn': '2027-03-14', 'dueKm': 19000}),
          VehiclePaper(kind: PaperKind.insurance, expiresOn: d(2027, 3, 14)));
      expect(VehiclePaper.fromJson({'kind': 'service', 'dueKm': 0}), isNull);
      expect(VehiclePaper.fromJson({'kind': 'service', 'dueKm': 19000.5}), isNull);
      expect(VehiclePaper.fromJson(null), isNull);
      expect(VehiclePaper.fromJson('x'), isNull);
    });

    test('changes keep the card order and leave the rest alone', () {
      final v1 = GaragePapers.fromJson(body).of('v1');
      final renewed = v1.withPaper(VehiclePaper(kind: PaperKind.insurance, expiresOn: d(2028, 1, 1)));
      expect(renewed.papers.map((p) => p.kind), PaperKind.vehicleKinds);
      expect(renewed.of(PaperKind.insurance)!.expiresOn, d(2028, 1, 1));
      expect(renewed.odometerKm, 18240);

      final cleared = v1.without(PaperKind.puc);
      expect(cleared.papers.map((p) => p.kind), [PaperKind.insurance, PaperKind.service]);
      expect(cleared.missing, [PaperKind.puc]);
      expect(cleared.withPaper(VehiclePaper(kind: PaperKind.puc, expiresOn: d(2027, 6, 1))).papers.map((p) => p.kind),
          PaperKind.vehicleKinds);
      expect(v1.withOdometer(null).odometerKm, isNull);
      expect(v1.withOdometer(19000).papers, v1.papers);

      final all = GaragePapers.fromJson(body);
      expect(all.withLicence(null).licence, isNull);
      expect(all.withLicence(null).of('v1').papers, v1.papers);
      expect(all.withVehicle('v2', cleared).of('v2').papers, cleared.papers);
      expect(all.withVehicle('v2', cleared).licence, all.licence);
    });
  });

  group('what the sheet sends', () {
    test('a dated paper sends only its date', () {
      expect(paperPayload(PaperKind.insurance, expiresOn: d(2027, 1, 1)), {'expiresOn': '2027-01-01'});
      expect(paperPayload(PaperKind.licence, expiresOn: d(2031, 6, 30)), {'expiresOn': '2031-06-30'});
      // A reading typed before switching kinds is not sent along.
      expect(paperPayload(PaperKind.puc, expiresOn: d(2027, 3, 4), dueKm: '19000'), {'expiresOn': '2027-03-04'});
    });

    test('a service sends both, with null for the one left empty', () {
      expect(paperPayload(PaperKind.service, dueKm: ' 19000 '), {'expiresOn': null, 'dueKm': 19000});
      expect(paperPayload(PaperKind.service, expiresOn: d(2027, 3, 14)), {'expiresOn': '2027-03-14', 'dueKm': null});
      expect(paperPayload(PaperKind.service, expiresOn: d(2027, 3, 14), dueKm: '19000'),
          {'expiresOn': '2027-03-14', 'dueKm': 19000});
    });

    test('nothing in a payload could carry a document number or a photo', () {
      for (final kind in PaperKind.values) {
        final keys = paperPayload(kind, expiresOn: d(2027, 1, 1), dueKm: '5').keys.toSet();
        expect(keys.difference({'expiresOn', 'dueKm'}), isEmpty, reason: kind.name);
      }
    });

    test('ready to save', () {
      expect(paperReady(PaperKind.insurance), isFalse);
      expect(paperReady(PaperKind.insurance, expiresOn: d(2027, 1, 1)), isTrue);
      expect(paperReady(PaperKind.licence, dueKm: '19000'), isFalse);
      expect(paperReady(PaperKind.service), isFalse);
      expect(paperReady(PaperKind.service, dueKm: '19000'), isTrue);
      expect(paperReady(PaperKind.service, expiresOn: d(2027, 3, 14)), isTrue);
      expect(paperReady(PaperKind.service, dueKm: '0'), isFalse);
      expect(paperReady(PaperKind.service, expiresOn: d(2027, 3, 14), dueKm: '9999999'), isFalse);
    });

    test('a reading is whole km in range; empty is fine', () {
      expect(checkKm(''), isNull);
      expect(checkKm(' 19000 '), isNull);
      expect(checkKm('2000000'), isNull);
      expect(checkKm('2000001'), 'Enter a reading up to 20,00,000 km');
      expect(checkKm('0'), isNotNull);
      expect(checkKm('0', zeroAllowed: true), isNull);
      expect(checkKm('12.5'), isNotNull);
      expect(checkKm('-4', zeroAllowed: true), isNotNull);
      expect(checkKm('lots'), isNotNull);
    });

    test('the server paths', () {
      expect(PaperPaths.mine, '/users/me/papers');
      expect(PaperPaths.licence, '/users/me/papers/licence');
      expect(PaperPaths.paper('v1', PaperKind.puc), '/users/me/vehicles/v1/papers/puc');
      expect(PaperPaths.paper('v1', PaperKind.insurance), '/users/me/vehicles/v1/papers/insurance');
      expect(PaperPaths.paper('v1', PaperKind.service), '/users/me/vehicles/v1/papers/service');
      expect(PaperPaths.odometer('v1'), '/users/me/vehicles/v1/odometer');
    });
  });

  group('dates', () {
    test('the date bounds mirror the server: five years back, and per kind ahead', () {
      expect(PaperLimits.firstDate(today), d(2021, 12, 20));
      expect(PaperLimits.lastDate(PaperKind.insurance, today), d(2032, 12, 20));
      expect(PaperLimits.lastDate(PaperKind.puc, today), d(2028, 12, 20));
      expect(PaperLimits.lastDate(PaperKind.service, today), d(2029, 12, 20));
      expect(PaperLimits.lastDate(PaperKind.licence, today), d(2051, 12, 20));
      // 29 Feb lands on 28 Feb in a short year.
      expect(PaperLimits.lastDate(PaperKind.puc, d(2028, 2, 29)), d(2030, 2, 28));
      expect(PaperLimits.firstDate(d(2028, 2, 29)), d(2023, 2, 28));
      expect(PaperLimits.maxKm, 2000000);
    });

    test('the calendar opens on the saved date, or today, inside the bounds', () {
      expect(initialPaperDate(PaperKind.puc, today), today);
      expect(initialPaperDate(PaperKind.puc, today, d(2027, 3, 14)), d(2027, 3, 14));
      expect(initialPaperDate(PaperKind.puc, today, d(2040, 1, 1)), d(2028, 12, 20));
      expect(initialPaperDate(PaperKind.puc, today, d(2001, 1, 1)), d(2021, 12, 20));
    });

    test('today is India\'s date, whatever zone the phone is in', () {
      // 18:29 UTC is 23:59 in India; a minute later it is the next day there.
      expect(indiaToday(DateTime.utc(2026, 12, 20, 18, 29)), d(2026, 12, 20));
      expect(indiaToday(DateTime.utc(2026, 12, 20, 18, 30)), d(2026, 12, 21));
      expect(indiaToday(DateTime.utc(2026, 12, 19, 23, 59)), d(2026, 12, 20));
      expect(indiaToday(DateTime.utc(2026, 12, 31, 20, 0)), d(2027, 1, 1));
    });

    test('date keys go both ways, and only real dates come back', () {
      expect(parseDateKey('2027-03-14'), d(2027, 3, 14));
      expect(dateKey(d(2027, 3, 4)), '2027-03-04');
      expect(dateKey(dateOnly(DateTime(2027, 3, 14, 23, 59))), '2027-03-14');
      for (final bad in ['2027-02-30', '2027-3-14', '14-03-2027', '2027-03-14T00:00:00Z', '', null, 20270314]) {
        expect(parseDateKey(bad), isNull, reason: '$bad');
      }
      expect(parseDateKey('2028-02-29'), d(2028, 2, 29));
    });

    test('dates read "14 Mar 2027"', () {
      expect(paperDateLabel(d(2027, 3, 14)), '14 Mar 2027');
      expect(paperDateLabel(d(2026, 12, 3)), '3 Dec 2026');
    });

    test('days between ignores the time of day', () {
      expect(daysBetween(d(2026, 12, 20), d(2027, 1, 1)), 12);
      expect(daysBetween(d(2026, 12, 20), d(2026, 12, 3)), -17);
      expect(daysBetween(DateTime(2026, 12, 20, 23), DateTime(2026, 12, 21, 1)), 1);
    });

    test('km are grouped the Indian way', () {
      expect(formatKm(0), '0');
      expect(formatKm(760), '760');
      expect(formatKm(18240), '18,240');
      expect(formatKm(118240), '1,18,240');
      expect(formatKm(2000000), '20,00,000');
      expect(formatKm(12345678), '1,23,45,678');
    });
  });

  group('kinds', () {
    test('wire names and labels', () {
      expect(PaperKind.values.map((k) => k.wire), ['insurance', 'puc', 'service', 'licence']);
      expect(PaperKind.values.map((k) => k.label),
          ['Insurance', 'Pollution certificate', 'Next service', 'Driving licence']);
      expect(PaperKind.parse(' PUC '), PaperKind.puc);
      expect(PaperKind.parse('rc'), isNull);
      expect(PaperKind.parse(null), isNull);
    });

    test('the licence is the rider\'s, not a vehicle\'s', () {
      expect(PaperKind.licence.forVehicle, isFalse);
      expect(PaperKind.vehicleKinds, [PaperKind.insurance, PaperKind.puc, PaperKind.service]);
    });
  });
}
