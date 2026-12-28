import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/services/usage_data.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/chat_poll.dart';
import 'package:flettra_mobile/src/widgets/chat_photo.dart';
import 'package:flettra_mobile/src/widgets/chat_poll_card.dart';
import 'package:flettra_mobile/src/widgets/chat_poll_sheets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Yelagiri poll as the server sends it: 5 in (the reader among them),
/// 2 with other plans, 12 in the circle.
Map<String, dynamic> yelagiri({
  bool closed = false,
  bool multiple = false,
  bool canClose = false,
  List<String> mine = const ['a'],
}) =>
    {
      'id': 'poll-1',
      'messageId': 'msg-1',
      'question': 'Anybody up for the Yelagiri ride?',
      'multiple': multiple,
      'closed': closed,
      'closedAt': closed ? '2026-12-28T07:00:00.000Z' : null,
      'options': [
        {
          'id': 'a',
          'text': "I'm in",
          'count': 5,
          'voters': [
            {'id': 'u1', 'name': 'Sathya', 'profilePicture': null},
            {'id': 'u2', 'name': 'Arun', 'profilePicture': null},
            {'id': 'u3', 'name': 'Kavya', 'profilePicture': null},
          ],
        },
        {
          'id': 'b',
          'text': 'I have other plans',
          'count': 2,
          'voters': [
            {'id': 'u4', 'name': 'Ravi', 'profilePicture': null},
            {'id': 'u5', 'name': 'Meera', 'profilePicture': null},
          ],
        },
      ],
      'answered': 7,
      'members': 12,
      'myOptionIds': mine,
      'canClose': canClose,
    };

ChatPoll poll({
  bool closed = false,
  bool multiple = false,
  bool canClose = false,
  List<String> mine = const ['a'],
}) =>
    ChatPoll.fromJson(
        yelagiri(closed: closed, multiple: multiple, canClose: canClose, mine: mine))!;

/// The server turning a request down with [status] and a reason.
DioException refusal(int status, String message) {
  final request = RequestOptions(path: '/chat/polls');
  return DioException(
    requestOptions: request,
    type: DioExceptionType.badResponse,
    response: Response(requestOptions: request, statusCode: status, data: {'message': message}),
  );
}

