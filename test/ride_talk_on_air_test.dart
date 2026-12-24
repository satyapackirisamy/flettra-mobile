import 'dart:typed_data';

import 'package:flettra_mobile/src/services/ride_talk.dart';
import 'package:flettra_mobile/src/utils/ride_talk_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ride_talk_fakes.dart';

/// Who wears the talking ring: the one rule ([talkOnAir]) every surface
/// reads, and the service's [RideTalk.onAir] that feeds it.

TalkClip _clip(String userId, String name) => TalkClip(
      id: 'clip-$userId',
      rideId: 'ride-1',
      userId: userId,
      name: name,
      duration: const Duration(seconds: 3),
      audio: Uint8List(32),
      levels: const [0.2, 0.8],
      sentAt: DateTime(2026, 12, 20, 10),
      replay: false,
    );

const _roster = [
  {'userId': 'me-1', 'name': 'Arjun'},
  {'userId': 'kabir-1', 'name': 'Kabir'},
  {'userId': 'meera-1', 'name': 'Meera'},
];

void main() {
  group('the rule', () {
    test('a clip playing here rings the rider who said it, and no one else',
        () {
      final air = talkOnAir(
          playing: _clip('kabir-1', 'Kabir'), micLive: false, myId: 'me-1');
      expect(air.heardId, 'kabir-1');
      expect(air.me, isFalse);
      expect(air.rings('kabir-1'), isTrue);
      expect(air.rings('meera-1'), isFalse);
      expect(air.rings('me-1'), isFalse);
      expect(air.nobodyTalking, isFalse);
      expect(air.lineFor('kabir-1'), 'Kabir is talking');
      expect(air.tagFor('kabir-1'), 'Kabir is talking');
      expect(air.lineFor('meera-1'), isNull);
      expect(air.tagFor('meera-1'), isNull);
    });

    test('while I talk, I am ringed: said as "You", and no tag', () {
      final air = talkOnAir(playing: null, micLive: true, myId: 'me-1');
      expect(air.heardId, isNull);
      expect(air.me, isTrue);
      expect(air.rings('me-1'), isTrue);
      expect(air.rings('kabir-1'), isFalse);
      expect(air.lineFor('me-1'), 'You are talking');
      // My own pin has the ring and the halo, never the tag.
      expect(air.tagFor('me-1'), isNull);
    });

    test('a clip playing while I talk rings us both', () {
      final air = talkOnAir(
          playing: _clip('kabir-1', 'Kabir'), micLive: true, myId: 'me-1');
      expect(air.rings('kabir-1'), isTrue);
      expect(air.rings('me-1'), isTrue);
      expect(air.rings('meera-1'), isFalse);
      expect(air.tagFor('kabir-1'), 'Kabir is talking');
      expect(air.tagFor('me-1'), isNull);
    });

    test('nobody talking: no ring and no tag for anyone', () {
      final air = talkOnAir(playing: null, micLive: false, myId: 'me-1');
      expect(air, TalkOnAir.nobody);
      expect(air.nobodyTalking, isTrue);
      for (final id in ['me-1', 'kabir-1', 'meera-1']) {
        expect(air.rings(id), isFalse);
        expect(air.lineFor(id), isNull);
        expect(air.tagFor(id), isNull);
      }
    });

    test('the rule has no way to ring a rider who only holds the floor', () {
      // The floor is not one of its inputs: only what plays here, and my
      // own microphone.
      final air = talkOnAir(playing: null, micLive: false, myId: 'me-1');
      expect(air.rings('kabir-1'), isFalse);
    });

    test('a missing id never matches', () {
      final talking = talkOnAir(playing: null, micLive: true, myId: null);
      expect(talking.me, isTrue);
      expect(talking.rings(null), isFalse);
      expect(talking.rings(''), isFalse);
      expect(talking.lineFor(null), isNull);
      final heard = talkOnAir(
          playing: _clip('kabir-1', 'Kabir'), micLive: false, myId: null);
      expect(heard.rings(null), isFalse);
      expect(heard.rings('kabir-1'), isTrue);
    });

    test('a rider with no name is still said in the app\'s words', () {
      final air = talkOnAir(
          playing: _clip('kabir-1', talkName(null)),
          micLive: false,
          myId: 'me-1');
      expect(air.tagFor('kabir-1'), 'A rider is talking');
    });

    test('two readings of the same moment are equal', () {
      TalkOnAir read() => talkOnAir(
          playing: _clip('kabir-1', 'Kabir'), micLive: false, myId: 'me-1');
      expect(read(), read());
      expect(read().hashCode, read().hashCode);
      expect(read(),
          isNot(talkOnAir(playing: null, micLive: true, myId: 'me-1')));
    });
  });

  group('from the service', () {
    Future<void> join(WidgetTester tester, TalkKit kit) async {
      kit.setUp = (ch) => ch.roster = [..._roster];
      await kit.join(tester);
    }

    talkTest('nobody is on air until something plays or I talk',
        (tester, kit) async {
      await join(tester, kit);
      expect(kit.talk.onAir, TalkOnAir.nobody);
    });

    talkTest('the rider who holds the floor is not ringed until their clip '
        'plays here', (tester, kit) async {
      await join(tester, kit);
      kit.ch.receive('rideTalkTalking', {
        'rideId': 'ride-1',
        'talking': {'userId': 'kabir-1', 'name': 'Kabir'},
      });
      await tester.pump();
      // Everyone is told he holds the floor...
      expect(kit.talk.floor?.userId, 'kabir-1');
      // ...and nothing of his can be heard yet: no ring.
      expect(kit.talk.onAir.nobodyTalking, isTrue);
      expect(kit.talk.onAir.rings('kabir-1'), isFalse);

      kit.ch.receive('rideTalkTalking', {'rideId': 'ride-1', 'talking': null});
      kit.ch.receive('rideTalkClip',
          clipEvent(id: 'k1', userId: 'kabir-1', name: 'Kabir'));
      await tester.pump();
      expect(kit.talk.playing?.id, 'k1');
      expect(kit.talk.onAir.rings('kabir-1'), isTrue);
      expect(kit.talk.onAir.rings('meera-1'), isFalse);
      expect(kit.talk.onAir.rings('me-1'), isFalse);
      expect(kit.talk.onAir.tagFor('kabir-1'), 'Kabir is talking');
    });

    talkTest('the ring is gone the moment the clip ends, and moves to the '
        'next rider heard', (tester, kit) async {
      await join(tester, kit);
      var told = 0;
      kit.talk.addListener(() => told++);
      kit.ch.receive('rideTalkClip',
          clipEvent(id: 'k1', userId: 'kabir-1', name: 'Kabir'));
      kit.ch.receive('rideTalkClip',
          clipEvent(id: 'm1', userId: 'meera-1', name: 'Meera'));
      await tester.pump();
      expect(kit.talk.onAir.rings('kabir-1'), isTrue);

      final before = told;
      kit.audio.finishPlayback();
      await tester.pump();
      // Told at once, with nobody on air in the quiet between two clips.
      expect(told, greaterThan(before));
      expect(kit.talk.onAir.nobodyTalking, isTrue);

      await kit.pass(tester, TalkLimits.gap);
      await tester.pump();
      expect(kit.talk.playing?.id, 'm1');
      expect(kit.talk.onAir.rings('meera-1'), isTrue);
      expect(kit.talk.onAir.rings('kabir-1'), isFalse);

      kit.audio.finishPlayback();
      await tester.pump();
      expect(kit.talk.onAir, TalkOnAir.nobody);
    });

    talkTest('holding the button puts me on air, and letting go takes me off',
        (tester, kit) async {
      await join(tester, kit);
      await kit.hold(tester, const Duration(seconds: 2));
      expect(kit.talk.micLive, isTrue);
      expect(kit.talk.onAir.me, isTrue);
      expect(kit.talk.onAir.rings('me-1'), isTrue);
      expect(kit.talk.onAir.rings('kabir-1'), isFalse);
      expect(kit.talk.onAir.tagFor('me-1'), isNull);

      await kit.release(tester);
      await tester.pump(const Duration(milliseconds: 200));
      expect(kit.talk.micLive, isFalse);
      expect(kit.talk.onAir.rings('me-1'), isFalse);
    });

    talkTest('waiting for the floor with the button held is not talking',
        (tester, kit) async {
      kit.setUp = (ch) {
        ch.roster = [..._roster];
        ch.answers['requestRideTalkFloor'] = (_) => {
              'ok': false,
              'code': 'floor_busy',
              'talking': {'userId': 'kabir-1', 'name': 'Kabir'},
            };
      };
      await kit.join(tester);
      kit.talk.press();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(kit.talk.holding, isTrue);
      expect(kit.talk.mine, TalkMine.waiting);
      expect(kit.talk.micLive, isFalse);
      // Held, but not heard: neither of us is ringed.
      expect(kit.talk.onAir.nobodyTalking, isTrue);
      kit.talk.cancelPress();
      await tester.pump();
    });

    talkTest('a surface showing another ride sees nobody on air',
        (tester, kit) async {
      await join(tester, kit);
      kit.ch.receive('rideTalkClip',
          clipEvent(id: 'k1', userId: 'kabir-1', name: 'Kabir'));
      await tester.pump();
      expect(kit.talk.onAirFor('ride-1').rings('kabir-1'), isTrue);
      expect(kit.talk.onAirFor('ride-2'), TalkOnAir.nobody);
    });
  });
}
