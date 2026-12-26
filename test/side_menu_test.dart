import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flettra_mobile/src/screens/buddies_screen.dart';
import 'package:flettra_mobile/src/screens/garage_screen.dart';
import 'package:flettra_mobile/src/screens/login_screen.dart';
import 'package:flettra_mobile/src/screens/my_rides_screen.dart';
import 'package:flettra_mobile/src/screens/profile_screen.dart';
import 'package:flettra_mobile/src/screens/ride_list_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/theme/theme_controller.dart';
import 'package:flettra_mobile/src/widgets/menu/side_menu.dart';
import 'package:flettra_mobile/src/widgets/sliding_segments.dart';

/// The side menu opened from Home's menu button, and the My rides page it
/// leads to. Every request is answered by [_FakeServer]; nothing leaves the
/// test.

String _inDays(int days) =>
    DateTime.now().add(Duration(days: days)).toIso8601String().substring(0, 10);

Map<String, dynamic> _ride(String id, String name,
        {String status = 'scheduled', int inDays = 3, String host = 'me'}) =>
    {
      'id': id,
      'name': name,
      'origin': 'Chennai',
      'destination': 'Pondicherry',
      'departureDate': _inDays(inDays),
      'seatsAvailable': 2,
      'pricePerSeat': '0',
      'transportMode': 'bike',
      'status': status,
      'coverImage': '',
      'driverId': host,
      'driver': {'id': host, 'name': 'Satya Prakash'},
      'passengers': const [],
    };

final _me = {
  'id': 'me',
  'name': 'Satya Prakash',
  'location': 'Chennai, Tamil Nadu',
  'profilePicture': null,
};

/// Answers what the menu and the pages it opens ask for, each answer inside
/// `{success, data}`. Anything else is an empty list.
class _FakeServer implements HttpClientAdapter {
  _FakeServer();

  List<Map<String, dynamic>> myRides = const [];
  List<Map<String, dynamic>> requests = const [];

  /// My rides answers with a server error while this is set.
  bool ridesFail = false;

  /// Every path asked for, in order.
  final List<String> asked = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    asked.add(path);
    if (path == '/users/profile') return _ok(_me);
    if (path == '/rides/my-rides') {
      if (ridesFail) return _json(500, {'message': 'down'});
      return _ok(myRides);
    }
    if (path == '/users/buddies/requests') return _ok(requests);
    return _ok(<dynamic>[]);
  }

  ResponseBody _ok(Object? data) =>
      _json(200, {'success': true, 'data': data, 'timestamp': 'now'});

  ResponseBody _json(int status, Map<String, dynamic> body) =>
      ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}

Future<void> _loadDmSans() async {
  final loader = FontLoader('DMSans');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/DMSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

Future<void> _pump(WidgetTester tester, Widget home,
    {ThemeData? theme}) async {
  tester.view.physicalSize = const Size(390, 844) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: theme ?? AppTheme.light, home: home));
  await tester.pumpAndSettle();
}

/// [home] under an app that follows [themeController], as the real one does,
/// so a change of theme reaches every page that is open.
Future<void> _pumpThemed(WidgetTester tester, Widget home,
    {Size size = const Size(390, 844), double textScale = 1}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ValueListenableBuilder<ThemeMode>(
    valueListenable: themeController,
    builder: (context, mode, _) => MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: mode,
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: app!,
      ),
      home: home,
    ),
  ));
  await tester.pumpAndSettle();
}

/// The tap target of one choice on the menu's theme switch.
Finder _choice(ThemeMode mode) => find.descendant(
    of: find.byType(SideMenuThemeSwitch),
    matching: find.byKey(SlidingSegments.segmentKey(mode)));

bool _isChosen(WidgetTester tester, ThemeMode mode) =>
    tester.widget<Semantics>(_choice(mode)).properties.selected == true;

/// Home, from fixed rides, signed in as [_me].
Widget _home() => RideListScreen(
      previewRides: [_ride('h1', 'Konkan coast loop')],
      previewUser: _me,
    );

