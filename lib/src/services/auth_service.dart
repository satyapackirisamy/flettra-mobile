import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'api_service.dart';
import 'live_ride_session.dart';
import 'my_gender.dart';
import 'push_service.dart';
import 'ride_talk.dart';
import 'ride_tracker.dart';
import 'session.dart';
import 'usage_data.dart';

class AuthService {
  final ApiService _apiService = ApiService();
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  Future<void> _saveTokens(Map<String, dynamic> data) async {
    if (data['access_token'] != null) {
      await _storage.write(key: 'jwt_token', value: data['access_token']);
      UsageData.instance.tokenSaved(data['access_token']);
    }
    if (data['refresh_token'] != null) {
      await _storage.write(key: 'refresh_token', value: data['refresh_token']);
    }
  }

  // Returns the user map from the login response — no second getUser() call needed
  Future<Map<String, dynamic>> login(String email, String password) async {
    final response = await _apiService.client.post('/auth/login', data: {
      'email': email,
      'password': password,
    });
    final body = response.data as Map<String, dynamic>;
    await _saveTokens(body);
    UsageData.instance.count(UsageEvent.signedIn);
    return (body['user'] as Map<String, dynamic>?) ?? {};
  }

  Future<void> register(Map<String, dynamic> data) async {
    final response = await _apiService.client.post('/auth/register', data: data);
    await _saveTokens(response.data as Map<String, dynamic>);
    UsageData.instance.count(UsageEvent.signedUp);
  }

  Future<void> sendOtp(String identifier) async {
    await _apiService.client.post('/auth/send-otp', data: {
      'identifier': identifier,
    });
  }

  Future<void> verifyOtp(String identifier, String code, {Map<String, dynamic>? registrationData}) async {
    final response = await _apiService.client.post('/auth/verify-otp', data: {
      'identifier': identifier,
      'code': code,
      if (registrationData != null) 'registrationData': registrationData,
    });
    await _saveTokens(response.data as Map<String, dynamic>);
    UsageData.instance.count(
        registrationData != null ? UsageEvent.signedUp : UsageEvent.signedIn);
  }

  /// Changes the signed-in rider's password.
  ///
  /// The server signs every other phone and browser out and answers with a
  /// fresh session for this one, which is saved here so this phone stays
  /// signed in.
  Future<void> changePassword(String current, String next) async {
    Future<Response<dynamic>> send() =>
        _apiService.client.post('/auth/change-password', data: {
          'currentPassword': current,
          'newPassword': next,
        });

    Response<dynamic> response;
    try {
      response = await send();
    } on DioException catch (e) {
      // Sign-in routes are not renewed on their own. A session that ran out
      // while the rider was typing is renewed here, once, and the change sent
      // again: a wrong password is a 400, so a 401 is only ever the session.
      if (e.response?.statusCode != 401 || !await refreshToken()) rethrow;
      response = await send();
    }
    await _saveTokens(response.data as Map<String, dynamic>);

    // Fingerprint and face sign-in replays a saved password. When it is this
    // account's, it follows the change, or that sign-in would stop working.
    try {
      final savedEmail = await _storage.read(key: 'saved_email');
      final mine = await signedInEmail();
      if (savedEmail != null &&
          mine != null &&
          savedEmail.trim().toLowerCase() == mine.toLowerCase() &&
          await _storage.read(key: 'saved_password') != null) {
        await _storage.write(key: 'saved_password', value: next);
      }
    } catch (_) {}
  }

  /// Asks the server to email a link for choosing a new password. The server
  /// answers the same whether or not the address has an account.
  Future<void> sendPasswordResetLink(String email) async {
    await _apiService.client
        .post('/auth/forgot-password', data: {'email': email.trim()});
  }

  /// The email the signed-in rider's session was made for, read from the
  /// session on this phone. Null when signed out or when it carries none.
  Future<String?> signedInEmail() async {
    return emailInToken(await _storage.read(key: Session.accessKey));
  }

  /// The email a session token carries, or null.
  @visibleForTesting
  static String? emailInToken(String? token) {
    if (token == null) return null;
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final body = jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      final email = body is Map ? body['email'] : null;
      return email is String && email.trim().isNotEmpty ? email.trim() : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> refreshToken() async {
    try {
      final refreshToken = await _storage.read(key: 'refresh_token');
      if (refreshToken == null) return false;

      final response = await _apiService.client.post('/auth/refresh', data: {
        'refreshToken': refreshToken,
      });
      await _saveTokens(response.data as Map<String, dynamic>);
      return true;
    } catch (e) {
      debugPrint('[Auth] Token refresh failed: $e');
      return false;
    }
  }

  Future<void> logout() async {
    // Before anything that waits on the network: the live ride stops sharing
    // this rider's position now, not after the server has answered. The
    // lock-screen tracker goes with it.
    RideTracker.instance.stop();
    // Ride talk too: the microphone, if it was live, is off before anything
    // else happens.
    RideTalk.instance.stop();
    LiveRideSession.instance.stop();
    // The next rider on this phone starts with nothing of this one's.
    forgetMyGender();
    // Then, while the session can still authorise it: stop this phone
    // receiving the account's notifications.
    await PushService.instance.stop();
    try {
      final refreshToken = await _storage.read(key: 'refresh_token');
      if (refreshToken != null) {
        await _apiService.client.post('/auth/logout', data: {'refreshToken': refreshToken});
      }
    } catch (_) {}
    await Session.clear();
  }

  Future<bool> isAuthenticated() async {
    final token = await _storage.read(key: 'jwt_token');
    return token != null;
  }

  Future<Map<String, dynamic>> getUser() async {
    final response = await _apiService.client.get('/users/profile');
    return response.data;
  }

  /// Returns the current user's ID from secure storage (no network call).
  /// Saves the user ID at login so it's available offline.
  Future<String?> getCurrentUserId() async {
    return _storage.read(key: 'user_id');
  }

  /// Call after login/register to persist the user ID locally.
  Future<void> saveUserId(String id) async {
    await _storage.write(key: 'user_id', value: id);
  }
}
