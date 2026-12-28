import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'screens/login_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/main_screen.dart';
import 'screens/must_update_screen.dart';
import 'screens/admin/admin_dashboard_screen.dart';
import 'services/api_service.dart';
import 'services/app_update.dart';
import 'services/auth_service.dart';
import 'services/deep_link_service.dart';
import 'services/push_service.dart';
import 'services/session.dart';
import 'theme/app_theme.dart';
import 'theme/app_typography.dart';
import 'theme/flettra_colors.dart';
import 'theme/theme_controller.dart';
import 'widgets/launch/launch_timeline.dart' show LaunchColors;
import 'widgets/motion.dart';

class FlettraApp extends StatefulWidget {
  const FlettraApp({super.key});

  @override
  State<FlettraApp> createState() => _FlettraAppState();
}

class _FlettraAppState extends State<FlettraApp> {
  /// Deep links arrive before any screen exists, so navigation for them has to
  /// go through a key rather than a BuildContext.
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  /// Coming back to the app after a while is the same situation as opening
  /// it: the server may have gone to sleep in the meantime.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () {
      ApiService.warmUp();
      // A new version may have come out while the app was away.
      unawaited(AppUpdate.instance.check(force: false));
    });
    DeepLinkService.instance
      ..attach(_navigatorKey)
      ..start();
    PushService.instance.attach(_navigatorKey);
    Session.expired.addListener(_onSessionExpired);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    Session.expired.removeListener(_onSessionExpired);
    DeepLinkService.instance.dispose();
    super.dispose();
  }

  /// The server has refused to renew the session, so nothing behind sign-in
  /// can load any more. Go back to the start from wherever the app is, rather
  /// than leaving a row of tabs that can only fail.
  void _onSessionExpired() {
    // The session is already gone, so the server cannot be told; dropping the
    // device token is what stops this account's notifications reaching here.
    unawaited(PushService.instance.stop(tellServer: false));
    _navigatorKey.currentState?.pushAndRemoveUntil(
      fadeThroughRoute(const LoginScreen(launch: true)),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeController,
      builder: (context, mode, _) => MaterialApp(
        title: 'Flettra',
        navigatorKey: _navigatorKey,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: mode,
        // Honour the phone's font-size setting, but bound it. Unbounded Dynamic
        // Type overflows every fixed-height row; ignoring it entirely — which is
        // what the app did before — fails anyone who has turned it up.
        builder: (context, child) {
          // On a near-black canvas, dark status-bar glyphs are invisible. The
          // app shipped with no overlay style at all, which was survivable on
          // white and is not now that dark is the default.
          final isDark = Theme.of(context).brightness == Brightness.dark;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness:
                  isDark ? Brightness.light : Brightness.dark,
              statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
              systemNavigationBarColor: context.c.surfaceSunken,
              systemNavigationBarIconBrightness:
                  isDark ? Brightness.light : Brightness.dark,
            ),
            child: MediaQuery.withClampedTextScaling(
              minScaleFactor: AppTypography.minScale,
              maxScaleFactor: AppTypography.maxScale,
              // Over every screen, signed in or not, while this install is
              // too old to carry on.
              child: UpdateGate(child: child ?? const SizedBox.shrink()),
            ),
          );
        },
        home: const AuthCheck(),
      ),
    );
  }
}

/// Shown while the session is being resolved.
///
/// The first frames ([loader] false, while the stored session is read) are
/// the plain launch canvas in every theme, the same colour as the native
/// launch screen, so a signed-out launch goes straight into the launch
/// sequence with nothing in between. Once a stored session is found and is
/// being checked, the bike rides as before: on the launch canvas in Daylight,
/// on the dark surface in Nightshift so it does not flash white.
class _Splash extends StatelessWidget {
  const _Splash({this.loader = true});

  final bool loader;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor:
          loader && dark ? context.c.surface : LaunchColors.background,
      body: loader ? const Center(child: BikeLoader()) : null,
    );
  }
}

class AuthCheck extends StatefulWidget {
  const AuthCheck({super.key});

  @override
  State<AuthCheck> createState() => _AuthCheckState();
}

/// Where a launch ends up once the stored session has been checked.
/// [checking]: reading the stored session (local, a few ms); [verifying]: a
/// session is stored and the profile is being fetched.
enum _Gate { checking, verifying, signedOut, onboarding, admin, home }

class _AuthCheckState extends State<AuthCheck> {
  final AuthService _authService = AuthService();
  _Gate _gate = _Gate.checking;
  bool _precached = false;

  @override
  void initState() {
    super.initState();
    // Resolved once, here. It used to be started from build(), so every rebuild
    // fetched the profile again and dropped back to the splash.
    _resolve();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Decode the logo now, alongside the session check, so it is ready
    // before it falls into view.
    if (!_precached) {
      _precached = true;
      precacheImage(const AssetImage('assets/branding/logo_mark.png'), context)
          .catchError((Object _) {});
    }
  }

  Future<void> _resolve() async {
    var gate = _Gate.signedOut;
    try {
      if (await _authService.isAuthenticated()) {
        if (mounted) setState(() => _gate = _Gate.verifying);
        gate = await _gateForStoredSession();
      }
    } catch (_) {
      // Storage could not be read: treat as signed out.
    }
    if (mounted) setState(() => _gate = gate);
  }

  Future<_Gate> _gateForStoredSession() async {
    try {
      final user = await _authService.getUser();
      if (user['role']?.toString().toLowerCase() == 'admin') return _Gate.admin;
      if (user['onboardingCompleted'] != true) return _Gate.onboarding;
      return _Gate.home;
    } catch (_) {
      // A stored token is not proof of a session. If the server rejected it and
      // would not renew it, the tokens have been cleared by now — that is a
      // signed-out launch, not a reason to open the main screens. If they are
      // still there, the server just could not be reached; let the person in
      // and let each screen report its own failure.
      return await _authService.isAuthenticated() ? _Gate.home : _Gate.signedOut;
    }
  }

  @override
  Widget build(BuildContext context) {
    // The splash fades into wherever the launch lands instead of cutting.
    return AnimatedSwitcher(
      duration: prefersReducedMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: KeyedSubtree(
        key: ValueKey<_Gate>(_gate),
        child: switch (_gate) {
          _Gate.checking => const _Splash(loader: false),
          _Gate.verifying => const _Splash(),
          _Gate.signedOut => const OnboardingScreen(),
          _Gate.onboarding => const OnboardingScreen(isPostAuth: true),
          _Gate.admin => const AdminDashboardScreen(),
          _Gate.home => const MainScreen(fromLaunch: true),
        },
      ),
    );
  }
}
