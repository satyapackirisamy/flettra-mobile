import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/services/api_account.dart';
import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/live/sos_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Calls {
  final sent = <({double? lat, double? lng})>[];
  final opened = <Uri>[];
  Object? failWith;
  bool launchWorks = true;

  SosActions actions({EmergencyContact? contact}) => SosActions(
        send: (rideId, {lat, lng}) async {
          final f = failWith;
          if (f != null) throw f;
          sent.add((lat: lat, lng: lng));
          return 4;
        },
        contact: () async => contact,
        launch: (uri) async {
          opened.add(uri);
          return launchWorks;
        },
      );
}

const _anitha = EmergencyContact(name: 'Anitha R', phone: '+91 98765 43210');

void main() {
  Future<void> show(WidgetTester tester, SosActions actions,
      {LivePoint? at = (lat: 12.5, lng: 77.25), Duration age = Duration.zero}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSosSheet(context,
                rideId: 'ride-1',
                rideName: 'Wayanad ride',
                position: () => at == null
                    ? null
                    : (lat: at.lat, lng: at.lng, at: DateTime.now().subtract(age)),
                actions: actions),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> hold(WidgetTester tester, Duration howLong) async {
    final gesture =
        await tester.startGesture(tester.getCenter(find.byKey(const Key('sos-hold'))));
    // The first frame starts the clock of the fill.
    await tester.pump();
    await tester.pump(howLong);
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('says who will be told, with the emergency contact', (tester) async {
    await show(tester, _Calls().actions(contact: _anitha));
    expect(find.text('Send an SOS'), findsOneWidget);
    expect(find.text('Everyone on this ride'), findsOneWidget);
    expect(find.text('Anitha R, your emergency contact'), findsOneWidget);
    expect(find.text('Hold for 2 seconds to send'), findsOneWidget);
    expect(find.text('Call 112'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    // The number itself is never shown.
    expect(find.textContaining('98765'), findsNothing);
  });

  testWidgets('without a contact, a quiet line says where to add one',
      (tester) async {
    await show(tester, _Calls().actions());
    expect(find.text('No emergency contact yet. Add one in Settings, Account.'),
        findsOneWidget);
  });

  testWidgets('letting go early sends nothing', (tester) async {
    final calls = _Calls();
    await show(tester, calls.actions(contact: _anitha));
    await hold(tester, const Duration(milliseconds: 1200));
    expect(calls.sent, isEmpty);
    expect(calls.opened, isEmpty);
    expect(find.text('Hold for 2 seconds to send'), findsOneWidget);
  });

  testWidgets('holding the full two seconds sends, then opens the text',
      (tester) async {
    final calls = _Calls();
    await show(tester, calls.actions(contact: _anitha));
    final gesture =
        await tester.startGesture(tester.getCenter(find.byKey(const Key('sos-hold'))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));
    expect(find.text('Keep holding'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1100));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(calls.sent, [(lat: 12.5, lng: 77.25)]);
    expect(find.text('SOS sent to 4 riders'), findsOneWidget);
    final sms = calls.opened.single;
    expect(sms.scheme, 'sms');
    expect(sms.toString(), contains('+919876543210'));
    expect(Uri.decodeComponent(sms.toString()),
        contains("SOS. I need help. I'm on a Flettra ride (Wayanad ride). "
            'My position: https://maps.google.com/?q=12.500000,77.250000'));
  });

  testWidgets('without a position, no position is sent and no link is written',
      (tester) async {
    final calls = _Calls();
    await show(tester, calls.actions(contact: _anitha), at: null);
    await hold(tester, const Duration(milliseconds: 2100));
    expect(calls.sent, [(lat: null, lng: null)]);
    expect(Uri.decodeComponent(calls.opened.single.toString()),
        isNot(contains('maps.google.com')));
  });

  testWidgets('a position older than two minutes is not sent as current',
      (tester) async {
    final calls = _Calls();
    await show(tester, calls.actions(contact: _anitha),
        age: const Duration(minutes: 3));
    expect(find.text('Your last position is too old to send.'), findsOneWidget);
    await hold(tester, const Duration(milliseconds: 2100));
    expect(calls.sent, [(lat: null, lng: null)]);
    expect(Uri.decodeComponent(calls.opened.single.toString()),
        isNot(contains('maps.google.com')));
  });

  testWidgets('with no signal it says so at once and points to 112',
      (tester) async {
    final calls = _Calls()
      ..failWith = DioException.connectionError(
          requestOptions: RequestOptions(path: '/rides/ride-1/sos'),
          reason: 'no network');
    await show(tester, calls.actions(contact: _anitha));
    await hold(tester, const Duration(milliseconds: 2100));
    expect(find.text('No signal, so the SOS did not go out. Call 112.'),
        findsOneWidget);
    expect(find.text('Call 112'), findsOneWidget);
  });

  testWidgets('a failure says so and still offers 112 and the text',
      (tester) async {
    final calls = _Calls()..failWith = Exception('offline');
    await show(tester, calls.actions(contact: _anitha));
    await hold(tester, const Duration(milliseconds: 2100));
    expect(find.text("Couldn't send the SOS. Check your connection."),
        findsOneWidget);
    expect(find.text('You can still call 112 or text Anitha.'), findsOneWidget);
    expect(find.text('Text Anitha'), findsOneWidget);

    await tester.tap(find.text('Call 112'));
    await tester.pumpAndSettle();
    expect(calls.opened.single, Uri(scheme: 'tel', path: '112'));
  });

  testWidgets('too soon again: the server says why', (tester) async {
    final calls = _Calls()
      ..failWith = DioException(
        requestOptions: RequestOptions(path: '/rides/ride-1/sos'),
        response: Response(
          requestOptions: RequestOptions(path: '/rides/ride-1/sos'),
          statusCode: 429,
          data: {'message': 'You sent an SOS a moment ago. Wait 30 seconds.'},
        ),
        type: DioExceptionType.badResponse,
      );
    await show(tester, calls.actions());
    await hold(tester, const Duration(milliseconds: 2100));
    expect(find.text('You sent an SOS a moment ago. Wait 30 seconds.'),
        findsOneWidget);
  });

  testWidgets('with a screen reader on, a plain button and a confirm',
      (tester) async {
    final calls = _Calls();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: MediaQuery(
        data: const MediaQueryData(accessibleNavigation: true, size: Size(390, 844)),
        child: Scaffold(
          body: SosSheet(
            rideId: 'ride-1',
            rideName: 'Wayanad ride',
            position: () => null,
            actions: calls.actions(),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send SOS'));
    await tester.pumpAndSettle();
    expect(find.text('Send an SOS?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Send SOS'));
    await tester.pumpAndSettle();
    expect(calls.sent, hasLength(1));
  });

  test('the text and link', () {
    expect(sosSmsText('Wayanad ride', null),
        "SOS. I need help. I'm on a Flettra ride (Wayanad ride).");
    expect(sosSmsUri('+91 98765-43210', 'hi there', ios: true).toString(),
        'sms:+919876543210&body=hi%20there');
    expect(sosSmsUri('98765 43210', 'hi', ios: false).toString(),
        'sms:9876543210?body=hi');
  });
}
