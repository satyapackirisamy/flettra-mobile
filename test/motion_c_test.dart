import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/login_screen.dart';
import 'package:flettra_mobile/src/screens/otp_verification_screen.dart';
import 'package:flettra_mobile/src/screens/registration_screen.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/common_fab.dart';
import 'package:flettra_mobile/src/widgets/motion.dart';
import 'package:flettra_mobile/src/widgets/network_image_widget.dart';

/// Motion pass, builder C: the sign-in buttons, the create button's turn and
/// the image fade. Nothing here reaches a server: every case stops at a check
/// the screen makes before any call.
/// Real DM Sans, so rows are measured at a phone's widths rather than the
/// test font's.
Future<void> _loadDmSans() async {
  final loader = FontLoader('DMSans');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/DMSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

Future<void> _pump(WidgetTester tester, Widget home,
    {bool reduceMotion = false, bool settle = true}) async {
  tester.view.physicalSize = const Size(390, 844) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: child!,
    ),
    home: home,
  ));
  // The sign-in page floats its headings and rides its window for as long as
  // it is open, so it never settles; give it a second instead.
  settle
      ? await tester.pumpAndSettle()
      : await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(_loadDmSans);

  group('sign in', () {
    testWidgets('the primary button is an AnswerButton that settles back '
        'with the existing message when a field is missing', (tester) async {
      await _pump(tester, const LoginScreen(), settle: false);

      final button = find.byType(AnswerButton);
      expect(button, findsOneWidget);
      expect(find.text('Sign In'), findsWidgets);

      await tester.tap(button);
      await tester.pump();
      expect(find.text('Please enter your email address'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(tester.state<AnswerButtonState>(button).phase, AnswerPhase.idle);
    });

    testWidgets('a missing password keeps its message too', (tester) async {
      await _pump(tester, const LoginScreen(), settle: false);
      await tester.enterText(find.byType(TextField).first, 'rider@example.com');
      await tester.tap(find.byType(AnswerButton));
      await tester.pump();
      expect(find.text('Please enter your password'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('create account', () {
    testWidgets('an empty form does not call out, and the button settles',
        (tester) async {
      await _pump(tester, const RegistrationScreen());
      final button = find.byType(AnswerButton);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(tester.state<AnswerButtonState>(button).phase, AnswerPhase.idle);
    });
  });

  group('verify code', () {
    testWidgets('a short code keeps its message and the button settles',
        (tester) async {
      await _pump(tester, const OtpVerificationScreen(identifier: 'a@b.co'));
      final button = find.byType(AnswerButton);
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pump();
      expect(find.text('Please enter valid 6-digit code'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.state<AnswerButtonState>(button).phase, AnswerPhase.idle);
    });
  });

  group('create button', () {
    double turns(WidgetTester tester) => tester
        .widget<AnimatedRotation>(find.descendant(
            of: find.byType(CommonFab), matching: find.byType(AnimatedRotation)))
        .turns;

    testWidgets('the plus turns a quarter-half while the sheet is open',
        (tester) async {
      await _pump(
          tester, const Scaffold(body: Center(child: CommonFab())));
      expect(turns(tester), 0);

      await tester.tap(find.byType(CommonFab));
      await tester.pumpAndSettle();
      expect(find.text('Create'), findsWidgets);
      expect(turns(tester), 0.125);

      // Dismiss the sheet by tapping the scrim.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(turns(tester), 0);
    });
  });

  group('network image', () {
    testWidgets('fades in over 200 ms and clears its placeholder as fast',
        (tester) async {
      await _pump(tester,
          const SafeNetworkImage(url: 'https://example.com/a.jpg', width: 52));
      final image =
          tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
      expect(image.fadeInDuration, const Duration(milliseconds: 200));
      expect(image.fadeOutDuration, const Duration(milliseconds: 200));
    });

    testWidgets('does not fade under reduced motion', (tester) async {
      await _pump(
          tester, const SafeNetworkImage(url: 'https://example.com/a.jpg'),
          reduceMotion: true);
      final image =
          tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
      expect(image.fadeInDuration, Duration.zero);
      expect(image.fadeOutDuration, Duration.zero);
    });
  });
}
