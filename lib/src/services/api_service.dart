import 'dart:async';

import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../config.dart';
import 'offline_outbox.dart';
import 'offline_rides.dart';
import 'session.dart';
import 'usage_data.dart';
import '../utils/api_errors.dart';
import '../utils/jwt_expiry.dart';
import '../widgets/network_image_widget.dart' as img_helper;

/// What came of asking the server for a fresh access token.
enum _Renewal {
  /// New tokens are stored; the request can be sent again.
  renewed,

  /// The server said no. The session is over and has been cleared.
  refused,

  /// No answer either way — offline, a timeout, a server error. The session may
  /// still be good, so it is left alone.
  failed,
}

class ApiService {
  late Dio _dio;
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  // URL comes from lib/src/config.dart (gitignored).
  // New devs: cp lib/src/config.example.dart lib/src/config.dart
  static const String baseUrl = apiUrl;

  /// Lets a test answer requests without a network.
  @visibleForTesting
  static HttpClientAdapter? debugAdapter;

  static const String _retriedKey = 'flettra.retried';
  static const String _wakeRetriedKey = 'flettra.wakeRetried';

  /// On an answer that came from the phone's saved copy, not the server:
  /// when the server last gave it (a [DateTime]).
  static const String savedAtKey = 'flettra.savedAt';

  /// How long a read waits for the server when the phone holds a saved copy
  /// of the answer. Out on the road a weak signal would otherwise keep the
  /// rider looking at a spinner for a minute before the saved ride shows.
  @visibleForTesting
  static Duration savedCopyPatience = const Duration(seconds: 8);

  /// How long to wait before the one automatic retry of a request the server
  /// did not answer. Long enough for a host that is starting up to get a
  /// little further; short enough that someone who is simply offline is told
  /// so quickly.
  @visibleForTesting
  static Duration wakeRetryPause = const Duration(seconds: 2);

  static DateTime? _lastWarmUp;

