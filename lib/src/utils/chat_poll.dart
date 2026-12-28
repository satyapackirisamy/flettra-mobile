/// Polls in a ride's or a circle's chat, as the server sends them, and the
/// rules the "Ask a poll" sheet checks before it sends one.
library;

/// Someone who picked an answer.
class PollVoter {
  const PollVoter({required this.id, required this.name, this.picture});

  final String id;
  final String name;
  final String? picture;

  static PollVoter? fromJson(dynamic json) {
    if (json is! Map) return null;
    final id = json['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final name = (json['name'] ?? '').toString().trim();
    final picture = (json['profilePicture'] ?? '').toString().trim();
    return PollVoter(
      id: id,
      name: name.isEmpty ? 'Rider' : name,
      picture: picture.isEmpty ? null : picture,
    );
  }
}

/// One answer of a poll, with how many picked it.
class PollOption {
  const PollOption({
    required this.id,
    required this.text,
    this.count = 0,
    this.voters = const [],
  });

  final String id;
  final String text;
  final int count;

  /// The first few who picked it in a chat; all of them in the voters list.
  final List<PollVoter> voters;

  static PollOption? fromJson(dynamic json) {
    if (json is! Map) return null;
    final id = json['id']?.toString() ?? '';
    final text = (json['text'] ?? '').toString();
    if (id.isEmpty || text.isEmpty) return null;
    final voters = <PollVoter>[];
    final raw = json['voters'];
    if (raw is List) {
      for (final v in raw) {
        final voter = PollVoter.fromJson(v);
        if (voter != null) voters.add(voter);
      }
    }
    final count = json['count'];
    return PollOption(
      id: id,
      text: text,
      count: count is num ? count.toInt().clamp(0, 1 << 30) : voters.length,
      voters: voters,
    );
  }
}

/// A poll as the signed-in rider sees it.
class ChatPoll {
  const ChatPoll({
    required this.id,
    required this.messageId,
    required this.question,
    required this.options,
    this.multiple = false,
    this.closed = false,
    this.answered = 0,
    this.members = 0,
    this.myOptionIds = const {},
    this.canClose = false,
  });

  final String id;
  final String messageId;
  final String question;
  final List<PollOption> options;

  /// Whether a member may pick more than one answer.
  final bool multiple;
  final bool closed;

  /// How many members have picked at least one answer.
  final int answered;

  /// How many members the chat has.
  final int members;
  final Set<String> myOptionIds;

  /// The rider who asked, the ride's host or the circle's admin, while open.
  final bool canClose;

  /// Null for anything that is not a usable poll: the message then reads as
  /// its plain text.
  static ChatPoll? fromJson(dynamic json) {
    if (json is! Map) return null;
    final id = json['id']?.toString() ?? '';
    final question = (json['question'] ?? '').toString();
    final options = <PollOption>[];
    final raw = json['options'];
    if (raw is List) {
      for (final o in raw) {
        final option = PollOption.fromJson(o);
        if (option != null) options.add(option);
      }
    }
    if (id.isEmpty || question.isEmpty || options.length < 2) return null;
    final mine = json['myOptionIds'];
    int count(dynamic v) => v is num ? v.toInt().clamp(0, 1 << 30) : 0;
    return ChatPoll(
      id: id,
      messageId: json['messageId']?.toString() ?? '',
      question: question,
      options: options,
      multiple: json['multiple'] == true,
      closed: json['closed'] == true,
      answered: count(json['answered']),
      members: count(json['members']),
      myOptionIds: {
        if (mine is List)
          for (final m in mine) m.toString(),
      },
      canClose: json['canClose'] == true,
    );
  }

  /// The poll of a chat message, or null when it has none.
  static ChatPoll? ofMessage(dynamic message) {
    if (message is! Map || message['messageType'] != 'poll') return null;
    return fromJson(message['poll']);
  }

  /// What the rider's vote becomes when they tap [optionId]: tapping their
  /// own answer takes it back; in a poll with one answer, another answer
  /// replaces it.
  Set<String> afterTap(String optionId) {
    if (myOptionIds.contains(optionId)) {
      return {...myOptionIds}..remove(optionId);
    }
    return multiple ? {...myOptionIds, optionId} : {optionId};
  }

  /// This poll with the rider's vote changed to [picked], counted at once so
  /// the tap shows before the server answers. The faces are left as they
  /// are; the server's answer brings the right ones.
  ChatPoll withMyVote(Set<String> picked) {
    final hadAnswered = myOptionIds.isNotEmpty;
    final hasAnswered = picked.isNotEmpty;
    return ChatPoll(
      id: id,
      messageId: messageId,
      question: question,
      multiple: multiple,
      closed: closed,
      members: members,
      canClose: canClose,
      myOptionIds: picked,
      answered: (answered + (hasAnswered ? 1 : 0) - (hadAnswered ? 1 : 0))
          .clamp(0, 1 << 30),
      options: [
        for (final o in options)
          PollOption(
            id: o.id,
            text: o.text,
            voters: o.voters,
            count: (o.count +
                    (picked.contains(o.id) ? 1 : 0) -
                    (myOptionIds.contains(o.id) ? 1 : 0))
                .clamp(0, 1 << 30),
          ),
      ],
    );
  }

  /// How much of its bar an answer fills, 0 to 1: its share of the members
  /// who answered.
  double shareOf(PollOption option) =>
      answered <= 0 ? 0 : (option.count / answered).clamp(0.0, 1.0);

  /// "7 of 12 answered", or "Closed · 7 of 12 answered".
  String get tally {
    final line = members > 0
        ? '$answered of $members answered'
        : answered == 1
            ? '1 answered'
            : '$answered answered';
    return closed ? 'Closed · $line' : line;
  }
}

/// What the "Ask a poll" sheet holds to: the server checks the same.
abstract final class PollRules {
  static const int questionMax = 200;
  static const int answerMax = 60;
  static const int answersMin = 2;
  static const int answersMax = 6;

  static String _oneLine(String raw) => raw.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Why [raw] cannot be the question, or null.
  static String? questionError(String raw) {
    final q = _oneLine(raw);
    if (q.isEmpty) return 'Type a question';
    if (q.length > questionMax) return 'Keep the question under $questionMax characters';
    return null;
  }

  /// The answers as they are sent: tidied, without the empty ones.
  static List<String> answersOf(List<String> raw) =>
      [for (final a in raw.map(_oneLine)) if (a.isNotEmpty) a];

  /// Why these answers cannot be sent, or null.
  static String? answersError(List<String> raw) {
    final answers = answersOf(raw);
    if (answers.length < answersMin) return 'Add at least two answers';
    if (answers.length > answersMax) return 'A poll takes up to $answersMax answers';
    if (answers.any((a) => a.length > answerMax)) {
      return 'Keep each answer under $answerMax characters';
    }
    if (answers.map((a) => a.toLowerCase()).toSet().length != answers.length) {
      return 'Two answers are the same';
    }
    return null;
  }
}
