import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/medical_card_screen.dart';
import 'package:flettra_mobile/src/screens/profile_screen.dart';
import 'package:flettra_mobile/src/services/api_account.dart';
import 'package:flettra_mobile/src/services/api_medical_card.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/medical/rider_medical_card_sheet.dart';
import 'package:flettra_mobile/src/widgets/settle/pill_button.dart';

/// Answers the medical card routes as the server does, each answer inside
/// `{success, data}`, and keeps what was asked.
class _Server implements HttpClientAdapter {
  final List<String> calls = [];
  final List<Object?> bodies = [];
  final Map<String, Object? Function()> answers = {};
  final Map<String, (int, String)> failures = {};

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final call = '${options.method} ${options.uri.path}';
    calls.add(call);
    if (options.method != 'GET') bodies.add(options.data);
    final failure = failures[call];
    if (failure != null) {
      return _json(failure.$1, {'statusCode': failure.$1, 'message': failure.$2});
    }
    final answer = answers[call];
    if (answer == null) return _json(404, {'message': 'not in this test: $call'});
    return _json(200, {'success': true, 'data': answer(), 'timestamp': 'now'});
  }

  ResponseBody _json(int status, Map<String, dynamic> body) =>
      ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}

/// Holds the card in memory the way the server does: only the keys sent
/// change, and null or an empty line clears.
class _FakeCard {
  _FakeCard([this.card = const MedicalCard()]);

  MedicalCard card;
  final List<Map<String, dynamic>> saves = [];
  final List<EmergencyContact?> contacts = [];
  int loads = 0;

  /// The next loads or saves fail, then one goes through.
  int failLoads = 0;
  int failSaves = 0;

  /// When set, a save waits for this before answering.
  Completer<void>? hold;

  MedicalCardSource get source => MedicalCardSource(
        load: () async {
          loads++;
          if (failLoads > 0) {
            failLoads--;
            throw Exception('offline');
          }
          return card;
        },
        save: (changes) async {
          saves.add(changes);
          await hold?.future;
          if (failSaves > 0) {
            failSaves--;
            throw Exception('offline');
          }
          return card = card.copyWith(
            bloodGroup: changes.containsKey('bloodGroup') ? changes['bloodGroup'] : card.bloodGroup,
            allergies: changes.containsKey('allergies') ? changes['allergies'] : card.allergies,
            conditions: changes.containsKey('conditions') ? changes['conditions'] : card.conditions,
            medicines: changes.containsKey('medicines') ? changes['medicines'] : card.medicines,
            shared: changes['shared'] as bool?,
          );
        },
        saveEmergencyContact: (contact) async {
          contacts.add(contact);
          card = card.copyWith(emergencyContact: contact);
          return AccountInfo(emergencyContact: contact);
        },
      );
}