Widget app(Widget child, {ThemeData? theme, double textScale = 1}) => MaterialApp(
      theme: theme ?? AppTheme.light,
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: page!,
      ),
      home: Scaffold(body: SingleChildScrollView(child: Center(child: SizedBox(width: 300, child: child)))),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('a poll from the server', () {
    test('is read with its answers, counts, faces and the reader\'s vote', () {
      final p = poll();
      expect(p.question, 'Anybody up for the Yelagiri ride?');
      expect(p.options.map((o) => '${o.text}=${o.count}'), ["I'm in=5", 'I have other plans=2']);
      expect(p.options.first.voters.map((v) => v.name), ['Sathya', 'Arun', 'Kavya']);
      expect(p.myOptionIds, {'a'});
      expect(p.tally, '7 of 12 answered');
      expect(p.shareOf(p.options.first), closeTo(5 / 7, 0.001));
      expect(poll(closed: true).tally, 'Closed · 7 of 12 answered');
    });

    test('belongs to a poll message only', () {
      expect(ChatPoll.ofMessage({'messageType': 'poll', 'poll': yelagiri()})?.id, 'poll-1');
      expect(ChatPoll.ofMessage({'messageType': 'text', 'poll': yelagiri()}), isNull);
      expect(ChatPoll.ofMessage({'messageType': 'poll', 'content': 'Poll: When?'}), isNull,
          reason: 'a poll message with no poll reads as its text');
      expect(ChatPoll.ofMessage('poll'), isNull);
    });

    test('that this app cannot use is no poll at all', () {
      expect(ChatPoll.fromJson(null), isNull);
      expect(ChatPoll.fromJson({...yelagiri(), 'id': null}), isNull);
      expect(ChatPoll.fromJson({...yelagiri(), 'question': ''}), isNull);
      expect(ChatPoll.fromJson({...yelagiri(), 'options': [{'id': 'a', 'text': 'Only one'}]}), isNull);
      expect(ChatPoll.fromJson({...yelagiri(), 'options': 'two'}), isNull);
    });

    test('survives odd values without a wrong number', () {
      final p = ChatPoll.fromJson({
        ...yelagiri(),
        'answered': 'seven',
        'members': null,
        'myOptionIds': 'a',
        'options': [
          {'id': 'a', 'text': 'Yes', 'count': -3, 'voters': 'nobody'},
          {'id': 'b', 'text': 'No', 'voters': [{'id': 'u1'}, 'x', {'name': 'No id'}]},
        ],
      })!;
      expect(p.answered, 0);
      expect(p.myOptionIds, isEmpty);
      expect(p.options[0].count, 0);
      expect(p.options[1].count, 1);
      expect(p.options[1].voters.single.name, 'Rider');
      expect(p.shareOf(p.options[1]), 0, reason: 'nobody counted as answered: no bar');
      expect(p.tally, '0 answered');
    });
  });

  group('tapping an answer', () {
    test('picks it, replaces the one before, and takes your own back', () {
      expect(poll(mine: []).afterTap('a'), {'a'});
      expect(poll(mine: ['a']).afterTap('b'), {'b'});
      expect(poll(mine: ['a']).afterTap('a'), isEmpty);
    });

    test('adds to the others when the poll takes several', () {
      expect(poll(multiple: true, mine: ['a']).afterTap('b'), {'a', 'b'});
      expect(poll(multiple: true, mine: ['a', 'b']).afterTap('a'), {'b'});
    });

    test('shows at once in the counts', () {
      final changed = poll(mine: ['a']).withMyVote({'b'});
      expect(changed.options.map((o) => o.count), [4, 3]);
      expect(changed.answered, 7);
      expect(changed.myOptionIds, {'b'});

      final first = poll(mine: []).withMyVote({'b'});
      expect(first.options.map((o) => o.count), [5, 3]);
      expect(first.answered, 8);

      final back = poll(mine: ['a']).withMyVote({});
      expect(back.options.map((o) => o.count), [4, 2]);
      expect(back.answered, 6);
    });
  });

  group('what the sheet lets through', () {
    test('a question', () {
      expect(PollRules.questionError('  '), 'Type a question');
      expect(PollRules.questionError('When?'), isNull);
      expect(PollRules.questionError('q' * 201), contains('200'));
    });

    test('two to six answers that differ', () {
      expect(PollRules.answersError(['Yes', '']), 'Add at least two answers');
      expect(PollRules.answersError(['Yes', 'No']), isNull);
      expect(PollRules.answersError(['Yes', ' yes ']), 'Two answers are the same');
      expect(PollRules.answersError(['1', '2', '3', '4', '5', '6', '7']), contains('6'));
      expect(PollRules.answersError(['Yes', 'n' * 61]), contains('60'));
      expect(PollRules.answersOf([' I\'m  in ', '', 'Other plans']), ["I'm in", 'Other plans']);
    });
  });

  test('asking and voting are counted, with nothing of what was asked or picked', () {
    final asked = UsageData.actionFor('POST', '/chat/polls',
        {'groupId': 'g1', 'question': 'Anybody up?', 'options': ['Yes', 'No']});
    expect(asked!.$1.wire, 'poll_asked');
    expect(asked.$2, isEmpty);

    final voted = UsageData.actionFor('POST', '/chat/polls/poll-1/vote', {'optionIds': ['a']});
    expect(voted!.$1.wire, 'poll_voted');
    expect(voted.$2, isEmpty);

    expect(UsageData.actionFor('GET', '/chat/polls/poll-1/voters', null), isNull);
  });

  group('the poll in a chat', () {
    late List<String> tapped;
    late int opened;

    Future<void> show(WidgetTester tester, ChatPoll p, {ThemeData? theme, double textScale = 1}) async {
      tapped = [];
      opened = 0;
      await tester.pumpWidget(app(
        ChatPollCard(poll: p, onVote: tapped.add, onSeeVoters: () => opened++),
        theme: theme,
        textScale: textScale,
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the question, each answer with its count, and who has answered', (tester) async {
      await show(tester, poll());

      expect(find.text('Poll'), findsOneWidget);
      expect(find.text('Anybody up for the Yelagiri ride?'), findsOneWidget);
      expect(find.text('7 of 12 answered'), findsOneWidget);
      expect(find.text('+2'), findsOneWidget, reason: 'five picked the first answer, three faces came');
      expect(find.text(ChatPollCard.pickSeveral), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('names each answer for a screen reader, with the count and whose it is', (tester) async {
      final handle = tester.ensureSemantics();
      await show(tester, poll());

      expect(find.bySemanticsLabel("I'm in, 5 votes, your answer"), findsOneWidget);
      expect(find.bySemanticsLabel('I have other plans, 2 votes'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('marks your answer with a tick and no other', (tester) async {
      await show(tester, poll());
      final mine = find.descendant(
          of: find.byKey(const Key('poll-answer-a')), matching: find.byIcon(Icons.check_rounded));
      final other = find.descendant(
          of: find.byKey(const Key('poll-answer-b')), matching: find.byIcon(Icons.check_rounded));
      expect(mine, findsWidgets);
      expect(other, findsNothing);
    });

    testWidgets('tapping an answer says which one', (tester) async {
      await show(tester, poll());
      await tester.tap(find.byKey(const Key('poll-answer-b')));
      await tester.tap(find.byKey(const Key('poll-answer-a')));
      expect(tapped, ['b', 'a']);
    });

    testWidgets('a closed poll says so, keeps its result and takes no taps', (tester) async {
      await show(tester, poll(closed: true));

      expect(find.text('Poll · Closed'), findsOneWidget);
      expect(find.text('Closed · 7 of 12 answered'), findsOneWidget);
      await tester.tap(find.byKey(const Key('poll-answer-b')), warnIfMissed: false);
      expect(tapped, isEmpty);
    });

    testWidgets('says when more than one answer may be picked', (tester) async {
      await show(tester, poll(multiple: true));
      expect(find.text(ChatPollCard.pickSeveral), findsOneWidget);
    });

    testWidgets('opens who voted', (tester) async {
      await show(tester, poll());
      await tester.tap(find.text(ChatPollCard.seeVoters));
      expect(opened, 1);
    });

    testWidgets('fits in the dark theme and at the largest text', (tester) async {
      await show(tester, poll(), theme: AppTheme.dark);
      expect(tester.takeException(), isNull);

      await show(tester, poll(multiple: true), textScale: 2);
      expect(tester.takeException(), isNull);
      expect(find.text('I have other plans'), findsWidgets);
    });

    testWidgets('your answer is drawn on the lime fill in its own ink, in both themes', (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await show(tester, poll(), theme: theme);
        // The answer's words appear twice: once on the ground, once on the fill.
        final copies = tester.widgetList<Text>(find.descendant(
            of: find.byKey(const Key('poll-answer-a')), matching: find.text("I'm in")));
        expect(copies, hasLength(2));
        expect(copies.map((t) => t.style!.color).toSet(), hasLength(2),
            reason: 'one colour for the ground, another for the lime');
      }
    });
  });

  group('Ask a poll', () {
    late List<PollDraft> sent;

    Future<void> open(
      WidgetTester tester, {
      Future<Map<String, dynamic>> Function(PollDraft)? send,
    }) async {
      sent = [];
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: AskPollSheet(
            send: send ??
                (draft) async {
                  sent.add(draft);
                  return {'id': 'msg-1', 'messageType': 'poll', 'poll': yelagiri()};
                },
          ),
        ),
      ));
      await tester.pump();
    }

    Future<void> fill(WidgetTester tester, String question, List<String> answers) async {
      await tester.enterText(find.byKey(const Key('poll-question')), question);
      for (var i = 0; i < answers.length; i++) {
        await tester.enterText(find.byKey(Key('poll-answer-field-$i')), answers[i]);
      }
      await tester.pump();
    }

    testWidgets('starts with a question, two answers and one choice per rider', (tester) async {
      await open(tester);

      expect(find.text(AskPollSheet.title), findsOneWidget);
      expect(find.byKey(const Key('poll-answer-field-0')), findsOneWidget);
      expect(find.byKey(const Key('poll-answer-field-1')), findsOneWidget);
      expect(find.byKey(const Key('poll-answer-field-2')), findsNothing);
      expect(find.byKey(const Key('poll-remove-answer-0')), findsNothing,
          reason: 'a poll cannot have fewer than two answers');
      expect(tester.widget<Switch>(find.byKey(const Key('poll-multiple'))).value, isFalse);
    });

    testWidgets('sends the question and answers, tidied', (tester) async {
      await open(tester);
      await fill(tester, '  Anybody up for the  Yelagiri ride? ', [" I'm in", 'I have other plans ']);
      await tester.tap(find.byKey(const Key('poll-send')));
      await tester.pump();

      expect(sent, hasLength(1));
      expect(sent.single.question, 'Anybody up for the Yelagiri ride?');
      expect(sent.single.answers, ["I'm in", 'I have other plans']);
      expect(sent.single.multiple, isFalse);
    });

    testWidgets('says what is missing and sends nothing', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('poll-send')));
      await tester.pump();

      expect(find.text('Type a question'), findsOneWidget);
      expect(find.text('Add at least two answers'), findsOneWidget);
      expect(sent, isEmpty);

      await fill(tester, 'When?', ['Sat', 'sat']);
      await tester.tap(find.byKey(const Key('poll-send')));
      await tester.pump();
      expect(find.text('Type a question'), findsNothing);
      expect(find.text('Two answers are the same'), findsOneWidget);
      expect(sent, isEmpty);
    });

    testWidgets('takes up to six answers, and an added one can be removed', (tester) async {
      await open(tester);
      for (var i = 0; i < 4; i++) {
        await tester.ensureVisible(find.byKey(const Key('poll-add-answer')));
        await tester.tap(find.byKey(const Key('poll-add-answer')));
        await tester.pump();
      }
      expect(find.byKey(const Key('poll-answer-field-5')), findsOneWidget);
      expect(find.byKey(const Key('poll-add-answer')), findsNothing);

      await fill(tester, 'Which day?', ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']);
      await tester.ensureVisible(find.byKey(const Key('poll-remove-answer-1')));
      await tester.tap(find.byKey(const Key('poll-remove-answer-1')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('poll-answer-field-5')), findsNothing);
      expect(find.text('Tue'), findsNothing);
      expect(find.text('Wed'), findsOneWidget, reason: 'the others keep their words');

      await tester.ensureVisible(find.byKey(const Key('poll-send')));
      await tester.tap(find.byKey(const Key('poll-send')));
      await tester.pump();
      expect(sent.single.answers, ['Mon', 'Wed', 'Thu', 'Fri', 'Sat']);
    });

    testWidgets('can let riders pick more than one', (tester) async {
      await open(tester);
      await fill(tester, 'Which days suit?', ['Sat', 'Sun']);
      await tester.tap(find.byKey(const Key('poll-multiple')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('poll-send')));
      await tester.pump();
      expect(sent.single.multiple, isTrue);
    });

    testWidgets('shows the server\'s reason when it refuses, and can be sent again', (tester) async {
      var tries = 0;
      await open(tester, send: (draft) async {
        tries++;
        if (tries == 1) throw refusal(429, 'You have asked a lot of polls. Try again in a while.');
        return {'id': 'msg-1', 'messageType': 'poll', 'poll': yelagiri()};
      });
      await fill(tester, 'When?', ['Sat', 'Sun']);
      await tester.tap(find.byKey(const Key('poll-send')));
      await tester.pump();
      await tester.pump();

      expect(find.text('You have asked a lot of polls. Try again in a while.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('poll-send')));
      await tester.pump();
      expect(tries, 2);
    });

    testWidgets('sends once however often the button is tapped', (tester) async {
      final gate = Completer<Map<String, dynamic>>();
      var tries = 0;
      await open(tester, send: (draft) {
        tries++;
        return gate.future;
      });
      await fill(tester, 'When?', ['Sat', 'Sun']);
      await tester.tap(find.byKey(const Key('poll-send')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('poll-send')), warnIfMissed: false);
      await tester.pump();
      expect(tries, 1);
      gate.complete({'id': 'msg-1', 'messageType': 'poll', 'poll': yelagiri()});
      await tester.pump();
    });
  });

  group('who voted', () {
    Future<void> open(
      WidgetTester tester,
      ChatPoll shown, {
      Future<ChatPoll> Function()? load,
      Future<void> Function()? close,
    }) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: PollVotersSheet(
            // A new sheet each time: one shown twice in a test keeps its first poll.
            key: UniqueKey(),
            poll: shown,
            load: load ?? () async => shown,
            close: close ?? () async {},
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('lists everyone under their answer once the full list arrives', (tester) async {
      final everyone = ChatPoll.fromJson({
        ...yelagiri(),
        'options': [
          {
            'id': 'a',
            'text': "I'm in",
            'count': 5,
            'voters': [
              for (final n in ['Sathya', 'Arun', 'Kavya', 'Dinesh', 'Latha'])
                {'id': n, 'name': n, 'profilePicture': null},
            ],
          },
          {'id': 'b', 'text': 'I have other plans', 'count': 0, 'voters': []},
        ],
        'answered': 5,
      })!;
      await open(tester, poll(), load: () async => everyone);

      expect(find.text('Anybody up for the Yelagiri ride?'), findsOneWidget);
      expect(find.text('5 of 12 answered'), findsOneWidget);
      for (final name in ['Sathya', 'Arun', 'Kavya', 'Dinesh', 'Latha']) {
        expect(find.text(name), findsOneWidget);
      }
      expect(find.text(PollVotersSheet.nobody), findsOneWidget);
      expect(find.text('Loading the rest…'), findsNothing);
    });

    testWidgets('keeps what the chat had when the full list cannot be loaded', (tester) async {
      await open(tester, poll(), load: () async => throw refusal(500, 'boom'));
      expect(find.text(PollVotersSheet.loadFailed), findsOneWidget);
      expect(find.text('Sathya'), findsOneWidget);
    });

    testWidgets('offers "Close poll" only to someone who may', (tester) async {
      await open(tester, poll());
      expect(find.byKey(const Key('poll-close')), findsNothing);

      await open(tester, poll(canClose: true));
      expect(find.byKey(const Key('poll-close')), findsOneWidget);
    });

    testWidgets('closes after asking first', (tester) async {
      var closed = 0;
      await open(tester, poll(canClose: true), close: () async => closed++);

      await tester.tap(find.byKey(const Key('poll-close')));
      await tester.pumpAndSettle();
      expect(find.text('Close this poll?'), findsOneWidget);
      expect(closed, 0);

      await tester.tap(find.text('Keep it open'));
      await tester.pumpAndSettle();
      expect(closed, 0);

      await tester.tap(find.byKey(const Key('poll-close')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(PollVotersSheet.closeLabel).last);
      await tester.pumpAndSettle();
      expect(closed, 1);
    });
  });

  group('the + sheet of a chat', () {
    Future<void> open(WidgetTester tester, {VoidCallback? onAskPoll}) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => pickChatPhoto(context, onAskPoll: onAskPoll),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('offers a poll in a ride or circle chat', (tester) async {
      var asked = 0;
      await open(tester, onAskPoll: () => asked++);

      expect(find.text('Photo library'), findsOneWidget);
      expect(find.text('Camera'), findsOneWidget);
      await tester.tap(find.text(chatAskPollLabel));
      await tester.pumpAndSettle();
      expect(asked, 1);
      expect(find.text('Photo library'), findsNothing, reason: 'the sheet closed');
    });

    testWidgets('offers photos only in a chat between two', (tester) async {
      await open(tester);
      expect(find.text('Photo library'), findsOneWidget);
      expect(find.text(chatAskPollLabel), findsNothing);
    });
  });
}
