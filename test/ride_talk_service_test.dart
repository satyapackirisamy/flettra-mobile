import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flettra_mobile/src/services/ride_talk.dart';
import 'package:flettra_mobile/src/utils/ride_talk_models.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ride_talk_fakes.dart';

const _arunTalking = {
  'rideId': 'ride-1',
  'talking': {'userId': 'arun-1', 'name': 'Arun'},
};
const _nobodyTalking = {'rideId': 'ride-1', 'talking': null};

void main() {
  group('turning ride talk on', () {
    talkTest('looking at a ride does not turn it on', (tester, kit) async {
      await kit.talk.start();
      await kit.talk.view('ride-1', ride: talkRide());
      await tester.pump();

      expect(kit.talk.rideId, 'ride-1');
      expect(kit.talk.joined, isFalse);
      expect(kit.talk.link, TalkLink.off);
      expect(kit.talk.rideState, TalkRideState.inProgress);
      expect(kit.channels, isEmpty);
      expect(kit.audio.log, isEmpty);
      expect(kit.talk.canTalk, isFalse);
    });

    talkTest('joining connects, tells the server and remembers the ride',
        (tester, kit) async {
      await kit.join(tester);

      expect(kit.talk.joined, isTrue);
      expect(kit.talk.joinedTo('ride-1'), isTrue);
      expect(kit.talk.link, TalkLink.on);
      expect(kit.ch.sentOf('joinRideTalk').single, {'rideId': 'ride-1'});
      expect(kit.store.saved, {'ride-1'});
      expect(kit.talk.canTalk, isTrue);
      // The rider is not in their own list.
      expect([for (final r in kit.talk.others) r.name], ['Arun', 'Divya']);
      expect(kit.talk.myId, 'me-1');
    });

    talkTest('the list follows the server', (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkRoster', {
        'rideId': 'ride-1',
        'riders': [
          {'userId': 'me-1', 'name': 'Me'},
          {'userId': 'kavya-1', 'name': 'Kavya'},
        ],
      });
      expect([for (final r in kit.talk.others) r.name], ['Kavya']);

      // Another ride's list is not this ride's.
      kit.ch.receive('rideTalkRoster', {'rideId': 'ride-2', 'riders': const []});
      expect(kit.talk.others, hasLength(1));
    });

    talkTest('a rider who is not in the ride is told so', (tester, kit) async {
      kit.setUp = (ch) => ch.answers['joinRideTalk'] =
          (_) => {'ok': false, 'code': 'not_member'};
      await kit.join(tester);

      expect(kit.talk.joined, isFalse);
      expect(kit.talk.rideState, TalkRideState.notMember);
      expect(kit.talk.link, TalkLink.off);
      expect(kit.ch.closed, isTrue);
      expect(kit.store.saved, isEmpty);
    });

    talkTest('a ride that has not started cannot have ride talk',
        (tester, kit) async {
      kit.session.statuses['ride-1'] = 'upcoming';
      await kit.talk.start();
      await kit.talk.join('ride-1', ride: talkRide(status: 'upcoming'));
      await tester.pump();

      expect(kit.talk.rideState, TalkRideState.notStarted);
      expect(kit.talk.joined, isFalse);
      expect(kit.channels, isEmpty);
      // The choice is kept: it comes on by itself when the ride starts.
      expect(kit.store.saved, {'ride-1'});

      kit.session.statuses['ride-1'] = 'ongoing';
      kit.session.tell();
      await tester.pump();
      expect(kit.talk.joined, isTrue);
      expect(kit.talk.link, TalkLink.on);
    });

    talkTest('the server saying the ride is over closes it', (tester, kit) async {
      kit.setUp = (ch) => ch.answers['joinRideTalk'] = (_) =>
          {'ok': false, 'code': 'ride_not_in_progress', 'status': 'completed'};
      await kit.join(tester);

      expect(kit.talk.rideState, TalkRideState.ended);
      expect(kit.talk.joined, isFalse);
      expect(kit.store.saved, isEmpty);
    });

    talkTest('a paused ride still has ride talk', (tester, kit) async {
      kit.session.statuses['ride-1'] = 'paused';
      await kit.join(tester);
      expect(kit.talk.link, TalkLink.on);
      expect(kit.talk.rideState, TalkRideState.inProgress);
    });

    talkTest('no answer from the server is tried again', (tester, kit) async {
      var answers = false;
      kit.setUp = (ch) {
        final ok = ch.answers['joinRideTalk']!;
        ch.answers['joinRideTalk'] = (data) => answers ? ok(data) : null;
      };
      await kit.join(tester);
      expect(kit.talk.link, TalkLink.offline);
      expect(kit.talk.joined, isTrue);
      expect(kit.talk.canTalk, isFalse);

      answers = true;
      await kit.pass(tester, RideTalk.retryEvery);
      expect(kit.talk.link, TalkLink.on);
      expect(kit.ch.count('joinRideTalk'), 2);
    });

    talkTest('with nobody signed in yet it waits and tries again',
        (tester, kit) async {
      kit.online = false;
      await kit.join(tester);
      expect(kit.talk.link, TalkLink.offline);
      expect(kit.channels, isEmpty);

      kit.online = true;
      await kit.pass(tester, RideTalk.retryEvery);
      expect(kit.talk.link, TalkLink.on);
    });

    talkTest('a dropped connection shows offline and joins again on return',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkTalking', _arunTalking);
      kit.ch.drop();
      expect(kit.talk.link, TalkLink.offline);
      expect(kit.talk.floor, isNull);
      expect(kit.talk.canTalk, isFalse);

      kit.ch.connect();
      await tester.pump();
      expect(kit.talk.link, TalkLink.on);
      expect(kit.ch.count('joinRideTalk'), 2);
    });

    talkTest('leaving tells the server, closes up and forgets the choice',
        (tester, kit) async {
      await kit.join(tester);
      final ch = kit.ch;
      kit.talk.leave();
      await tester.pump();

      expect(ch.sentOf('leaveRideTalk').single, {'rideId': 'ride-1'});
      expect(ch.closed, isTrue);
      expect(kit.talk.joined, isFalse);
      expect(kit.talk.link, TalkLink.off);
      expect(kit.talk.rideId, 'ride-1');
      expect(kit.store.saved, isEmpty);
      expect(kit.files.clears, greaterThan(0));
    });

    talkTest('it comes back on by itself for a ride it was on for',
        (tester, kit) async {
      kit.store.saved = {'ride-1'};
      kit.session
        ..activeRideId = 'ride-1'
        ..activeRide = talkRide();
      await kit.talk.start();
      await tester.pump();

      expect(kit.talk.joinedTo('ride-1'), isTrue);
      expect(kit.talk.link, TalkLink.on);
      // Still nothing has touched the microphone.
      expect(kit.audio.asks, 0);
      expect(kit.audio.checks, 0);
      expect(kit.audio.starts, 0);
    });

    talkTest('a ride that ended meanwhile is forgotten, not joined',
        (tester, kit) async {
      kit.store.saved = {'ride-1'};
      kit.session.statuses['ride-1'] = 'completed';
      await kit.talk.start();
      await tester.pump();

      expect(kit.talk.joined, isFalse);
      expect(kit.channels, isEmpty);
      expect(kit.store.saved, isEmpty);
    });

    talkTest('a ride the server refuses is not asked about again and again',
        (tester, kit) async {
      kit.store.saved = {'ride-1'};
      kit.setUp = (ch) => ch.answers['joinRideTalk'] =
          (_) => {'ok': false, 'code': 'ride_not_in_progress', 'status': 'upcoming'};
      kit.session.activeRideId = 'ride-1';
      await kit.talk.start();
      await tester.pump();
      expect(kit.channels, hasLength(1));

      for (var i = 0; i < 5; i++) {
        kit.session.tell();
        await tester.pump();
      }
      expect(kit.channels, hasLength(1));
    });

    talkTest('signing out forgets every ride', (tester, kit) async {
      await kit.join(tester);
      kit.talk.stop();
      await tester.pump();

      expect(kit.store.saved, isEmpty);
      expect(kit.talk.rideId, isNull);
      expect(kit.talk.joined, isFalse);
      expect(kit.talk.myId, isNull);
      expect(kit.ch.closed, isTrue);
    });
  });

  group('who is talking', () {
    talkTest('the server says who holds the floor', (tester, kit) async {
      await kit.join(tester);
      expect(kit.talk.floor, isNull);

      kit.ch.receive('rideTalkTalking', _arunTalking);
      expect(kit.talk.floor?.line, 'Arun is talking');
      expect(kit.talk.floor?.userId, 'arun-1');

      kit.ch.receive('rideTalkTalking', _nobodyTalking);
      expect(kit.talk.floor, isNull);
    });

    talkTest('a talker on the other side of a block has no name',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkTalking', {
        'rideId': 'ride-1',
        'talking': {'userId': null, 'name': null},
      });
      expect(kit.talk.floor?.userId, isNull);
      expect(kit.talk.floor?.line, 'Another rider is talking');
    });

    talkTest('the rider is never shown as "someone talking" to themselves',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkTalking', {
        'rideId': 'ride-1',
        'talking': {'userId': 'me-1', 'name': 'Me'},
      });
      expect(kit.talk.floor, isNull);
    });
  });

  group('listening', () {
    talkTest('clips play by themselves, one at a time, in the order they came',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkClip', clipEvent(id: 'first'));
      kit.ch.receive('rideTalkClip',
          clipEvent(id: 'second', userId: 'divya-1', name: 'Divya'));
      kit.ch.receive('rideTalkClip', clipEvent(id: 'third'));
      await tester.pump();

      expect(kit.audio.played, ['in-first.m4a']);
      expect(kit.talk.playing?.id, 'first');
      expect(kit.talk.playing?.name, 'Arun');
      expect(kit.talk.queued, 2);
      expect(kit.audio.active, isTrue);

      kit.audio.finishPlayback();
      await tester.pump();
      expect(kit.talk.playing, isNull);
      // A breath between two clips.
      await kit.pass(tester, TalkLimits.gap);
      expect(kit.audio.played, ['in-first.m4a', 'in-second.m4a']);
      expect(kit.talk.playing?.name, 'Divya');

      kit.audio.finishPlayback();
      await tester.pump();
      await kit.pass(tester, TalkLimits.gap);
      expect(kit.audio.played.last, 'in-third.m4a');
      kit.audio.finishPlayback();
      await tester.pump();
      await kit.pass(tester, TalkLimits.gap);
      expect(kit.talk.playing, isNull);
      expect(kit.talk.queued, 0);
      // Each file is deleted as soon as it has been played.
      expect(kit.files.nothingLeft, isTrue);
    });

    talkTest('the sound is taken before a clip and given back after the last',
        (tester, kit) async {
      await kit.join(tester);
      expect(kit.audio.active, isFalse);
      kit.ch.receive('rideTalkClip', clipEvent());
      await tester.pump();
      expect(kit.audio.log, containsAllInOrder(['activate', 'play']));

      kit.audio.finishPlayback();
      await tester.pump();
      await kit.pass(tester, TalkLimits.gap);
      expect(kit.audio.active, isTrue);
      await kit.pass(tester, RideTalk.settleAfter);
      expect(kit.audio.active, isFalse);
    });

    talkTest("the rider's own clip is never played back", (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkClip', clipEvent(userId: 'me-1', name: 'Me'));
      await tester.pump();
      expect(kit.audio.played, isEmpty);
      expect(kit.talk.playing, isNull);
      expect(kit.talk.missed, isEmpty);
    });

    talkTest('the same clip sent twice plays once', (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkClip', clipEvent(id: 'same'));
      kit.ch.receive('rideTalkClip', clipEvent(id: 'same'));
      await tester.pump();
      expect(kit.talk.queued, 0);
      kit.audio.finishPlayback();
      await tester.pump();
      await kit.pass(tester, TalkLimits.gap);
      expect(kit.audio.played, hasLength(1));
    });

    talkTest('a clip older than two minutes is not played', (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkClip',
          clipEvent(ageMs: TalkLimits.keep.inMilliseconds));
      await tester.pump();
      expect(kit.audio.played, isEmpty);
      expect(kit.talk.missed, isEmpty);
    });

    talkTest('a clip that grows too old while it waits is dropped',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkClip', clipEvent(id: 'now'));
      kit.ch.receive('rideTalkClip', clipEvent(id: 'stale', ageMs: 110000));
      await tester.pump();
      expect(kit.talk.queued, 1);

      await kit.pass(tester, const Duration(seconds: 12));
      kit.audio.finishPlayback();
      await tester.pump();
      await kit.pass(tester, TalkLimits.gap);
      expect(kit.audio.played, ['in-now.m4a']);
      expect(kit.talk.queued, 0);
    });

    talkTest('what is not a clip for this ride is ignored', (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkClip', clipEvent(rideId: 'ride-2'));
      kit.ch.receive('rideTalkClip', clipEvent(codec: 'opus'));
      kit.ch.receive('rideTalkClip', {...clipEvent(), 'audio': '***'});
      kit.ch.receive('rideTalkClip', 'hello');
      kit.ch.receive('rideTalkClip', null);
      await tester.pump();
      expect(kit.audio.played, isEmpty);
      expect(kit.talk.queued, 0);
    });

    talkTest('a clip that will not play is skipped, and the next one plays',
        (tester, kit) async {
      await kit.join(tester);
      kit.audio.refuseActivate = true;
      kit.ch.receive('rideTalkClip', clipEvent(id: 'a'));
      kit.ch.receive('rideTalkClip', clipEvent(id: 'b'));
      await tester.pump();
      expect(kit.audio.played, isEmpty);

      kit.audio.refuseActivate = false;
      await kit.pass(tester, TalkLimits.gap);
      expect(kit.audio.played, ['in-b.m4a']);
    });

    talkTest('a clip never plays longer than a clip may be', (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkClip', clipEvent(durationMs: 3000));
      await tester.pump();
      expect(kit.audio.playing, isTrue);
      // The player never says it finished: it is stopped a little after.
      await kit.pass(tester, const Duration(seconds: 5));
      await tester.pump();
      expect(kit.audio.playing, isFalse);
      expect(kit.talk.playing, isNull);
    });

    talkTest('skip stops the clip and moves to the next', (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkClip', clipEvent(id: 'a'));
      kit.ch.receive('rideTalkClip', clipEvent(id: 'b'));
      await tester.pump();
      kit.talk.skip();
      await tester.pump();
      expect(kit.audio.playbackStops, 1);
      expect(kit.talk.playing?.id, 'b');
    });

    talkTest('how loud the playing clip is follows what the sender measured',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkClip', clipEvent(levels: const [0, 15, 6]));
      await tester.pump();
      expect(kit.talk.playingLevel(), 0);
      await kit.pass(tester, const Duration(milliseconds: 120));
      expect(kit.talk.playingLevel(), 1);
      await kit.pass(tester, const Duration(milliseconds: 100));
      expect(kit.talk.playingLevel(), closeTo(0.4, 0.001));
    });

    talkTest('clips said just before joining are offered, not played',
        (tester, kit) async {
      kit.setUp = (ch) {
        final ok = ch.answers['joinRideTalk']!;
        ch.answers['joinRideTalk'] = (data) {
          // The server sends what it kept before it answers.
          ch.receive('rideTalkClip',
              clipEvent(id: 'old-1', replay: true, ageMs: 40000));
          ch.receive('rideTalkClip',
              clipEvent(id: 'old-2', replay: true, ageMs: 9000));
          return ok(data);
        };
      };
      await kit.join(tester);

      expect(kit.audio.played, isEmpty);
      expect(kit.talk.missed, hasLength(2));
      expect(kit.talk.missedWhileAway, isFalse);

      kit.talk.playMissed();
      await tester.pump();
      expect(kit.talk.missed, isEmpty);
      expect(kit.audio.played, ['in-old-1.m4a']);
      kit.audio.finishPlayback();
      await tester.pump();
      await kit.pass(tester, TalkLimits.gap);
      expect(kit.audio.played.last, 'in-old-2.m4a');
    });

    talkTest('missed clips can be let go without playing', (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkClip', clipEvent(replay: true));
      expect(kit.talk.missed, hasLength(1));
      kit.talk.dismissMissed();
      await tester.pump();
      expect(kit.talk.missed, isEmpty);
      expect(kit.audio.played, isEmpty);
    });

    talkTest('nothing arrives once ride talk is left', (tester, kit) async {
      await kit.join(tester);
      final ch = kit.ch;
      kit.ch.receive('rideTalkClip', clipEvent(id: 'a'));
      await tester.pump();
      kit.talk.leave();
      await tester.pump();
      expect(kit.audio.playing, isFalse);
      expect(kit.audio.active, isFalse);

      ch.receive('rideTalkClip', clipEvent(id: 'b'));
      await tester.pump();
      expect(kit.audio.played, ['in-a.m4a']);
      expect(kit.talk.playing, isNull);
    });
  });

  group('the microphone permission', () {
    talkTest('nothing asks about the microphone until the talk button is pressed',
        (tester, kit) async {
      await kit.talk.start();
      await kit.talk.view('ride-1', ride: talkRide());
      await kit.join(tester);
      kit.ch.receive('rideTalkTalking', _arunTalking);
      kit.ch.receive('rideTalkClip', clipEvent());
      await tester.pump();
      kit.audio.finishPlayback();
      await tester.pump();
      kit.app(AppLifecycleState.paused);
      kit.app(AppLifecycleState.resumed);
      await kit.pass(tester, const Duration(seconds: 3));
      kit.talk.leave();
      await kit.join(tester);

      expect(kit.audio.asks, 0);
      expect(kit.audio.checks, 0);
      expect(kit.audio.starts, 0);
      expect(kit.talk.mic, TalkMic.unknown);
    });

    talkTest('the first press asks; the press after it records',
        (tester, kit) async {
      kit.audio
        ..allowed = false
        ..allowedAfterAsk = true;
      await kit.join(tester);

      kit.talk.press();
      await tester.pump();
      expect(kit.audio.asks, 1);
      expect(kit.talk.mic, TalkMic.granted);
      // The prompt took the press: nothing was recorded behind it.
      expect(kit.audio.starts, 0);
      expect(kit.audio.recording, isFalse);
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.talk.notice, 'The microphone is on. Hold the button to talk.');
      kit.talk.release();

      await kit.pass(tester, const Duration(seconds: 1));
      await kit.hold(tester, const Duration(seconds: 2));
      expect(kit.audio.asks, 1);
      expect(kit.audio.recording, isTrue);
      await kit.release(tester);
      expect(kit.clipsSent, hasLength(1));
    });

    talkTest('refused: nothing records and Settings is offered',
        (tester, kit) async {
      kit.audio
        ..allowed = false
        ..allowedAfterAsk = false;
      await kit.join(tester);

      kit.talk.press();
      await tester.pump();
      kit.talk.release();
      await tester.pump();
      expect(kit.talk.mic, TalkMic.denied);
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.audio.starts, 0);
      expect(kit.audio.recording, isFalse);
      expect(kit.clipsSent, isEmpty);

      await kit.talk.openMicSettings();
      expect(kit.audio.settingsOpened, 1);

      // Back from Settings with the switch on: read, not asked.
      final asks = kit.audio.asks;
      kit.audio.allowed = true;
      kit.app(AppLifecycleState.paused);
      kit.app(AppLifecycleState.resumed);
      await tester.pump();
      expect(kit.talk.mic, TalkMic.granted);
      expect(kit.audio.asks, asks);
    });

    talkTest('a press that is not allowed to talk asks nothing',
        (tester, kit) async {
      kit.audio.allowed = false;
      // Not joined.
      await kit.talk.start();
      await kit.talk.view('ride-1', ride: talkRide());
      kit.talk.press();
      await tester.pump();
      expect(kit.audio.asks, 0);
      expect(kit.audio.checks, 0);

      // Joined, but offline.
      await kit.join(tester);
      kit.ch.drop();
      kit.talk.press();
      await tester.pump();
      expect(kit.audio.asks, 0);
      expect(kit.audio.checks, 0);
    });
  });

  group('talking', () {
    talkTest('hold records, release sends', (tester, kit) async {
      await kit.join(tester);

      kit.talk.press();
      await tester.pump();
      expect(kit.audio.recording, isTrue);
      expect(kit.talk.mine, TalkMine.recording);
      expect(kit.talk.micLive, isTrue);
      expect(kit.talk.holding, isTrue);
      expect(kit.talk.recordingSince, isNotNull);
      expect(kit.ch.sentOf('requestRideTalkFloor').single, {'rideId': 'ride-1'});

      kit.audio.levels.add(0.5);
      await kit.pass(tester, const Duration(seconds: 1));
      expect(kit.talk.micLevel.value, 0.5);
      kit.audio.levels.add(1);
      await kit.pass(tester, const Duration(seconds: 1));

      await kit.release(tester);
      expect(kit.audio.recording, isFalse);
      expect(kit.audio.stops, 1);
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.talk.micLive, isFalse);
      expect(kit.talk.micLevel.value, 0);
      expect(kit.talk.sentCount, 1);
      expect(kit.talk.pending, isNull);

      final sent = kit.clipsSent.single;
      expect(sent['rideId'], 'ride-1');
      expect(sent['clipId'], matches(RegExp(r'^[A-Za-z0-9_-]{8,48}$')));
      expect(sent['codec'], 'aac-m4a');
      expect(sent['durationMs'], 2000);
      expect(base64Decode(sent['audio'] as String), kit.files.recorded);
      expect(sent['levels'], [8, 15]);
      // The recording is not left on the phone.
      expect(kit.files.nothingLeft, isTrue);
      // Start, then stop: never the other way round, never side by side.
      expect(kit.audio.log.where((c) => c == 'start' || c == 'stop' || c == 'cancel'),
          ['start', 'stop']);
    });

    talkTest('the sound is given back a moment after a clip is sent',
        (tester, kit) async {
      await kit.join(tester);
      await kit.hold(tester, const Duration(seconds: 2));
      expect(kit.audio.active, isTrue);
      await kit.release(tester);
      await kit.pass(tester, RideTalk.settleAfter);
      expect(kit.audio.active, isFalse);
    });

    talkTest('a slipped thumb sends nothing', (tester, kit) async {
      await kit.join(tester);
      await kit.hold(tester, const Duration(milliseconds: 400));
      await kit.release(tester);

      expect(kit.audio.recording, isFalse);
      expect(kit.clipsSent, isEmpty);
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.talk.notice, 'Too short. Hold the button while you talk.');
      // The floor is handed back at once.
      expect(kit.ch.count('releaseRideTalkFloor'), 1);

      await kit.pass(tester, RideTalk.noticeFor);
      expect(kit.talk.notice, isNull);
    });

    talkTest('a tap stops the microphone at once and says to hold',
        (tester, kit) async {
      await kit.join(tester);
      await kit.hold(tester, const Duration(milliseconds: 120));
      expect(kit.audio.recording, isTrue);
      await kit.release(tester);

      expect(kit.audio.recording, isFalse);
      expect(kit.audio.cancels, 1);
      expect(kit.clipsSent, isEmpty);
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.talk.notice, 'Hold the button while you talk');
    });

    talkTest('double tap keeps talking without holding; a tap sends',
        (tester, kit) async {
      await kit.join(tester);
      await kit.hold(tester, const Duration(milliseconds: 100));
      await kit.release(tester);
      await kit.pass(tester, const Duration(milliseconds: 150));

      await kit.hold(tester, const Duration(milliseconds: 100));
      expect(kit.talk.latched, isTrue);
      await kit.release(tester);
      // The thumb is off the button and the microphone is still live.
      expect(kit.talk.holding, isFalse);
      expect(kit.talk.latched, isTrue);
      expect(kit.audio.recording, isTrue);
      expect(kit.talk.mine, TalkMine.recording);

      await kit.pass(tester, const Duration(seconds: 4));
      kit.talk.press();
      await tester.pump();
      expect(kit.audio.recording, isTrue);
      await kit.release(tester);

      expect(kit.audio.recording, isFalse);
      expect(kit.talk.latched, isFalse);
      expect(kit.clipsSent, hasLength(1));
      expect(kit.clipsSent.single['durationMs'], greaterThanOrEqualTo(4000));
    });

    talkTest('two slow taps are two taps, not a double tap', (tester, kit) async {
      await kit.join(tester);
      await kit.hold(tester, const Duration(milliseconds: 100));
      await kit.release(tester);
      await kit.pass(tester, const Duration(milliseconds: 600));
      await kit.hold(tester, const Duration(milliseconds: 100));
      expect(kit.talk.latched, isFalse);
      await kit.release(tester);
      expect(kit.audio.recording, isFalse);
      expect(kit.clipsSent, isEmpty);
    });

    talkTest('a screen reader starts with one activation and sends with the next',
        (tester, kit) async {
      await kit.join(tester);
      kit.talk.toggleForAccessibility();
      await tester.pump();
      expect(kit.audio.recording, isTrue);
      expect(kit.talk.latched, isTrue);

      await kit.pass(tester, const Duration(seconds: 3));
      kit.talk.toggleForAccessibility();
      await tester.pump();
      expect(kit.audio.recording, isFalse);
      expect(kit.clipsSent.single['durationMs'], 3000);
    });

    talkTest('at thirty seconds it stops by itself and sends', (tester, kit) async {
      await kit.join(tester);
      kit.talk.press();
      await tester.pump();
      await kit.pass(tester, const Duration(seconds: 29));
      expect(kit.audio.recording, isTrue);
      expect(kit.clipsSent, isEmpty);

      await kit.pass(tester, const Duration(seconds: 1));
      await tester.pump();
      expect(kit.audio.recording, isFalse);
      expect(kit.talk.micLive, isFalse);
      expect(kit.clipsSent.single['durationMs'], 30000);

      // Still holding: nothing more is recorded until a new press.
      await kit.pass(tester, const Duration(seconds: 10));
      expect(kit.audio.starts, 1);
      await kit.release(tester);
      expect(kit.clipsSent, hasLength(1));
    });

    talkTest('a latched talk stops at thirty seconds too', (tester, kit) async {
      await kit.join(tester);
      kit.talk.toggleForAccessibility();
      await tester.pump();
      await kit.pass(tester, TalkLimits.maxClip);
      await tester.pump();
      expect(kit.audio.recording, isFalse);
      expect(kit.talk.latched, isFalse);
      expect(kit.clipsSent, hasLength(1));
    });

    talkTest('while someone talks, a press waits and starts when they finish',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkTalking', _arunTalking);

      kit.talk.press();
      await tester.pump();
      expect(kit.talk.mine, TalkMine.waiting);
      expect(kit.audio.recording, isFalse);
      expect(kit.audio.starts, 0);
      expect(kit.ch.count('requestRideTalkFloor'), 0);

      await kit.pass(tester, const Duration(seconds: 2));
      kit.ch.receive('rideTalkTalking', _nobodyTalking);
      await tester.pump();
      expect(kit.talk.mine, TalkMine.recording);
      expect(kit.audio.recording, isTrue);

      await kit.pass(tester, const Duration(seconds: 2));
      await kit.release(tester);
      expect(kit.clipsSent, hasLength(1));
    });

    talkTest('letting go while waiting sends nothing', (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkTalking', _arunTalking);
      await kit.hold(tester, const Duration(seconds: 2));
      await kit.release(tester);
      expect(kit.talk.mine, TalkMine.idle);

      kit.ch.receive('rideTalkTalking', _nobodyTalking);
      await tester.pump();
      expect(kit.audio.starts, 0);
      expect(kit.clipsSent, isEmpty);
    });

    talkTest('beaten to the floor: the recording is thrown away and the press waits',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.answers['requestRideTalkFloor'] = (_) => Future.delayed(
          const Duration(milliseconds: 200),
          () => {
                'ok': false,
                'code': 'floor_busy',
                'talking': {'userId': 'arun-1', 'name': 'Arun'},
              });

      kit.talk.press();
      await tester.pump();
      expect(kit.audio.recording, isTrue);
      await kit.pass(tester, const Duration(milliseconds: 200));
      await tester.pump();

      expect(kit.audio.recording, isFalse);
      expect(kit.audio.cancels, 1);
      expect(kit.talk.mine, TalkMine.waiting);
      expect(kit.talk.floor?.line, 'Arun is talking');
      expect(kit.clipsSent, isEmpty);

      // Arun finishes: the rider, still holding, talks.
      kit.ch.answers['requestRideTalkFloor'] = (_) => {'ok': true};
      await kit.pass(tester, const Duration(seconds: 3));
      kit.ch.receive('rideTalkTalking', _nobodyTalking);
      await tester.pump();
      expect(kit.audio.recording, isTrue);
      expect(kit.audio.starts, 2);
      await kit.pass(tester, const Duration(seconds: 2));
      await kit.release(tester);
      expect(kit.clipsSent.single['durationMs'], 2000);
    });

    talkTest('beaten to the floor after letting go: nothing waits',
        (tester, kit) async {
      await kit.join(tester);
      final answer = Completer<Map<String, dynamic>>();
      kit.ch.answers['requestRideTalkFloor'] = (_) => answer.future;
      await kit.hold(tester, const Duration(milliseconds: 100));
      await kit.release(tester);
      answer.complete({'ok': true});
      await tester.pump();

      // Granted to a press that is over: handed straight back.
      expect(kit.ch.count('releaseRideTalkFloor'), greaterThanOrEqualTo(1));
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.audio.recording, isFalse);
    });

    talkTest('pressing too often is refused kindly', (tester, kit) async {
      await kit.join(tester);
      kit.ch.answers['requestRideTalkFloor'] =
          (_) => {'ok': false, 'code': 'rate_limited', 'retryAfterMs': 60000};
      kit.talk.press();
      await tester.pump();
      expect(kit.audio.recording, isFalse);
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.talk.notice,
          'You are pressing talk very often. Give it a minute.');
      kit.talk.release();
    });

    talkTest('a microphone that will not start says so', (tester, kit) async {
      await kit.join(tester);
      kit.audio.failStart = true;
      kit.talk.press();
      await tester.pump();
      expect(kit.audio.recording, isFalse);
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.talk.micLive, isFalse);
      expect(kit.talk.notice, "The microphone couldn't start. Try again.");
      kit.talk.release();
      await tester.pump();
      expect(kit.clipsSent, isEmpty);
    });

    talkTest('during a phone call the microphone is not taken',
        (tester, kit) async {
      await kit.join(tester);
      kit.audio.refuseActivate = true;
      kit.talk.press();
      await tester.pump();
      expect(kit.audio.starts, 0);
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.talk.notice, "The microphone couldn't start. Try again.");
      kit.talk.release();
    });

    talkTest('a recording that came out empty or too big is not sent',
        (tester, kit) async {
      await kit.join(tester);
      kit.files.recorded = fakeM4a(TalkLimits.maxClipBytes + 1);
      await kit.hold(tester, const Duration(seconds: 2));
      await kit.release(tester);
      expect(kit.clipsSent, isEmpty);
      expect(kit.talk.notice, 'That clip was too big to send. Try a shorter one.');
      expect(kit.talk.mine, TalkMine.idle);

      kit.files.recorded = Uint8List(0);
      await kit.pass(tester, const Duration(seconds: 1));
      await kit.hold(tester, const Duration(seconds: 2));
      await kit.release(tester);
      expect(kit.clipsSent, isEmpty);
      expect(kit.talk.notice, "That didn't record. Try again.");
      expect(kit.audio.recording, isFalse);
    });

    talkTest('clips wait while the rider talks, then play from their start',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkClip', clipEvent(id: 'a'));
      await tester.pump();
      expect(kit.audio.playing, isTrue);

      // The floor came free and the rider talks over the tail of the clip.
      kit.talk.press();
      await tester.pump();
      expect(kit.audio.playing, isFalse);
      expect(kit.audio.recording, isTrue);
      expect(kit.talk.playing, isNull);
      expect(kit.talk.queued, 1);

      // Nothing plays into the open microphone.
      kit.ch.receive('rideTalkClip', clipEvent(id: 'b'));
      await kit.pass(tester, const Duration(seconds: 2));
      expect(kit.audio.played, ['in-a.m4a']);

      await kit.release(tester);
      await kit.pass(tester, TalkLimits.gap);
      expect(kit.audio.played, ['in-a.m4a', 'in-a.m4a']);
      expect(kit.talk.queued, 1);
    });

    talkTest('the talk button does nothing while a clip is on its way',
        (tester, kit) async {
      await kit.join(tester);
      final answer = Completer<Map<String, dynamic>>();
      kit.ch.answers['sendRideTalkClip'] = (_) => answer.future;
      await kit.hold(tester, const Duration(seconds: 2));
      await kit.release(tester);
      expect(kit.talk.mine, TalkMine.sending);

      kit.talk.press();
      await tester.pump();
      expect(kit.audio.starts, 1);
      kit.talk.release();
      answer.complete({'ok': true});
      await tester.pump();
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.talk.sentCount, 1);
    });
  });

  group('a clip that does not go', () {
    Future<void> record(WidgetTester tester, TalkKit kit) async {
      await kit.hold(tester, const Duration(seconds: 2));
      await kit.release(tester);
    }

    talkTest('no answer: kept, and "try again" sends the very same clip',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.answers['sendRideTalkClip'] = (_) => null;
      await record(tester, kit);

      expect(kit.talk.mine, TalkMine.failed);
      expect(kit.talk.problem, TalkProblem.offline);
      expect(kit.talk.pending, isNotNull);
      expect(kit.audio.recording, isFalse);

      kit.ch.answers['sendRideTalkClip'] = (_) => {'ok': true};
      kit.talk.retrySend();
      await tester.pump();
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.talk.sentCount, 1);
      expect(kit.clipsSent, hasLength(2));
      // The same id, so the server can tell a second send from a second clip.
      expect(kit.clipsSent[0]['clipId'], kit.clipsSent[1]['clipId']);
    });

    talkTest('it goes by itself when the connection is back', (tester, kit) async {
      await kit.join(tester);
      kit.talk.press();
      await tester.pump();
      await kit.pass(tester, const Duration(seconds: 2));
      // The connection drops mid-sentence: the rider keeps talking.
      kit.ch.drop();
      expect(kit.audio.recording, isTrue);
      await kit.release(tester);
      expect(kit.talk.mine, TalkMine.failed);
      expect(kit.talk.problem, TalkProblem.offline);

      kit.ch.connect();
      await tester.pump();
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.talk.sentCount, 1);
    });

    talkTest('someone else was talking: it goes when they finish',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.answers['sendRideTalkClip'] = (_) => {
            'ok': false,
            'code': 'floor_busy',
            'talking': {'userId': 'divya-1', 'name': 'Divya'},
          };
      await record(tester, kit);
      expect(kit.talk.problem, TalkProblem.busy);
      expect(kit.talk.floor?.line, 'Divya is talking');

      kit.ch.answers['sendRideTalkClip'] = (_) => {'ok': true};
      kit.ch.receive('rideTalkTalking', _nobodyTalking);
      await tester.pump();
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.talk.sentCount, 1);
    });

    talkTest('too many clips: it says when to try again', (tester, kit) async {
      await kit.join(tester);
      kit.ch.answers['sendRideTalkClip'] =
          (_) => {'ok': false, 'code': 'rate_limited', 'retryAfterMs': 20000};
      await record(tester, kit);
      expect(kit.talk.problem, TalkProblem.rateLimited);
      expect(kit.talk.retryAt, kit.now.add(const Duration(seconds: 20)));
    });

    talkTest('refused for what it is: dropped, not offered again',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.answers['sendRideTalkClip'] =
          (_) => {'ok': false, 'code': 'too_large'};
      await record(tester, kit);
      expect(kit.talk.pending, isNull);
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.talk.notice, "That clip couldn't be sent.");
    });

    talkTest('discard throws it away', (tester, kit) async {
      await kit.join(tester);
      kit.ch.answers['sendRideTalkClip'] = (_) => null;
      await record(tester, kit);
      kit.talk.discardPending();
      await tester.pump();
      expect(kit.talk.pending, isNull);
      expect(kit.talk.mine, TalkMine.idle);
      expect(kit.talk.problem, isNull);
    });

    talkTest('after two minutes it is too old to send', (tester, kit) async {
      await kit.join(tester);
      kit.ch.answers['sendRideTalkClip'] = (_) => null;
      await record(tester, kit);
      await kit.pass(tester, TalkLimits.keep);
      kit.ch.answers['sendRideTalkClip'] = (_) => {'ok': true};
      kit.talk.retrySend();
      await tester.pump();
      expect(kit.talk.pending, isNull);
      expect(kit.talk.sentCount, 0);
      expect(kit.talk.notice, 'That clip was too old to send.');
      expect(kit.clipsSent, hasLength(1));
    });

    talkTest('a new press replaces it', (tester, kit) async {
      await kit.join(tester);
      kit.ch.answers['sendRideTalkClip'] = (_) => null;
      await record(tester, kit);
      final first = kit.clipsSent.single['clipId'];

      kit.ch.answers['sendRideTalkClip'] = (_) => {'ok': true};
      await kit.pass(tester, const Duration(seconds: 1));
      await record(tester, kit);
      expect(kit.talk.sentCount, 1);
      expect(kit.clipsSent.last['clipId'], isNot(first));
      expect(kit.talk.pending, isNull);
    });

    talkTest('the ride ending while it waits lets it go', (tester, kit) async {
      await kit.join(tester);
      kit.ch.answers['sendRideTalkClip'] =
          (_) => {'ok': false, 'code': 'ride_not_in_progress', 'status': 'completed'};
      await record(tester, kit);
      expect(kit.talk.pending, isNull);
      expect(kit.talk.rideState, TalkRideState.ended);
      expect(kit.talk.joined, isFalse);
    });
  });

  // The promise the whole feature rests on: the microphone is live only
  // while the rider is talking, and every way out of that turns it off.
  group('the microphone always stops', () {
    final throwsAway = <String, void Function(TalkKit kit)>{
      'the app goes to the background': (k) => k.app(AppLifecycleState.paused),
      'something covers the app (a call screen, the app switcher)': (k) =>
          k.app(AppLifecycleState.inactive),
      'the app is hidden': (k) => k.app(AppLifecycleState.hidden),
      'the app is closed': (k) => k.app(AppLifecycleState.detached),
      'the ride talk screen closes': (k) => k.talk.screenClosed(),
      'the system takes the press away': (k) => k.talk.cancelPress(),
      'a call or another app takes the sound': (k) =>
          k.audio.interrupts.add(TalkInterruption.began),
      'the recorder is stopped from outside': (k) =>
          k.audio.interrupts.add(TalkInterruption.micLost),
      'the server says the ride has ended': (k) => k.ch.receive(
          'rideTalkClosed', {'rideId': 'ride-1', 'status': 'completed'}),
      'the app learns the ride has ended': (k) {
        k.session.statuses['ride-1'] = 'completed';
        k.session.tell();
      },
      'the ride is cancelled': (k) {
        k.session.statuses['ride-1'] = 'cancelled';
        k.session.tell();
      },
      'the rider leaves ride talk': (k) => k.talk.leave(),
      'the rider signs out': (k) => k.talk.stop(),
    };

    for (final entry in throwsAway.entries) {
      talkTest('when ${entry.key}: recording stops and nothing is sent',
          (tester, kit) async {
        await kit.join(tester);
        await kit.hold(tester, const Duration(seconds: 2));
        expect(kit.audio.recording, isTrue);
        expect(kit.talk.micLive, isTrue);

        entry.value(kit);
        await tester.pump();

        expect(kit.audio.recording, isFalse, reason: 'the recorder is off');
        expect(kit.audio.cancels, 1);
        expect(kit.audio.stops, 0);
        expect(kit.talk.micLive, isFalse);
        expect(kit.talk.mine, TalkMine.idle);
        expect(kit.talk.holding, isFalse);
        expect(kit.talk.latched, isFalse);
        expect(kit.talk.micLevel.value, 0);
        expect(kit.files.nothingLeft, isTrue);

        // Nothing brings it back: not letting go, not the cap, not time.
        kit.talk.release();
        await kit.pass(tester, const Duration(seconds: 40));
        expect(kit.audio.starts, 1);
        expect(kit.audio.recording, isFalse);
        expect(kit.clipsSent, isEmpty);
      });

      talkTest('when ${entry.key} while the recorder is still starting',
          (tester, kit) async {
        await kit.join(tester);
        final gate = kit.audio.startGate = Completer<void>();
        kit.talk.press();
        await tester.pump();
        expect(kit.audio.recording, isFalse);
        // Shown as recording from the moment the microphone is asked for.
        expect(kit.talk.micLive, isTrue);

        entry.value(kit);
        await tester.pump();
        gate.complete();
        await tester.pump();

        // It started late, and was stopped straight after.
        expect(kit.audio.recording, isFalse, reason: 'the recorder is off');
        expect(kit.audio.log.where((c) => c == 'start' || c == 'cancel'),
            ['start', 'cancel']);
        expect(kit.talk.micLive, isFalse);
        await kit.pass(tester, const Duration(seconds: 40));
        expect(kit.audio.recording, isFalse);
        expect(kit.clipsSent, isEmpty);
      });

      talkTest('when ${entry.key} during a hands-free talk', (tester, kit) async {
        await kit.join(tester);
        kit.talk.toggleForAccessibility();
        await tester.pump();
        await kit.pass(tester, const Duration(seconds: 2));
        expect(kit.audio.recording, isTrue);

        entry.value(kit);
        await tester.pump();
        expect(kit.audio.recording, isFalse, reason: 'the recorder is off');
        expect(kit.talk.latched, isFalse);
        await kit.pass(tester, const Duration(seconds: 40));
        expect(kit.clipsSent, isEmpty);
      });
    }

    talkTest('when the rider lets go: recording stops before the clip is sent',
        (tester, kit) async {
      await kit.join(tester);
      final answer = Completer<Map<String, dynamic>>();
      kit.ch.answers['sendRideTalkClip'] = (_) => answer.future;
      await kit.hold(tester, const Duration(seconds: 2));
      await kit.release(tester);

      expect(kit.audio.recording, isFalse);
      expect(kit.talk.micLive, isFalse);
      expect(kit.talk.mine, TalkMine.sending);
      answer.complete({'ok': true});
      await tester.pump();
    });

    talkTest('leaving the app just after letting go throws the clip away',
        (tester, kit) async {
      await kit.join(tester);
      final gate = kit.audio.startGate = Completer<void>();
      kit.talk.press();
      await tester.pump();
      await kit.pass(tester, const Duration(seconds: 2));
      // Let go and gone before the recorder has even finished starting.
      kit.talk.release();
      kit.app(AppLifecycleState.paused);
      gate.complete();
      await tester.pump();

      expect(kit.audio.recording, isFalse);
      expect(kit.talk.micLive, isFalse);
      expect(kit.clipsSent, isEmpty);
      expect(kit.files.nothingLeft, isTrue);
    });

    talkTest('the recording state is shown for as long as the microphone is live',
        (tester, kit) async {
      await kit.join(tester);
      final seen = <(bool, bool)>[];
      kit.talk.addListener(
          () => seen.add((kit.audio.recording, kit.talk.micLive)));
      await kit.hold(tester, const Duration(seconds: 2));
      await kit.release(tester);
      await kit.hold(tester, const Duration(seconds: 1));
      kit.app(AppLifecycleState.paused);
      await tester.pump();

      // Never a moment where the recorder runs and the service says it is
      // not recording.
      expect(seen.where((s) => s.$1 && !s.$2), isEmpty);
      expect(seen.where((s) => s.$1), isNotEmpty);
    });
  });

  group('interruptions', () {
    talkTest('a call stops playback; the clip plays again when the call ends',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkClip', clipEvent(id: 'a'));
      await tester.pump();
      kit.audio.interrupts.add(TalkInterruption.began);
      await tester.pump();
      expect(kit.audio.playing, isFalse);
      expect(kit.talk.playing, isNull);
      expect(kit.talk.queued, 1);

      // Nothing plays over the call.
      kit.ch.receive('rideTalkClip', clipEvent(id: 'b'));
      await kit.pass(tester, const Duration(seconds: 5));
      expect(kit.audio.played, ['in-a.m4a']);

      kit.audio.interrupts.add(TalkInterruption.ended);
      await tester.pump();
      expect(kit.audio.played, ['in-a.m4a', 'in-a.m4a']);
    });

    talkTest('a lost microphone says nothing was sent', (tester, kit) async {
      await kit.join(tester);
      await kit.hold(tester, const Duration(seconds: 2));
      kit.audio.interrupts.add(TalkInterruption.micLost);
      await tester.pump();
      expect(kit.talk.notice, 'Another app took the microphone. Nothing was sent.');
      kit.talk.release();
    });

    talkTest('the headset chip follows what the phone plays through',
        (tester, kit) async {
      kit.audio.output = TalkOutput.bluetooth;
      await kit.join(tester);
      expect(kit.talk.output, TalkOutput.bluetooth);

      kit.audio.outs.add(TalkOutput.phone);
      await tester.pump();
      expect(kit.talk.output, TalkOutput.phone);
      kit.audio.outs.add(TalkOutput.wired);
      await tester.pump();
      expect(kit.talk.output, TalkOutput.wired);
    });
  });

  group('the app in the background', () {
    talkTest('playback stops, and what was not heard is offered on return',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkClip', clipEvent(id: 'a'));
      kit.ch.receive('rideTalkClip', clipEvent(id: 'b'));
      await tester.pump();
      expect(kit.audio.playing, isTrue);

      kit.app(AppLifecycleState.inactive);
      // Covered for a moment is not gone: the clip carries on.
      expect(kit.audio.playing, isTrue);
      kit.app(AppLifecycleState.paused);
      await tester.pump();
      expect(kit.audio.playing, isFalse);
      expect(kit.audio.active, isFalse);
      expect(kit.talk.foreground, isFalse);
      expect(kit.talk.canTalk, isFalse);

      // The socket has left by now; if a clip still slips in, it waits.
      kit.ch.receive('rideTalkClip', clipEvent(id: 'c'));
      await kit.pass(tester, const Duration(seconds: 20));
      expect(kit.audio.played, ['in-a.m4a']);

      kit.app(AppLifecycleState.resumed);
      await tester.pump();
      expect(kit.talk.foreground, isTrue);
      expect([for (final c in kit.talk.missed) c.id], ['a', 'b', 'c']);
      expect(kit.talk.missedWhileAway, isTrue);
      // Offered, not played by surprise.
      expect(kit.audio.playing, isFalse);

      kit.talk.playMissed();
      await tester.pump();
      expect(kit.talk.playing?.id, 'a');
      expect(kit.talk.missed, isEmpty);
      expect(kit.talk.missedWhileAway, isFalse);
    });

    talkTest('what the server kept while the app was away is offered too',
        (tester, kit) async {
      await kit.join(tester);
      kit.app(AppLifecycleState.paused);
      kit.ch.drop();
      await kit.pass(tester, const Duration(seconds: 50));

      final ok = kit.ch.answers['joinRideTalk']!;
      kit.ch.answers['joinRideTalk'] = (data) {
        kit.ch.receive('rideTalkClip',
            clipEvent(id: 'away-1', replay: true, ageMs: 30000));
        kit.ch.receive('rideTalkClip',
            clipEvent(id: 'away-2', replay: true, ageMs: 5000));
        return ok(data);
      };
      kit.app(AppLifecycleState.resumed);
      kit.ch.connect();
      await tester.pump();

      expect(kit.talk.link, TalkLink.on);
      expect(kit.talk.missed, hasLength(2));
      expect(kit.talk.missedWhileAway, isTrue);
      expect(kit.audio.played, isEmpty);
    });

    talkTest('a clip already heard is not offered again after coming back',
        (tester, kit) async {
      await kit.join(tester);
      kit.ch.receive('rideTalkClip', clipEvent(id: 'heard'));
      await tester.pump();
      kit.audio.finishPlayback();
      await tester.pump();
      await kit.pass(tester, TalkLimits.gap);

      kit.app(AppLifecycleState.paused);
      kit.ch.drop();
      kit.app(AppLifecycleState.resumed);
      final ok = kit.ch.answers['joinRideTalk']!;
      kit.ch.answers['joinRideTalk'] = (data) {
        kit.ch.receive('rideTalkClip', clipEvent(id: 'heard', replay: true));
        return ok(data);
      };
      kit.ch.connect();
      await tester.pump();
      expect(kit.talk.missed, isEmpty);
    });

    talkTest('missed clips that have grown too old are gone on return',
        (tester, kit) async {
      await kit.join(tester);
      kit.app(AppLifecycleState.paused);
      kit.ch.receive('rideTalkClip', clipEvent(id: 'a'));
      await kit.pass(tester, TalkLimits.keep);
      kit.app(AppLifecycleState.resumed);
      await tester.pump();
      expect(kit.talk.missed, isEmpty);
      expect(kit.talk.missedWhileAway, isFalse);
    });

    talkTest('the talk button does nothing in the background', (tester, kit) async {
      await kit.join(tester);
      kit.app(AppLifecycleState.paused);
      kit.talk.press();
      await tester.pump();
      expect(kit.audio.starts, 0);
      expect(kit.audio.checks, 0);
      expect(kit.talk.mine, TalkMine.idle);
    });
  });
}
