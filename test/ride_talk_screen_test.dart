import 'package:flettra_mobile/src/screens/ride_talk_screen.dart';
import 'package:flettra_mobile/src/services/ride_talk.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/widgets/ride_talk/ride_talk_pill.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ride_talk_fakes.dart';

const _arunTalking = {
  'rideId': 'ride-1',
  'talking': {'userId': 'arun-1', 'name': 'Arun'},
};

void main() {
  /// Opens the ride talk screen for ride-1 on a phone-sized view.
  Future<void> open(
    WidgetTester tester,
    TalkKit kit, {
    Size size = const Size(390, 844),
    double textScale = 1,
    TargetPlatform platform = TargetPlatform.iOS,
    String status = 'ongoing',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await kit.talk.start();
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light.copyWith(platform: platform),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: RideTalkScreen(
          rideId: 'ride-1', ride: talkRide(status: status), talk: kit.talk),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> join(WidgetTester tester, TalkKit kit) async {
    await tester.ensureVisible(find.byKey(const Key('talk-join')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('talk-join')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// A finger down on the talk button.
  Future<TestGesture> thumbDown(WidgetTester tester) async {
    final gesture = await tester
        .startGesture(tester.getCenter(find.byKey(const Key('talk-button'))));
    await tester.pump();
    return gesture;
  }

  String textOf(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data ?? '';

  group('before joining', () {
    talkTest('says what ride talk is and waits to be turned on',
        (tester, kit) async {
      await open(tester, kit);

      expect(find.text('Talk to your ride group'), findsOneWidget);
      expect(find.text('Join ride talk'), findsOneWidget);
      expect(
          find.text('The microphone is on only while you talk, and the '
              'screen shows when it is.'),
          findsOneWidget);
      expect(find.text('Works while Flettra is open on your screen.'),
          findsOneWidget);
      // No talk button, no way to leave, and nothing has been set up.
      expect(find.byKey(const Key('talk-button')), findsNothing);
      expect(find.byKey(const Key('talk-leave')), findsNothing);
      expect(kit.channels, isEmpty);
      expect(kit.audio.log, isEmpty);
      expect(kit.audio.asks + kit.audio.checks, 0);
    });

    talkTest('"Join ride talk" turns it on, without touching the microphone',
        (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);

      expect(find.byKey(const Key('talk-button')), findsOneWidget);
      expect(textOf(tester, 'talk-prompt'), 'Hold to talk');
      expect(textOf(tester, 'talk-prompt-detail'),
          'Double-tap to keep talking, tap to send');
      expect(textOf(tester, 'talk-now-title'), 'Nobody is talking');
      expect(textOf(tester, 'talk-now-caption'),
          'Hold the button to talk to 2 riders');
      expect(textOf(tester, 'talk-riders-line'), '2 riders have ride talk on');
      expect(find.text('Phone speaker'), findsOneWidget);
      expect(find.text('Leave'), findsOneWidget);
      expect(find.byKey(const Key('talk-recording')), findsNothing);
      expect(kit.store.saved, {'ride-1'});
      expect(kit.audio.asks + kit.audio.checks, 0);
      expect(kit.audio.starts, 0);
    });

    talkTest('a ride it was on for opens straight to the talk button',
        (tester, kit) async {
      kit.store.saved = {'ride-1'};
      await open(tester, kit);
      expect(find.byKey(const Key('talk-button')), findsOneWidget);
      expect(find.text('Join ride talk'), findsNothing);
    });

    talkTest('on for another ride: joining here says it turns off there',
        (tester, kit) async {
      kit.session.statuses['ride-9'] = 'ongoing';
      await kit.talk.start();
      await kit.talk.join('ride-9');
      await tester.pump();
      await open(tester, kit);

      expect(find.byKey(const Key('talk-join-elsewhere')), findsOneWidget);
      await join(tester, kit);
      expect(kit.talk.joinedTo('ride-1'), isTrue);
      expect(kit.channels.first.closed, isTrue);
      expect(find.byKey(const Key('talk-button')), findsOneWidget);
    });
  });

  group('a ride that cannot have ride talk', () {
    talkTest('not started yet', (tester, kit) async {
      kit.session.statuses['ride-1'] = 'upcoming';
      await open(tester, kit, status: 'upcoming');
      expect(find.text('Ride talk opens when the ride starts'), findsOneWidget);
      expect(find.byKey(const Key('talk-button')), findsNothing);
      expect(find.text('Join ride talk'), findsNothing);
    });

    talkTest('ended while the screen was open', (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      final gesture = await thumbDown(tester);
      expect(kit.audio.recording, isTrue);

      kit.ch.receive('rideTalkClosed', {'rideId': 'ride-1', 'status': 'completed'});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('This ride has ended'), findsOneWidget);
      expect(find.text('Ride talk closes with the ride. Voice clips are not kept.'),
          findsOneWidget);
      expect(find.byKey(const Key('talk-button')), findsNothing);
      expect(kit.audio.recording, isFalse);
      await gesture.up();
      await tester.pump();
      expect(kit.clipsSent, isEmpty);
    });

    talkTest('not a rider in it', (tester, kit) async {
      kit.setUp = (ch) => ch.answers['joinRideTalk'] =
          (_) => {'ok': false, 'code': 'not_member'};
      await open(tester, kit);
      await join(tester, kit);
      expect(find.text('Ride talk is for riders in this ride'), findsOneWidget);
      expect(find.byKey(const Key('talk-button')), findsNothing);
    });
  });

  group('listening', () {
    talkTest('says who is talking, then plays them', (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);

      kit.ch.receive('rideTalkTalking', _arunTalking);
      await tester.pump();
      expect(textOf(tester, 'talk-now-title'), 'Arun is talking');
      expect(textOf(tester, 'talk-now-caption'),
          'You will hear it when they let go');
      expect(find.byKey(const Key('talk-skip')), findsNothing);

      kit.ch.receive('rideTalkTalking', {'rideId': 'ride-1', 'talking': null});
      kit.ch.receive('rideTalkClip', clipEvent(id: 'a', durationMs: 7000));
      kit.ch.receive('rideTalkClip', clipEvent(id: 'b'));
      await tester.pump();
      expect(textOf(tester, 'talk-now-title'), 'Arun is talking');
      expect(textOf(tester, 'talk-now-caption'), '0:07 · 1 more waiting');
      expect(kit.audio.played, ['in-a.m4a']);

      await tester.tap(find.byKey(const Key('talk-skip')));
      await tester.pump();
      expect(kit.audio.playbackStops, 1);
      expect(kit.talk.playing?.id, 'b');
    });

    talkTest('a talker on the other side of a block is not named',
        (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      kit.ch.receive('rideTalkTalking', {
        'rideId': 'ride-1',
        'talking': {'userId': null, 'name': null},
      });
      await tester.pump();
      expect(textOf(tester, 'talk-now-title'), 'Another rider is talking');
    });

    talkTest('clips from before joining are offered with a Play button',
        (tester, kit) async {
      kit.setUp = (ch) {
        final ok = ch.answers['joinRideTalk']!;
        ch.answers['joinRideTalk'] = (data) {
          ch.receive('rideTalkClip', clipEvent(id: 'o1', replay: true));
          ch.receive('rideTalkClip', clipEvent(id: 'o2', replay: true));
          return ok(data);
        };
      };
      await open(tester, kit);
      await join(tester, kit);

      expect(find.text('2 voice clips from just before you joined'),
          findsOneWidget);
      expect(kit.audio.played, isEmpty);

      await tester.tap(find.byKey(const Key('talk-missed-play')));
      await tester.pump();
      expect(kit.audio.played, ['in-o1.m4a']);
      expect(find.byKey(const Key('talk-missed')), findsNothing);
    });

    talkTest('"while you were away" after the app comes back',
        (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      kit.app(AppLifecycleState.paused);
      kit.ch.receive('rideTalkClip', clipEvent(id: 'x'));
      kit.app(AppLifecycleState.resumed);
      await tester.pump();

      expect(find.text('1 voice clip while you were away'), findsOneWidget);
      await tester.tap(find.byKey(const Key('talk-missed-dismiss')));
      await tester.pump();
      expect(find.byKey(const Key('talk-missed')), findsNothing);
      expect(kit.audio.played, isEmpty);
    });

    talkTest('the headset chip is green only with a headset',
        (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      expect(find.text('Phone speaker'), findsOneWidget);
      expect(find.text('Helmet headset connected'), findsNothing);

      kit.audio.outs.add(TalkOutput.bluetooth);
      await tester.pump();
      await tester.pump();
      expect(find.text('Helmet headset connected'), findsOneWidget);
      // On iPhone the headset is the microphone too: nothing more to say.
      expect(find.byKey(const Key('talk-output-note')), findsNothing);

      kit.audio.outs.add(TalkOutput.wired);
      await tester.pump();
      await tester.pump();
      expect(find.text('Wired headset connected'), findsOneWidget);
    });

    talkTest('on Android a Bluetooth headset says the phone is the microphone',
        (tester, kit) async {
      kit.audio.output = TalkOutput.bluetooth;
      await open(tester, kit, platform: TargetPlatform.android);
      await join(tester, kit);
      expect(find.text('Helmet headset connected'), findsOneWidget);
      expect(find.text("You talk through the phone's microphone"),
          findsOneWidget);
    });

    talkTest('more than five riders fold into "+2"', (tester, kit) async {
      kit.setUp = (ch) => ch.roster = [
            {'userId': 'me-1', 'name': 'Me'},
            for (var i = 0; i < 7; i++) {'userId': 'r-$i', 'name': 'Rider $i'},
          ];
      await open(tester, kit);
      await join(tester, kit);
      expect(find.text('+2'), findsOneWidget);
      expect(textOf(tester, 'talk-riders-line'), '7 riders have ride talk on');
    });

    talkTest('alone in ride talk', (tester, kit) async {
      kit.setUp = (ch) => ch.roster = [
            {'userId': 'me-1', 'name': 'Me'},
          ];
      await open(tester, kit);
      await join(tester, kit);
      expect(textOf(tester, 'talk-riders-line'),
          'No one else has ride talk on yet');
      expect(textOf(tester, 'talk-now-caption'),
          'You can talk once another rider joins');
    });
  });

  group('the talk button', () {
    talkTest('hold shows recording for as long as the microphone is live',
        (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);

      final gesture = await thumbDown(tester);
      expect(kit.audio.recording, isTrue);
      expect(find.byKey(const Key('talk-recording')), findsOneWidget);
      expect(find.text('Recording'), findsOneWidget);
      expect(textOf(tester, 'talk-prompt'), 'Release to send');
      expect(textOf(tester, 'talk-now-title'), 'You are talking');

      await kit.pass(tester, const Duration(seconds: 7));
      await tester.pump(const Duration(milliseconds: 50));
      expect(textOf(tester, 'talk-prompt-detail'), '0:07 of 0:30');
      expect(find.text('0:07'), findsOneWidget);

      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(kit.audio.recording, isFalse);
      expect(find.byKey(const Key('talk-recording')), findsNothing);
      expect(kit.clipsSent.single['durationMs'], 7000);
      expect(textOf(tester, 'talk-prompt'), 'Hold to talk');
      expect(textOf(tester, 'talk-now-title'), 'Nobody is talking');
    });

    talkTest('letting go anywhere on the screen still sends', (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      final gesture = await thumbDown(tester);
      await kit.pass(tester, const Duration(seconds: 2));
      // The thumb slid off the button before it lifted.
      await gesture.moveBy(const Offset(120, -260));
      expect(kit.audio.recording, isTrue);
      await gesture.up();
      await tester.pump();
      expect(kit.audio.recording, isFalse);
      expect(kit.clipsSent, hasLength(1));
    });

    talkTest('a press the system takes away sends nothing', (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      final gesture = await thumbDown(tester);
      await kit.pass(tester, const Duration(seconds: 2));
      await gesture.cancel();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(kit.audio.recording, isFalse);
      expect(find.byKey(const Key('talk-recording')), findsNothing);
      expect(kit.clipsSent, isEmpty);
    });

    talkTest('a second finger changes nothing', (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      final first = await thumbDown(tester);
      await kit.pass(tester, const Duration(seconds: 1));
      final second = await tester.startGesture(
          tester.getCenter(find.byKey(const Key('talk-button'))),
          pointer: 9);
      await second.up();
      await tester.pump();
      expect(kit.audio.recording, isTrue);
      await kit.pass(tester, const Duration(seconds: 1));
      await first.up();
      await tester.pump();
      expect(kit.clipsSent.single['durationMs'], 2000);
    });

    talkTest('double tap talks hands-free and a tap sends', (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      final centre = tester.getCenter(find.byKey(const Key('talk-button')));

      var gesture = await tester.startGesture(centre);
      await kit.pass(tester, const Duration(milliseconds: 80));
      await gesture.up();
      await kit.pass(tester, const Duration(milliseconds: 120));
      gesture = await tester.startGesture(centre);
      await kit.pass(tester, const Duration(milliseconds: 80));
      await gesture.up();
      await tester.pump();

      expect(kit.audio.recording, isTrue);
      expect(find.byKey(const Key('talk-recording')), findsOneWidget);
      expect(textOf(tester, 'talk-prompt'), 'Tap to send');

      await kit.pass(tester, const Duration(seconds: 3));
      gesture = await tester.startGesture(centre);
      await kit.pass(tester, const Duration(milliseconds: 80));
      await gesture.up();
      await tester.pump();
      expect(kit.audio.recording, isFalse);
      expect(kit.clipsSent, hasLength(1));
    });

    talkTest('while someone talks it waits its turn', (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      kit.ch.receive('rideTalkTalking', _arunTalking);
      await tester.pump();

      final gesture = await thumbDown(tester);
      expect(textOf(tester, 'talk-prompt'), 'Waiting for Arun to finish');
      expect(textOf(tester, 'talk-prompt-detail'),
          'Keep holding. You talk when they finish.');
      expect(kit.audio.recording, isFalse);
      expect(find.byKey(const Key('talk-recording')), findsNothing);

      kit.ch.receive('rideTalkTalking', {'rideId': 'ride-1', 'talking': null});
      await tester.pump();
      expect(kit.audio.recording, isTrue);
      expect(find.byKey(const Key('talk-recording')), findsOneWidget);
      await gesture.cancel();
      await tester.pump();
    });

    talkTest('a short tap says to hold', (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      final gesture = await thumbDown(tester);
      await kit.pass(tester, const Duration(milliseconds: 100));
      await gesture.up();
      await tester.pump();
      expect(textOf(tester, 'talk-prompt-detail'),
          'Hold the button while you talk');
      expect(kit.audio.recording, isFalse);
    });

    talkTest('closing the screen stops the microphone and sends nothing',
        (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      final gesture = await thumbDown(tester);
      await kit.pass(tester, const Duration(seconds: 2));
      expect(kit.audio.recording, isTrue);

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();
      expect(kit.audio.recording, isFalse);
      expect(kit.talk.micLive, isFalse);
      await gesture.up();
      await tester.pump();
      expect(kit.clipsSent, isEmpty);
      // Listening stays on after the screen is gone.
      expect(kit.talk.joined, isTrue);
    });

    talkTest('a screen reader can start and send with two activations',
        (tester, kit) async {
      final handle = tester.ensureSemantics();
      await open(tester, kit);
      await join(tester, kit);

      final button = find.bySemanticsLabel('Talk');
      expect(button, findsOneWidget);
      expect(
          tester.getSemantics(button),
          matchesSemantics(
            label: 'Talk',
            hint: 'Double tap to start talking, then double tap to send',
            isButton: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true,
          ));

      tester.semantics.tap(find.semantics.byLabel('Talk'));
      await tester.pump();
      expect(kit.audio.recording, isTrue);
      await kit.pass(tester, const Duration(seconds: 2));

      tester.semantics.tap(find.semantics.byPredicate((node) =>
          node.label == 'Recording' &&
          node.getSemanticsData().hasAction(SemanticsAction.tap)));
      await tester.pump();
      expect(kit.audio.recording, isFalse);
      expect(kit.clipsSent, hasLength(1));
      handle.dispose();
    });
  });

  group('alone on ride talk', () {
    talkTest('the button rests until another rider joins, and asks for nothing',
        (tester, kit) async {
      final handle = tester.ensureSemantics();
      kit.audio.allowed = false;
      kit.setUp = (ch) => ch.roster = [
            {'userId': 'me-1', 'name': 'Me'},
          ];
      await open(tester, kit);
      await join(tester, kit);

      expect(textOf(tester, 'talk-prompt'), 'Waiting for another rider');
      expect(textOf(tester, 'talk-prompt-detail'),
          'The button turns on when someone else joins ride talk');
      expect(find.text('Hold to talk'), findsNothing);
      final talkButton = find.byKey(const Key('talk-button'));
      expect(
          tester.getSemantics(talkButton),
          matchesSemantics(
            label: 'Waiting for another rider',
            hint: 'Turns on when someone else joins ride talk',
            isButton: true,
            hasEnabledState: true,
            isEnabled: false,
            hasTapAction: false,
          ));
      // Muted: the resting grey disc, not lime, and no press-in.
      final c = AppTheme.light.extension<FlettraColors>() ?? FlettraColors.light;
      BoxDecoration disc() => tester
          .widgetList<AnimatedContainer>(find.descendant(
              of: find.byKey(const Key('talk-button')),
              matching: find.byType(AnimatedContainer)))
          .map((w) => w.decoration)
          .whereType<BoxDecoration>()
          .last;
      expect(disc().color, c.surfaceSunken);
      final gesture = await thumbDown(tester);
      await kit.pass(tester, const Duration(seconds: 2));
      for (final scale in tester.widgetList<AnimatedScale>(find.descendant(
          of: find.byKey(const Key('talk-button')),
          matching: find.byType(AnimatedScale)))) {
        expect(scale.scale, 1);
      }
      await gesture.up();
      await tester.pump();
      // Nothing happened: no microphone, no prompt for it, nothing sent.
      expect(kit.audio.asks + kit.audio.checks, 0);
      expect(kit.audio.starts, 0);
      expect(kit.clipsSent, isEmpty);
      expect(textOf(tester, 'talk-prompt'), 'Waiting for another rider');

      // Arun turns ride talk on: the button wakes at once.
      kit.ch.receive('rideTalkRoster', {
        'rideId': 'ride-1',
        'riders': [
          {'userId': 'me-1', 'name': 'Me'},
          {'userId': 'arun-1', 'name': 'Arun'},
        ],
      });
      await tester.pump(const Duration(milliseconds: 400));
      expect(textOf(tester, 'talk-prompt'), 'Hold to talk');
      expect(disc().color, c.highlight);
      expect(
          tester.getSemantics(talkButton),
          matchesSemantics(
            label: 'Talk',
            hint: 'Double tap to start talking, then double tap to send',
            isButton: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true,
          ));
      // Only now, on a real press, is the microphone asked for.
      final press = await thumbDown(tester);
      expect(kit.audio.asks, 1);
      await press.up();
      await tester.pump(const Duration(milliseconds: 300));
      handle.dispose();
    });
  });

  group('when something is wrong', () {
    talkTest('microphone refused: says so and opens Settings',
        (tester, kit) async {
      kit.audio
        ..allowed = false
        ..allowedAfterAsk = false;
      await open(tester, kit);
      await join(tester, kit);
      // Not asked yet: joining is not a reason to.
      expect(kit.audio.asks, 0);
      expect(find.byKey(const Key('talk-mic-card')), findsNothing);

      final gesture = await thumbDown(tester);
      await gesture.up();
      await tester.pump();
      expect(kit.audio.asks, 1);
      expect(find.text('The microphone is off for Flettra'), findsOneWidget);
      expect(
          find.text('Turn it on in Settings to talk. You can still hear '
              'the others.'),
          findsOneWidget);
      expect(kit.audio.recording, isFalse);
      expect(textOf(tester, 'talk-prompt'), 'The microphone is off');

      await tester.tap(find.byKey(const Key('talk-mic-settings')));
      await tester.pump();
      expect(kit.audio.settingsOpened, 1);

      // Switched on in Settings and back: the card goes.
      kit.audio.allowed = true;
      kit.app(AppLifecycleState.paused);
      kit.app(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('talk-mic-card')), findsNothing);
      expect(textOf(tester, 'talk-prompt'), 'Hold to talk');
    });

    talkTest('a clip that did not go: why, try again, discard',
        (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      kit.ch.answers['sendRideTalkClip'] = (_) => null;
      final gesture = await thumbDown(tester);
      await kit.pass(tester, const Duration(seconds: 2));
      await gesture.up();
      await tester.pump();

      expect(find.text("Your clip hasn't been sent"), findsOneWidget);
      expect(textOf(tester, 'talk-failed-why'),
          'No connection. It goes by itself when you are back online.');

      kit.ch.answers['sendRideTalkClip'] = (_) => {'ok': true};
      await tester.tap(find.byKey(const Key('talk-failed-retry')));
      await tester.pump();
      expect(find.byKey(const Key('talk-failed')), findsNothing);
      expect(kit.talk.sentCount, 1);
    });

    talkTest('discard throws the unsent clip away', (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      kit.ch.answers['sendRideTalkClip'] = (_) =>
          {'ok': false, 'code': 'rate_limited', 'retryAfterMs': 20000};
      final gesture = await thumbDown(tester);
      await kit.pass(tester, const Duration(seconds: 2));
      await gesture.up();
      await tester.pump();
      expect(textOf(tester, 'talk-failed-why'),
          'Too many clips in a minute. Try again shortly.');

      await tester.tap(find.byKey(const Key('talk-failed-discard')));
      await tester.pump();
      expect(find.byKey(const Key('talk-failed')), findsNothing);
      expect(kit.talk.pending, isNull);
    });

    talkTest('no connection: says so, offers to try now, and the button rests',
        (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      kit.ch.drop();
      await tester.pump();

      expect(find.text('No connection. Trying again.'), findsOneWidget);
      expect(textOf(tester, 'talk-prompt'), 'No connection');

      final gesture = await thumbDown(tester);
      await gesture.up();
      await tester.pump();
      expect(kit.audio.starts, 0);
      expect(kit.audio.asks + kit.audio.checks, 0);

      await tester.tap(find.byKey(const Key('talk-link-retry')));
      await tester.pump();
      expect(kit.ch.reconnects, 1);
      expect(find.byKey(const Key('talk-link')), findsNothing);
      expect(textOf(tester, 'talk-prompt'), 'Hold to talk');
    });

    talkTest('connecting is shown while the server has not answered',
        (tester, kit) async {
      kit.autoConnect = false;
      await open(tester, kit);
      await join(tester, kit);
      expect(find.text('Connecting to ride talk'), findsOneWidget);
      expect(textOf(tester, 'talk-prompt'), 'Connecting');
      kit.ch.connect();
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('talk-link')), findsNothing);
      expect(textOf(tester, 'talk-prompt'), 'Hold to talk');
    });
  });

  group('leaving', () {
    talkTest('"Leave" turns ride talk off and goes back to the start',
        (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      kit.ch.receive('rideTalkClip', clipEvent());
      await tester.pump();
      final ch = kit.ch;

      await tester.tap(find.byKey(const Key('talk-leave')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Join ride talk'), findsOneWidget);
      expect(find.byKey(const Key('talk-button')), findsNothing);
      expect(ch.sentOf('leaveRideTalk'), hasLength(1));
      expect(kit.audio.playing, isFalse);
      expect(kit.store.saved, isEmpty);
    });
  });

  group('small phones and large text', () {
    talkTest('everything fits with every card showing', (tester, kit) async {
      kit.audio
        ..allowed = false
        ..allowedAfterAsk = false
        ..output = TalkOutput.bluetooth;
      kit.setUp = (ch) {
        final ok = ch.answers['joinRideTalk']!;
        ch.answers['joinRideTalk'] = (data) {
          ch.receive('rideTalkClip', clipEvent(replay: true));
          return ok(data);
        };
      };
      await open(tester, kit,
          size: const Size(320, 568),
          textScale: 1.3,
          platform: TargetPlatform.android);
      expect(tester.takeException(), isNull);
      await join(tester, kit);
      final gesture = await thumbDown(tester);
      await gesture.up();
      await tester.pump();
      kit.ch.receive('rideTalkTalking', {
        'rideId': 'ride-1',
        'talking': {'userId': 'arun-1', 'name': 'Arunachalam Venkatasubramanian'},
      });
      kit.ch.drop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('talk-mic-card')), findsOneWidget);
      expect(find.byKey(const Key('talk-link')), findsOneWidget);
      expect(find.byKey(const Key('talk-missed')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    talkTest('a phone on its side puts the button beside, and it still works',
        (tester, kit) async {
      await open(tester, kit, size: const Size(667, 375));
      expect(tester.takeException(), isNull);
      await join(tester, kit);
      kit.ch.receive('rideTalkClip', clipEvent());
      await tester.pump();
      expect(tester.takeException(), isNull);

      final button = tester.getRect(find.byKey(const Key('talk-button')));
      final card = tester.getRect(find.byKey(const Key('talk-now-title')));
      expect(button.left, greaterThan(card.right));
      expect(button.bottom, lessThanOrEqualTo(375));
      expect(button.top, greaterThanOrEqualTo(0));

      final gesture = await thumbDown(tester);
      expect(kit.audio.recording, isTrue);
      await kit.pass(tester, const Duration(seconds: 2));
      await gesture.up();
      await tester.pump();
      expect(kit.clipsSent, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    talkTest('the join panel scrolls instead of overflowing', (tester, kit) async {
      await open(tester, kit, size: const Size(320, 480), textScale: 1.3);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const Key('talk-join')));
      await join(tester, kit);
      expect(kit.talk.joined, isTrue);
    });

    talkTest('the talk button is big enough for a gloved thumb',
        (tester, kit) async {
      await open(tester, kit);
      await join(tester, kit);
      final size = tester.getSize(find.byKey(const Key('talk-button')));
      expect(size.width, greaterThanOrEqualTo(104));
      expect(size.height, greaterThanOrEqualTo(104));
      for (final key in ['talk-leave']) {
        final s = tester.getSize(find.byKey(Key(key)));
        expect(s.height, greaterThanOrEqualTo(48), reason: key);
        expect(s.width, greaterThanOrEqualTo(48), reason: key);
      }
    });
  });

  group('the pill on the live map', () {
    Future<void> showPill(WidgetTester tester, TalkKit kit) async {
      await kit.talk.start();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Center(
            child: RideTalkPill(
                rideId: 'ride-1', ride: talkRide(), talk: kit.talk),
          ),
        ),
      ));
      await tester.pump();
    }

    talkTest('says "Ride talk" and does nothing by itself', (tester, kit) async {
      await showPill(tester, kit);
      expect(find.text('Ride talk'), findsOneWidget);
      expect(kit.channels, isEmpty);
      expect(kit.audio.log, isEmpty);
      expect(kit.talk.rideId, isNull);
      final size = tester.getSize(find.byKey(const Key('ride-talk-pill')));
      expect(size.height, greaterThanOrEqualTo(48));
    });

    talkTest('follows ride talk once it is on', (tester, kit) async {
      await showPill(tester, kit);
      await kit.join(tester);
      expect(find.text('Ride talk on'), findsOneWidget);
      expect(find.byKey(const Key('ride-talk-pill-on')), findsOneWidget);

      kit.ch.receive('rideTalkTalking', _arunTalking);
      await tester.pump();
      expect(find.text('Arun is talking'), findsOneWidget);

      kit.ch.receive('rideTalkTalking', {'rideId': 'ride-1', 'talking': null});
      kit.ch.receive('rideTalkClip',
          clipEvent(userId: 'divya-1', name: 'Divya'));
      await tester.pump();
      expect(find.text('Divya is talking'), findsOneWidget);

      kit.audio.finishPlayback();
      await tester.pump();
      kit.ch.receive('rideTalkClip', clipEvent(replay: true));
      await tester.pump();
      expect(find.text('1 voice clip waiting'), findsOneWidget);

      kit.talk.dismissMissed();
      kit.ch.drop();
      await tester.pump();
      expect(find.text('Ride talk, no connection'), findsOneWidget);
    });

    talkTest('another ride being on does not light this one', (tester, kit) async {
      kit.session.statuses['ride-9'] = 'ongoing';
      await showPill(tester, kit);
      await kit.talk.start();
      await kit.talk.join('ride-9');
      await tester.pump();
      expect(find.text('Ride talk'), findsOneWidget);
    });

    talkTest('is not there for a ride that is over', (tester, kit) async {
      kit.session.statuses['ride-1'] = 'completed';
      await showPill(tester, kit);
      expect(find.byKey(const Key('ride-talk-pill')), findsNothing);
      expect(find.text('Ride talk'), findsNothing);
    });

    talkTest('opens the ride talk screen', (tester, kit) async {
      await showPill(tester, kit);
      await tester.tap(find.byKey(const Key('ride-talk-pill')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Talk to your ride group'), findsOneWidget);
      expect(find.byKey(const Key('talk-join')), findsOneWidget);
    });
  });
}