/// [text] inside the open menu, not on Home beneath it.
Finder _inMenu(String text) =>
    find.descendant(of: find.byType(SideMenu), matching: find.text(text));

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Menu'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadDmSans);

  late _FakeServer server;

  setUp(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
            .accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    FlutterSecureStorage.setMockInitialValues({'user_id': 'me'});
    SharedPreferences.setMockInitialValues({});
    themeController.value = ThemeController.defaultMode;
    ApiService.wakeRetryPause = Duration.zero;
    PackageInfo.setMockInitialValues(
      appName: 'Flettra',
      packageName: 'com.flettra.app',
      version: '1.0.13',
      buildNumber: '13',
      buildSignature: '',
    );
    server = _FakeServer();
    ApiService.debugAdapter = server;
  });

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
    themeController.value = ThemeController.defaultMode;
  });

  group('side menu', () {
    for (final entry in {'Daylight': AppTheme.light, 'Nightshift': AppTheme.dark}
        .entries) {
      testWidgets('the menu button opens the menu (${entry.key})',
          (tester) async {
        await _pump(tester, _home(), theme: entry.value);

        // The avatar is gone from the header; a round menu button took its place.
        expect(find.byType(SideMenu), findsNothing);
        expect(find.byTooltip('Menu'), findsOneWidget);
        expect(find.byIcon(Icons.menu_rounded), findsOneWidget);

        await _openMenu(tester);

        expect(tester.takeException(), isNull);
        expect(find.byType(SideMenu), findsOneWidget);
        expect(_inMenu('Satya Prakash'), findsOneWidget);
        expect(_inMenu('Chennai'), findsOneWidget);
        expect(_inMenu('View profile'), findsOneWidget);
        expect(_inMenu('Flettra 1.0.13'), findsOneWidget);
      });
    }

    testWidgets('has the three rows and the four quiet ones, and nothing else',
        (tester) async {
      await _pump(tester, _home());
      await _openMenu(tester);

      final rows = tester
          .widgetList<SideMenuRow>(find.byType(SideMenuRow))
          .map((r) => (r.label, r.quiet))
          .toList();
      expect(rows, [
        ('My rides', false),
        ('Buddies', false),
        ('Garage', false),
        ('Theme', true),
        ('Settings', true),
        ('Help and support', true),
        ('Sign out', true),
      ]);
      for (final gone in ['Home', 'Groups', 'Notifications', 'Safety']) {
        expect(find.text(gone), findsNothing);
      }
    });

    testWidgets('the panel is about 80 % wide and sits over the whole app',
        (tester) async {
      await _pump(tester, _home());
      await _openMenu(tester);

      final panel = tester.getRect(find
          .ancestor(of: find.byType(SideMenu), matching: find.byType(Material))
          .first);
      expect(panel.left, 0);
      expect(panel.width, closeTo(312, 0.5));
      expect(panel.height, 844);
    });

    testWidgets('count pills show when there is something to count',
        (tester) async {
      server
        ..myRides = [
          _ride('a', 'Out now', status: 'ongoing', inDays: 0),
          _ride('b', 'Resting tonight', status: 'paused', inDays: -1),
          _ride('c', 'Next week'),
        ]
        ..requests = [
          {'id': 'q1', 'sender': {'id': 'x', 'name': 'Kabir Khan'}},
          {'id': 'q2', 'sender': {'id': 'y', 'name': 'Meera Nair'}},
          {'id': 'q3', 'sender': {'id': 'z', 'name': 'Arun'}},
        ];
      await _pump(tester, _home());
      await _openMenu(tester);

      expect(_inMenu('2 on'), findsOneWidget);
      expect(_inMenu('3 new'), findsOneWidget);
    });

    testWidgets('a ride the rider left is not counted as on the road',
        (tester) async {
      server.myRides = [
        _ride('a', 'Out now', status: 'ongoing', inDays: 0),
        {..._ride('b', 'Left at lunch', status: 'ongoing', inDays: 0), 'youLeft': true},
      ];
      await _pump(tester, _home());
      await _openMenu(tester);
      expect(_inMenu('1 on'), findsOneWidget);
    });

    testWidgets('count pills hide when there is nothing to count',
        (tester) async {
      server.myRides = [_ride('c', 'Next week')];
      await _pump(tester, _home());
      await _openMenu(tester);

      for (final row in tester.widgetList<SideMenuRow>(find.byType(SideMenuRow))) {
        expect(row.badge, isNull, reason: row.label);
      }
      final pill = find.descendant(
          of: find.byType(SideMenu),
          matching: find.textContaining(RegExp(r'^\d+ (on|new)$')));
      expect(pill, findsNothing);
    });

    testWidgets('slides in from the left over 260 ms, as a route that is '
        'not a page', (tester) async {
      TestWidgetsFlutterBinding.instance.platformDispatcher
          .clearAccessibilityFeaturesTestValue();
      await _pump(tester, _home());
      await tester.tap(find.byTooltip('Menu'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      Rect panel() => tester.getRect(find
          .ancestor(of: find.byType(SideMenu), matching: find.byType(Material))
          .first);
      expect(panel().left, lessThan(0));

      await tester.pump(const Duration(milliseconds: 200));
      expect(panel().left, 0);

      // The floating live-map window stays off anything that is not a page.
      final route = ModalRoute.of(tester.element(find.byType(SideMenu)));
      expect(route, isA<SideMenuRoute<void>>());
      expect(route, isNot(isA<PageRoute<dynamic>>()));
      expect(route!.opaque, isFalse);
    });

    testWidgets('a tap on the scrim closes it', (tester) async {
      await _pump(tester, _home());
      await _openMenu(tester);

      await tester.tapAt(const Offset(370, 400));
      await tester.pumpAndSettle();
      expect(find.byType(SideMenu), findsNothing);
    });

    testWidgets('a swipe to the left closes it', (tester) async {
      await _pump(tester, _home());
      await _openMenu(tester);

      await tester.fling(_inMenu('Garage'), const Offset(-200, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.byType(SideMenu), findsNothing);
    });

    testWidgets('system back closes it', (tester) async {
      await _pump(tester, _home());
      await _openMenu(tester);

      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      await nav.maybePop();
      await tester.pumpAndSettle();
      expect(find.byType(SideMenu), findsNothing);
      expect(find.byType(RideListScreen), findsOneWidget);
    });

    final pages = <String, Type>{
      'My rides': MyRidesScreen,
      'Buddies': BuddiesScreen,
      'Garage': GarageScreen,
    };
    for (final entry in pages.entries) {
      testWidgets('"${entry.key}" closes the menu and opens its page',
          (tester) async {
        await _pump(tester, _home());
        await _openMenu(tester);

        await tester.tap(_inMenu(entry.key));
        await tester.pumpAndSettle();

        expect(find.byType(SideMenu), findsNothing);
        expect(find.byType(entry.value), findsOneWidget);
        expect(tester.takeException(), isNull);
        // The Garage page has its own title over the list.
        if (entry.key == 'Garage') {
          expect(
              find.descendant(
                  of: find.byType(AppBar), matching: find.text('Garage')),
              findsOneWidget);
        }

        // Back goes to Home, with the menu shut.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(RideListScreen), findsOneWidget);
        expect(find.byType(SideMenu), findsNothing);
      });
    }

    testWidgets('Settings opens the same sheet as the You page gear',
        (tester) async {
      await _pump(tester, _home());
      await _openMenu(tester);

      await tester.tap(_inMenu('Settings'));
      await tester.pumpAndSettle();

      expect(find.byType(SideMenu), findsNothing);
      expect(find.byType(YouSettingsSheet), findsOneWidget);
      expect(find.text('Account'), findsOneWidget);
    });

    group('sign out', () {
      const storage = FlutterSecureStorage();

      Future<void> askToSignOut(WidgetTester tester) async {
        FlutterSecureStorage.setMockInitialValues({
          'user_id': 'me',
          'jwt_token': 'access',
          'refresh_token': 'refresh',
        });
        await _pump(tester, _home());
        await _openMenu(tester);
        await tester.tap(_inMenu('Sign out'));
        await tester.pumpAndSettle();
      }

      testWidgets('sits below Help and support, in the warning colour',
          (tester) async {
        await _pump(tester, _home());
        await _openMenu(tester);
        final help = tester.getTopLeft(_inMenu('Help and support'));
        final out = tester.getTopLeft(_inMenu('Sign out'));
        expect(out.dy, greaterThan(help.dy));
        final row = tester.widget<SideMenuRow>(find.ancestor(
            of: _inMenu('Sign out'), matching: find.byType(SideMenuRow)));
        expect(row.icon, Icons.logout_rounded);
        expect(row.color, FlettraColors.light.bad);
        final label = tester.widget<Text>(_inMenu('Sign out'));
        expect(label.style?.color, FlettraColors.light.bad);
        final icon = tester.widget<Icon>(find.descendant(
            of: find.byType(SideMenu),
            matching: find.byIcon(Icons.logout_rounded)));
        expect(icon.color, FlettraColors.light.bad);
      });

      testWidgets('closes the menu and asks first; Cancel stays signed in',
          (tester) async {
        await askToSignOut(tester);
        expect(find.byType(SideMenu), findsNothing);
        expect(find.text('Sign out of Flettra?'), findsOneWidget);
        expect(find.widgetWithText(TextButton, 'Cancel'), findsOneWidget);
        expect(find.widgetWithText(TextButton, 'Sign out'), findsOneWidget);

        await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Sign out of Flettra?'), findsNothing);
        expect(find.byType(RideListScreen), findsOneWidget);
        expect(find.byType(LoginScreen), findsNothing);
        expect(server.asked, isNot(contains('/auth/logout')));
        expect(await storage.read(key: 'jwt_token'), 'access');
      });

      testWidgets('confirming signs out and lands on the sign-in page',
          (tester) async {
        await askToSignOut(tester);
        await tester.tap(find.widgetWithText(TextButton, 'Sign out'));
        await tester.pumpAndSettle();

        expect(server.asked, contains('/auth/logout'));
        expect(await storage.read(key: 'jwt_token'), isNull);
        expect(await storage.read(key: 'refresh_token'), isNull);
        final login = tester.widget<LoginScreen>(find.byType(LoginScreen));
        expect(login.launch, isTrue);
        expect(find.byType(RideListScreen), findsNothing);
      });
    });

    testWidgets('the header closes the menu and shows the profile',
        (tester) async {
      var shown = 0;
      await _pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showSideMenu(context,
                    user: _me, onViewProfile: () => shown++),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('View profile'));
      await tester.pumpAndSettle();

      expect(find.byType(SideMenu), findsNothing);
      expect(shown, 1);
    });

    testWidgets('every row is at least 48 tall', (tester) async {
      await _pump(tester, _home());
      await _openMenu(tester);

      for (final row in find.byType(SideMenuRow).evaluate()) {
        expect(tester.getSize(find.byWidget(row.widget)).height,
            greaterThanOrEqualTo(48));
      }
    });
  });

  group('theme switch', () {
    testWidgets('sits under the Theme row, above Settings, with three choices',
        (tester) async {
      await _pumpThemed(tester, _home());
      await _openMenu(tester);

      expect(_inMenu('Theme'), findsOneWidget);
      for (final label in ['Light', 'Dark', 'System']) {
        expect(
            find.descendant(
                of: find.byType(SideMenuThemeSwitch),
                matching: find.text(label)),
            findsOneWidget,
            reason: label);
      }
      // Light and Dark carry a small sun and moon; Auto is words only.
      Finder inSwitch(IconData icon) => find.descendant(
          of: find.byType(SideMenuThemeSwitch), matching: find.byIcon(icon));
      expect(inSwitch(Icons.light_mode_rounded), findsOneWidget);
      expect(inSwitch(Icons.dark_mode_rounded), findsOneWidget);
      expect(
          find.descendant(
              of: find.byType(SideMenuThemeSwitch),
              matching: find.byType(Icon)),
          findsNWidgets(2));

      final row = tester.getRect(find.widgetWithText(SideMenuRow, 'Theme'));
      final control = tester.getRect(find.byType(SideMenuThemeSwitch));
      final settings =
          tester.getRect(find.widgetWithText(SideMenuRow, 'Settings'));
      expect(control.top, greaterThanOrEqualTo(row.bottom));
      expect(settings.top, greaterThanOrEqualTo(control.bottom));
      // Inset to the menu's 16 margin on both sides of the 312 panel.
      expect(control.left, 16);
      expect(control.right, closeTo(296, 0.5));

      // The Theme row names the control; it is not a button itself.
      final theme = tester
          .widget<SideMenuRow>(find.widgetWithText(SideMenuRow, 'Theme'));
      expect(theme.onTap, isNull);
      expect(theme.quiet, isTrue);
    });

    testWidgets('the chosen one is what the app is set to', (tester) async {
      // Nothing stored: the app opens in Daylight.
      await _pumpThemed(tester, _home());
      await _openMenu(tester);
      expect(_isChosen(tester, ThemeMode.light), isTrue);
      expect(_isChosen(tester, ThemeMode.dark), isFalse);
      expect(_isChosen(tester, ThemeMode.system), isFalse);
      expect(
          tester
              .widget<SideMenuRow>(find.widgetWithText(SideMenuRow, 'Theme'))
              .icon,
          Icons.light_mode_outlined);
    });

    testWidgets('opens on Dark, with a moon, for a rider who chose dark',
        (tester) async {
      SharedPreferences.setMockInitialValues({'appearance_mode': 'dark'});
      await tester.runAsync(themeController.load);
      await _pumpThemed(tester, _home());
      await _openMenu(tester);

      expect(_isChosen(tester, ThemeMode.dark), isTrue);
      expect(_isChosen(tester, ThemeMode.light), isFalse);
      expect(
          tester
              .widget<SideMenuRow>(find.widgetWithText(SideMenuRow, 'Theme'))
              .icon,
          Icons.dark_mode_outlined);
    });

    testWidgets('Dark turns the whole app dark, keeps the menu open and is '
        'remembered', (tester) async {
      final haptics = <Object?>[];
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await _pumpThemed(tester, _home());
      await _openMenu(tester);
      haptics.clear();
      Brightness of(Type page) =>
          Theme.of(tester.element(find.byType(page))).brightness;
      expect(of(SideMenu), Brightness.light);
      expect(of(RideListScreen), Brightness.light);

      await tester.tap(_choice(ThemeMode.dark));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(themeController.value, ThemeMode.dark);
      // One selection click for the choice, and nothing else.
      expect(haptics, ['HapticFeedbackType.selectionClick']);
      // Still open, and both it and the page under it changed.
      expect(find.byType(SideMenu), findsOneWidget);
      expect(of(SideMenu), Brightness.dark);
      expect(of(RideListScreen), Brightness.dark);
      expect(_isChosen(tester, ThemeMode.dark), isTrue);
      expect(_isChosen(tester, ThemeMode.light), isFalse);
      expect(
          tester
              .widget<SideMenuRow>(find.widgetWithText(SideMenuRow, 'Theme'))
              .icon,
          Icons.dark_mode_outlined);

      // Stored where the app reads its appearance from at launch.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('appearance_mode'), 'dark');
      final next = ThemeController();
      await next.load();
      expect(next.value, ThemeMode.dark);
    });

    testWidgets('Auto follows the phone, and Light comes back',
        (tester) async {
      await _pumpThemed(tester, _home());
      await _openMenu(tester);

      await tester.tap(_choice(ThemeMode.system));
      await tester.pumpAndSettle();
      expect(themeController.value, ThemeMode.system);
      expect(_isChosen(tester, ThemeMode.system), isTrue);
      expect(find.byType(SideMenu), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('appearance_mode'), 'system');

      // The phone turns dark: the app follows it.
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(find.byType(SideMenu))).brightness,
          Brightness.dark);

      await tester.tap(_choice(ThemeMode.light));
      await tester.pumpAndSettle();
      expect(themeController.value, ThemeMode.light);
      expect(Theme.of(tester.element(find.byType(SideMenu))).brightness,
          Brightness.light);
      expect(prefs.getString('appearance_mode'), 'light');
    });

    testWidgets('the track is a sunken pill 40 tall with an ink thumb, and '
        'every choice is 48 tall to the touch', (tester) async {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        themeController.value = mode;
        await _pumpThemed(tester, _home());
        await _openMenu(tester);
        final c = mode == ThemeMode.dark
            ? FlettraColors.dark
            : FlettraColors.light;

        final track = tester.widget<Container>(find
            .descendant(
                of: find.byType(SideMenuThemeSwitch),
                matching: find.byType(Container))
            .first);
        final box = track.decoration! as BoxDecoration;
        expect(box.color, c.surfaceSunken);
        expect(box.border, Border.all(color: c.rule));
        expect(tester.getSize(find.byWidget(track)).height, 40);

        final thumb = tester.widget<DecoratedBox>(find.descendant(
            of: find.byType(SideMenuThemeSwitch),
            matching: find.byKey(SlidingSegments.thumbKey)));
        expect((thumb.decoration as BoxDecoration).color, c.solid);

        for (final choice in ThemeMode.values) {
          final size = tester.getSize(_choice(choice));
          expect(size.height, greaterThanOrEqualTo(48), reason: '$choice');
          expect(size.width, greaterThanOrEqualTo(44), reason: '$choice');
        }
        final chosen = tester.widget<Text>(find.descendant(
            of: find.byType(SideMenuThemeSwitch),
            matching: find.text(mode == ThemeMode.dark ? 'Dark' : 'Light')));
        expect(chosen.style?.color, c.onSolid);
        expect(chosen.style?.fontWeight, FontWeight.w600);
        final other = tester.widget<Text>(find.descendant(
            of: find.byType(SideMenuThemeSwitch),
            matching: find.text('System')));
        expect(other.style?.color, c.ink2);

        // Close it for the next theme.
        await tester.tapAt(const Offset(370, 400));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('says what each choice is, and which is on', (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpThemed(tester, _home());
      await _openMenu(tester);

      expect(
          tester.getSemantics(_choice(ThemeMode.light)),
          matchesSemantics(
            label: 'Light theme',
            isButton: true,
            isSelected: true,
            hasSelectedState: true,
            isInMutuallyExclusiveGroup: true,
            hasTapAction: true,
          ));
      expect(
          tester.getSemantics(_choice(ThemeMode.system)),
          matchesSemantics(
            label: 'System theme, follows the phone',
            isButton: true,
            hasSelectedState: true,
            isInMutuallyExclusiveGroup: true,
            hasTapAction: true,
          ));
      handle.dispose();
    });

    testWidgets('the menu still fits a small phone at the largest text, and '
        'scrolls to its last line', (tester) async {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        themeController.value = mode;
        await _pumpThemed(tester, _home(),
            size: const Size(320, 568), textScale: 1.3);
        await _openMenu(tester);
        expect(tester.takeException(), isNull, reason: '$mode');

        // Nothing in the switch is cut: it is as wide as the panel allows.
        final control = tester.getRect(find.byType(SideMenuThemeSwitch));
        expect(control.left, 16);
        expect(control.right, closeTo(320 * 0.8 - 16, 0.5));

        await tester.ensureVisible(_inMenu('Flettra 1.0.13'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$mode');
        expect(
            tester.getRect(_inMenu('Flettra 1.0.13')).bottom,
            lessThanOrEqualTo(568));

        await tester.tapAt(const Offset(300, 300));
        await tester.pumpAndSettle();
      }
    });
  });

  group('My rides', () {
    test('sorts rides by the rules Home uses', () {
      expect(myRidesTabOf(_ride('a', 'a', status: 'ongoing', inDays: -2)),
          MyRidesTab.onRoad);
      expect(myRidesTabOf(_ride('b', 'b', status: 'paused', inDays: -1)),
          MyRidesTab.onRoad);
      expect(myRidesTabOf(_ride('c', 'c', inDays: 0)), MyRidesTab.upcoming);
      expect(myRidesTabOf(_ride('d', 'd', inDays: 9)), MyRidesTab.upcoming);
      expect(myRidesTabOf(_ride('e', 'e', status: 'completed', inDays: -3)),
          MyRidesTab.past);
      expect(myRidesTabOf(_ride('f', 'f', status: 'cancelled', inDays: 4)),
          MyRidesTab.past);
      // Its day went by without it starting.
      expect(myRidesTabOf(_ride('g', 'g', inDays: -2)), MyRidesTab.past);
      expect(
          myRidesTabOf({..._ride('h', 'h'), 'adminStatus': 'rejected'}),
          MyRidesTab.past);
    });

    testWidgets('puts each ride in its tab and opens on "On the road"',
        (tester) async {
      server.myRides = [
        _ride('a', 'Out on the coast', status: 'ongoing', inDays: 0),
        _ride('b', 'Hills next week', inDays: 7),
        _ride('c', 'Tomorrow to Mahabs', inDays: 1),
        _ride('d', 'Last month loop', status: 'completed', inDays: -30),
        _ride('e', 'Last week loop', status: 'completed', inDays: -7),
      ];
      await _pump(tester, const MyRidesScreen());

      expect(find.text('My rides'), findsOneWidget);
      expect(find.text('Out on the coast'), findsOneWidget);
      expect(find.text('Hills next week'), findsNothing);

      await tester.tap(find.text('Upcoming'));
      await tester.pumpAndSettle();
      expect(find.text('Out on the coast'), findsNothing);
      // Soonest first.
      expect(tester.getTopLeft(find.text('Tomorrow to Mahabs')).dy,
          lessThan(tester.getTopLeft(find.text('Hills next week')).dy));

      await tester.tap(find.text('Past'));
      await tester.pumpAndSettle();
      expect(find.text('Tomorrow to Mahabs'), findsNothing);
      // Latest first.
      expect(tester.getTopLeft(find.text('Last week loop')).dy,
          lessThan(tester.getTopLeft(find.text('Last month loop')).dy));
    });

    testWidgets('opens on "Upcoming" when nothing is on the road',
        (tester) async {
      server.myRides = [_ride('b', 'Hills next week', inDays: 7)];
      await _pump(tester, const MyRidesScreen());

      expect(find.text('Hills next week'), findsOneWidget);
    });

    testWidgets('every tab has an empty state, and Create ride starts one',
        (tester) async {
      var created = 0;
      await _pump(tester, MyRidesScreen(onCreateRide: () => created++));

      expect(find.text('Plan your next ride'), findsOneWidget);
      await tester.tap(find.text('Create ride'));
      expect(created, 1);

      await tester.tap(find.text('On the road'));
      await tester.pumpAndSettle();
      expect(find.text('No ride on the road'), findsOneWidget);

      await tester.tap(find.text('Past'));
      await tester.pumpAndSettle();
      expect(find.text('No past rides yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed load says so and tries again', (tester) async {
      server
        ..ridesFail = true
        ..myRides = [_ride('b', 'Hills next week', inDays: 7)];
      await _pump(tester, const MyRidesScreen());

      expect(find.text("Couldn't load your rides"), findsOneWidget);

      server.ridesFail = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't load your rides"), findsNothing);
      expect(find.text('Hills next week'), findsOneWidget);
    });
  });
}