const _full = MedicalCard(
  bloodGroup: 'O-',
  allergies: 'Penicillin',
  conditions: 'Asthma',
  medicines: 'Inhaler in the tank bag',
  shared: true,
  emergencyContact: EmergencyContact(name: 'Meera Rao', phone: '+919876543210'),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the card itself', () {
    test('reads what the server sends and shrugs off what it does not know', () {
      final card = MedicalCard.fromJson({
        'bloodGroup': 'AB-',
        'allergies': '  Peanuts ',
        'conditions': '',
        'medicines': null,
        'shared': true,
        'emergencyContact': {'name': 'Meera', 'phone': '+919876543210'},
      });
      expect(card.bloodGroup, 'AB-');
      expect(card.allergies, 'Peanuts');
      expect(card.conditions, isNull);
      expect(card.medicines, isNull);
      expect(card.shared, isTrue);
      expect(card.emergencyContact?.name, 'Meera');
      expect(card.isEmpty, isFalse);

      final odd = MedicalCard.fromJson({'bloodGroup': 'Z+', 'shared': 'yes'});
      expect(odd.bloodGroup, isNull);
      expect(odd.shared, isFalse);
      expect(odd.isEmpty, isTrue);
      expect(MedicalCard.fromJson('nonsense').isEmpty, isTrue);
    });

    test('shows a real minus sign and reads the group aloud in words', () {
      expect(bloodGroups, hasLength(8));
      expect(bloodGroupLabel('AB-'), 'AB−');
      expect(bloodGroupLabel('O+'), 'O+');
      expect(bloodGroupSpoken('O-'), 'O negative');
      expect(bloodGroupSpoken('A+'), 'A positive');
    });

    test('a save carries only what changed, and null for what was cleared', () {
      expect(medicalCardChanges(_full, _full), isEmpty);
      expect(
        medicalCardChanges(
            _full, _full.copyWith(allergies: 'Penicillin, peanuts')),
        {'allergies': 'Penicillin, peanuts'},
      );
      expect(
        medicalCardChanges(_full,
            _full.copyWith(bloodGroup: null, medicines: '   ', shared: false)),
        {'bloodGroup': null, 'medicines': null, 'shared': false},
      );
      // The emergency contact is saved with the account, never from here.
      expect(
        medicalCardChanges(_full, _full.copyWith(emergencyContact: null)),
        isEmpty,
      );
    });

    test("whose card opens on a ride: nobody's while the ride is closed", () {
      final open = RideMedicalCards.fromJson({
        'open': true,
        'opensAt': '2026-12-09T00:00:00.000Z',
        'closesAt': null,
        'riderIds': ['a', 'b', null, ''],
      });
      expect(open.has('a'), isTrue);
      expect(open.has('c'), isFalse);
      expect(open.has(null), isFalse);
      expect(open.riderIds, {'a', 'b'});

      final shut = RideMedicalCards.fromJson({
        'open': false,
        'riderIds': ['a'],
      });
      expect(shut.has('a'), isFalse);
      expect(RideMedicalCards.fromJson(null).open, isFalse);
    });
  });

  group('the calls', () {
    late _Server server;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      ApiService.wakeRetryPause = Duration.zero;
      server = _Server();
      ApiService.debugAdapter = server;
    });

    tearDown(() {
      ApiService.debugAdapter = null;
      ApiService.wakeRetryPause = const Duration(seconds: 2);
    });

    test('reads my card', () async {
      server.answers['GET /users/me/medical-card'] = () => {
            'bloodGroup': 'B+',
            'allergies': null,
            'conditions': 'Asthma',
            'medicines': null,
            'shared': false,
            'emergencyContact': null,
          };
      final card = await ApiService().getMyMedicalCard();
      expect(card.bloodGroup, 'B+');
      expect(card.conditions, 'Asthma');
      expect(card.shared, isFalse);
      expect(server.calls, ['GET /users/me/medical-card']);
    });

    test('saves with PUT, sending exactly the keys it was given', () async {
      server.answers['PUT /users/me/medical-card'] = () => {
            'bloodGroup': null,
            'allergies': null,
            'conditions': null,
            'medicines': null,
            'shared': true,
            'emergencyContact': null,
          };
      final card = await ApiService()
          .saveMyMedicalCard({'bloodGroup': null, 'shared': true});
      expect(card.shared, isTrue);
      expect(server.calls, ['PUT /users/me/medical-card']);
      expect(server.bodies.single, {'bloodGroup': null, 'shared': true});
    });

    test("asks once for a ride's open cards", () async {
      server.answers['GET /rides/ride-1/medical-cards'] = () => {
            'open': true,
            'opensAt': '2026-12-09T00:00:00.000Z',
            'closesAt': null,
            'riderIds': ['u1', 'u2'],
          };
      final cards = await ApiService().rideMedicalCards('ride-1');
      expect(cards.open, isTrue);
      expect(cards.riderIds, {'u1', 'u2'});
    });

    test("reads a ride mate's card, and throws when the server refuses", () async {
      server.answers['GET /rides/ride-1/riders/u1/medical-card'] = () => {
            'userId': 'u1',
            'name': 'Arjun Menon',
            'bloodGroup': 'O-',
            'allergies': 'Penicillin',
            'conditions': null,
            'medicines': null,
            'emergencyContact': {'name': 'Meera Rao', 'phone': '+919876543210'},
          };
      final card = await ApiService().riderMedicalCard('ride-1', 'u1');
      expect(card.name, 'Arjun Menon');
      expect(card.bloodGroup, 'O-');
      expect(card.emergencyContact?.phone, '+919876543210');

      server.failures['GET /rides/ride-1/riders/u2/medical-card'] =
          (404, 'No medical card to show');
      await expectLater(
          ApiService().riderMedicalCard('ride-1', 'u2'), throwsA(isA<DioException>()));
    });
  });

  group('Medical card screen', () {
    Future<void> show(WidgetTester tester, _FakeCard fake,
        {ThemeData? theme, Size size = const Size(390, 844), double text = 1}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: theme ?? AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: MedicalCardScreen(source: fake.source),
      ));
      await tester.pumpAndSettle();
    }

    PillButton saveButton(WidgetTester tester) =>
        tester.widget<PillButton>(find.byKey(const Key('medical-save')));

    for (final (name, theme) in [('light', AppTheme.light), ('dark', AppTheme.dark)]) {
      testWidgets('a new rider sees an empty card, sharing off ($name)', (tester) async {
        final fake = _FakeCard();
        await show(tester, fake, theme: theme);
        expect(find.text('Medical card'), findsOneWidget);
        expect(find.text(MedicalCardScreen.intro), findsOneWidget);
        for (final group in bloodGroups) {
          expect(find.text(bloodGroupLabel(group)), findsOneWidget);
        }
        expect(find.text('Allergies'), findsOneWidget);
        expect(find.text('Health conditions'), findsOneWidget);
        expect(find.text('Medicines I carry'), findsOneWidget);
        expect(find.text('Call in an emergency'), findsOneWidget);
        expect(find.text('Add an emergency contact'), findsOneWidget);
        expect(find.text(MedicalCardScreen.shareTitle), findsOneWidget);
        expect(find.text(MedicalCardScreen.shareNote), findsOneWidget);
        expect(tester.widget<Switch>(find.byKey(const Key('medical-share'))).value, isFalse);
        // Nothing changed yet: nothing to save.
        expect(saveButton(tester).onTap, isNull);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a filled card shows what the server holds ($name)', (tester) async {
        await show(tester, _FakeCard(_full), theme: theme);
        expect(find.text('Penicillin'), findsOneWidget);
        expect(find.text('Asthma'), findsOneWidget);
        expect(find.text('Inhaler in the tank bag'), findsOneWidget);
        expect(find.text('Meera Rao · +919876543210'), findsOneWidget);
        expect(find.text('Change'), findsOneWidget);
        expect(tester.widget<Switch>(find.byKey(const Key('medical-share'))).value, isTrue);
        // The chosen group is filled; the others are not.
        Color? fill(String group) => (tester
                .widget<AnimatedContainer>(find.descendant(
                    of: find.byKey(Key('blood-$group')),
                    matching: find.byType(AnimatedContainer)))
                .decoration as BoxDecoration)
            .color;
        expect(fill('O-'), isNot(fill('A+')));
        expect(fill('A+'), fill('B-'));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('save sends only what changed, then says so', (tester) async {
      final fake = _FakeCard(_full);
      await show(tester, fake);

      await tester.enterText(find.byKey(const Key('medical-allergies')), 'Penicillin, peanuts');
      await tester.pump();
      expect(saveButton(tester).onTap, isNotNull);
      await tester.tap(find.byKey(const Key('medical-save')));
      await tester.pumpAndSettle();

      expect(fake.saves, [
        {'allergies': 'Penicillin, peanuts'},
      ]);
      expect(find.text(MedicalCardScreen.saved), findsOneWidget);
      // Saved: nothing left to send.
      expect(saveButton(tester).onTap, isNull);
    });

    testWidgets('tapping the chosen blood group again clears it', (tester) async {
      final fake = _FakeCard(_full);
      await show(tester, fake);

      await tester.tap(find.byKey(const Key('blood-O-')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('medical-save')));
      await tester.pumpAndSettle();
      expect(fake.saves.single, {'bloodGroup': null});
      expect(fake.card.bloodGroup, isNull);

      // Choosing one, then another, sends the last.
      await tester.tap(find.byKey(const Key('blood-A+')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('blood-B-')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('medical-save')));
      await tester.pumpAndSettle();
      expect(fake.saves.last, {'bloodGroup': 'B-'});
    });

    testWidgets('emptying a line clears it, and the switch travels as a boolean',
        (tester) async {
      final fake = _FakeCard(_full);
      await show(tester, fake);

      await tester.enterText(find.byKey(const Key('medical-medicines')), '   ');
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('medical-share')));
      await tester.tap(find.byKey(const Key('medical-share')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('medical-save')));
      await tester.pumpAndSettle();

      expect(fake.saves.single, {'medicines': null, 'shared': false});
      expect(fake.saves.single['shared'], isA<bool>());
    });

    testWidgets('a line stops at 300 characters', (tester) async {
      final fake = _FakeCard();
      await show(tester, fake);
      await tester.enterText(find.byKey(const Key('medical-conditions')), 'x' * 400);
      await tester.pump();
      await tester.tap(find.byKey(const Key('medical-save')));
      await tester.pumpAndSettle();
      expect((fake.saves.single['conditions'] as String).length, medicalLineMax);
    });

    testWidgets('the button shows it is saving, and takes no second tap',
        (tester) async {
      final fake = _FakeCard()..hold = Completer<void>();
      await show(tester, fake);
      await tester.tap(find.byKey(const Key('blood-A+')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('medical-save')));
      await tester.pump();
      expect(saveButton(tester).busy, isTrue);
      await tester.tap(find.byKey(const Key('medical-save')));
      await tester.pump();
      expect(fake.saves, hasLength(1));

      fake.hold!.complete();
      await tester.pumpAndSettle();
      expect(saveButton(tester).busy, isFalse);
      expect(find.text(MedicalCardScreen.saved), findsOneWidget);
    });

    testWidgets('a failed save says so plainly and keeps what was typed',
        (tester) async {
      final fake = _FakeCard()..failSaves = 1;
      await show(tester, fake);
      await tester.enterText(find.byKey(const Key('medical-allergies')), 'Peanuts');
      await tester.pump();
      await tester.tap(find.byKey(const Key('medical-save')));
      await tester.pumpAndSettle();

      expect(find.text(MedicalCardScreen.saveFailed), findsOneWidget);
      expect(find.textContaining('Exception'), findsNothing);
      expect(find.text('Peanuts'), findsOneWidget);
      // Still unsaved, so it can be sent again.
      expect(saveButton(tester).onTap, isNotNull);

      await tester.tap(find.byKey(const Key('medical-save')));
      await tester.pumpAndSettle();
      expect(fake.card.allergies, 'Peanuts');
    });

    testWidgets('a card that will not load offers another try', (tester) async {
      final fake = _FakeCard(_full)..failLoads = 1;
      await show(tester, fake);
      expect(find.text(MedicalCardScreen.loadFailed), findsOneWidget);
      expect(find.byKey(const Key('medical-save')), findsNothing);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(fake.loads, 2);
      expect(find.text('Penicillin'), findsOneWidget);
    });

    testWidgets('shows a placeholder while the card loads', (tester) async {
      final gate = Completer<MedicalCard>();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: MedicalCardScreen(
          source: MedicalCardSource(
            load: () => gate.future,
            save: (_) async => const MedicalCard(),
            saveEmergencyContact: (_) async => const AccountInfo(),
          ),
        ),
      ));
      await tester.pump();
      expect(find.bySemanticsLabel('Loading your medical card'), findsOneWidget);
      expect(find.text('Blood group'), findsNothing);
      gate.complete(_full);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Blood group'), findsOneWidget);
    });

    testWidgets('the emergency contact is added through its own sheet',
        (tester) async {
      final fake = _FakeCard();
      await show(tester, fake);
      // Something typed on the card first: it must survive the sheet.
      await tester.enterText(find.byKey(const Key('medical-allergies')), 'Peanuts');
      await tester.pump();

      await tester.ensureVisible(find.byKey(const Key('medical-contact')));
      await tester.tap(find.byKey(const Key('medical-contact')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('contact-name-field')), 'Meera Rao');
      await tester.enterText(find.byKey(const Key('contact-phone-field')), '9876543210');
      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle();

      expect(fake.contacts, hasLength(1));
      expect(fake.contacts.single?.name, 'Meera Rao');
      expect(find.textContaining('Meera Rao ·'), findsOneWidget);
      expect(find.text('Add an emergency contact'), findsNothing);
      // The card itself was not saved by that, and the line is still there.
      expect(fake.saves, isEmpty);
      expect(find.text('Peanuts'), findsOneWidget);
    });

    testWidgets('sharing an empty card says there is nothing to show yet',
        (tester) async {
      final fake = _FakeCard();
      await show(tester, fake);
      await tester.ensureVisible(find.byKey(const Key('medical-share')));
      await tester.tap(find.byKey(const Key('medical-share')));
      await tester.pumpAndSettle();
      expect(find.text(MedicalCardScreen.emptyShareNote), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('blood-A+')));
      await tester.tap(find.byKey(const Key('blood-A+')));
      await tester.pumpAndSettle();
      expect(find.text(MedicalCardScreen.emptyShareNote), findsNothing);
    });

    testWidgets('leaving with unsaved changes asks first', (tester) async {
      final fake = _FakeCard();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                      builder: (_) => MedicalCardScreen(source: fake.source))),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('blood-A+')));
      await tester.pump();

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.byType(MedicalCardScreen), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();
      expect(find.byType(MedicalCardScreen), findsNothing);
      expect(fake.saves, isEmpty);
    });

    for (final (name, theme) in [('light', AppTheme.light), ('dark', AppTheme.dark)]) {
      testWidgets('fits a small phone at large text without overflow ($name)',
          (tester) async {
        await show(tester, _FakeCard(_full),
            theme: theme, size: const Size(320, 568), text: 1.3);
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(MedicalCardScreen.shareTitle), findsOneWidget);

        await show(tester, _FakeCard(),
            theme: theme, size: const Size(320, 568), text: 1.3);
        await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group("a ride mate's card", () {
    const card = RiderMedicalCard(
      userId: 'u1',
      name: 'Arjun Menon',
      bloodGroup: 'O-',
      allergies: 'Penicillin',
      medicines: 'Inhaler in the tank bag',
      emergencyContact: EmergencyContact(name: 'Meera Rao', phone: '+919876543210'),
    );

    Future<List<Uri>> open(
      WidgetTester tester, {
      required Future<RiderMedicalCard> Function() load,
      ThemeData? theme,
      Size size = const Size(390, 844),
      double text = 1,
      bool canCall = true,
    }) async {
      final launched = <Uri>[];
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: theme ?? AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showRiderMedicalCard(
                context,
                rideId: 'ride-1',
                userId: 'u1',
                name: 'Arjun',
                load: load,
                launch: (uri) async {
                  launched.add(uri);
                  return canCall;
                },
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return launched;
    }

    for (final (name, theme) in [('light', AppTheme.light), ('dark', AppTheme.dark)]) {
      testWidgets('shows the blood group large and leaves out empty lines ($name)',
          (tester) async {
        await open(tester, load: () async => card, theme: theme);
        expect(find.text('Arjun Menon'), findsOneWidget);
        expect(find.text('O−'), findsOneWidget);
        expect(find.text('Allergies'), findsOneWidget);
        expect(find.text('Penicillin'), findsOneWidget);
        expect(find.text('Medicines they carry'), findsOneWidget);
        // Nothing was written under conditions: the heading is left out too.
        expect(find.text('Health conditions'), findsNothing);
        expect(find.text('Call Meera Rao'), findsOneWidget);
        final group = tester.widget<Text>(find.text('O−'));
        expect(group.style!.fontSize, greaterThanOrEqualTo(28));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Call opens the phone with the emergency contact', (tester) async {
      final launched = await open(tester, load: () async => card);
      await tester.tap(find.byKey(const Key('medical-call')));
      await tester.pumpAndSettle();
      expect(launched.single.toString(), 'tel:+919876543210');
      expect(find.textContaining("Couldn't start the call"), findsNothing);
    });

    testWidgets('a phone that cannot call shows the number instead', (tester) async {
      await open(tester, load: () async => card, canCall: false);
      await tester.tap(find.byKey(const Key('medical-call')));
      await tester.pumpAndSettle();
      expect(find.textContaining('+919876543210'), findsOneWidget);
    });

    testWidgets('no emergency contact: no call button', (tester) async {
      await open(tester,
          load: () async =>
              const RiderMedicalCard(userId: 'u1', name: 'Arjun Menon', bloodGroup: 'A+'));
      expect(find.text('A+'), findsOneWidget);
      expect(find.byKey(const Key('medical-call')), findsNothing);
      expect(find.text('In an emergency'), findsNothing);
    });

    for (final (status, message) in [
      (403, 'Medical cards open the day before a ride and close the day after it ends'),
      (404, 'No medical card to show'),
    ]) {
      testWidgets('a $status is one quiet line, never the server\'s words',
          (tester) async {
        await open(tester, load: () async {
          throw DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.badResponse,
            response: Response<dynamic>(
              requestOptions: RequestOptions(path: '/x'),
              statusCode: status,
              data: {'statusCode': status, 'message': message},
            ),
          );
        });
        expect(find.text(medicalCardUnavailable), findsOneWidget);
        expect(find.textContaining(message), findsNothing);
        expect(find.byKey(const Key('medical-call')), findsNothing);
        // The rider's name from the ride page still heads the sheet.
        expect(find.text('Arjun'), findsOneWidget);
      });
    }

    testWidgets('fits a small phone at large text without overflow', (tester) async {
      await open(
        tester,
        load: () async => const RiderMedicalCard(
          userId: 'u1',
          name: 'Arjun Menon Krishnamurthy',
          bloodGroup: 'AB-',
          allergies: 'Penicillin, peanuts, dust, shellfish and bee stings',
          conditions: 'Asthma since childhood; mild hypertension',
          medicines: 'Inhaler in the tank bag, tablets in the left pannier',
          emergencyContact:
              EmergencyContact(name: 'Meera Krishnamurthy Rao', phone: '+919876543210'),
        ),
        theme: AppTheme.dark,
        size: const Size(320, 568),
        text: 1.3,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('AB−'), findsOneWidget);
    });
  });

  group('Settings', () {
    testWidgets('Medical card sits under Appearance and opens from its row',
        (tester) async {
      var opened = 0;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: YouSettingsSheet(
            onHelp: () {},
            onPlans: () {},
            onAccount: () {},
            onSignOut: () {},
            onAppearance: () {},
            onMedicalCard: () => opened++,
            onWhatsNew: () {},
            plans: false,
            version: Future.value('1.0.0'),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final appearance = tester.getCenter(find.text('Appearance')).dy;
      final medical = tester.getCenter(find.text('Medical card')).dy;
      final account = tester.getCenter(find.text('Account')).dy;
      expect(appearance, lessThan(medical));
      expect(medical, lessThan(account));
      await tester.tap(find.text('Medical card'));
      expect(opened, 1);
    });

    testWidgets('the row is left out where nothing opens it', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: YouSettingsSheet(
            onHelp: () {},
            onPlans: () {},
            onAccount: () {},
            onSignOut: () {},
            plans: false,
            version: Future.value('1.0.0'),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Medical card'), findsNothing);
    });
  });
}
