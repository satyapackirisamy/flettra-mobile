import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flettra_mobile/src/app.dart';
import 'package:flettra_mobile/src/screens/login_screen.dart';
import 'package:flettra_mobile/src/screens/onboarding_screen.dart';
import 'package:flettra_mobile/src/screens/registration_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/session.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/widgets/launch/launch_splash.dart';
import 'package:flettra_mobile/src/widgets/launch/riding_window.dart';
import 'package:flettra_mobile/src/widgets/motion.dart';

/// The launch sequence ("logo drops and splashes", splash-login-spec.md),
/// driven with fake time.

const _localAuth = MethodChannel('plugins.flutter.io/local_auth');
const _linkChannels = [
  MethodChannel('com.llfbandit.app_links/messages'),
  MethodChannel('com.llfbandit.app_links/events'),
];

/// Seconds since the launch timeline's first tick.
class _Clock {
  _Clock(this.tester);
  final WidgetTester tester;
  double now = 0;

  Future<void> to(double seconds) async {
    assert(seconds >= now);
    await tester.pump(
        Duration(microseconds: ((seconds - now) * 1e6).round()));
    now = seconds;
  }
}

/// A 390 × 844 phone at 3x with a 20 pt status bar, which puts the header
/// logo exactly where the mockup has it (24, 44).
void _phone(WidgetTester tester, {double top = 20}) {
  tester.view.physicalSize = const Size(390, 844) * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(top: top * 3, bottom: 34 * 3);
  addTearDown(tester.view.reset);
}

Future<_Clock> _pumpLogin(
  WidgetTester tester, {
  bool launch = true,
  ThemeData? theme,
  double top = 20,
}) async {
  _phone(tester, top: top);
  await tester.pumpWidget(MaterialApp(
    theme: theme ?? AppTheme.light,
    home: LoginScreen(launch: launch),
  ));
  // The first tick of the timeline: t = 0.
  await tester.pump();
  return _Clock(tester);
}

Finder get _logo => find
    .descendant(
        of: find.byType(LaunchLogo), matching: find.byType(RepaintBoundary))
    .first;

void _expectLogo(WidgetTester tester, Offset centre, double w, double h,
    {String? at}) {
  final rect = tester.getRect(_logo);
  expect(rect.center.dx, moreOrLessEquals(centre.dx, epsilon: 0.5),
      reason: 'x at $at');
  expect(rect.center.dy, moreOrLessEquals(centre.dy, epsilon: 0.5),
      reason: 'y at $at');
  expect(rect.width, moreOrLessEquals(w, epsilon: 0.5), reason: 'w at $at');
  expect(rect.height, moreOrLessEquals(h, epsilon: 0.5), reason: 'h at $at');
}

Finder _pieceOf(Finder content) => find
    .ancestor(of: content, matching: find.byType(LaunchPiece))
    .first;

double _opacity(WidgetTester tester, Finder piece) => tester
    .widget<Opacity>(
        find.descendant(of: piece, matching: find.byType(Opacity)).first)
    .opacity;

bool _hasFocus(WidgetTester tester, Finder field) => tester
    .widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)))
    .focusNode
    .hasFocus;

/// The pieces of the page, in the order the spec lists their arrival.
Map<String, (Finder, double)> _pieces({required bool biometric}) => {
      'header text': (find.text('FLETTRA'), 3.20),
      'headline': (find.text('Welcome\nback.'), 3.28),
      'tagline': (find.text('Your next adventure awaits  '), 3.36),
      'riding window': (find.byType(RidingWindow), 3.40),
      'card': (
        find
            .descendant(
                of: find.byWidgetPredicate((w) => w is LaunchPiece && w.card),
                matching: find.byType(Container))
            .first,
        3.48
      ),
      'card title': (find.text('Use OTP'), 3.62),
      'email': (find.text('Email Address'), 3.69),
      'password': (find.text('Password'), 3.76),
      'forgot': (find.text('Forgot password?'), 3.83),
      'button': (find.byType(AnswerButton), 3.90),
      'or': (find.text('OR'), 3.97),
      if (biometric)
        'biometric': (find.text('Sign in with Face ID / Fingerprint'), 4.04),
      'create account': (
        find.textContaining('New to Flettra?', findRichText: true),
        biometric ? 4.11 : 4.04
      ),
    };

