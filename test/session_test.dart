import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flettra_mobile/src/app.dart';
import 'package:flettra_mobile/src/screens/main_screen.dart';
import 'package:flettra_mobile/src/screens/onboarding_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/session.dart';

/// Stands in for the backend's auth behaviour: access tokens are either
/// current or not, and a refresh token works exactly once — the server rotates
/// it on every use, which is what made simultaneous renewals fail.
class _FakeServer implements HttpClientAdapter {
  String? validAccess;
  String? validRefresh;
  bool offline = false;
  int refreshCalls = 0;
  int _issued = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    // Let other requests interleave, as they do on a real connection.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    if (offline) {
      throw DioException.connectionError(
          requestOptions: options, reason: 'offline');
    }

    if (options.path == '/auth/refresh') {
      refreshCalls++;
      final sent = (options.data as Map)['refreshToken'];
      if (validRefresh == null || sent != validRefresh) {
        return _json(401, {'success': false, 'message': 'Invalid or revoked refresh token'});
      }
      _issued++;
      validAccess = 'access-$_issued';
      validRefresh = 'refresh-$_issued';
      return _json(200, {
        'success': true,
        'data': {'access_token': validAccess, 'refresh_token': validRefresh},
        'timestamp': 'now',
      });
    }

    final auth = options.headers['Authorization'];
    if (validAccess == null || auth != 'Bearer $validAccess') {
      return _json(401, {'success': false, 'message': 'Unauthorized'});
    }
    return _json(200, {
      'success': true,
      'data': {'id': 'u1', 'onboardingCompleted': true, 'path': options.path},
      'timestamp': 'now',
    });
  }

  ResponseBody _json(int status, Map<String, dynamic> body) =>
      ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const storage = FlutterSecureStorage();
  late _FakeServer server;
  late int expiredBefore;

  setUp(() {
    server = _FakeServer();
    ApiService.debugAdapter = server;
    SharedPreferences.setMockInitialValues({});
    expiredBefore = Session.expired.value;
  });

  tearDown(() {
    ApiService.debugAdapter = null;
    debugDefaultTargetPlatformOverride = null;
  });

  int expiredTicks() => Session.expired.value - expiredBefore;

  group('renewing an expired access token', () {
    test('requests rejected together share one renewal and all succeed',
        () async {
      FlutterSecureStorage.setMockInitialValues({
        Session.accessKey: 'access-old',
        Session.refreshKey: 'refresh-0',
      });
      server
        ..validAccess = 'access-current'
        ..validRefresh = 'refresh-0';

      // Each screen owns its own ApiService, and they all load at once.
      final results = await Future.wait([
        ApiService().getProfile(),
        ApiService().getGroups(),
        ApiService().getBuddies(),
        ApiService().getFriendsTimeline(),
        ApiService().getMyRides(),
      ]);

      expect(results.map((r) => r.statusCode), everyElement(200));
      expect(server.refreshCalls, 1);
      expect(await storage.read(key: Session.accessKey), server.validAccess);
      expect(await storage.read(key: Session.refreshKey), server.validRefresh);
      expect(expiredTicks(), 0);
    });

    test('a refused renewal ends the session and says so once', () async {
      FlutterSecureStorage.setMockInitialValues({
        Session.accessKey: 'stale',
        Session.refreshKey: 'left-over-from-an-older-install',
        Session.userIdKey: 'u1',
      });
      server
        ..validAccess = 'access-current'
        ..validRefresh = 'refresh-0';

      final outcomes = await Future.wait([
        for (final call in [
          ApiService().getProfile,
          ApiService().getGroups,
          ApiService().getBuddies,
        ])
          call().then<Object>((r) => r, onError: (Object e) => e),
      ]);

      expect(outcomes, everyElement(isA<DioException>()));
      expect(await storage.read(key: Session.accessKey), isNull);
      expect(await storage.read(key: Session.refreshKey), isNull);
      expect(await storage.read(key: Session.userIdKey), isNull);
      expect(expiredTicks(), 1);
    });

    test('an access token with no refresh token cannot continue', () async {
      FlutterSecureStorage.setMockInitialValues({Session.accessKey: 'stale'});
      server.validAccess = 'access-current';

      await expectLater(ApiService().getProfile(), throwsA(isA<DioException>()));

      expect(server.refreshCalls, 0);
      expect(await storage.read(key: Session.accessKey), isNull);
      expect(expiredTicks(), 1);
    });

    test('no connection is not a reason to sign anyone out', () async {
      FlutterSecureStorage.setMockInitialValues({
        Session.accessKey: 'access-old',
        Session.refreshKey: 'refresh-0',
      });
      server.offline = true;

      await expectLater(ApiService().getProfile(), throwsA(isA<DioException>()));

      expect(await storage.read(key: Session.accessKey), 'access-old');
      expect(await storage.read(key: Session.refreshKey), 'refresh-0');
      expect(expiredTicks(), 0);
    });

    test('a signed-out request is rejected without touching the session',
        () async {
      FlutterSecureStorage.setMockInitialValues({});
      server.validAccess = 'access-current';

      await expectLater(ApiService().getProfile(), throwsA(isA<DioException>()));

      expect(server.refreshCalls, 0);
      expect(expiredTicks(), 0);
    });
  });

  group('a fresh install', () {
    const stored = {
      Session.accessKey: 'from-the-last-install',
      Session.refreshKey: 'from-the-last-install',
    };

    test('on iOS drops whatever the Keychain kept, once', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      FlutterSecureStorage.setMockInitialValues({...stored});

      await Session.clearIfFreshInstall();
      expect(await storage.read(key: Session.accessKey), isNull);
      expect(await storage.read(key: Session.refreshKey), isNull);

      // Signing in afterwards must survive the next launch.
      await storage.write(key: Session.accessKey, value: 'new-login');
      await Session.clearIfFreshInstall();
      expect(await storage.read(key: Session.accessKey), 'new-login');
    });

    test('elsewhere leaves storage alone', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      FlutterSecureStorage.setMockInitialValues({...stored});

      await Session.clearIfFreshInstall();

      expect(await storage.read(key: Session.accessKey), 'from-the-last-install');
    });
  });

  group('launch', () {
    // The app root starts deep-link listening, which has no platform here.
    const linkChannels = [
      MethodChannel('com.llfbandit.app_links/messages'),
      MethodChannel('com.llfbandit.app_links/events'),
    ];

    setUp(() {
      for (final channel in linkChannels) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async => null);
      }
    });

    tearDown(() {
      for (final channel in linkChannels) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      }
    });

    testWidgets('a stored login the server refuses opens sign-in, not the tabs',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({
        Session.accessKey: 'stale',
        Session.refreshKey: 'left-over-from-an-older-install',
      });
      server
        ..validAccess = 'access-current'
        ..validRefresh = 'refresh-0';

      await tester.pumpWidget(const FlettraApp());
      // Real async (the fake server's delays) has to run outside fake time.
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.byType(MainScreen), findsNothing);
      expect(await tester.runAsync(() => storage.read(key: Session.accessKey)),
          isNull);

      // Onboarding runs an auto-advance timer; take the tree down cleanly.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
