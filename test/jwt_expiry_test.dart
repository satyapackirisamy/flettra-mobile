import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flettra_mobile/src/services/live_socket.dart';
import 'package:flettra_mobile/src/utils/jwt_expiry.dart';
import 'package:flettra_mobile/src/utils/user_display.dart';

/// A token shaped like the server's, expiring at [expiry]. Not signed: the app
/// only reads the middle part.
String tokenExpiring(DateTime expiry) {
  String part(Map<String, dynamic> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  final exp = expiry.toUtc().millisecondsSinceEpoch ~/ 1000;
  return '${part({'alg': 'HS256'})}.${part({'sub': 'rider', 'exp': exp})}.sig';
}

void main() {
  final now = DateTime.utc(2026, 12, 7, 12);

  test('a token with time left is not about to expire', () {
    final token = tokenExpiring(now.add(const Duration(minutes: 10)));
    expect(jwtExpiresWithin(token, const Duration(minutes: 1), now: now), isFalse);
  });

  test('a token inside the margin, or past it, counts as expired', () {
    final soon = tokenExpiring(now.add(const Duration(seconds: 30)));
    final gone = tokenExpiring(now.subtract(const Duration(minutes: 5)));
    expect(jwtExpiresWithin(soon, const Duration(minutes: 1), now: now), isTrue);
    expect(jwtExpiresWithin(gone, const Duration(minutes: 1), now: now), isTrue);
  });

  test('a token that cannot be read is treated as expired', () {
    expect(jwtExpiry('not-a-token'), isNull);
    expect(jwtExpiresWithin('a.b.c', Duration.zero, now: now), isTrue);
  });

  test('reconnect waits grow, then hold', () {
    expect(liveSocketBackoff(0), const Duration(seconds: 1));
    expect(liveSocketBackoff(2), const Duration(seconds: 4));
    expect(liveSocketBackoff(40), const Duration(seconds: 15));
  });

  test('one name stays one name', () {
    expect(splitFullName('Sathya'), (first: 'Sathya', last: ''));
    expect(splitFullName('  Sathya   Packirisamy '), (first: 'Sathya', last: 'Packirisamy'));
    expect(splitFullName('Ana Maria de Souza'), (first: 'Ana', last: 'Maria de Souza'));
    expect(splitFullName('   '), (first: '', last: ''));
  });
}
