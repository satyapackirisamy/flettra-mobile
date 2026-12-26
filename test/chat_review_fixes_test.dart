import 'package:flettra_mobile/src/utils/chat_merge.dart';
import 'package:flettra_mobile/src/utils/chat_outbox.dart';
import 'package:flettra_mobile/src/utils/mentions.dart';
import 'package:flettra_mobile/src/widgets/chat_composer.dart';
import 'package:flettra_mobile/src/widgets/mention_text.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void type(MentionTextController c, String text) => c.value = TextEditingValue(
      text: text, selection: TextSelection.collapsed(offset: text.length));

  group('mention list loading', () {
    test('a failed load is not asked again until a new "@"', () async {
      var calls = 0;
      final c = MentionTextController();
      final t = MentionTypeahead(
        controller: c,
        load: () async {
          calls++;
          throw Exception('offline');
        },
      );
      type(c, '@v');
      await pumpEventQueue();
      type(c, '@vi');
      await pumpEventQueue();
      type(c, '@vik');
      await pumpEventQueue();
      expect(calls, 1, reason: 'the same "@" must not ask again');

      type(c, '@vik and @p');
      await pumpEventQueue();
      expect(calls, 2, reason: 'a new "@" may try again');
      t.dispose();
    });
  });

  group('picking a suggestion', () {
    test('closes the list and does not reopen it for that mention', () async {
      final c = MentionTextController();
      final t = MentionTypeahead(
        controller: c,
        load: () async => const [
          MentionCandidate(id: 'a', name: 'Priya'),
          MentionCandidate(id: 'b', name: 'Priya Shah'),
        ],
      );
      type(c, 'hi @pri');
      await pumpEventQueue();
      expect(t.suggestions.map((p) => p.id), ['a', 'b']);

      t.pick(t.suggestions.first);
      await pumpEventQueue();
      expect(c.text, 'hi @Priya ');
      expect(t.suggestions, isEmpty);

      // A new "@" opens it again.
      type(c, 'hi @Priya and @pr');
      await pumpEventQueue();
      expect(t.suggestions, isNotEmpty);
      t.dispose();
    });

    test('a pick that would pass the field limit is not inserted', () async {
      final c = MentionTextController();
      final t = MentionTypeahead(
        controller: c,
        maxLength: 8,
        load: () async => const [MentionCandidate(id: 'a', name: 'Priya Shah')],
      );
      type(c, 'hi @pr');
      await pumpEventQueue();
      t.pick(t.suggestions.single);
      expect(c.text, 'hi @pr');
      expect(c.mentions, isEmpty);
      t.dispose();
    });
  });

  group('two riders with the same name', () {
    const first = Mention(id: 'p1', name: 'Priya');
    const second = Mention(id: 'p2', name: 'Priya');

    test('each "@Name" maps to the rider picked in that order', () {
      final spans = splitMentions('@Priya and @Priya', [first, second])
          .where((s) => s.mention != null)
          .map((s) => s.mention!.id);
      expect(spans, ['p1', 'p2']);
      expect(mentionsInText('@Priya and @Priya', [first, second]), [first, second]);
    });

    test('a repeat of one name with one entry stays that rider', () {
      final ids = splitMentions('@Priya, @Priya', [first])
          .where((s) => s.mention != null)
          .map((s) => s.mention!.id);
      expect(ids, ['p1', 'p1']);
    });

    test('a pick whose name was deleted no longer takes a place', () {
      final c = MentionTextController();
      type(c, '@Priya ');
      c.addPicked(first);
      // The first name is deleted; the second pick then replaces "@pr".
      type(c, '@pr');
      c.addPicked(second);
      type(c, '@Priya ');
      expect(c.mentions, [second]);
    });
  });

  group('staying at the end of a chat', () {
    test('only follows new messages when already near the end', () {
      expect(shouldStickToBottom(1000, 1000), isTrue);
      expect(shouldStickToBottom(1000 - chatBottomSlack, 1000), isTrue);
      expect(shouldStickToBottom(400, 1000), isFalse);
    });
  });

  group('outbox', () {
    test('holds while offline and sends each message once', () {
      final box = ChatOutbox();
      final sent = <Map<String, dynamic>>[];
      final photo = <String, dynamic>{'messageType': 'image'};

      expect(box.sendOrHold({'mediaUrl': '/a.jpg'},
          connected: false, emit: sent.add, photo: photo), isFalse);
      // A retry while it waits must not queue it again.
      expect(box.sendOrHold({'mediaUrl': '/a.jpg'},
          connected: false, emit: sent.add, photo: photo), isFalse);
      expect(box.holdsPhoto(photo), isTrue);
      expect(sent, isEmpty, reason: 'nothing goes out on a dead connection');

      for (final held in box.takeAll()) {
        sent.add(held.fields);
      }
      expect(sent, hasLength(1));
      expect(box.isEmpty, isTrue);

      expect(box.sendOrHold({'content': 'hi'}, connected: true, emit: sent.add),
          isTrue);
      expect(sent, hasLength(2));
    });

    test('knows which text is waiting', () {
      final box = ChatOutbox()
        ..sendOrHold({'content': 'hi'}, connected: false, emit: (_) {});
      expect(box.holdsText('hi'), isTrue);
      expect(box.holdsText('other'), isFalse);
    });
  });

  test('the emoji panel fits a phone on its side', () {
    expect(ChatComposer.emojiPanelHeightFor(800), ChatComposer.emojiPanelHeight);
    expect(ChatComposer.emojiPanelHeightFor(360), 360 * 0.4);
  });
}
