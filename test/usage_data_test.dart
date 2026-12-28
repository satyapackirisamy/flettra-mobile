import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flettra_mobile/src/screens/usage_data_screen.dart';
import 'package:flettra_mobile/src/services/session.dart';
import 'package:flettra_mobile/src/services/usage_data.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';

/// Stands in for PostHog and writes down everything it is asked to do.
class _Sink implements UsageSink {
  final List<String> log = [];

  @override
  Future<void> start({required bool testBuild}) async => log.add('start');
  @override
  Future<void> resume() async => log.add('resume');
  @override
  Future<void> pause() async => log.add('pause');
  @override
  Future<void> identify(String accountId) async => log.add('identify $accountId');
  @override
  Future<void> forget() async => log.add('forget');
  @override
  Future<void> count(String name, Map<String, Object> details) async =>
      log.add(details.isEmpty ? 'count $name' : 'count $name $details');
  @override
  Future<void> screen(String name) async => log.add('screen $name');
}

String _token(Map<String, Object?> body) {
  String part(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part(body)}.signature';
}

final String _rider = _token({
  'sub': 'rider-1',
  'role': 'user',
  'email': 'someone@example.com',
  'name': 'Some One',
});
final String _otherRider = _token({'sub': 'rider-2', 'role': 'user'});
final String _admin = _token({'sub': 'admin-1', 'role': 'admin'});
final String _testAccount =
    _token({'sub': 'robot-1', 'role': 'user', 'test': true});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Sink sink;
  final usage = UsageData.instance;

  Future<void> begin({
    String? token,
    bool? savedChoice,
    bool counts = true,
  }) async {
    SharedPreferences.setMockInitialValues(
        {if (savedChoice != null) 'usage_data_enabled': savedChoice});
    FlutterSecureStorage.setMockInitialValues(
        {if (token != null) Session.accessKey: token});
    sink = _Sink();
    usage.debugReset(sink: sink, counts: counts);
    await usage.start();
  }

  tearDown(() => usage.debugReset());

  group('who is counted', () {
    test('the account number comes from the token, and nothing else', () {
      final who = UsageAccount.fromToken(_rider)!;
      expect(who.id, 'rider-1');
      expect(who.leftOut, isFalse);
    });

    test('admins and test accounts are left out', () {
      expect(UsageAccount.fromToken(_admin)!.leftOut, isTrue);
      expect(UsageAccount.fromToken(_testAccount)!.leftOut, isTrue);
    });

    test('a token that cannot be read is nobody', () {
      expect(UsageAccount.fromToken(null), isNull);
      expect(UsageAccount.fromToken('not a token'), isNull);
      expect(UsageAccount.fromToken('a.b.c'), isNull);
      expect(UsageAccount.fromToken(_token({'role': 'user'})), isNull);
    });

    test('a signed-in rider is counted by account number only', () async {
      await begin(token: _rider);
      expect(sink.log, ['start', 'resume', 'identify rider-1']);
      expect(sink.log.join(' '), isNot(contains('example.com')));
      expect(sink.log.join(' '), isNot(contains('Some One')));
    });

    test('signed out, the service is never started', () async {
      await begin();
      usage.count(UsageEvent.rideCreated);
      usage.screen(UsageScreen.rides);
      await usage.settled;
      expect(sink.log, isEmpty);
    });

    test('an admin or a test account never starts the service', () async {
      await begin(token: _admin);
      usage.count(UsageEvent.rideStarted);
      await usage.settled;
      expect(sink.log, isEmpty);

      await begin(token: _testAccount);
      usage.count(UsageEvent.rideStarted);
      usage.screen(UsageScreen.liveMap);
      await usage.settled;
      expect(sink.log, isEmpty);
    });

    test('a build that does not count sends nothing', () async {
      await begin(token: _rider, counts: false);
      usage.count(UsageEvent.rideCreated);
      await usage.settled;
      expect(sink.log, isEmpty);
    });

    test('signing in starts it, and the sign-in itself is counted', () async {
      await begin();
      usage.tokenSaved(_rider);
      usage.count(UsageEvent.signedIn);
      await usage.settled;
      expect(sink.log,
          ['start', 'resume', 'identify rider-1', 'count signed_in']);
    });

    test('signing out forgets the rider and stops', () async {
      await begin(token: _rider);
      sink.log.clear();
      usage.signedOut();
      usage.count(UsageEvent.postCreated);
      await usage.settled;
      expect(sink.log, ['forget', 'pause']);
    });

    test('the next rider on the phone is a new person', () async {
      await begin(token: _rider);
      usage.signedOut();
      await usage.settled;
      usage.tokenSaved(_otherRider);
      await usage.settled;
      expect(sink.log, [
        'start', 'resume', 'identify rider-1',
        'forget', 'pause',
        'resume', 'identify rider-2',
      ]);
    });

    test('a renewed token for the same rider changes nothing', () async {
      await begin(token: _rider);
      sink.log.clear();
      usage.tokenSaved(_rider);
      await usage.settled;
      expect(sink.log, isEmpty);
    });

    test('Session.clear ends the counting', () async {
      await begin(token: _rider);
      sink.log.clear();
      await Session.clear();
      await usage.settled;
      expect(sink.log, ['forget', 'pause']);
    });
  });

  group('the Settings switch', () {
    test('is on until the rider turns it off', () async {
      await begin(token: _rider);
      expect(usage.enabled.value, isTrue);
    });

    test('off: the rider is forgotten, nothing more is sent, and it is saved',
        () async {
      await begin(token: _rider);
      sink.log.clear();
      await usage.setEnabled(false);
      usage.count(UsageEvent.rideCreated);
      usage.screen(UsageScreen.rides);
      await usage.settled;
      expect(sink.log, ['forget', 'pause']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('usage_data_enabled'), isFalse);
    });

    test('off at launch: the service is not started at all', () async {
      await begin(token: _rider, savedChoice: false);
      expect(usage.enabled.value, isFalse);
      usage.count(UsageEvent.rideCreated);
      await usage.settled;
      expect(sink.log, isEmpty);
    });

    test('back on: counting picks up again', () async {
      await begin(token: _rider);
      await usage.setEnabled(false);
      sink.log.clear();
      await usage.setEnabled(true);
      usage.count(UsageEvent.signalSent, {UsageDetail.kind: 'fuel_stop'});
      await usage.settled;
      expect(sink.log, [
        'resume',
        'identify rider-1',
        'count signal_sent {kind: fuel_stop}',
      ]);
    });
  });

  group('what a count may carry', () {
    test('a yes or no, a small number, or one code word', () {
      expect(
        UsageData.clean({
          UsageDetail.accepted: true,
          UsageDetail.page: 3,
          UsageDetail.transport: 'car',
          UsageDetail.kind: 'fuel_stop',
        }),
        {'accepted': true, 'page': 3, 'transport': 'car', 'kind': 'fuel_stop'},
      );
    });

    test('never free text, a name, an address, an amount or a position', () {
      for (final value in <Object?>[
        'Chennai to Munnar',
        'someone@example.com',
        'Priya',
        '+91 98765 43210',
        '12.9716,77.5946',
        12.9716,
        1500,
        -1,
        null,
        ['car'],
        {'lat': 12.9},
        'a' * 40,
        '',
      ]) {
        expect(UsageData.clean({UsageDetail.kind: value}), isEmpty,
            reason: 'let through: $value');
      }
    });
  });

  group('actions counted from server calls', () {
    (String, Map<String, Object>)? action(String method, String path,
        [Object? data]) {
      final found = UsageData.actionFor(method, path, data);
      return found == null
          ? null
          : (found.$1.wire, UsageData.clean(found.$2));
    }

    void expectAction((String, Map<String, Object>)? got, String name,
        [Map<String, Object> details = const {}]) {
      expect(got, isNotNull);
      expect(got!.$1, name);
      expect(got.$2, details);
    }

    test('a new ride says bike or car and who can see it, and no more', () {
      expectAction(
        action('POST', '/rides', {
          'name': 'Weekend in the hills',
          'origin': 'Chennai',
          'destination': 'Munnar',
          'transportMode': 'car',
          'visibility': 'public',
          'budget': 4500,
        }),
        'ride_created',
        {'transport': 'car', 'visibility': 'public'},
      );
    });

    test('a signal says which kind, never where', () {
      expectAction(
        action('POST', '/rides/abc-123/signals',
            {'kind': 'fuel_stop', 'lat': 12.97, 'lng': 77.59}),
        'signal_sent',
        {'kind': 'fuel_stop'},
      );
    });

    test('an SOS, a medical card and a post carry nothing at all', () {
      expectAction(
          action('POST', '/rides/abc/sos', {'lat': 12.97, 'lng': 77.59}),
          'sos_sent');
      expectAction(
          action('PUT', '/users/me/medical-card',
              {'bloodGroup': 'O+', 'allergies': 'Penicillin'}),
          'medical_card_saved');
      expectAction(action('POST', '/timeline', {'content': 'Tea country'}),
          'post_created');
    });

    test('the answer to a join request says yes or no', () {
      expectAction(
          action('POST', '/rides/requests/r1/respond', {'status': 'accepted'}),
          'join_answered',
          {'accepted': true});
      expectAction(
          action('POST', '/rides/requests/r1/respond', {'status': 'rejected'}),
          'join_answered',
          {'accepted': false});
    });

    test('each action has its own call', () {
      expect(action('POST', '/rides/abc/request')?.$1, 'join_requested');
      expect(action('POST', '/rides/abc/start')?.$1, 'ride_started');
      expect(action('POST', '/rides/abc/complete')?.$1, 'ride_ended');
      expect(action('POST', '/rides/abc/cancel')?.$1, 'ride_cancelled');
      expect(action('POST', '/rides/abc/leave')?.$1, 'ride_left');
      expect(action('POST', '/rides/abc/packing')?.$1, 'packing_item_added');
      expect(action('POST', '/rides/abc/packing/i1/claim')?.$1,
          'packing_item_claimed');
      expect(action('POST', '/expenses')?.$1, 'expense_added');
      expect(action('POST', '/timeline/p1/comments')?.$1, 'comment_added');
      expect(action('POST', '/road-hazards')?.$1, 'hazard_reported');
      expect(action('POST', '/groups')?.$1, 'group_created');
      expect(action('POST', '/groups/g1/join')?.$1, 'group_joined');
      expect(action('POST', '/users/buddies/requests/u1')?.$1,
          'buddy_requested');
      expect(action('POST', '/users/buddies/requests/q1/accept')?.$1,
          'buddy_accepted');
      expect(action('POST', '/users/me/vehicles')?.$1, 'vehicle_added');
      expect(action('POST', '/ratings')?.$1, 'ride_rated');
      expect(action('PATCH', '/users/onboarding/complete')?.$1,
          'onboarding_completed');
    });

    test('reading, and calls that are not actions, count nothing', () {
      expect(action('GET', '/rides'), isNull);
      expect(action('GET', '/rides/abc/signals'), isNull);
      expect(action('POST', '/rides/abc/chat/read'), isNull);
      expect(action('POST', '/timeline/p1/like'), isNull);
      expect(action('POST', '/auth/refresh'), isNull);
      expect(action('POST', '/notifications/register-token'), isNull);
      expect(action('DELETE', '/rides/abc'), isNull);
    });

    test('a finished call is counted once, for a rider being counted',
        () async {
      await begin(token: _rider);
      sink.log.clear();
      usage.requestDone('POST', '/rides/abc/start', null);
      usage.requestDone('GET', '/rides/abc', null);
      await usage.settled;
      expect(sink.log, ['count ride_started']);
    });

    test('every name PostHog will see is a plain code word', () {
      final word = RegExp(r'^[a-z][a-z0-9_]*$');
      for (final e in UsageEvent.values) {
        expect(word.hasMatch(e.wire), isTrue, reason: e.wire);
      }
      for (final s in UsageScreen.values) {
        expect(word.hasMatch(s.wire), isTrue, reason: s.wire);
      }
      for (final d in UsageDetail.values) {
        expect(word.hasMatch(d.wire), isTrue, reason: d.wire);
      }
      expect(UsageEvent.values.map((e) => e.wire).toSet().length,
          UsageEvent.values.length);
      expect(UsageScreen.values.map((e) => e.wire).toSet().length,
          UsageScreen.values.length);
    });
  });

  group('the Usage data page', () {
    Future<void> open(WidgetTester tester, {ThemeMode mode = ThemeMode.light}) {
      return tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: mode,
        home: const UsageDataScreen(),
      ));
    }

    testWidgets('says what is counted and what is never sent', (tester) async {
      await tester.runAsync(() => begin(token: _rider));
      await open(tester);
      expect(find.text('Usage data'), findsOneWidget);
      expect(find.text('Share usage data'), findsOneWidget);
      for (final line in [
        ...UsageDataScreen.counted,
        ...UsageDataScreen.neverSent,
      ]) {
        expect(find.text(line), findsOneWidget);
      }
      expect(find.text('Read the privacy policy'), findsOneWidget);
      expect(find.text(UsageDataScreen.onNote), findsOneWidget);
    });

    testWidgets('the switch turns it off and back on', (tester) async {
      await tester.runAsync(() => begin(token: _rider));
      await open(tester);

      await tester.tap(find.byKey(const Key('usage-data-switch')));
      await tester.pumpAndSettle();
      await tester.pump();
      expect(usage.enabled.value, isFalse);
      expect(find.text(UsageDataScreen.offNote), findsOneWidget);

      await tester.tap(find.byKey(const Key('usage-data-switch')));
      await tester.pumpAndSettle();
      await tester.pump();
      expect(usage.enabled.value, isTrue);
      expect(find.text(UsageDataScreen.onNote), findsOneWidget);
    });

    testWidgets('reads the same in the dark theme', (tester) async {
      await tester.runAsync(() => begin(token: _rider));
      await open(tester, mode: ThemeMode.dark);
      expect(find.text('What we count'), findsOneWidget);
      expect(find.text('What we never send'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('the Settings row says whether it is on', () {
      expect(UsageDataScreen.rowNote(true), 'On · helps us improve Flettra');
      expect(UsageDataScreen.rowNote(false), 'Off');
    });
  });
}
