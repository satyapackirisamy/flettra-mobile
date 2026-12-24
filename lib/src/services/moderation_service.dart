import 'package:dio/dio.dart';
import '../utils/blocked_riders.dart';
import 'api_service.dart';

/// Where the Blocked riders screen reads its list and sends its changes. The
/// default talks to the server; a test passes its own so no network is needed.
class BlockedRidersSource {
  const BlockedRidersSource({
    required this.load,
    required this.unblock,
    required this.block,
  });

  factory BlockedRidersSource.api() => const BlockedRidersSource(
        load: ModerationService.blockedRiders,
        unblock: ModerationService.unblockUser,
        block: ModerationService.blockUser,
      );

  /// Newest first.
  final Future<List<BlockedRider>> Function() load;
  final Future<void> Function(String userId) unblock;

  /// Blocks again, for Undo.
  final Future<void> Function(String userId) block;
}

class ModerationService {
  static final _api = ApiService();

  // ── Block ──────────────────────────────────────────────────────────────────

  /// `GET /moderation/blocks`: everyone this person has blocked, newest
  /// first.
  static Future<List<BlockedRider>> blockedRiders() async {
    final res = await _api.client.get('/moderation/blocks');
    return BlockedRider.listFrom(res.data);
  }

  static Future<void> blockUser(String userId) async {
    await _api.client.post('/moderation/block/$userId');
  }

  static Future<void> unblockUser(String userId) async {
    await _api.client.delete('/moderation/block/$userId');
  }

  static Future<bool> isBlocked(String userId) async {
    try {
      final res = await _api.client.get('/moderation/block/$userId');
      final data = res.data is Map ? res.data['data'] : res.data;
      return data == true;
    } catch (_) {
      return false;
    }
  }

  // ── Mute ───────────────────────────────────────────────────────────────────

  static Future<void> muteUser(String userId) async {
    await _api.client.post('/moderation/mute/$userId');
  }

  static Future<void> unmuteUser(String userId) async {
    await _api.client.delete('/moderation/mute/$userId');
  }

  static Future<bool> isMuted(String userId) async {
    try {
      final res = await _api.client.get('/moderation/mute/$userId');
      final data = res.data is Map ? res.data['data'] : res.data;
      return data == true;
    } catch (_) {
      return false;
    }
  }

  // ── Report ─────────────────────────────────────────────────────────────────

  static Future<void> reportPost(
    String postId, {
    required String reason,
    String? details,
  }) async {
    await _api.client.post(
      '/moderation/report/post/$postId',
      data: {'reason': reason, if (details != null) 'details': details},
    );
  }
}