/// The sequence holding at frame 0: opaque canvas, logo above the screen,
/// every piece hidden.
void _expectFrameZero(WidgetTester tester) {
  expect(find.byType(SplashBackdrop), findsOneWidget);
  final pose =
      tester.renderObject<RenderLaunchLogo>(find.byType(LaunchLogo)).pose;
  expect(pose.toCentre, 1);
  expect(pose.lift, lessThanOrEqualTo(-596));
  for (final text in ['FLETTRA', 'Use OTP', 'Email Address']) {
    expect(
        tester
            .widget<Opacity>(find
                .descendant(
                    of: find
                        .ancestor(
                            of: find.text(text),
                            matching: find.byType(LaunchPiece))
                        .first,
                    matching: find.byType(Opacity))
                .first)
            .opacity,
        0,
        reason: text);
  }
}

/// Pumps a sign-in page that was pushed with a transition until its route
/// has arrived, checking that the sequence waits at frame 0 meanwhile.
/// Returns a clock at the sequence's first tick (t = 0).
Future<_Clock> _arrive(WidgetTester tester) async {
  final route = ModalRoute.of(tester.element(find.byType(LoginScreen)))!;
  var frames = 0;
  while (route.animation!.status != AnimationStatus.completed) {
    _expectFrameZero(tester);
    await tester.pump(const Duration(milliseconds: 16));
    expect(++frames, lessThan(200), reason: 'the route never arrived');
  }
  expect(frames, greaterThan(0), reason: 'there was a transition to wait for');
  // Still frame 0 on the frame the transition completed.
  _expectFrameZero(tester);
  await tester.pump(); // the sequence's first tick
  _expectFrameZero(tester);
  return _Clock(tester);
}

