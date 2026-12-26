import 'package:flettra_mobile/src/utils/mentions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const vikram = Mention(id: 'u1', name: 'Vikram');
  const vikramS = Mention(id: 'u2', name: 'Vikram S');
  const priya = Mention(id: 'u3', name: 'Priya');

  group('activeMentionQuery', () {
    test('finds the "@query" at the cursor', () {
      const text = 'Thanks @vi';
      expect(activeMentionQuery(text, text.length),
          const MentionQuery(start: 7, end: 10, query: 'vi'));
    });

    test('a bare "@" is an empty query', () {
      expect(activeMentionQuery('@', 1),
          const MentionQuery(start: 0, end: 1, query: ''));
    });

    test('a name with a space is still being typed', () {
      const text = 'hey @Vikram S';
      expect(activeMentionQuery(text, text.length)?.query, 'Vikram S');
    });

    test('an "@" inside a word, like an email address, is not a mention', () {
      const text = 'mail me at a@b';
      expect(activeMentionQuery(text, text.length), isNull);
    });

    test('nothing when the cursor is outside the word', () {
      const text = '@vi and more';
      expect(activeMentionQuery(text, 0), isNull);
      expect(activeMentionQuery('no at sign', 5), isNull);
      expect(activeMentionQuery('@vi\nnext', 8), isNull);
      expect(activeMentionQuery('@vi  two spaces', 6), isNull);
    });

    test('a cursor out of range is ignored', () {
      expect(activeMentionQuery('@vi', 10), isNull);
      expect(activeMentionQuery('@vi', -1), isNull);
    });
  });

  group('mentionNameMatches', () {
    test('matches the start of the name or of any word in it', () {
      expect(mentionNameMatches('Vikram S', 'vi'), isTrue);
      expect(mentionNameMatches('Vikram S', 's'), isTrue);
      expect(mentionNameMatches('Vikram S', 'Vikram S'), isTrue);
      expect(mentionNameMatches('Vikram S', 'kram'), isFalse);
      expect(mentionNameMatches('Priya', ''), isTrue);
    });
  });

  group('insertMention', () {
    test('replaces the typed query and puts the cursor after a space', () {
      const text = 'Thanks @vi';
      final q = activeMentionQuery(text, text.length)!;
      final r = insertMention(text, q, 'Vikram S')!;
      expect(r.text, 'Thanks @Vikram S ');
      expect(r.cursor, r.text.length);
    });

    test('keeps the text after the cursor without doubling the space', () {
      const text = 'Hi @pr see you';
      final q = activeMentionQuery(text, 6)!;
      final r = insertMention(text, q, 'Priya')!;
      expect(r.text, 'Hi @Priya see you');
      expect(r.cursor, 'Hi @Priya '.length);
    });
  });

  group('splitMentions', () {
    test('the longest name wins', () {
      final spans = splitMentions('Nice. @Vikram S which exit?', [vikram, vikramS]);
      expect(spans, const [
        MentionSpan('Nice. '),
        MentionSpan('@Vikram S', vikramS),
        MentionSpan(' which exit?'),
      ]);
    });

    test('the shorter name still matches on its own', () {
      final spans = splitMentions('@Vikram, ok', [vikram, vikramS]);
      expect(spans.first, const MentionSpan('@Vikram', vikram));
    });

    test('a name must end at a word boundary', () {
      expect(splitMentions('@Vikramaditya', [vikram]),
          const [MentionSpan('@Vikramaditya')]);
    });

    test('a hand-typed name not in the list stays plain', () {
      expect(splitMentions('hi @Someone', [priya]),
          const [MentionSpan('hi @Someone')]);
    });

    test('several mentions and case differences', () {
      final spans = splitMentions('@priya and @Vikram S', [priya, vikramS]);
      expect(spans.where((s) => s.mention != null).map((s) => s.mention),
          [priya, vikramS]);
    });

    test('empty text and no mentions', () {
      expect(splitMentions('', [priya]), isEmpty);
      expect(splitMentions('plain', const []), const [MentionSpan('plain')]);
    });
  });

  group('mentionsInText', () {
    test('keeps only names still in the text, once each', () {
      final picked = [vikramS, priya];
      expect(mentionsInText('@Vikram S and @Vikram S again', picked), [vikramS]);
      expect(mentionsInText('nobody now', picked), isEmpty);
    });

    test('stops at the limit', () {
      final many = [
        for (var i = 0; i < 12; i++) Mention(id: 'id$i', name: 'Rider$i'),
      ];
      final text = many.map((m) => '@${m.name}').join(' ');
      expect(mentionsInText(text, many), hasLength(maxMentions));
    });
  });

  group('mentionsFrom', () {
    test('reads the server list and skips anything malformed', () {
      expect(
        mentionsFrom([
          {'id': 'u1', 'name': 'Vikram'},
          {'id': '', 'name': 'x'},
          'junk',
          {'name': 'no id'},
        ]),
        [vikram],
      );
      expect(mentionsFrom(null), isEmpty);
      expect(mentionsFrom('nope'), isEmpty);
    });
  });
}
