import '../utils/chat_poll.dart';
import 'api_service.dart';

/// The chat poll calls.
extension PollsApi on ApiService {
  /// `POST /chat/polls`. Asks a poll in a ride's or a circle's chat; the
  /// answer is the chat message that holds it.
  Future<Map<String, dynamic>> askPoll({
    String? rideId,
    String? groupId,
    required String question,
    required List<String> answers,
    bool multiple = false,
  }) async {
    final res = await client.post('/chat/polls', data: {
      if (rideId != null) 'rideId': rideId,
      if (groupId != null) 'groupId': groupId,
      'question': question,
      'options': answers,
      'multiple': multiple,
    });
    final data = res.data;
    if (data is! Map || ChatPoll.ofMessage(data) == null) {
      throw const FormatException('No poll in the answer');
    }
    return Map<String, dynamic>.from(data);
  }

  /// `POST /chat/polls/:id/vote`. [optionIds] becomes the rider's whole
  /// vote; none takes it back.
  Future<ChatPoll> votePoll(String pollId, Set<String> optionIds) async {
    final res = await client.post('/chat/polls/$pollId/vote',
        data: {'optionIds': optionIds.toList()});
    return _poll(res.data);
  }

  /// `POST /chat/polls/:id/close`.
  Future<ChatPoll> closePoll(String pollId) async =>
      _poll((await client.post('/chat/polls/$pollId/close')).data);

  /// `GET /chat/polls/:id/voters`. The poll with every voter of every answer.
  Future<ChatPoll> pollVoters(String pollId) async =>
      _poll((await client.get('/chat/polls/$pollId/voters')).data);

  ChatPoll _poll(dynamic data) {
    final poll = ChatPoll.fromJson(data);
    if (poll == null) throw const FormatException('No poll in the answer');
    return poll;
  }
}
