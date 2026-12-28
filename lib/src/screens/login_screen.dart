import 'dart:async';

import 'package:flutter/material.dart';
import '../utils/api_errors.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:local_auth/local_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../services/auth_service.dart';
import 'otp_verification_screen.dart';
import '../widgets/account/account_sheets.dart';
import 'registration_screen.dart';
import 'main_screen.dart';
import 'admin/admin_dashboard_screen.dart';
import '../widgets/motion.dart';
import '../widgets/launch/launch_splash.dart';
import '../widgets/launch/riding_window.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.launch = false});

  /// Plays the launch sequence (the logo drops, splashes and flies into the
  /// header while the page floats in) every time the page is opened this way:
  /// from the intro's "Get Started", and on every sign-out. A plain
  /// `LoginScreen()` (back from registration, for instance) shows the page
  /// already in place.
  final bool launch;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with TickerProviderStateMixin {
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();
  final _authService = AuthService();
  final _localStorage = const FlutterSecureStorage();
  final _localAuth = LocalAuthentication();
  bool _isLoading = false;
  bool _isPasswordLogin = true;
  bool _obscurePassword = true;
  bool _biometricAvailable = false;

  /// The launch sequence's one timeline (4.8 s), while it plays.
  AnimationController? _launch;

  /// The 0.2 s cross-fade that replaces the sequence under reduce motion.
  AnimationController? _fadeIn;

  /// Seconds for the floating headings and the riding window.
  late final AmbientClock _clock = AmbientClock(this);

  /// The splash canvas is up (removed once the sequence has finished).
  bool _splashing = false;
  bool _still = false;
  bool _decided = false;

  /// The route this page arrived on, and its transition while that runs.
  ModalRoute<Object?>? _route;
  Animation<double>? _arrival;

  /// The header logo, which is also the logo that drops and flies.
  final GlobalKey _logoKey = GlobalKey();

  // Brand Colors — Flettra orange palette
  // TODO(theme): these statics predate the token system; read context.c.* at
  // the call site instead of holding colours in static fields.

  @override
  void initState() {
    super.initState();
    _checkBiometricAvailability();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = prefersReducedMotion(context);
    _route = ModalRoute.of(context);
    if (!_decided) {
      _decided = true;
      if (widget.launch) {
        if (_still) {
          _fadeIn = AnimationController(
              vsync: this, duration: const Duration(milliseconds: 200))
            ..forward();
        } else {
          _splashing = true;
          _launch = AnimationController(vsync: this, duration: LaunchTimeline.duration)
            ..addStatusListener((status) {
              if (status == AnimationStatus.completed && mounted) {
                setState(() => _splashing = false);
              }
            });
          _startWhenArrived();
        }
      }
    }
    _clock.running = !_still;
  }

  /// The sequence starts from frame 0 only once the route that brought this
  /// page in has finished its transition (the previous screen has faded to the
  /// plain canvas). Until then the timeline holds at 0: opaque canvas, logo
  /// above the screen, every piece hidden, input gated. No route, or one that
  /// has already arrived: it starts at once.
  void _startWhenArrived() {
    final launch = _launch;
    if (!mounted || launch == null || launch.status != AnimationStatus.dismissed) {
      return;
    }
    final route = _route;
    if (route == null) {
      launch.forward();
      return;
    }
    // A freshly pushed route spends its first frame offstage (for heroes),
    // reporting a finished animation it has not run; look again next frame.
    if (route.offstage) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startWhenArrived());
      return;
    }
    final arrival = route.animation;
    if (arrival == null || arrival.status == AnimationStatus.completed) {
      launch.forward();
      return;
    }
    _arrival = arrival..addStatusListener(_onArrival);
  }

  void _onArrival(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _arrival?.removeStatusListener(_onArrival);
    _arrival = null;
    _startWhenArrived();
  }

  Future<void> _checkBiometricAvailability() async {
    try {
      final canAuth = await _localAuth.canCheckBiometrics;
      final isDeviceSupported = await _localAuth.isDeviceSupported();
      final savedEmail = await _localStorage.read(key: 'saved_email');
      if (mounted) {
        setState(() {
          _biometricAvailable = (canAuth || isDeviceSupported) && savedEmail != null;
        });
      }
    } catch (_) {}
  }

  Future<void> _handleBiometricLogin() async {
    try {
      final authenticated = await _localAuth.authenticate(
        localizedReason: 'Sign in to Flettra',
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
      if (!authenticated || !mounted) return;

      final savedEmail = await _localStorage.read(key: 'saved_email');
      final savedPassword = await _localStorage.read(key: 'saved_password');
      if (savedEmail == null || savedPassword == null) {
        _showSnack('No saved credentials. Please sign in with your password first.');
        return;
      }

      setState(() => _isLoading = true);
      try {
        final user = await _authService.login(savedEmail, savedPassword);
        if (user['id'] != null) await _authService.saveUserId(user['id'].toString());
        if (mounted) {
          final role = user['role']?.toString().toLowerCase();
          if (role == 'admin') {
            Navigator.of(context).pushAndRemoveUntil(
              fadeThroughRoute(const AdminDashboardScreen()),
              (route) => false,
            );
          } else {
            Navigator.of(context).pushAndRemoveUntil(
              fadeThroughRoute(const MainScreen()),
              (route) => false,
            );
          }
        }
      } catch (_) {
        if (mounted) _showSnack('Biometric login failed. Please sign in manually.');
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    } on PlatformException {
      if (mounted) _showSnack('Biometric authentication not available.');
    }
  }

  /// "Forgot password?": asks for the email, starting from what is already
  /// typed here when that is one, and has the server send a reset link.
  void _forgotPassword() {
    final typed = _identifierController.text.trim();
    showForgotPasswordSheet(
      context,
      initialEmail: typed.contains('@') ? typed : '',
      send: _authService.sendPasswordResetLink,
    );
  }

  @override
  void dispose() {
    _arrival?.removeStatusListener(_onArrival);
    _launch?.dispose();
    _fadeIn?.dispose();
    _clock.dispose();
    _identifierController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  /// Runs the sign-in (or sends the code) for the primary button. True when
  /// it went through; on failure the error snackbar is already showing.
  Future<bool> _handleLogin() async {
    final identifier = _identifierController.text.trim();
    if (identifier.isEmpty) {
      _showSnack('Please enter your email address');
      return false;
    }

    if (_isPasswordLogin) {
      final password = _passwordController.text.trim();
      if (password.isEmpty) {
        _showSnack('Please enter your password');
        return false;
      }

      setState(() => _isLoading = true);
      try {
        final user = await _authService.login(identifier, password);
        // Save credentials so biometric login can re-authenticate later
        await _localStorage.write(key: 'saved_email', value: identifier);
        await _localStorage.write(key: 'saved_password', value: password);
        // Persist user ID for offline access (e.g. moderation own-post check)
        if (user['id'] != null) await _authService.saveUserId(user['id'].toString());
        if (mounted) {
          final role = user['role']?.toString().toLowerCase();
          if (role == 'admin') {
            Navigator.of(context).pushAndRemoveUntil(
              fadeThroughRoute(const AdminDashboardScreen()),
              (route) => false,
            );
          } else {
            Navigator.of(context).pushAndRemoveUntil(
              fadeThroughRoute(const MainScreen()),
              (route) => false,
            );
          }
        }
        // This screen is being replaced: the dots carry until it has gone,
        // rather than a tick nobody needs.
        return Completer<bool>().future;
      } catch (e) {
        if (mounted) {
          String msg = 'Login failed. Please check your credentials.';
          if (e is DioException) {
            if (e.response?.statusCode == 401) {
              msg = 'Invalid email or password.';
            } else if (isServerUnreachable(e)) {
              msg = serverUnreachableMessage;
            } else {
              msg = 'Error ${e.response?.statusCode}: ${e.response?.data ?? e.message}';
            }
          } else {
            msg = 'Error: $e';
          }
          _showSnack(msg);
        }
        return false;
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    } else {
      setState(() => _isLoading = true);
      try {
        await _authService.sendOtp(identifier);
        if (mounted) {
          Navigator.of(context).push(
            fadeThroughRoute(OtpVerificationScreen(identifier: identifier),
            ),
          );
        }
        return true;
      } catch (e) {
        if (mounted) {
          _showSnack('Failed to send OTP. Please try again.');
        }
        return false;
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: AppTypography.dmSans(fontSize: 13, fontWeight: FontWeight.w600)),
        backgroundColor: context.c.strong,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Daylight's sign-in page is the launch canvas's own colour, so the splash
    // fading away leaves no edge. Nightshift keeps its surface: there the
    // light canvas fades into the dark page, like lights going down.
    final launch = _launch;
    // The card's contents arrive one after another, in whatever order of
    // them is present (no password in OTP mode, biometric only when set up).
    var item = 0;
    double nextItem() => LaunchTimeline.cardItemAt(item++);

    return Scaffold(
      backgroundColor: dark ? context.c.surface : LaunchColors.background,
      body: LaunchScope(
        timeline: launch,
        clock: _clock,
        still: _still,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_splashing && launch != null)
              SplashBackdrop(
                key: const ValueKey('launch-splash'),
                timeline: launch,
                logo: _logoKey,
                darkPage: dark,
              ),
            KeyedSubtree(
              key: const ValueKey('sign-in-page'),
              child: FadeTransition(
                opacity: _fadeIn ?? kAlwaysCompleteAnimation,
                child: LaunchInputGate(
                  timeline: launch,
                  child: _buildPage(nextItem),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPage(double Function() nextItem) {
    return SafeArea(
          // While the logo falls from above the screen it must not be cut off
          // at the safe area; afterwards the page clips as before.
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            clipBehavior: _splashing ? Clip.none : Clip.hardEdge,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: MediaQuery.of(context).size.height -
                    MediaQuery.of(context).padding.top -
                    MediaQuery.of(context).padding.bottom,
              ),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Header ──────────────────────────────────────────
                    _buildHeader(),

                    // ── Form Card ────────────────────────────────────────
                    Expanded(
                      child: LaunchPiece(
                        at: LaunchTimeline.cardAt,
                        card: true,
                        child: Container(
                        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: context.c.surfaceRaised,
                          borderRadius: BorderRadius.circular(28),
                          boxShadow: [
                            BoxShadow(
                              color: context.c.brand.withOpacity(0.06),
                              blurRadius: 32,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Form Header Row
                            LaunchPiece(
                              at: nextItem(),
                              child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    LaunchDrift(
                                      period: 4.6,
                                      lead: 0.8,
                                      child: Text(
                                        'Sign In',
                                        style: AppTypography.dmSans(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w800,
                                          color: context.c.ink,
                                          height: 1.1,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      // The page headline already says
                                      // "Welcome back." in both modes.
                                      _isPasswordLogin
                                          ? 'Use your email and password.'
                                          : 'We\'ll send a code to your email.',
                                      style: AppTypography.dmSans(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: context.c.ink3,
                                      ),
                                    ),
                                  ],
                                ),
                                _buildToggleChip(),
                              ],
                              ),
                            ),

                            const SizedBox(height: 24),

                            // Email Field
                            LaunchPiece(
                              at: nextItem(),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildInputLabel('Email Address'),
                                  const SizedBox(height: 6),
                                  _buildInputField(
                                    controller: _identifierController,
                                    hint: 'john@example.com',
                                    icon: Icons.mail_outline_rounded,
                                    keyboardType: TextInputType.emailAddress,
                                  ),
                                ],
                              ),
                            ),

                            if (_isPasswordLogin) ...[
                              const SizedBox(height: 16),
                              LaunchPiece(
                                at: nextItem(),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    _buildInputLabel('Password'),
                                    const SizedBox(height: 6),
                                    _buildInputField(
                                      controller: _passwordController,
                                      hint: 'Your password',
                                      icon: Icons.lock_outline_rounded,
                                      isPassword: true,
                                      isObscure: _obscurePassword,
                                      onToggleObscure: () =>
                                          setState(() => _obscurePassword = !_obscurePassword),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              LaunchPiece(
                                at: nextItem(),
                                child: Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  key: const Key('login-forgot-password'),
                                  onPressed: _forgotPassword,
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                                    minimumSize: Size.zero,
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: Text(
                                    'Forgot password?',
                                    style: AppTypography.dmSans(
                                      fontSize: 12,
                                      color: context.c.brand,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                ),
                              ),
                            ],

                            const SizedBox(height: 24),

                            // Login Button
                            LaunchPiece(at: nextItem(), child: _buildPrimaryButton()),

                            const SizedBox(height: 20),

                            // Divider
                            LaunchPiece(
                              at: nextItem(),
                              child: Row(
                              children: [
                                Expanded(child: Divider(color: context.c.rule)),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  child: Text(
                                    'OR',
                                    style: AppTypography.dmSans(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: context.c.ink3,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                ),
                                Expanded(child: Divider(color: context.c.rule)),
                              ],
                              ),
                            ),

                            if (_biometricAvailable) ...[
                              const SizedBox(height: 16),
                              LaunchPiece(at: nextItem(), child: _buildBiometricButton()),
                              const SizedBox(height: 16),
                            ] else
                              const SizedBox(height: 20),

                            // Register Link
                            LaunchPiece(
                              at: nextItem(),
                              child: Center(
                              child: GestureDetector(
                                onTap: () => Navigator.of(context).push(
                                  fadeThroughRoute(const RegistrationScreen()),
                                ),
                                child: Text.rich(
                                  TextSpan(
                                    text: 'New to Flettra? ',
                                    style: AppTypography.dmSans(
                                      fontSize: 13,
                                      color: context.c.ink3,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    children: [
                                      TextSpan(
                                        text: 'Create account',
                                        style: AppTypography.dmSans(
                                          fontSize: 13,
                                          color: context.c.brand,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            ),
                          ],
                        ),
                      ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
    );
  }

  // ─── Header Section ─────────────────────────────────────────────────────────
  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Brand mark row
          Row(
            children: [
              // The logo. While the launch plays this same element drops,
              // splashes and flies here; it is never swapped.
              LaunchLogo(
                key: _logoKey,
                timeline: _launch,
                screen: MediaQuery.sizeOf(context),
                child: const RepaintBoundary(child: _LogoTile()),
              ),
              const SizedBox(width: 12),
              LaunchPiece(
                at: LaunchTimeline.headerAt,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'FLETTRA',
                      style: AppTypography.dmSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: context.c.ink,
                        letterSpacing: 2.0,
                        height: 1.0,
                      ),
                    ),
                    Text(
                      'Social Travel',
                      style: AppTypography.dmSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: context.c.ink3,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 28),

          // Hero headline, with the riding window in the space to its right,
          // vertically centred on the two lines. The window overhangs the
          // headline's own height rather than pushing the tagline down.
          SizedBox(
            width: double.infinity,
            child: Stack(
            clipBehavior: Clip.none,
            children: [
              LaunchPiece(
                at: LaunchTimeline.headlineAt,
                child: LaunchDrift(
                  period: 4.2,
                  child: Text(
                    'Welcome\nback.',
                    style: AppTypography.dmSans(
                      fontSize: 34,
                      fontWeight: FontWeight.w700,
                      color: context.c.ink,
                      height: 1.1,
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: RidingWindow.size,
                child: OverflowBox(
                  minWidth: RidingWindow.size,
                  maxWidth: RidingWindow.size,
                  minHeight: RidingWindow.size,
                  maxHeight: RidingWindow.size,
                  child: LaunchPiece(
                    at: LaunchTimeline.windowAt,
                    child: LaunchDrift(
                      period: 5.0,
                      lead: 1.6,
                      child: RidingWindow(clock: _clock, still: _still),
                    ),
                  ),
                ),
              ),
            ],
            ),
          ),
          const SizedBox(height: 8),
          LaunchPiece(
            at: LaunchTimeline.taglineAt,
            child: Row(
            children: [
              Text(
                'Your next adventure awaits  ',
                style: AppTypography.dmSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: context.c.ink3,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: context.c.brand.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '✦ Ride on',
                  style: AppTypography.dmSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: context.c.brand,
                  ),
                ),
              ),
            ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── OTP / Password Toggle ───────────────────────────────────────────────────
  Widget _buildToggleChip() {
    return GestureDetector(
      onTap: () => setState(() => _isPasswordLogin = !_isPasswordLogin),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: context.c.brand.withOpacity(0.08),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: context.c.brand.withOpacity(0.15)),
        ),
        child: Text(
          _isPasswordLogin ? 'Use OTP' : 'Use Password',
          style: AppTypography.dmSans(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: context.c.brand,
            letterSpacing: 0.3,
          ),
        ),
      ),
    );
  }

  // ─── Input Label ─────────────────────────────────────────────────────────────
  Widget _buildInputLabel(String label) {
    return Text(
      label,
      style: AppTypography.dmSans(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: context.c.ink,
        letterSpacing: 0.2,
      ),
    );
  }

  // ─── Input Field ─────────────────────────────────────────────────────────────
  Widget _buildInputField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool isPassword = false,
    bool isObscure = false,
    VoidCallback? onToggleObscure,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return TextField(
      controller: controller,
      obscureText: isObscure,
      keyboardType: keyboardType,
      style: AppTypography.dmSans(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: context.c.ink,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: AppTypography.dmSans(
          fontSize: 14,
          color: context.c.ink3,
          fontWeight: FontWeight.w400,
        ),
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 14, right: 10),
          child: Icon(icon, color: context.c.ink3, size: 19),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        suffixIcon: isPassword
            ? IconButton(
                icon: Icon(
                  isObscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  color: context.c.ink3,
                  size: 19,
                ),
                onPressed: onToggleObscure,
                splashRadius: 20,
              )
            : null,
        filled: true,
        fillColor: context.c.surfaceSunken,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: context.c.rule, width: 1.0),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: context.c.brand, width: 1.5),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: context.c.rule),
        ),
      ),
    );
  }

  // ─── Biometric Button ────────────────────────────────────────────────────────
  Widget _buildBiometricButton() {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: OutlinedButton.icon(
        onPressed: _isLoading ? null : _handleBiometricLogin,
        icon: const Icon(Icons.fingerprint_rounded, size: 22),
        label: Text(
          'Sign in with Face ID / Fingerprint',
          style: AppTypography.dmSans(
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: context.c.brand,
          side: BorderSide(color: context.c.brand, width: 1.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
    );
  }

  // ─── Primary Button ───────────────────────────────────────────────────────────
  Widget _buildPrimaryButton() {
    // A fixed height, so the page's IntrinsicHeight can measure the button
    // without asking the AnswerButton's LayoutBuilder (which cannot answer).
    return SizedBox(
      height: 52,
      child: AnswerButton(
      label: _isPasswordLogin ? 'Sign In' : 'Send Code',
      doneLabel: _isPasswordLogin ? null : 'Sent',
      trailingIcon: Icons.arrow_forward_rounded,
      iconSize: 18,
      height: 52,
      borderRadius: BorderRadius.circular(16),
      textStyle: AppTypography.dmSans(
        fontSize: 15,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.2,
      ),
      // The biometric sign-in shares the busy flag. While this button's own
      // call runs it is already busy and ignores taps; by the time it settles
      // back, the flag has been cleared.
      onPressed: _isLoading ? null : _handleLogin,
      ),
    );
  }
}

/// The header logo: a 44 pt tile. The artwork's dark tile is 1036 of its
/// 1254 px, the rest is glow, so the image is drawn at 53.3 pt and offset to
/// put the tile exactly in the 44 pt box, with the glow overhanging.
class _LogoTile extends StatelessWidget {
  const _LogoTile();

  static const double tile = 44;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: tile,
      height: tile,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: -4.6,
            top: -4.7,
            width: 53.3,
            height: 53.3,
            child: Image.asset(
              'assets/branding/logo_mark.png',
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              excludeFromSemantics: true,
            ),
          ),
        ],
      ),
    );
  }
}