/// Real DM Sans, so the rows measure as on a phone.
Future<void> _loadDmSans() async {
  final loader = FontLoader('DMSans');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/DMSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

/// True when nothing above [content] fades it.
bool _shown(WidgetTester tester, Finder content) => tester
    .widgetList<Opacity>(find.ancestor(of: content, matching: find.byType(Opacity)))
    .every((o) => o.opacity == 1);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadDmSans);

  late List<MethodCall> authCalls;
  var biometrics = false;

  setUp(() {
    biometrics = false;
    authCalls = [];
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_localAuth, (call) async {
      authCalls.add(call);
      return switch (call.method) {
        'getAvailableBiometrics' => biometrics ? <String>['face'] : <String>[],
        'isDeviceSupported' => biometrics,
        'authenticate' => false,
        _ => null,
      };
    });
    for (final channel in _linkChannels) {
      messenger.setMockMethodCallHandler(channel, (call) async => null);
    }
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_localAuth, null);
    for (final channel in _linkChannels) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    ApiService.debugAdapter = null;
  });

  group('timeline', () {
    test('the logo follows the spec table', () {
      LogoPose p(double t) => LaunchTimeline.logo(t);
      expect(p(0).toCentre, 1);
      expect(p(0).lift, -596);
      expect(p(0).scaleX, 2.6);
      expect(p(0.55).lift, moreOrLessEquals(0));
      expect(p(0.68).lift, moreOrLessEquals(10));
      expect(p(0.68).scaleX, moreOrLessEquals(3.1));
      expect(p(0.68).scaleY, moreOrLessEquals(2.1));
      expect(p(0.95).lift, moreOrLessEquals(-6));
      expect(p(0.95).scaleX, moreOrLessEquals(2.45));
      expect(p(0.95).scaleY, moreOrLessEquals(2.8));
      expect(p(1.25).lift, 0);
      expect(p(2.0).scaleX, 2.6);
      expect(p(3.4).isRest, isTrue);
      // Accelerating fall: less than half the way at half the time.
      expect(p(0.275).lift, lessThan(-596 / 2));
    });

    test('pool, rings, droplets and canvas keep their times', () {
      expect(LaunchTimeline.pool(0.5).scale, 0);
      expect(LaunchTimeline.pool(0.95).scale, moreOrLessEquals(1.25));
      expect(LaunchTimeline.pool(2.0).scale, moreOrLessEquals(1.1));
      expect(LaunchTimeline.pool(3.3).scale, 0);
      expect(LaunchTimeline.ring(0.5).opacity, 0);
      expect(LaunchTimeline.ring(1.0).scale, greaterThan(0.3));
      expect(LaunchTimeline.ring(1.71).opacity, 0);
      expect(LaunchTimeline.ring(0.70, delay: 0.18).opacity, 0);
      expect(LaunchTimeline.droplet(0.59).opacity, greaterThan(0));
      expect(LaunchTimeline.droplet(1.2).opacity, 1);
      expect(LaunchTimeline.droplet(1.6).opacity, 0);
      expect(LaunchTimeline.droplets, hasLength(16));
      expect(LaunchTimeline.backgroundOpacity(2.7), 1);
      expect(LaunchTimeline.backgroundOpacity(2.95), moreOrLessEquals(0.5));
      expect(LaunchTimeline.backgroundOpacity(3.2), 0);
    });

    test('the drift goes up 6 pt and back, out of phase', () {
      expect(LaunchTimeline.drift(0, 4.2), 0);
      expect(LaunchTimeline.drift(2.1, 4.2), moreOrLessEquals(-6));
      expect(LaunchTimeline.drift(4.2, 4.2), moreOrLessEquals(0));
      expect(LaunchTimeline.drift(0, 5.0, lead: 1.6),
          isNot(moreOrLessEquals(0)));
    });
  });

  group('splash', () {
    testWidgets('the logo drops, squashes, rebounds and flies to the header',
        (tester) async {
      final clock = await _pumpLogin(tester);
      const rest = Offset(46, 66); // the mockup's 24, 44 tile
      const centre = Offset(195, 422);
      expect(find.byType(SplashBackdrop), findsOneWidget);

      _expectLogo(tester, centre - const Offset(0, 596), 44 * 2.6, 44 * 2.6,
          at: '0.00');
      await clock.to(0.55);
      _expectLogo(tester, centre, 44 * 2.6, 44 * 2.6, at: '0.55');
      await clock.to(0.68);
      _expectLogo(tester, centre + const Offset(0, 10), 44 * 3.1, 44 * 2.1,
          at: '0.68');
      await clock.to(0.95);
      _expectLogo(tester, centre - const Offset(0, 6), 44 * 2.45, 44 * 2.8,
          at: '0.95');
      await clock.to(1.25);
      _expectLogo(tester, centre, 44 * 2.6, 44 * 2.6, at: '1.25');
      await clock.to(2.5);
      _expectLogo(tester, centre, 44 * 2.6, 44 * 2.6, at: '2.50');
      await clock.to(3.0);
      final mid = tester.getRect(_logo);
      expect(mid.center.dx, inExclusiveRange(rest.dx, centre.dx));
      await clock.to(3.4);
      _expectLogo(tester, rest, 44, 44, at: '3.40');

      // It is the header's own logo, resting where the header lays it out.
      final header = tester.getTopLeft(find.byType(LaunchLogo));
      expect(header, const Offset(24, 44));
      await clock.to(5.0);
      await tester.pump();
    });

    testWidgets('the flight is measured from wherever the header lands',
        (tester) async {
      final clock = await _pumpLogin(tester, top: 47);
      const rest = Offset(46, 47 + 24 + 22.0);
      await clock.to(0.55);
      _expectLogo(tester, const Offset(195, 422), 114.4, 114.4, at: '0.55');
      await clock.to(3.4);
      _expectLogo(tester, rest, 44, 44, at: '3.40');
      await clock.to(5.0);
    });

    testWidgets('the page is hidden until 2.7 s, then arrives in order',
        (tester) async {
      final clock = await _pumpLogin(tester);
      final pieces = _pieces(biometric: false).entries.toList();

      for (final e in pieces) {
        final piece = _pieceOf(e.value.$1);
        expect(piece, findsOneWidget, reason: e.key);
        expect(tester.widget<LaunchPiece>(piece).at,
            moreOrLessEquals(e.value.$2), reason: e.key);
      }

      for (final t in [0.0, 1.0, 2.0, 2.7, 3.19]) {
        await clock.to(t);
        for (final e in pieces) {
          expect(_opacity(tester, _pieceOf(e.value.$1)), 0,
              reason: '${e.key} at $t');
        }
      }

      for (var i = 0; i < pieces.length; i++) {
        final start = pieces[i].value.$2;
        await clock.to(start + 0.03);
        expect(_opacity(tester, _pieceOf(pieces[i].value.$1)), greaterThan(0),
            reason: '${pieces[i].key} has started');
        for (final later in pieces.skip(i + 1)) {
          if (later.value.$2 > start + 0.03) {
            expect(_opacity(tester, _pieceOf(later.value.$1)), 0,
                reason: '${later.key} waits for ${pieces[i].key}');
          }
        }
      }

      await clock.to(4.8);
      for (final e in pieces) {
        expect(_opacity(tester, _pieceOf(e.value.$1)), 1, reason: e.key);
      }
      await clock.to(5.0);
    });

    testWidgets('with Face ID set up, its button arrives before the link',
        (tester) async {
      biometrics = true;
      FlutterSecureStorage.setMockInitialValues({'saved_email': 'a@b.co'});
      final clock = await _pumpLogin(tester);
      await clock.to(0.1);
      for (final e in _pieces(biometric: true).entries) {
        expect(tester.widget<LaunchPiece>(_pieceOf(e.value.$1)).at,
            moreOrLessEquals(e.value.$2),
            reason: e.key);
      }
      await clock.to(5.0);
    });

    testWidgets('the form cannot be touched before the fade, and can after',
        (tester) async {
      final clock = await _pumpLogin(tester);
      final email = find.byType(TextField).first;

      await clock.to(2.0);
      await tester.tap(email, warnIfMissed: false);
      await tester.pump();
      expect(_hasFocus(tester, email), isFalse);
      // Not even by asking for it.
      tester
          .widget<EditableText>(
              find.descendant(of: email, matching: find.byType(EditableText)))
          .focusNode
          .requestFocus();
      await tester.pump();
      expect(_hasFocus(tester, email), isFalse);

      await clock.to(4.8);
      await tester.tap(email);
      await tester.pump();
      expect(_hasFocus(tester, email), isTrue);
      await tester.enterText(email, 'rider@example.com');
      expect(find.text('rider@example.com'), findsOneWidget);
      await clock.to(5.0);
    });

    testWidgets('the splash layers are gone once it has played',
        (tester) async {
      final clock = await _pumpLogin(tester);
      final email = find.byType(TextField).first;
      await clock.to(4.0);
      await tester.tap(email, warnIfMissed: false);
      await clock.to(4.9);
      await tester.pump();
      expect(find.byType(SplashBackdrop), findsNothing);
      expect(
          tester.renderObject<RenderLaunchLogo>(find.byType(LaunchLogo))
              .pose
              .isRest,
          isTrue);
      // Focus taken during the arrival survives the splash going away.
      expect(_hasFocus(tester, email), isTrue);
      // Only the ambient motion keeps running.
      expect(tester.hasRunningAnimations, isTrue);
    });

    testWidgets('opening it with launch again plays it again',
        (tester) async {
      var clock = await _pumpLogin(tester);
      await clock.to(5.0);
      await tester.pump();
      expect(find.byType(SplashBackdrop), findsNothing);

      await tester.pumpWidget(const SizedBox());
      clock = await _pumpLogin(tester);
      expect(find.byType(SplashBackdrop), findsOneWidget);
      _expectLogo(tester, const Offset(195, 422 - 596.0), 114.4, 114.4,
          at: '0.00, second time');
      await clock.to(0.55);
      _expectLogo(tester, const Offset(195, 422), 114.4, 114.4,
          at: '0.55, second time');
      await clock.to(5.0);
    });

    testWidgets('a plain visit has the page in place, ambient motion on',
        (tester) async {
      final clock = await _pumpLogin(tester, launch: false);
      expect(find.byType(SplashBackdrop), findsNothing);
      for (final e in _pieces(biometric: false).entries) {
        expect(_shown(tester, e.value.$1), isTrue,
            reason: '${e.key} is simply in place');
      }
      expect(
          tester.renderObject<RenderLaunchLogo>(find.byType(LaunchLogo))
              .pose
              .isRest,
          isTrue);
      final email = find.byType(TextField).first;
      await tester.tap(email);
      await tester.pump();
      expect(_hasFocus(tester, email), isTrue);
      final before = tester.getTopLeft(find.text('Welcome\nback.'));
      await clock.to(2.1);
      expect(tester.getTopLeft(find.text('Welcome\nback.')).dy,
          lessThan(before.dy));
    });

    testWidgets('"Sign in" from registration does not replay it',
        (tester) async {
      _phone(tester);
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.light, home: const RegistrationScreen()));
      await tester.pump();
      final link =
          find.textContaining('Already have an account?', findRichText: true);
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pump();
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byType(SplashBackdrop), findsNothing);
      }
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(_shown(tester, find.text('FLETTRA')), isTrue);
    });

    testWidgets('only the headings and the riding window move afterwards',
        (tester) async {
      final clock = await _pumpLogin(tester);
      await clock.to(4.8);
      Map<String, Offset> where() => {
            'headline': tester.getTopLeft(find.text('Welcome\nback.')),
            'title': tester.getTopLeft(find.text('Sign In').first),
            'window': tester.getTopLeft(find.byType(RidingWindow)),
            'email': tester.getTopLeft(find.byType(TextField).first),
            'password': tester.getTopLeft(find.byType(TextField).last),
            'button': tester.getTopLeft(find.byType(AnswerButton)),
            'forgot': tester.getTopLeft(find.text('Forgot password?')),
            'toggle': tester.getTopLeft(find.text('Use OTP')),
            'tagline':
                tester.getTopLeft(find.text('Your next adventure awaits  ')),
            'logo': tester.getTopLeft(_logo),
          };
      final a = where();
      await clock.to(6.0);
      final b = where();
      for (final key in ['headline', 'title', 'window']) {
        expect(a[key], isNot(b[key]), reason: '$key floats');
        expect((a[key]! - b[key]!).dx, 0);
        expect((a[key]! - b[key]!).distance, lessThanOrEqualTo(6.01));
      }
      for (final key in [
        'email', 'password', 'button', 'forgot', 'toggle', 'tagline', 'logo'
      ]) {
        expect(b[key], a[key], reason: '$key stays still');
      }
    });

    testWidgets('the riding window sits right of the headline, centred on it',
        (tester) async {
      final clock = await _pumpLogin(tester, launch: false);
      final window = tester.getRect(find.byType(RidingWindow));
      final headline = tester.getRect(find.text('Welcome\nback.'));
      expect(window.size, const Size(108, 108));
      expect(window.right, 390 - 24);
      expect(window.center.dy, moreOrLessEquals(headline.center.dy, epsilon: 6.01));
      expect(window.left, greaterThan(headline.right));
      // About where the mockup has it (top 96 pt).
      expect(window.top, moreOrLessEquals(96, epsilon: 10));
      await clock.to(1.0);
    });

    testWidgets('the riding window says what it shows', (tester) async {
      final handle = tester.ensureSemantics();
      final clock = await _pumpLogin(tester, launch: false);
      expect(find.bySemanticsLabel(RidingWindow.semanticsLabel), findsOneWidget);
      await clock.to(1.0);
      handle.dispose();
    });

    testWidgets('in Nightshift the light canvas fades into the dark page',
        (tester) async {
      final clock = await _pumpLogin(tester, theme: AppTheme.dark);
      expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          FlettraColors.dark.surface);
      expect(tester.widget<SplashBackdrop>(find.byType(SplashBackdrop)).darkPage,
          isTrue);
      await clock.to(5.0);
      await tester.pump();
      expect(find.byType(SplashBackdrop), findsNothing);
    });

    testWidgets('in Daylight the page is the launch canvas colour',
        (tester) async {
      final clock = await _pumpLogin(tester);
      expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          LaunchColors.background);
      await clock.to(5.0);
    });
  });

  group('reduce motion', () {
    testWidgets('no splash, a short cross-fade, then nothing moves',
        (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

      await _pumpLogin(tester);
      expect(find.byType(SplashBackdrop), findsNothing);
      for (final e in _pieces(biometric: false).entries) {
        expect(_shown(tester, e.value.$1), isTrue, reason: e.key);
      }
      expect(
          tester.renderObject<RenderLaunchLogo>(find.byType(LaunchLogo))
              .pose
              .isRest,
          isTrue);
      expect(tester.getTopLeft(find.byType(LaunchLogo)), const Offset(24, 44));

      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.hasRunningAnimations, isFalse);
      final headline = tester.getTopLeft(find.text('Welcome\nback.'));
      await tester.pump(const Duration(seconds: 3));
      expect(tester.getTopLeft(find.text('Welcome\nback.')), headline);
      final painter = tester
          .widget<CustomPaint>(find.descendant(
              of: find.byType(RidingWindow),
              matching: find.byType(CustomPaint)))
          .painter as RidingWindowPainter;
      expect(painter.still, isTrue);
      await tester.pumpAndSettle();
    });
  });

  group('the form behaves as before', () {
    Future<void> landed(WidgetTester tester) async {
      final clock = await _pumpLogin(tester);
      await clock.to(4.9);
      await tester.pump();
    }

    testWidgets('sign in asks for the email first', (tester) async {
      await landed(tester);
      await tester.tap(find.byType(AnswerButton));
      await tester.pump();
      expect(find.text('Please enter your email address'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(tester.state<AnswerButtonState>(find.byType(AnswerButton)).phase,
          AnswerPhase.idle);
    });

    testWidgets('then for the password', (tester) async {
      await landed(tester);
      await tester.enterText(find.byType(TextField).first, 'a@b.co');
      await tester.tap(find.byType(AnswerButton));
      await tester.pump();
      expect(find.text('Please enter your password'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('the OTP toggle swaps the password for a code',
        (tester) async {
      await landed(tester);
      expect(find.text('Welcome\nback.'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(2));
      await tester.tap(find.text('Use OTP'));
      await tester.pump();
      expect(find.text('Use Password'), findsOneWidget);
      expect(find.text('Send Code'), findsOneWidget);
      expect(find.text("We'll send a code to your email."), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Welcome\nback.'), findsOneWidget);
      await tester.tap(find.text('Use Password'));
      await tester.pump();
      expect(find.byType(TextField), findsNWidgets(2));
    });

    testWidgets('the biometric button asks the device', (tester) async {
      biometrics = true;
      FlutterSecureStorage.setMockInitialValues({'saved_email': 'a@b.co'});
      await landed(tester);
      final button = find.text('Sign in with Face ID / Fingerprint');
      expect(button, findsOneWidget);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      final auth = authCalls.where((c) => c.method == 'authenticate');
      expect(auth, hasLength(1));
      expect((auth.single.arguments as Map)['localizedReason'],
          'Sign in to Flettra');
    });

    testWidgets('no biometric button without saved credentials',
        (tester) async {
      biometrics = true;
      await landed(tester);
      expect(find.text('Sign in with Face ID / Fingerprint'), findsNothing);
    });

    testWidgets('"Create account" opens registration', (tester) async {
      await landed(tester);
      final link = find.textContaining('New to Flettra?', findRichText: true);
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RegistrationScreen), findsOneWidget);
    });
  });

  group('launch gate', () {
    testWidgets('a signed-out launch starts on the plain canvas, then the '
        'carousel', (tester) async {
      _phone(tester);
      await tester.pumpWidget(const FlettraApp());
      // First frame: the launch screen's colour and nothing else.
      expect(find.byType(BikeLoader), findsNothing);
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          LaunchColors.background);

      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final intro =
          tester.widget<OnboardingScreen>(find.byType(OnboardingScreen));
      expect(intro.isPostAuth, isFalse);
      expect(find.byType(LoginScreen), findsNothing);
      expect(find.byType(SplashBackdrop), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('"Get Started" plays the sequence from frame 0 once the '
        'transition is done', (tester) async {
      _phone(tester);
      await tester.pumpWidget(const FlettraApp());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Get Started'));
      // The pushed page's first frame is laid out offstage (for heroes).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(LoginScreen), findsOneWidget);

      final clock = await _arrive(tester);
      expect(find.byType(OnboardingScreen), findsNothing);
      _expectLogo(tester, const Offset(195, 422 - 596.0), 114.4, 114.4,
          at: '0.00');
      await clock.to(0.55);
      _expectLogo(tester, const Offset(195, 422), 114.4, 114.4, at: '0.55');
      await clock.to(3.4);
      _expectLogo(tester, const Offset(46, 66), 44, 44, at: '3.40');
      await clock.to(5.0);
      await tester.pump();
      expect(find.byType(SplashBackdrop), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('session expiry lands on a sign-in page that plays',
        (tester) async {
      _phone(tester);
      await tester.pumpWidget(const FlettraApp());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      Session.expired.value++;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(LoginScreen), findsOneWidget);
      final clock = await _arrive(tester);
      await clock.to(0.55);
      _expectLogo(tester, const Offset(195, 422), 114.4, 114.4, at: '0.55');
      await clock.to(5.0);
      await tester.pumpWidget(const SizedBox());
    });

    test('every sign-out opens the playing sign-in page; in-flow links do not',
        () {
      String read(String path) => File(path).readAsStringSync();
      const play = 'LoginScreen(launch: true)';
      final profile = read('lib/src/screens/profile_screen.dart');
      // Sign out (menu), sign out (helper), delete account.
      expect(play.allMatches(profile), hasLength(3));
      expect(profile, isNot(contains('OnboardingScreen(')));
      expect(read('lib/src/screens/admin/admin_dashboard_screen.dart'),
          contains('fadeThroughRoute(const $play)'));
      final app = read('lib/src/app.dart');
      expect(app, contains('fadeThroughRoute(const $play)'),
          reason: 'session expiry');
      expect(app, contains('_Gate.signedOut => const OnboardingScreen()'));
      expect(read('lib/src/screens/onboarding_screen.dart'),
          contains('fadeThroughRoute(const $play)'),
          reason: '"Get Started"');
      final registration = read('lib/src/screens/registration_screen.dart');
      expect(registration, contains('fadeThroughRoute(const LoginScreen())'));
      expect(registration, isNot(contains(play)));
    });

    testWidgets('a signed-in launch keeps its route and shows no splash',
        (tester) async {
      _phone(tester);
      FlutterSecureStorage.setMockInitialValues({
        Session.accessKey: 'access-current',
        Session.refreshKey: 'refresh-0',
      });
      ApiService.debugAdapter = _SignedInServer();

      await tester.pumpWidget(const FlettraApp());
      await tester.pump();
      await tester.pump();
      // Checking the stored session: the bike rides on the launch canvas.
      expect(find.byType(BikeLoader), findsOneWidget);

      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // A new account that has not finished the tutorial goes there, as
      // before; the launch sequence never ran.
      final onboarding =
          tester.widget<OnboardingScreen>(find.byType(OnboardingScreen));
      expect(onboarding.isPostAuth, isTrue);
      expect(find.byType(LoginScreen), findsNothing);
      expect(find.byType(SplashBackdrop), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    });
  });
}

/// Answers the profile request for a signed-in account that has not finished
/// the tutorial.
class _SignedInServer implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return ResponseBody.fromString(
      jsonEncode({
        'success': true,
        'data': {'id': 'u1', 'role': 'user', 'onboardingCompleted': false},
        'timestamp': 'now',
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