  /// Pokes the server so it is awake by the time the first real request goes.
  ///
  /// The API host stops after a quiet spell and takes half a minute or more to
  /// start again. Whoever opened the app first after that used to spend the
  /// whole wait staring at the sign-in button, and sometimes got "Cannot reach
  /// server". Calling this as the app opens moves the wait to the seconds the
  /// person spends looking at the first screen and typing.
  ///
  /// Never throws and never needs awaiting: it is a courtesy, not a step.
  static Future<void> warmUp({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final last = _lastWarmUp;
    // The host stays up for several minutes after any request.
    if (last != null && at.difference(last) < const Duration(minutes: 5)) return;
    _lastWarmUp = at;
    try {
      final dio = Dio(_baseOptions);
      final adapter = debugAdapter;
      if (adapter != null) dio.httpClientAdapter = adapter;
      await dio.get('/health');
    } catch (_) {
      // Asleep, offline, or mid-deploy: the real request will find out.
    }
  }

  @visibleForTesting
  static void debugResetWarmUp() => _lastWarmUp = null;

  /// Asks the server whether it is there, while a saved ride is on screen
  /// or something waits on the phone to be sent. When it answers, the saved
  /// copy steps aside and what waited goes out. Never throws.
  static Future<void> askIfReachable() async {
    try {
      final dio = Dio(_baseOptions.copyWith(
        connectTimeout: savedCopyPatience,
        receiveTimeout: savedCopyPatience,
      ));
      final adapter = debugAdapter;
      if (adapter != null) dio.httpClientAdapter = adapter;
      await dio.get('/health');
    } catch (_) {
      return;
    }
    OfflineRides.instance.reached();
    OfflineOutbox.instance.serverReached();
  }

  /// The renewal in flight, shared by every ApiService. Each screen builds its
  /// own instance, and they all load at once behind the tab bar.
  static Future<_Renewal>? _renewing;

  static BaseOptions get _baseOptions => BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 60),
        receiveTimeout: const Duration(seconds: 60),
        headers: {'Content-Type': 'application/json'},
      );

  ApiService() {
    OfflineRides.probe ??= askIfReachable;
    _dio = Dio(_baseOptions);
    final adapter = debugAdapter;
    if (adapter != null) _dio.httpClientAdapter = adapter;

    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        final token = await _storage.read(key: Session.accessKey);
        if (token != null) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        // A saved copy is waiting: give the server a short while, not a minute.
        if (options.method.toUpperCase() == 'GET' &&
            await OfflineRides.instance.saved(options.path) != null) {
          options.connectTimeout = savedCopyPatience;
          options.receiveTimeout = savedCopyPatience;
        }
        return handler.next(options);
      },
      onResponse: (response, handler) {
        response.data = _unwrap(response.data);
        // Offline rides: keep what the server said about a saved ride, and
        // send what waited for a connection.
        if (response.requestOptions.method.toUpperCase() == 'GET') {
          unawaited(OfflineRides.instance
              .noteAnswer(response.requestOptions.path, response.data));
        }
        OfflineRides.instance.reached();
        OfflineOutbox.instance.serverReached();
        // Usage data: counts the action this call stands for, if it is one.
        final asked = response.requestOptions;
        UsageData.instance.requestDone(asked.method, asked.path, asked.data);
        return handler.next(response);
      },
      onError: (DioException e, handler) async {
        final opts = e.requestOptions;

        // No answer, and the phone holds a saved copy of it (a ride kept for
        // offline): show that. No second try first; the next read is one.
        if (isServerUnreachable(e) && opts.method.toUpperCase() == 'GET') {
          final saved = await OfflineRides.instance.saved(opts.path);
          if (saved != null) {
            OfflineRides.instance.servedSaved(e);
            return handler.resolve(Response(
              requestOptions: opts,
              data: saved.data,
              statusCode: 200,
              extra: {savedAtKey: saved.at},
            ));
          }
        }

        // The server did not answer. Most often it was asleep and is now
        // starting, so one more try a moment later usually goes through.
        // Once only, and only for requests that are safe to send twice.
        if (isServerUnreachable(e) &&
            isSafeToRepeat(e) &&
            opts.extra[_wakeRetriedKey] != true) {
          opts.extra[_wakeRetriedKey] = true;
          await Future<void>.delayed(wakeRetryPause);
          try {
            return handler.resolve(await _dio.fetch(opts));
          } on DioException catch (retryError) {
            return handler.next(retryError);
          }
        }

        final rejected = e.response?.statusCode == 401;
        final isAuthCall = opts.path.contains('/auth/');
        final alreadyRetried = opts.extra[_retriedKey] == true;
        if (!rejected || isAuthCall || alreadyRetried) return handler.next(e);

        // If the stored token is no longer the one this request carried, another
        // request renewed the session while this one was in the air. Renewing
        // again would spend a refresh token that has already been rotated.
        final sent = opts.headers['Authorization'];
        final current = await _storage.read(key: Session.accessKey);
        final renewedElsewhere = current != null && sent != 'Bearer $current';

        if (!renewedElsewhere && await _renewSession() != _Renewal.renewed) {
          return handler.next(e);
        }

        try {
          opts.extra[_retriedKey] = true;
          return handler.resolve(await _dio.fetch(opts));
        } on DioException catch (retryError) {
          return handler.next(retryError);
        }
      },
    ));
  }

  /// Unwraps the `{ success, data, timestamp }` envelope the backend sends.
  static dynamic _unwrap(dynamic body) {
    if (body is Map && body['success'] != null && body.containsKey('data')) {
      return body['data'];
    }
    return body;
  }

  /// The access token to open a socket with, renewed first when it has run out
  /// or is about to. An HTTP call that is refused renews and goes again; a
  /// socket gets no second chance, the server simply hangs up on it.
  static Future<String?> freshAccessToken() async {
    const storage = FlutterSecureStorage();
    final token = await storage.read(key: Session.accessKey);
    if (token == null || token.isEmpty) return null;
    if (!jwtExpiresWithin(token, const Duration(seconds: 60))) return token;
    await _renewSession();
    return storage.read(key: Session.accessKey);
  }

  /// One renewal at a time. The server rotates the refresh token on every use,
  /// so when several requests were rejected together and each renewed on its
  /// own, the first one won and the rest presented a token that had just been
  /// revoked — and failed even though the session was fine.
  static Future<_Renewal> _renewSession() {
    return _renewing ??= _renew().whenComplete(() => _renewing = null);
  }

  static Future<_Renewal> _renew() async {
    const storage = FlutterSecureStorage();
    try {
      final refreshToken = await storage.read(key: Session.refreshKey);
      if (refreshToken == null || refreshToken.isEmpty) {
        // An access token with nothing to renew it is a session that cannot
        // continue. No tokens at all is simply "not signed in".
        if (await storage.read(key: Session.accessKey) == null) {
          return _Renewal.failed;
        }
        await Session.end();
        return _Renewal.refused;
      }

      // A bare client: no auth header, and none of the handling above.
      final dio = Dio(_baseOptions);
      final adapter = debugAdapter;
      if (adapter != null) dio.httpClientAdapter = adapter;

      final res = await dio.post('/auth/refresh', data: {'refreshToken': refreshToken});
      final payload = _unwrap(res.data);
      final access = payload is Map ? payload['access_token'] : null;
      if (access is! String || access.isEmpty) return _Renewal.failed;

      await storage.write(key: Session.accessKey, value: access);
      UsageData.instance.tokenSaved(access);
      final rotated = payload['refresh_token'];
      if (rotated is String && rotated.isNotEmpty) {
        await storage.write(key: Session.refreshKey, value: rotated);
      }
      return _Renewal.renewed;
    } on DioException catch (e) {
      // Only a clear "no" from the server ends the session. Anything else is a
      // connection problem, and signing someone out for that would be wrong.
      final status = e.response?.statusCode;
      if (status == 400 || status == 401 || status == 403) {
        await Session.end();
        return _Renewal.refused;
      }
      return _Renewal.failed;
    } catch (_) {
      return _Renewal.failed;
    }
  }

  Dio get client => _dio;

  // Profile
  Future<Response> getProfile() => _dio.get('/users/profile');
  Future<Response> getUserById(String id) => _dio.get('/users/$id');
  Future<Response> updateProfile(Map<String, dynamic> data) => _dio.patch('/users/profile', data: data);
  
  // Buddies
  Future<Response> getBuddies() => _dio.get('/users/buddies');
  Future<Response> getBuddyRequests() => _dio.get('/users/buddies/requests');
  Future<Response> sendBuddyRequest(String id) => _dio.post('/users/buddies/requests/$id');

  /// The ids of the riders this person has asked to be buddies with and who
  /// have not answered yet. A server that predates the list counts as none.
  Future<List<String>> getSentBuddyRequests() async {
    try {
      final res = await _dio.get('/users/buddies/requests/sent');
      final raw = res.data;
      final list = raw is List
          ? raw
          : (raw is Map && raw['data'] is List ? raw['data'] as List : const []);
      return [
        for (final item in list)
          if (item is Map && item['receiverId'] != null) item['receiverId'].toString(),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<Response> acceptBuddyRequest(String requestId) => _dio.post('/users/buddies/requests/$requestId/accept');
  Future<Response> rejectBuddyRequest(String requestId) => _dio.post('/users/buddies/requests/$requestId/reject');
  Future<Response> searchUsers(String query) => _dio.get('/users/search', queryParameters: {'location': query});

  // Rides
  /// [shareToken] is the ride's share link, when the page came from one: it
  /// opens a "My circle" ride for someone outside the circle.
  Future<Response> getRideDetails(String id, {String? shareToken}) => _dio.get(
        '/rides/$id',
        queryParameters: shareToken == null ? null : {'share': shareToken},
      );
  /// Asks to join a ride. [details] is what a car trip also wants to know:
  /// how many people, and whether they need seats or bring a car.
  Future<Response> requestJoinRide(String id, {Map<String, dynamic>? details}) =>
      _dio.post('/rides/$id/request', data: details);
  /// Takes back my own join request while the host has not answered.
  Future<Response> withdrawJoinRequest(String id) => _dio.delete('/rides/$id/request');
  /// I leave a ride I am on. Not for the host; allowed until the ride is
  /// completed or cancelled, on the road included.
  Future<Response> leaveRide(String id) => _dio.post('/rides/$id/leave');
  /// The host takes a rider off the ride. The rider is told, and cannot ask
  /// to join that ride again.
  Future<Response> removeRider(String id, String riderId) => _dio.delete('/rides/$id/riders/$riderId');
  Future<Response> getRideRequests(String id) => _dio.get('/rides/$id/requests');
  Future<Response> getMyRequestForRide(String rideId) => _dio.get('/rides/my-request/$rideId');
  Future<Response> handleRideRequest(String requestId, String status) => _dio.post('/rides/requests/$requestId/respond', data: {'status': status});
  Future<Response> getMyRides() => _dio.get('/rides/my-rides');
  
  // Ride Lifecycle
  Future<Response> startRide(String id) => _dio.post('/rides/$id/start');
  Future<Response> completeRide(String id) => _dio.post('/rides/$id/complete');
  Future<Response> cancelRide(String id) => _dio.post('/rides/$id/cancel');
  Future<Response> pauseRide(String id) => _dio.post('/rides/$id/pause');
  Future<Response> resumeRide(String id) => _dio.post('/rides/$id/resume');
  Future<Response> resetRide(String id) => _dio.post('/rides/$id/reset');
  Future<Response> deleteRide(String id) => _dio.delete('/rides/$id');

  // Groups
  Future<Response> getGroups() => _dio.get('/groups');
  Future<Response> getMyGroups() => _dio.get('/groups/my-groups');
  Future<Response> getGroupDetails(String id) => _dio.get('/groups/$id');
  Future<Response> createGroup(Map<String, dynamic> data) => _dio.post('/groups', data: data);
  Future<Response> joinGroup(String id) => _dio.post('/groups/$id/join');
  Future<Response> addGroupMembers(String id, List<String> userIds) =>
      _dio.post('/groups/$id/members', data: {'userIds': userIds});
  Future<Response> leaveGroup(String id, String userId) => _dio.delete('/groups/$id/members/$userId');
  /// `POST /groups/:id/chat/read`. Marks the circle's chat read up to now.
  Future<Response> markGroupChatRead(String id) => _dio.post('/groups/$id/chat/read');
  Future<Response> respondToGroupRequest(String groupId, String requestId, String status) => _dio.put('/groups/requests/$requestId', data: {'status': status});

  // Chat
  Future<Response> getRideMessages(String rideId) => _dio.get('/chat/ride/$rideId');
  Future<Response> getBuddyMessages(String buddyId) => _dio.get('/chat/buddy/$buddyId');
  Future<Response> getConversations() => _dio.get('/chat/conversations');
  Future<Response> getBuddyPresence(String buddyId) => _dio.get('/chat/buddy/$buddyId/presence');
  Future<Response> getGroupMessages(String groupId) => _dio.get('/chat/group/$groupId');

  // Expenses
  Future<Response> getExpenses(String rideId) => _dio.get('/expenses/ride/$rideId');
  Future<Response> getBalances(String rideId) => _dio.get('/expenses/ride/$rideId/balance');
  Future<Response> createExpense(Map<String, dynamic> data) => _dio.post('/expenses', data: data);
  Future<Response> updateExpense(String id, Map<String, dynamic> data) => _dio.patch('/expenses/$id', data: data);
  Future<Response> deleteExpense(String id) => _dio.delete('/expenses/$id');
  /// Reads a spoken sentence into an expense to confirm. Saves nothing.
  Future<Response> understandExpense(String rideId, String text) =>
      _dio.post('/expenses/ride/$rideId/understand', data: {'text': text});

  // Timeline
  Future<Response> getGlobalTimeline({int page = 1, int limit = 10}) =>
      _dio.get('/timeline/global', queryParameters: {'page': page, 'limit': limit});
  Future<Response> getFriendsTimeline({int page = 1, int limit = 10}) =>
      _dio.get('/timeline/friends', queryParameters: {'page': page, 'limit': limit});
  Future<Response> getUserPosts(String userId, {int page = 1, int limit = 10}) =>
      _dio.get('/timeline/user/$userId', queryParameters: {'page': page, 'limit': limit});
  Future<Response> getPost(String id) => _dio.get('/timeline/$id');
  Future<Response> getPostComments(String postId) => _dio.get('/timeline/$postId/comments');
  Future<Response> addPostComment(String postId, String content) =>
      _dio.post('/timeline/$postId/comments', data: {'content': content});
  /// A comment with the people it mentions, each `{id, name}`. Sent without
  /// the field when there are none, as an older server expects.
  Future<Response> addPostCommentWithMentions(
          String postId, String content, List<Map<String, String>> mentions) =>
      _dio.post('/timeline/$postId/comments', data: {
        'content': content,
        if (mentions.isNotEmpty) 'mentions': mentions,
      });
  Future<Response> deletePostComment(String postId, String commentId) =>
      _dio.delete('/timeline/$postId/comments/$commentId');
  Future<Response> createPost(Map<String, dynamic> data) => _dio.post('/timeline', data: data);
  Future<Response> updatePost(String id, Map<String, dynamic> data) => _dio.patch('/timeline/$id', data: data);
  Future<Response> deletePost(String id) => _dio.delete('/timeline/$id');
  Future<Response> likePost(String id) => _dio.post('/timeline/$id/like');

  // Admin
  Future<Response> getAdminStats() => _dio.get('/admin/dashboard/stats');
  Future<Response> getAdminUsers({int page = 1, int limit = 20, String? search}) => _dio.get('/admin/users', queryParameters: {'page': page, 'limit': limit, if (search != null) 'search': search});
  Future<Response> deleteUser(String id) => _dio.delete('/admin/users/$id');
  Future<Response> getAdminVendors({int page = 1, int limit = 20, String? type}) => _dio.get('/admin/vendors', queryParameters: {'page': page, 'limit': limit, if (type != null) 'type': type});
  Future<Response> deleteVendor(String id) => _dio.delete('/admin/vendors/$id');
  Future<Response> getAdminRides({int page = 1, int limit = 20}) => _dio.get('/admin/rides', queryParameters: {'page': page, 'limit': limit});
  Future<Response> deleteAdminRide(String id) => _dio.delete('/admin/rides/$id');
  Future<Response> subscribeToPlan(String userId, String planName, DateTime expiry) => _dio.put('/admin/users/$userId/subscription', data: {'plan': planName, 'expiryDate': expiry.toIso8601String()});

  // Destinations
  Future<Response> getDestinations() => _dio.get('/destinations');
  Future<Response> getDestinationDetails(String id) => _dio.get('/destinations/$id');
  Future<Response> createDestination(Map<String, dynamic> data) => _dio.post('/destinations', data: data);
  Future<Response> updateDestination(String id, Map<String, dynamic> data) => _dio.put('/destinations/$id', data: data);
  Future<Response> deleteDestination(String id) => _dio.delete('/destinations/$id');

  // Analytics
  Future<Response> getMyAnalytics() => _dio.get('/analytics/me');
  Future<Response> getLeaderboard() => _dio.get('/analytics/leaderboard');

  // Ratings
  Future<Response> createRating(Map<String, dynamic> data) => _dio.post('/ratings', data: data);
  Future<Response> getRideRatings(String rideId) => _dio.get('/ratings/ride/$rideId');
  Future<Response> getUserRating(String userId) => _dio.get('/ratings/user/$userId');

  // Payments & Subscriptions
  Future<Response> getSubscriptionPlans() => _dio.get('/payments/plans');
  Future<Response> getMySubscription() => _dio.get('/payments/subscription');
  Future<Response> createPaymentOrder(String planId) => _dio.post('/payments/create-order', data: {'planId': planId});
  Future<Response> verifyPayment(Map<String, dynamic> data) => _dio.post('/payments/verify', data: data);

  // Shared Rides
  Future<Response> getSharedRide(String token) => _dio.get('/rides/share/$token');

  // Route options between two towns, for the host to choose from.
  Future<Response> getRouteOptions({
    required String origin,
    required String destination,
    List<String> stops = const [],
    String? transportMode,
  }) =>
      _dio.post('/places/routes', data: {
        'origin': origin,
        'destination': destination,
        if (stops.isNotEmpty) 'stops': stops,
        if (transportMode != null) 'transportMode': transportMode,
      });

  // FCM Token
  Future<Response> registerFcmToken(String token, String platform) => _dio.post('/notifications/register-token', data: {'token': token, 'platform': platform});
  Future<Response> removeFcmToken(String token) => _dio.delete('/notifications/token/${Uri.encodeComponent(token)}');

  // Onboarding
  Future<Response> completeOnboarding() => _dio.patch('/users/onboarding/complete');

  // Ride with GPS
  Future<Response> startRideWithGps(String id, {double? lat, double? lng}) => _dio.post('/rides/$id/start', data: {if (lat != null) 'lat': lat, if (lng != null) 'lng': lng});
  Future<Response> completeRideWithGps(String id, {double? lat, double? lng}) => _dio.post('/rides/$id/complete', data: {if (lat != null) 'lat': lat, if (lng != null) 'lng': lng});

  static const String _placeholderImage = 'https://images.unsplash.com/photo-1476514525535-07fb3b4ae5f1?q=80&w=800';

  // Helper for all network images — always returns an absolute URL
  static String getFullImageUrl(String? path) {
    if (path == null || path.isEmpty) return _placeholderImage;
    if (path.startsWith('http')) return path;
    final cleanPath = path.startsWith('/') ? path : '/$path';
    return "$baseUrl$cleanPath";
  }

  // Returns an ImageProvider that uses <img> element on web to bypass CanvasKit CORS issues.
  static ImageProvider networkImageProvider(String url) => img_helper.networkImageProvider(url);

  // Avatars are drawn locally — see lib/src/widgets/avatar.dart.
  //
  // The helper that used to live here returned a ui-avatars.com URL for anyone
  // without a profile picture, built as:
  //
  //     'https://ui-avatars.com/api/?…&name=\$encoded'
  //
  // In a single-quoted Dart string `\$` escapes the dollar, so the literal text
  // `\$encoded` was sent as the name for every user — ui-avatars took the first
  // two letters of "encoded" and returned a tile reading **EN**. That is the
  // green "EN" avatar that appeared beside every person in the app.
  //
  // It also sent real names to a third party on every render and cost a network
  // round trip per avatar. Avatar draws initials on a tinted circle instead:
  // instant, offline, and nothing leaves the device.

  // Returns the RELATIVE path (e.g. /uploads/files/xxx.jpg) — callers must
  // use getFullImageUrl() for display.  Storing the relative path in the DB
  // keeps records portable across environments (local / production).
  Future<String> uploadImage(dynamic xFile) async {
    String fileName = xFile.name;
    final bytes = await xFile.readAsBytes();
    FormData formData = FormData.fromMap({
      "file": MultipartFile.fromBytes(bytes, filename: fileName),
    });
    final response = await _dio.post('/uploads/image', data: formData);
    return response.data['url'] as String; // e.g. /uploads/files/xxxx.jpg
  }
}
