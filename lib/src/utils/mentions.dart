/// "@Name" mentions in chat messages and post comments.
///
/// The text itself stays plain: a mention is "@" followed by the person's
/// display name, exactly as the app inserted it. Next to the text travels a
/// list of `{id, name}` saying who each name means, which is what the server
/// notifies and what the app draws as a mention. A name typed by hand, with no
/// entry in that list, stays ordinary text.
///
/// Kept free of Flutter so it can be tested on its own.
library;

/// The most mentions one message may carry; the server ignores the rest.
const int maxMentions = 10;

/// One person mentioned in a message.
class Mention {
  const Mention({required this.id, required this.name});

  final String id;
  final String name;

  Map<String, String> toJson() => {'id': id, 'name': name};

  @override
  bool operator ==(Object other) =>
      other is Mention && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => 'Mention($id, $name)';
}

/// The `mentions` of a message or comment as the server sends it. Anything
/// missing or malformed, as from an older server, is simply no mentions.
List<Mention> mentionsFrom(dynamic raw) {
  if (raw is! List) return const [];
  final out = <Mention>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final id = item['id']?.toString().trim() ?? '';
    final name = item['name']?.toString().trim() ?? '';
    if (id.isEmpty || name.isEmpty) continue;
    out.add(Mention(id: id, name: name));
  }
  return out;
}

/// The "@query" being typed at the cursor: [start] is the index of the "@",
/// [end] the cursor, [query] what follows the "@" up to the cursor.
class MentionQuery {
  const MentionQuery({required this.start, required this.end, required this.query});

  final int start;
  final int end;
  final String query;

  @override
  bool operator ==(Object other) =>
      other is MentionQuery &&
      other.start == start &&
      other.end == end &&
      other.query == query;

  @override
  int get hashCode => Object.hash(start, end, query);

  @override
  String toString() => 'MentionQuery($start, $end, "$query")';
}

/// The longest stretch after an "@" still treated as a name being typed.
const int _maxQueryLength = 40;

/// The mention being typed at [cursor] in [text], or null when there is none.
///
/// An "@" counts only at the start of the text or after a space or line
/// break, so an email address does not open the list. What follows it may
/// hold spaces, since names do ("@Vikram S"); whether anyone still matches is
/// for the caller to decide, which is what closes the list once the rider has
/// moved on to other words.
MentionQuery? activeMentionQuery(String text, int cursor) {
  if (cursor < 0 || cursor > text.length) return null;
  for (var i = cursor - 1; i >= 0 && cursor - i <= _maxQueryLength + 1; i--) {
    final ch = text[i];
    if (ch == '\n') return null;
    if (ch == '@') {
      final before = i == 0 ? ' ' : text[i - 1];
      if (before != ' ' && before != '\n') return null;
      final query = text.substring(i + 1, cursor);
      // Two spaces in a row, or a space first, is no longer a name.
      if (query.startsWith(' ') || query.contains('  ')) return null;
      return MentionQuery(start: i, end: cursor, query: query);
    }
  }
  return null;
}

/// Whether [name] is a match for what has been typed after the "@": the whole
/// name, or any word in it, starts with [query], ignoring case.
bool mentionNameMatches(String name, String query) {
  final q = query.toLowerCase();
  if (q.isEmpty) return true;
  final n = name.toLowerCase();
  if (n.startsWith(q)) return true;
  for (final word in n.split(RegExp(r'\s+'))) {
    if (word.startsWith(q)) return true;
  }
  return false;
}

/// The text after a suggestion is picked: the typed "@query" becomes
/// "@Name " and the cursor goes after the space.
///
/// Null when the result would be longer than [maxLength], the limit of the
/// field the name goes into; the field then stays as it was.
({String text, int cursor})? insertMention(String text, MentionQuery query, String name,
    {int? maxLength}) {
  final inserted = '@$name ';
  var after = text.substring(query.end);
  // A space already there would make two.
  if (after.startsWith(' ')) after = after.substring(1);
  final next = text.substring(0, query.start) + inserted + after;
  if (maxLength != null && next.length > maxLength) return null;
  return (text: next, cursor: query.start + inserted.length);
}

/// The mentions from [picked] whose "@Name" is still in [text], once each and
/// at most [maxMentions]. Deleting the name from the box drops the mention.
List<Mention> mentionsInText(String text, Iterable<Mention> picked) {
  final present = <Mention>[];
  final seen = <String>{};
  final spans = splitMentions(text, picked);
  for (final span in spans) {
    final m = span.mention;
    if (m == null || !seen.add(m.id)) continue;
    present.add(m);
    if (present.length == maxMentions) break;
  }
  return present;
}

/// A piece of message text: plain, or one "@Name" that is a mention.
class MentionSpan {
  const MentionSpan(this.text, [this.mention]);

  final String text;

  /// Who this piece mentions; null for plain text.
  final Mention? mention;

  @override
  bool operator ==(Object other) =>
      other is MentionSpan && other.text == text && other.mention == mention;

  @override
  int get hashCode => Object.hash(text, mention);

  @override
  String toString() => mention == null ? 'Text("$text")' : 'Mention("$text")';
}

bool _isNameChar(String ch) => RegExp(r'[\p{L}\p{N}_]', unicode: true).hasMatch(ch);

/// Splits [text] into plain pieces and "@Name" pieces for the names in
/// [mentions].
///
/// Longer names are tried first, so "@Vikram S" is one mention rather than
/// "@Vikram" followed by " S". A name only counts when it ends at a word
/// boundary: "@Vikrama" is not a mention of Vikram. Case is ignored, since
/// the text may have been edited after the name was picked.
///
/// Two people can share a display name. Their entries keep the order they
/// were picked in, and the first "@Name" in the text is the first of them,
/// the second the second; any more repeat the last.
List<MentionSpan> splitMentions(String text, Iterable<Mention> mentions) {
  // One entry per name; the people with that name in the order given.
  final sameName = <String, List<Mention>>{};
  for (final m in mentions) {
    if (m.name.isEmpty) continue;
    sameName.putIfAbsent(m.name.toLowerCase(), () => []).add(m);
  }
  final byLength = [for (final list in sameName.values) list.first]
    ..sort((a, b) => b.name.length.compareTo(a.name.length));
  if (byLength.isEmpty || !text.contains('@')) {
    return text.isEmpty ? const [] : [MentionSpan(text)];
  }
  final seenOfName = <String, int>{};

  final lower = text.toLowerCase();
  final spans = <MentionSpan>[];
  var plainStart = 0;
  var i = 0;
  while (i < text.length) {
    if (text[i] == '@' && (i == 0 || !_isNameChar(text[i - 1]))) {
      Mention? hit;
      for (final m in byLength) {
        final candidate = '@${m.name.toLowerCase()}';
        if (!lower.startsWith(candidate, i)) continue;
        final end = i + candidate.length;
        if (end < text.length && _isNameChar(text[end])) continue;
        hit = m;
        break;
      }
      if (hit != null) {
        if (plainStart < i) spans.add(MentionSpan(text.substring(plainStart, i)));
        final end = i + hit.name.length + 1;
        final key = hit.name.toLowerCase();
        final people = sameName[key]!;
        final n = seenOfName[key] ?? 0;
        seenOfName[key] = n + 1;
        final who = people[n < people.length ? n : people.length - 1];
        spans.add(MentionSpan(text.substring(i, end), who));
        i = end;
        plainStart = end;
        continue;
      }
    }
    i++;
  }
  if (plainStart < text.length) spans.add(MentionSpan(text.substring(plainStart)));
  return spans;
}
