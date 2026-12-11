import 'dart:typed_data';

import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/mentions.dart';
import 'package:flettra_mobile/src/widgets/chat_composer.dart';
import 'package:flettra_mobile/src/widgets/chat_message_body.dart';
import 'package:flettra_mobile/src/widgets/chat_photo.dart';
import 'package:flettra_mobile/src/widgets/mention_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget child) => MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(body: Column(children: [const Spacer(), child])),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('mentions in the composer', () {
    late MentionTextController controller;
    var loads = 0;

    Future<List<MentionCandidate>> people() async {
      loads++;
      return const [
        MentionCandidate(id: 'u1', name: 'Vikram S', tag: 'Host'),
        MentionCandidate(id: 'u2', name: 'Vinod K'),
        MentionCandidate(id: 'u3', name: 'Priya'),
      ];
    }

    setUp(() {
      controller = MentionTextController();
      loads = 0;
    });

    testWidgets('"@" opens the list, typing narrows it, picking inserts the name',
        (tester) async {
      await tester.pumpWidget(_app(ChatComposer(
        controller: controller,
        onSend: () {},
        loadMentionCandidates: people,
      )));

      expect(find.byType(MentionSuggestions), findsNothing);
      expect(loads, 0, reason: 'nobody is asked for until an "@" is typed');

      await tester.enterText(find.byType(TextField), 'Thanks @vi');
      await tester.pumpAndSettle();
      expect(find.byType(MentionSuggestions), findsOneWidget);
      expect(find.text('Vikram S'), findsOneWidget);
      expect(find.text('Host'), findsOneWidget);
      expect(find.text('Vinod K'), findsOneWidget);
      expect(find.text('Priya'), findsNothing);

      await tester.enterText(find.byType(TextField), 'Thanks @vik');
      await tester.pumpAndSettle();
      expect(find.text('Vinod K'), findsNothing);

      await tester.tap(find.text('Vikram S'));
      await tester.pumpAndSettle();
      expect(controller.text, 'Thanks @Vikram S ');
      expect(controller.mentions, const [Mention(id: 'u1', name: 'Vikram S')]);
      expect(find.byType(MentionSuggestions), findsNothing);
      expect(loads, 1);
    });

    testWidgets('the list hides when nobody matches', (tester) async {
      await tester.pumpWidget(_app(ChatComposer(
        controller: controller,
        onSend: () {},
        loadMentionCandidates: people,
      )));
      await tester.enterText(find.byType(TextField), '@zz');
      await tester.pumpAndSettle();
      expect(find.byType(MentionSuggestions), findsNothing);
    });

    testWidgets('a chat without mentions never opens the list', (tester) async {
      await tester.pumpWidget(_app(ChatComposer(controller: controller, onSend: () {})));
      await tester.enterText(find.byType(TextField), '@vi');
      await tester.pumpAndSettle();
      expect(find.byType(MentionSuggestions), findsNothing);
    });
  });

  group('emoji panel', () {
    testWidgets('the emoji button opens the panel, the text field closes it',
        (tester) async {
      final controller = MentionTextController();
      await tester.pumpWidget(_app(ChatComposer(controller: controller, onSend: () {})));

      const panel = ValueKey('emoji-panel');
      expect(find.byKey(panel), findsNothing);

      await tester.tap(find.byTooltip('Emoji'));
      await tester.pumpAndSettle();
      expect(find.byKey(panel), findsOneWidget);

      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(find.byKey(panel), findsNothing);
    });

    testWidgets('Back closes the panel before the screen', (tester) async {
      final controller = MentionTextController();
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        navigatorKey: navigator,
        home: const Scaffold(body: Text('home')),
      ));
      navigator.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          body: Column(children: [
            const Spacer(),
            ChatComposer(controller: controller, onSend: () {}),
          ]),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Emoji'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('emoji-panel')), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('emoji-panel')), findsNothing);
      expect(find.byType(ChatComposer), findsOneWidget,
          reason: 'the chat is still open');
    });
  });

  group('message bodies', () {
    final bytes = Uint8List.fromList(List<int>.filled(16, 0));

    testWidgets('a photo with no caption draws no text line', (tester) async {
      await tester.pumpWidget(_app(ChatMessageBody(
        message: {
          '_pending': true,
          'messageType': 'image',
          'content': '',
          '_bytes': bytes,
        },
        isMe: true,
        textStyle: const TextStyle(fontSize: 14),
      )));
      await tester.pump();
      expect(find.byType(ChatPhoto), findsOneWidget);
      expect(find.byType(Text), findsNothing);
    });

    testWidgets('a photo shows its caption, and a failed one offers a retry',
        (tester) async {
      var retried = 0;
      await tester.pumpWidget(_app(ChatMessageBody(
        message: {
          '_pending': true,
          '_failed': true,
          'messageType': 'image',
          'content': 'Fuel stop at Kamareddy',
          '_bytes': bytes,
        },
        isMe: true,
        textStyle: const TextStyle(fontSize: 14),
        onRetry: () => retried++,
      )));
      await tester.pump();
      expect(find.text('Fuel stop at Kamareddy'), findsOneWidget);
      await tester.tap(find.text("Couldn't send. Tap to retry."));
      expect(retried, 1);
    });

    testWidgets('mentions from the server are drawn as chips', (tester) async {
      await tester.pumpWidget(_app(const ChatMessageBody(
        message: {
          'content': 'Nice. @Vikram S which exit after the toll?',
          'mentions': [
            {'id': 'u1', 'name': 'Vikram S'},
          ],
        },
        isMe: false,
        textStyle: TextStyle(fontSize: 14),
      )));
      expect(find.text('@Vikram S'), findsOneWidget);
    });

    testWidgets('a message from an older server, with no mentions, is plain',
        (tester) async {
      await tester.pumpWidget(_app(const ChatMessageBody(
        message: {'content': 'Hi @Vikram S', 'mentions': null},
        isMe: false,
        textStyle: TextStyle(fontSize: 14),
      )));
      expect(find.text('Hi @Vikram S'), findsOneWidget);
    });
  });
}
