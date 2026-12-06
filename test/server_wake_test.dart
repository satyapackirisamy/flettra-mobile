import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/utils/api_errors.dart';

/// A server that does not answer its first [failures] requests, the way the
/// API host behaves while it is starting up after a quiet spell.
class _SleepyServer implements HttpClientAdapter {
  _SleepyServer({required this.failures, this.failWith});

  int failures;
  final DioException Function(RequestOptions)? failWith;
  final List<String> calls = [];
  int? gatewayStatus;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add('${options.method} ${options.path}');
    if (failures > 0) {
      failures--;
      final status = gatewayStatus;
      if (status != null) return _json(status, {'message': 'starting'});
      throw (failWith ?? _dropped)(options);
    }
    return _json(200, {
      'success': true,
      'data': {'ok': true},
      'timestamp': 'now',
    });
  }

  static DioException _dropped(RequestOptions o) =>
      DioException.connectionError(requestOptions: o, reason: 'no answer');

  ResponseBody _json(int status, Map<String, dynamic> body) =>
      ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.wakeRetryPause = Duration.zero;
    ApiService.debugResetWarmUp();
  });

  tearDown(() {
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
  });

  _SleepyServer serve(_SleepyServer server) {
    ApiService.debugAdapter = server;
    return server;
  }

  group('a request the server did not answer', () {
    test('is tried once more when it is a read, and then succeeds', () async {
      final server = serve(_SleepyServer(failures: 1));

      final response = await ApiService().client.get('/rides');

      expect(response.data, {'ok': true});
      expect(server.calls, ['GET /rides', 'GET /rides']);
    });

    test('is tried once more when the proxy answers for a starting server',
        () async {
      final server = serve(_SleepyServer(failures: 1))..gatewayStatus = 503;

      final response = await ApiService().client.get('/rides');

      expect(response.data, {'ok': true});
      expect(server.calls.length, 2);
    });

    test('is tried once more when it is a sign-in', () async {
      final server = serve(_SleepyServer(failures: 1));

      await ApiService().client.post('/auth/login', data: {'email': 'a@b.c'});

      expect(server.calls, ['POST /auth/login', 'POST /auth/login']);
    });

    test('is not sent twice when it may already have been carried out',
        () async {
      final server = serve(_SleepyServer(failures: 1));

      await expectLater(
        ApiService().client.post('/expenses', data: {'amount': 200}),
        throwsA(isA<DioException>()),
      );

      // One expense, not two.
      expect(server.calls, ['POST /expenses']);
    });

    test('is sent again when the connection was never made', () async {
      final server = serve(_SleepyServer(
        failures: 1,
        failWith: (o) => DioException.connectionTimeout(
            timeout: const Duration(seconds: 60), requestOptions: o),
      ));

      await ApiService().client.post('/expenses', data: {'amount': 200});

      expect(server.calls, ['POST /expenses', 'POST /expenses']);
    });

    test('is retried once only, then reported', () async {
      final server = serve(_SleepyServer(failures: 99));

      await expectLater(
        ApiService().client.get('/rides'),
        throwsA(predicate(isServerUnreachable)),
      );

      expect(server.calls.length, 2);
    });
  });

  group('waking the server as the app opens', () {
    test('asks for /health, and not again within minutes', () async {
      final server = serve(_SleepyServer(failures: 0));
      final opened = DateTime(2026, 12, 6, 10);

      await ApiService.warmUp(now: opened);
      await ApiService.warmUp(now: opened.add(const Duration(minutes: 1)));
      expect(server.calls, ['GET /health']);

      await ApiService.warmUp(now: opened.add(const Duration(minutes: 20)));
      expect(server.calls, ['GET /health', 'GET /health']);
    });

    test('never throws when the server is not there', () async {
      serve(_SleepyServer(failures: 99));

      await expectLater(ApiService.warmUp(), completes);
    });
  });

  group('what counts as unreachable', () {
    DioException answered(int status) {
      final request = RequestOptions(path: '/rides');
      return DioException.badResponse(
        statusCode: status,
        requestOptions: request,
        response: Response(requestOptions: request, statusCode: status),
      );
    }

    test('a refusal is an answer, not an outage', () {
      expect(isServerUnreachable(answered(401)), isFalse);
      expect(isServerUnreachable(answered(404)), isFalse);
      expect(isServerUnreachable(answered(500)), isFalse);
      expect(isServerUnreachable(StateError('other')), isFalse);
    });

    test('gateway errors mean the server behind the proxy is not up', () {
      for (final status in [502, 503, 504]) {
        expect(isServerUnreachable(answered(status)), isTrue, reason: '$status');
      }
    });

    test('the message names no host', () {
      expect(serverUnreachableMessage, isNot(contains('flettra.com')));
      expect(serverUnreachableMessage, isNot(contains('http')));
    });
  });
}
