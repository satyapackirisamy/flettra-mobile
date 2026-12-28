import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/change_password_screen.dart';
import 'package:flettra_mobile/src/screens/profile_screen.dart';
import 'package:flettra_mobile/src/services/api_account.dart';
import 'package:flettra_mobile/src/services/auth_service.dart';
import 'package:flettra_mobile/src/services/usage_data.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/api_errors.dart';
import 'package:flettra_mobile/src/widgets/account/account_checks.dart';
import 'package:flettra_mobile/src/widgets/account/account_sheets.dart';

/// The server turning a request down with [status] and, perhaps, a reason.
DioException refusal(int status, [String? message]) {
  final request = RequestOptions(path: '/auth/change-password');
  return DioException(
    requestOptions: request,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: request,
      statusCode: status,
      data: message == null ? null : {'message': message},
    ),
  );
}

String tokenWith(Map<String, Object?> claims) {
  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part(claims)}.signature';
}

void main() {
  group('what a new password must be', () {
    test('eight to seventy-two characters', () {
      expect(newPasswordError(''), 'Enter a new password');
      expect(newPasswordError('seven77'), 'Use at least 8 characters');
      expect(newPasswordError('eight888'), isNull);
      expect(newPasswordError('a' * 72), isNull);
      expect(newPasswordError('a' * 73), 'Keep it to 72 characters or fewer');
    });

    test('no space at either end, because sign-in trims what is typed', () {
      expect(newPasswordError(' longenough'), 'A password cannot start or end with a space');
      expect(newPasswordError('longenough '), 'A password cannot start or end with a space');
      expect(newPasswordError('long enough'), isNull);
    });

    test('different from the one in use now', () {
      expect(newPasswordError('samesame1', current: 'samesame1'),
          'Choose a password different from your current one');
      expect(newPasswordError('samesame2', current: 'samesame1'), isNull);
    });

    test('typed the same twice', () {
      expect(repeatPasswordError('newpass12', ''), 'Type the new password again');
      expect(repeatPasswordError('newpass12', 'newpass13'), 'The two new passwords do not match');
      expect(repeatPasswordError('newpass12', 'newpass12'), isNull);
    });
  });

  test('an email is checked before a link is asked for', () {
    expect(emailError('  '), 'Enter your email');
    expect(emailError('rider'), 'Enter a valid email address');
    expect(emailError('rider@flettra'), 'Enter a valid email address');
    expect(emailError('ri der@flettra.test'), 'Enter a valid email address');
    expect(emailError(' rider@flettra.test '), isNull);
  });

  test('the signed-in email is read from the session, and only if it is there', () {
    expect(AuthService.emailInToken(tokenWith({'sub': 'u1', 'email': 'rider@flettra.test'})),
        'rider@flettra.test');
    expect(AuthService.emailInToken(tokenWith({'sub': 'u1'})), isNull);
    expect(AuthService.emailInToken(tokenWith({'sub': 'u1', 'email': ''})), isNull);
    expect(AuthService.emailInToken('not-a-token'), isNull);
    expect(AuthService.emailInToken(null), isNull);
  });

  test('a password change is counted as an action, with nothing of what was typed', () {
    final got = UsageData.actionFor('POST', '/auth/change-password',
        {'currentPassword': 'old-secret', 'newPassword': 'new-secret'});
    expect(got, isNotNull);
    expect(got!.$1.wire, 'password_changed');
    expect(got.$2, isEmpty);
  });

  group('Change password screen', () {
    late List<(String, String)> sent;

    Future<void> show(
      WidgetTester tester, {
      Future<void> Function(String, String)? change,
      Future<bool> Function()? sendResetLink,
      bool withLink = true,
      ThemeData? theme,
    }) async {
      sent = [];
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: theme ?? AppTheme.light,
        home: ChangePasswordScreen(
          // A new screen each time: one test may show it more than once.
          key: UniqueKey(),
          source: PasswordSource(
            change: change ??
                (current, next) async {
                  sent.add((current, next));
                },
            sendResetLink: withLink ? (sendResetLink ?? () async => true) : null,
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> fill(WidgetTester tester, String current, String next, [String? again]) async {
      await tester.enterText(find.byKey(const Key('password-current')), current);
      await tester.enterText(find.byKey(const Key('password-new')), next);
      await tester.enterText(find.byKey(const Key('password-again')), again ?? next);
    }

    Future<void> submit(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('password-change')));
      await tester.tap(find.byKey(const Key('password-change')));
      await tester.pumpAndSettle();
    }

    String typed(WidgetTester tester, String key) =>
        tester.widget<TextField>(find.byKey(Key(key))).controller!.text;

    testWidgets('shows three hidden fields, the rule, and what happens to other devices', (tester) async {
      await show(tester);
      expect(find.text('Change password'), findsNWidgets(2)); // the title and the button
      for (final key in ['password-current', 'password-new', 'password-again']) {
        expect(tester.widget<TextField>(find.byKey(Key(key))).obscureText, isTrue);
      }
      expect(find.text('Current password'), findsOneWidget);
      expect(find.text('New password'), findsOneWidget);
      expect(find.text('Type the new password again'), findsOneWidget);
      expect(find.text('At least 8 characters'), findsOneWidget);
      expect(find.text(ChangePasswordScreen.otherDevices), findsOneWidget);
      expect(find.text(ChangePasswordScreen.forgot), findsOneWidget);
    });

    testWidgets('each field is named for a screen reader', (tester) async {
      final handle = tester.ensureSemantics();
      await show(tester);
      expect(find.bySemanticsLabel('Current password'), findsOneWidget);
      expect(find.bySemanticsLabel('New password'), findsOneWidget);
      expect(find.bySemanticsLabel('Type the new password again'), findsOneWidget);
      expect(find.byTooltip('Show password'), findsNWidgets(3));
      handle.dispose();
    });

    testWidgets('the eye shows and hides one field only', (tester) async {
      await show(tester);
      await tester.tap(find.byTooltip('Show password').first);
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(const Key('password-current'))).obscureText, isFalse);
      expect(tester.widget<TextField>(find.byKey(const Key('password-new'))).obscureText, isTrue);
      await tester.tap(find.byTooltip('Hide password'));
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(const Key('password-current'))).obscureText, isTrue);
    });

    testWidgets('sends nothing until all three fields are right', (tester) async {
      await show(tester);
      await submit(tester);
      expect(find.text('Enter your current password'), findsOneWidget);
      expect(find.text('Enter a new password'), findsOneWidget);
      expect(sent, isEmpty);

      await fill(tester, 'old-password', 'short');
      await submit(tester);
      expect(find.text('Use at least 8 characters'), findsOneWidget);
      expect(find.text('The two new passwords do not match'), findsNothing);
      expect(sent, isEmpty);

      await fill(tester, 'old-password', 'new-password', 'new-passwore');
      await submit(tester);
      expect(find.text('The two new passwords do not match'), findsOneWidget);
      expect(sent, isEmpty);

      await fill(tester, 'old-password', 'old-password');
      await submit(tester);
      expect(find.text('Choose a password different from your current one'), findsOneWidget);
      expect(sent, isEmpty);
    });

    testWidgets('an error goes away when its field is typed in again', (tester) async {
      await show(tester);
      await submit(tester);
      expect(find.text('Enter your current password'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('password-current')), 'o');
      await tester.pump();
      expect(find.text('Enter your current password'), findsNothing);
    });

    testWidgets('changes the password as typed, then empties the fields and says so', (tester) async {
      await show(tester);
      await fill(tester, 'old password', 'new pass word');
      await submit(tester);
      // Sent exactly as typed: a space inside a password is part of it.
      expect(sent, [('old password', 'new pass word')]);
      expect(find.text(ChangePasswordScreen.changed), findsOneWidget);
      for (final key in ['password-current', 'password-new', 'password-again']) {
        expect(typed(tester, key), isEmpty);
      }
    });

    testWidgets('a wrong current password shows the server\'s reason and keeps what was typed',
        (tester) async {
      await show(tester,
          change: (_, __) async => throw refusal(400, 'Your current password is not right.'));
      await fill(tester, 'wrong-one', 'new-password');
      await submit(tester);
      expect(find.text('Your current password is not right.'), findsOneWidget);
      expect(find.text(ChangePasswordScreen.changed), findsNothing);
      expect(typed(tester, 'password-new'), 'new-password');

      // The line goes once the rider starts correcting.
      await tester.enterText(find.byKey(const Key('password-current')), 'another');
      await tester.pump();
      expect(find.text('Your current password is not right.'), findsNothing);
    });

    testWidgets('too many tries reads in plain words, whichever limit said so', (tester) async {
      await show(tester,
          change: (_, __) async => throw refusal(429, 'ThrottlerException: Too Many Requests'));
      await fill(tester, 'old-password', 'new-password');
      await submit(tester);
      expect(find.text(tooManyTriesMessage), findsOneWidget);
      expect(find.textContaining('ThrottlerException'), findsNothing);

      await show(tester,
          change: (_, __) async => throw refusal(
              429, 'Too many tries. Wait 15 minutes, or use the reset link instead.'));
      await fill(tester, 'old-password', 'new-password');
      await submit(tester);
      expect(find.text('Too many tries. Wait 15 minutes, or use the reset link instead.'),
          findsOneWidget);
    });

    testWidgets('a server that cannot be reached, or gives no reason, still reads plainly',
        (tester) async {
      await show(tester,
          change: (_, __) async => throw DioException(
              requestOptions: RequestOptions(path: '/auth/change-password'),
              type: DioExceptionType.connectionError));
      await fill(tester, 'old-password', 'new-password');
      await submit(tester);
      expect(find.text(serverUnreachableMessage), findsOneWidget);

      await show(tester, change: (_, __) async => throw StateError('boom'));
      await fill(tester, 'old-password', 'new-password');
      await submit(tester);
      expect(find.text(ChangePasswordScreen.failed), findsOneWidget);
    });

    testWidgets('"Forgot it?" emails a reset link and says so', (tester) async {
      var asked = 0;
      await show(tester, sendResetLink: () async {
        asked++;
        return true;
      });
      await tester.tap(find.byKey(const Key('password-reset-link')));
      await tester.pumpAndSettle();
      expect(asked, 1);
      expect(find.text(ChangePasswordScreen.linkSent), findsOneWidget);
    });

    testWidgets('"Forgot it?" says when there is no email, or the link could not be sent',
        (tester) async {
      await show(tester, sendResetLink: () async => false);
      await tester.tap(find.byKey(const Key('password-reset-link')));
      await tester.pumpAndSettle();
      expect(find.text(ChangePasswordScreen.noEmail), findsOneWidget);

      await show(tester, sendResetLink: () async => throw refusal(500));
      await tester.tap(find.byKey(const Key('password-reset-link')));
      await tester.pumpAndSettle();
      expect(find.text(ChangePasswordScreen.linkFailed), findsOneWidget);

      await show(tester, sendResetLink: () async => throw refusal(429));
      await tester.tap(find.byKey(const Key('password-reset-link')));
      await tester.pumpAndSettle();
      expect(find.text(tooManyTriesMessage), findsOneWidget);
    });

    testWidgets('the link is left out where there is no way to send one', (tester) async {
      await show(tester, withLink: false);
      expect(find.text(ChangePasswordScreen.forgot), findsNothing);
    });

    testWidgets('draws in the dark theme too, at a large text size, without overflow',
        (tester) async {
      await show(tester, theme: AppTheme.dark);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark,
        home: MediaQuery(
          data: const MediaQueryData(size: Size(390, 844), textScaler: TextScaler.linear(1.6)),
          child: ChangePasswordScreen(
              source: PasswordSource(change: (_, __) async {}, sendResetLink: () async => true)),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('Account screen', () {
    testWidgets('Change password is the first row and opens the screen', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: AccountScreen(
          onDeleteAccount: (_) {},
          source: AccountDetailsSource(
            load: () async => const AccountInfo(),
            saveEmergencyContact: (_) async => const AccountInfo(),
          ),
          passwords: PasswordSource(change: (_, __) async {}),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text(ChangePasswordScreen.rowNote), findsOneWidget);
      expect(tester.getCenter(find.text('Change password')).dy,
          lessThan(tester.getCenter(find.text('Emergency contact')).dy));

      await tester.tap(find.byKey(const Key('account-change-password')));
      await tester.pumpAndSettle();
      expect(find.byType(ChangePasswordScreen), findsOneWidget);
    });
  });

  group('Forgot password sheet', () {
    late List<String> asked;

    Future<void> open(
      WidgetTester tester, {
      String initialEmail = '',
      Future<void> Function(String)? send,
      ThemeData? theme,
    }) async {
      asked = [];
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: theme ?? AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showForgotPasswordSheet(context,
                  initialEmail: initialEmail,
                  send: send ??
                      (email) async {
                        asked.add(email);
                      }),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Future<void> send(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('forgot-send')));
      await tester.pumpAndSettle();
    }

    testWidgets('starts from the email already typed on the sign-in screen', (tester) async {
      await open(tester, initialEmail: 'rider@flettra.test');
      expect(find.text('Reset your password'), findsOneWidget);
      expect(find.text('rider@flettra.test'), findsOneWidget);
      // Still named once it is filled in, on screen and for a screen reader.
      expect(find.text('Email'), findsOneWidget);
      expect(find.bySemanticsLabel('Email'), findsOneWidget);
    });

    testWidgets('asks for a real email before sending anything', (tester) async {
      await open(tester);
      await send(tester);
      expect(find.text('Enter your email'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('forgot-email-field')), 'rider');
      await send(tester);
      expect(find.text('Enter a valid email address'), findsOneWidget);
      expect(asked, isEmpty);
    });

    testWidgets('sends the trimmed email, then says to check it without saying whether it is known',
        (tester) async {
      await open(tester);
      await tester.enterText(find.byKey(const Key('forgot-email-field')), ' rider@flettra.test ');
      await send(tester);
      expect(asked, ['rider@flettra.test']);
      expect(find.text(ForgotPasswordSheet.sentTitle), findsOneWidget);
      expect(find.text(ForgotPasswordSheet.sentNote), findsOneWidget);
      expect(find.byKey(const Key('forgot-email-field')), findsNothing);

      await tester.tap(find.byKey(const Key('forgot-done')));
      await tester.pumpAndSettle();
      expect(find.text(ForgotPasswordSheet.sentTitle), findsNothing);
    });

    testWidgets('says so when the link could not be sent, and can be tried again', (tester) async {
      var tries = 0;
      await open(tester, initialEmail: 'rider@flettra.test', send: (_) async {
        tries++;
        if (tries == 1) throw refusal(429);
        if (tries == 2) throw refusal(500);
      });
      await send(tester);
      expect(find.text(tooManyTriesMessage), findsOneWidget);
      await send(tester);
      expect(find.text(ForgotPasswordSheet.failed), findsOneWidget);
      await send(tester);
      expect(find.text(ForgotPasswordSheet.sentTitle), findsOneWidget);
    });

    testWidgets('draws in the dark theme', (tester) async {
      await open(tester, theme: AppTheme.dark);
      expect(tester.takeException(), isNull);
      expect(find.text('Send reset link'), findsOneWidget);
    });
  });
}
