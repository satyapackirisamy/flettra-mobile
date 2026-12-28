import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/blocked_riders_screen.dart';
import 'package:flettra_mobile/src/screens/profile_screen.dart';
import 'package:flettra_mobile/src/services/api_account.dart';
import 'package:flettra_mobile/src/services/moderation_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/blocked_riders.dart';
import 'package:flettra_mobile/src/widgets/account/account_checks.dart';
import 'package:flettra_mobile/src/widgets/account/account_sheets.dart';
import 'package:flettra_mobile/src/widgets/you_page_parts.dart';

/// Holds the account in memory and keeps what each save was sent.
class _FakeAccount {
  _FakeAccount([this.info = const AccountInfo()]);

  AccountInfo info;
  final List<EmergencyContact?> savedContacts = [];

  AccountDetailsSource get source => AccountDetailsSource(
        load: () async => info,
        saveEmergencyContact: (v) async {
          savedContacts.add(v);
          return info = AccountInfo(emergencyContact: v);
        },
      );
}

void main() {
  Future<void> show(WidgetTester tester, _FakeAccount account, {ThemeData? theme, void Function()? onDelete}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      home: AccountScreen(onDeleteAccount: (_) => onDelete?.call(), source: account.source),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('Change password, Emergency contact, Blocked riders, then Delete account last', (tester) async {
    var asked = 0;
    await show(tester, _FakeAccount(), onDelete: () => asked++);
    final contact = tester.getCenter(find.text('Emergency contact')).dy;
    final blocked = tester.getCenter(find.text('Blocked riders')).dy;
    final delete = tester.getCenter(find.text('Delete account')).dy;
    expect(find.byType(SettingsRow), findsNWidgets(4));
    expect(tester.getCenter(find.text('Change password')).dy, lessThan(contact));
    expect(contact, lessThan(blocked));
    expect(blocked, lessThan(delete));
    expect(find.text('Told by SMS when you send an SOS'), findsOneWidget);
    expect(find.text('Removes your account and data for good'), findsOneWidget);
    await tester.tap(find.text('Delete account'));
    expect(asked, 1);
  });

  testWidgets('Blocked riders says how many, opens the list, and counts again', (tester) async {
    var riders = [
      const BlockedRider(id: 'u1', name: 'Rohan Iyer'),
      const BlockedRider(id: 'u2', name: 'Divya Nair'),
    ];
    Future<void> open(BlockedRidersSource? blocks) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AccountScreen(
          key: UniqueKey(),
          onDeleteAccount: (_) {},
          source: AccountDetailsSource(
            load: () async => const AccountInfo(),
            saveEmergencyContact: (_) async => const AccountInfo(),
            blockedRiders: blocks,
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    await open(BlockedRidersSource(
      load: () async => List.of(riders),
      unblock: (id) async => riders = [for (final r in riders) if (r.id != id) r],
      block: (_) async {},
    ));
    expect(find.text('2 riders'), findsOneWidget);

    await tester.tap(find.byKey(const Key('account-blocked-riders')));
    await tester.pumpAndSettle();
    expect(find.byType(BlockedRidersScreen), findsOneWidget);
    await tester.tap(find.text('Unblock').first);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('1 rider'), findsOneWidget);

    // A count that cannot be read shows nothing rather than a wrong number.
    await open(BlockedRidersSource(
      load: () async => throw Exception('offline'),
      unblock: (_) async {},
      block: (_) async {},
    ));
    expect(find.text('Blocked riders'), findsOneWidget);
    expect(find.textContaining(RegExp(r'\d+ riders?$')), findsNothing);
    expect(find.text('Nobody blocked'), findsNothing);

    await open(BlockedRidersSource(
      load: () async => const [],
      unblock: (_) async {},
      block: (_) async {},
    ));
    expect(find.text('Nobody blocked'), findsOneWidget);
  });

  testWidgets('shows what is saved', (tester) async {
    await show(
      tester,
      _FakeAccount(const AccountInfo(
        emergencyContact: EmergencyContact(name: 'Anitha', phone: '9840012345'),
      )),
    );
    expect(find.text('Anitha · 9840012345'), findsOneWidget);
  });

  testWidgets('the emergency contact sheet checks the phone and saves', (tester) async {
    final account = _FakeAccount();
    await show(tester, account);
    await tester.tap(find.text('Emergency contact'));
    await tester.pumpAndSettle();
    expect(
      find.text('When you send an SOS, your phone opens a ready-to-send SMS to this person with your position.'),
      findsOneWidget,
    );

    await tester.enterText(find.byKey(const Key('contact-name-field')), 'Anitha');
    await tester.enterText(find.byKey(const Key('contact-phone-field')), '12345');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a phone number of 8 to 15 digits'), findsOneWidget);
    expect(account.savedContacts, isEmpty);

    await tester.enterText(find.byKey(const Key('contact-phone-field')), '98400 12345');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(account.savedContacts.single?.name, 'Anitha');
    expect(account.savedContacts.single?.phone, '9840012345');
    expect(find.text('Anitha · 9840012345'), findsOneWidget);
  });

  testWidgets('works in the dark theme too', (tester) async {
    await show(tester, _FakeAccount(), theme: AppTheme.dark);
    expect(find.text('Emergency contact'), findsOneWidget);
    expect(find.text('Delete account'), findsOneWidget);
  });

  testWidgets('while loading, the rows say so and do not open; Delete account still works', (tester) async {
    final answer = Completer<AccountInfo>();
    var asked = 0;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: AccountScreen(
        onDeleteAccount: (_) => asked++,
        source: AccountDetailsSource(
          load: () => answer.future,
          saveEmergencyContact: (_) async => const AccountInfo(),
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('Loading…'), findsOneWidget);
    expect(find.text('Told by SMS when you send an SOS'), findsNothing);
    await tester.tap(find.text('Emergency contact'));
    await tester.pumpAndSettle();
    expect(find.byType(EmergencyContactSheet), findsNothing);
    await tester.tap(find.text('Delete account'));
    expect(asked, 1);

    answer.complete(const AccountInfo(emergencyContact: EmergencyContact(name: 'Anitha', phone: '9840012345')));
    await tester.pumpAndSettle();
    expect(find.text('Anitha · 9840012345'), findsOneWidget);
  });

  testWidgets('a failed load says so, retries, and keeps the sheets shut', (tester) async {
    var calls = 0;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: AccountScreen(
        onDeleteAccount: (_) {},
        source: AccountDetailsSource(
          load: () async {
            calls++;
            if (calls == 1) throw Exception('offline');
            return const AccountInfo();
          },
          saveEmergencyContact: (_) async => const AccountInfo(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account-load-failed')), findsOneWidget);
    expect(find.text('Told by SMS when you send an SOS'), findsNothing);
    expect(find.byType(EmergencyContactSheet), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byKey(const Key('account-load-failed')), findsNothing);
    expect(find.text('Told by SMS when you send an SOS'), findsOneWidget);
  });

  test('emergency contact checks', () {
    expect(phoneError('9840012345'), isNull);
    expect(phoneError('+91 98400 12345'), isNull);
    expect(normalisePhone('+91 98400-12345'), '+919840012345');
    expect(phoneError('12345678'), isNull);
    expect(phoneError('1234567'), isNotNull);
    expect(phoneError('1234567890123456'), isNotNull);
    expect(phoneError('98400abc45'), isNotNull);
    expect(phoneError('++919840012345'), isNotNull);
    expect(phoneError(''), isNotNull);
    expect(contactNameError(''), isNotNull);
    expect(contactNameError('Anitha'), isNull);
    expect(contactNameError('x' * 61), 'Keep the name to 60 characters or fewer');
  });
}
