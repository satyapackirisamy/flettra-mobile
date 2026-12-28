import 'package:flettra_mobile/src/utils/live_route.dart';
import 'package:flettra_mobile/src/utils/signal_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'signal_fakes.dart';

/// A straight road north from Mysore: a kilometre is 1/111.2 of a degree.
const _start = (lat: 12.30, lng: 76.60);
({double lat, double lng}) _at(double km) =>
    (lat: _start.lat + km / 111.2, lng: _start.lng);

void main() {
  final line = RouteLine.of([_at(0), _at(50), _at(100)]);

  group('the six signals', () {
    test('are these, in this order, with the names the server knows', () {
      expect([for (final k in SignalKind.values) k.wire],
          ['fuel_stop', 'regroup', 'break', 'slow_down', 'all_good', 'need_help']);
      expect([for (final k in SignalKind.values) k.label],
          ['Fuel stop', 'Regroup', 'Break', 'Slow down', 'All good', 'Need help']);
      for (final k in SignalKind.values) {
        expect(SignalKind.fromWire(k.wire), k);
      }
      expect(SignalKind.fromWire('sos'), isNull);
      expect(SignalKind.fromWire(null), isNull);
    });

    test('are said in a sentence', () {
      expect(SignalKind.fuelStop.spoken('Arjun'), 'Arjun says fuel stop');
      expect(SignalKind.regroup.spoken('Priya'), 'Priya says regroup');
      expect(SignalKind.takeBreak.spoken('Priya'), 'Priya says take a break');
      expect(SignalKind.slowDown.spoken('Priya'), 'Priya says slow down');
      expect(SignalKind.allGood.spoken('Priya'), 'Priya says all good');
      expect(SignalKind.needHelp.spoken('Priya'), 'Priya needs help');
      expect(SignalKind.fuelStop.spoken('  '), 'A rider says fuel stop');
    });

    test('a push says the same, and nothing for a kind this app does not know', () {
      expect(signalSpokenFor({'kind': 'fuel_stop', 'senderName': 'Arjun'}),
          'Arjun says fuel stop');
      expect(signalSpokenFor({'kind': 'regroup'}), 'A rider says regroup');
      expect(signalSpokenFor({'kind': 'horn', 'senderName': 'Arjun'}), isNull);
      expect(signalSpokenFor({'senderName': 'Arjun'}), isNull);
    });
  });

  group('a signal from the server', () {
    test('is read whole', () {
      final at = DateTime.utc(2026, 12, 26, 6, 30);
      final s = RideSignal.fromJson({
        'id': 's-1',
        'rideId': 'ride-1',
        'kind': 'fuel_stop',
        'label': 'Fuel stop',
        'senderId': 'u-1',
        'senderName': 'Arjun',
        'lat': 10.0889,
        'lng': 77.0595,
        'at': at.toIso8601String(),
        'mine': false,
        'acked': true,
        'acks': [
          {'userId': 'u-2', 'name': 'Priya', 'at': at.toIso8601String()},
          {'name': 'No id'},
        ],
        'recipients': 3,
      })!;
      expect(s.title, 'Arjun: Fuel stop');
      expect(s.kind, SignalKind.fuelStop);
      expect(s.position, (lat: 10.0889, lng: 77.0595));
      expect(s.at.toUtc(), at);
      expect(s.mine, isFalse);
      expect(s.acked, isTrue);
      expect([for (final a in s.acks) a.name], ['Priya']);
      expect(s.recipients, 3);
    });

    test('has no position without both halves', () {
      expect(
          RideSignal.fromJson({'id': 's', 'kind': 'regroup', 'lat': 10.1})!.position,
          isNull);
    });

    test('is left out when it has no id or a kind this app does not know', () {
      expect(RideSignal.fromJson({'kind': 'regroup'}), isNull);
      expect(RideSignal.fromJson({'id': 's', 'kind': 'horn'}), isNull);
      expect(RideSignal.fromJson('nonsense'), isNull);
      expect(
          RideSignal.listFromJson([
            {'id': 'a', 'kind': 'regroup'},
            {'id': 'b', 'kind': 'horn'},
            null,
          ]).map((s) => s.id),
          ['a']);
      expect(RideSignal.listFromJson({'not': 'a list'}), isEmpty);
    });

    test('goes back and forth through the fakes unchanged', () {
      final s = fakeSignal(lat: 12.5, lng: 76.6, acks: [
        SignalAck(userId: 'u-2', name: 'Priya', at: DateTime(2026, 12, 26, 12)),
      ]);
      final back = RideSignal.fromJson(signalJson(s))!;
      expect(back.title, s.title);
      expect(back.position, s.position);
      expect(back.acks.single.name, 'Priya');
    });
  });

  group('where the sender is', () {
    test('is ahead or behind along the route when both are on it', () {
      expect(signalWhere(me: _at(10), sender: _at(12), line: line), '2 km ahead of you');
      expect(signalWhere(me: _at(10), sender: _at(8.5), line: line),
          '1.5 km behind you');
      expect(signalWhere(me: _at(10), sender: _at(10.4), line: line),
          '400 m ahead of you');
      expect(signalWhere(me: _at(10), sender: _at(34), line: line),
          '24 km ahead of you');
      expect(signalWhere(me: _at(10), sender: _at(10.01), line: line), 'With you');
    });

    test('is a straight distance when one of us is off the route', () {
      final off = (lat: _at(10).lat, lng: _start.lng + 0.2); // some 20 km east
      expect(signalWhere(me: _at(10), sender: off, line: line), endsWith(' km away'));
      expect(signalWhere(me: off, sender: _at(10), line: line), endsWith(' km away'));
    });

    test('is a straight distance without a route', () {
      expect(signalWhere(me: _at(10), sender: _at(13), line: null), '3 km away');
      expect(signalWhere(me: _at(10), sender: _at(10), line: null), 'With you');
    });

    test('is left out when either position is missing', () {
      expect(signalWhere(me: null, sender: _at(12), line: line), isNull);
      expect(signalWhere(me: _at(10), sender: null, line: line), isNull);
    });

    test('keeps one decimal under ten kilometres, and drops a zero', () {
      expect(signalKm(0.42), '420 m');
      expect(signalKm(1.0), '1 km');
      expect(signalKm(1.46), '1.5 km');
      expect(signalKm(2.04), '2 km');
      expect(signalKm(9.96), '10 km');
      expect(signalKm(14.4), '14 km');
    });
  });

  test('how long ago', () {
    final now = DateTime(2026, 12, 26, 12);
    expect(signalAgo(now, now), 'Just now');
    expect(signalAgo(now.subtract(const Duration(seconds: 19)), now), 'Just now');
    expect(signalAgo(now.subtract(const Duration(seconds: 45)), now), '40 sec ago');
    expect(signalAgo(now.subtract(const Duration(minutes: 4)), now), '4 min ago');
    expect(signalAgo(now.subtract(const Duration(hours: 2)), now), '2 h ago');
    // The server's clock a little ahead of the phone's.
    expect(signalAgo(now.add(const Duration(seconds: 3)), now), 'Just now');
  });

  group('who has it', () {
    SignalAck ack(String name) =>
        SignalAck(userId: name.toLowerCase(), name: name, at: DateTime(2026));

    test('names them, and counts the rest', () {
      expect(
          signalAckLine(
              fakeSignal(mine: true, acks: [ack('Priya'), ack('Karthik')])),
          'Priya, Karthik · 1 not yet');
    });

    test('says so when everyone has', () {
      expect(
          signalAckLine(fakeSignal(
              mine: true, acks: [ack('Priya'), ack('Karthik'), ack('Meera')])),
          'Priya, Karthik, Meera · everyone has it');
    });

    test('waits while nobody has', () {
      expect(signalAckLine(fakeSignal(mine: true)), 'Waiting for 3 riders');
      expect(signalAckLine(fakeSignal(mine: true, recipients: 1)),
          'Waiting for 1 rider');
      expect(signalAckLine(fakeSignal(mine: true, recipients: 0)),
          'No one else is on this ride yet');
    });

    test('shortens a long list', () {
      expect(
          signalAckLine(fakeSignal(
              mine: true,
              recipients: 6,
              acks: [ack('A'), ack('B'), ack('C'), ack('D'), ack('E')])),
          'A, B, C +2 · 1 not yet');
    });
  });
}
