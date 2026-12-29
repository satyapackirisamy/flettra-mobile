import 'package:dio/dio.dart';

import 'api_service.dart';

/// Clubs: settings, admins, ownership and the posts on a club's page.
///
/// The server calls a club a group; older code calls it a circle. Joining,
/// leaving and the member list are on [ApiService] itself.
extension ClubsApi on ApiService {
  /// `PATCH /groups/:id`. Any of name, description, photoUrl, isPrivate,
  /// approveRequests and whoCanPost. The owner and admins only. Answers the
  /// club as it now stands.
  Future<Response> updateClub(String id, Map<String, dynamic> changes) =>
      client.patch('/groups/$id', data: changes);

  /// `DELETE /groups/:id`. Deletes the club for everyone. The owner only.
  Future<Response> deleteClub(String id) => client.delete('/groups/$id');

  /// `PUT /groups/:id/admins/:memberId`. The owner only.
  Future<Response> makeClubAdmin(String id, String memberId) =>
      client.put('/groups/$id/admins/$memberId');

  /// `DELETE /groups/:id/admins/:memberId`. The owner only.
  Future<Response> removeClubAdmin(String id, String memberId) =>
      client.delete('/groups/$id/admins/$memberId');

  /// `POST /groups/:id/handover`. Gives the club to another member; the old
  /// owner stays on as an admin. The owner only.
  Future<Response> handOverClub(String id, String userId) =>
      client.post('/groups/$id/handover', data: {'userId': userId});

  /// `GET /timeline/group/:id`. The club's posts, pinned ones first.
  Future<Response> clubPosts(String id, {int page = 1, int limit = 10}) =>
      client.get('/timeline/group/$id',
          queryParameters: {'page': page, 'limit': limit});

  /// `POST /timeline/:postId/pin`. The club's admins only.
  Future<Response> pinClubPost(String postId, bool pinned) =>
      client.post('/timeline/$postId/pin', data: {'pinned': pinned});

  /// `GET /rides?groupId=`. The rides planned for the club that this rider
  /// may see.
  Future<Response> clubRides(String id) =>
      client.get('/rides', queryParameters: {'groupId': id});
}
