import 'package:dio/dio.dart';

import 'api_service.dart';

/// Chat groups: see `utils/chat_group.dart` for what one is.
///
/// Adding buddies, leaving and the member list use the calls a club uses
/// (`addGroupMembers`, `leaveGroup`, `getGroupDetails` on [ApiService]); the
/// server answers them by a group's own rules.
extension ChatGroupsApi on ApiService {
  /// `POST /groups` with `kind: 'group'`. Starts a group with the rider and
  /// the buddies they picked, who are in at once. Answers the group.
  Future<Response> createChatGroup(String name, List<String> memberIds) =>
      client.post('/groups',
          data: {'name': name, 'kind': 'group', 'memberIds': memberIds});

  /// `PATCH /groups/:id`. The rider who made the group renames it.
  Future<Response> renameChatGroup(String id, String name) =>
      client.patch('/groups/$id', data: {'name': name});
}
