import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';
import '../theme/app_spacing.dart';
import 'package:pinput/pinput.dart';
import '../services/auth_service.dart';
import 'ride_list_screen.dart';
import 'admin/admin_dashboard_screen.dart';
import '../widgets/motion.dart';

class OtpVerificationScreen extends StatefulWidget {
  final String identifier;
  final Map<String, dynamic>? registrationData;

  const OtpVerificationScreen({
    super.key,
    required this.identifier,
    this.registrationData,
  });

  @override
  State<OtpVerificationScreen> createState() => _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends State<OtpVerificationScreen>
    with SingleTickerProviderStateMixin {
  final _authService = AuthService();
  bool _isLoading = false;
  final _pinController = TextEditingController();

  /// True while a verify started by filling the last box is running: the
  /// button shows its busy dots for it even though it was not tapped.
  bool _autoVerifying = false;

  /// One short shake of the code row when the code is not accepted.
  late final AnimationController _shake = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 300));

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  void _shakeRow() {
    if (!mounted || prefersReducedMotion(context)) return;
    _shake.forward(from: 0);
  }

  /// Filling the last box verifies straight away, as it always has.
  Future<void> _autoVerify() async {
    if (_isLoading) return;
    setState(() => _autoVerifying = true);
    final ok = await _handleVerify();
    if (!mounted) return;
    setState(() => _autoVerifying = false);
    // The button gives its own haptic when tapped; this path has no button.
    if (!ok) Haptic.warning();
  }

  /// The verify call. Never true: on success the whole stack is replaced, so
  /// the busy dots carry until this screen has gone.
  Future<bool> _handleVerify() async {
    if (_pinController.text.length != 6) {
       ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter valid 6-digit code')));
       return false;
    }
    setState(() => _isLoading = true);
    try {
      await _authService.verifyOtp(
        widget.identifier, 
        _pinController.text,
        registrationData: widget.registrationData,
      );
      final user = await _authService.getUser();
      if (mounted) {
        final role = user['role']?.toString().toLowerCase();
        if (role == 'admin') {
          Navigator.of(context).pushAndRemoveUntil(
            fadeThroughRoute(const AdminDashboardScreen()),
            (route) => false,
          );
        } else {
          Navigator.of(context).pushAndRemoveUntil(
            fadeThroughRoute(const RideListScreen()),
            (route) => false,
          );
        }
      }
      return Completer<bool>().future;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Verification failed: $e')),
        );
        _shakeRow();
      }
      return false;
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final defaultPinTheme = PinTheme(
      width: 56,
      height: 60,
      textStyle: AppTypography.dmSans(fontSize: 22, fontWeight: FontWeight.w700, color: context.c.ink),
      decoration: BoxDecoration(
        color: context.c.surfaceSunken,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.transparent),
      ),
    );

    return Scaffold(
      backgroundColor: context.c.surface,
      appBar: AppBar(
        leading: const BackButton(),
        elevation: 0,
        backgroundColor: Colors.transparent,
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 20),
            Text(
              'Verify Identity',
              style: AppTypography.dmSans(fontSize: 32, fontWeight: FontWeight.w800, color: context.c.ink),
            ),
             const SizedBox(height: 8),
            Text(
              'Enter the 6-digit code sent to ${widget.identifier}',
              style: AppTypography.dmSans(fontSize: 14, fontWeight: FontWeight.w500, color: const Color(0xFF64748B)),
            ),
            const SizedBox(height: 48),

            Center(
              child: AnimatedBuilder(
                animation: _shake,
                builder: (context, child) {
                  final t = _shake.value;
                  final dx = _shake.isAnimating
                      ? math.sin(t * math.pi * 4) * 8 * (1 - t)
                      : 0.0;
                  return Transform.translate(offset: Offset(dx, 0), child: child);
                },
                child: Pinput(
                length: 6,
                controller: _pinController,
                defaultPinTheme: defaultPinTheme,
                focusedPinTheme: defaultPinTheme.copyDecorationWith(
                   border: Border.all(color: context.c.brand, width: 2),
                   color: context.c.surfaceRaised,
                ),
                onCompleted: (pin) => _autoVerify(),
              ),
              ),
            ),

            const SizedBox(height: 48),

            if (_autoVerifying)
              // The same busy look the button takes when tapped.
              Center(
                child: Container(
                  width: AppTouch.min * 2,
                  height: AppTouch.min,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: context.c.brand,
                    borderRadius: AppRadius.cardR,
                  ),
                  child: AnswerDots(color: context.c.onBrand),
                ),
              )
            else
              AnswerButton(
                label: 'VERIFY & ENTER',
                onPressed: _isLoading ? null : _handleVerify,
              ),
          ],
        ),
      ),
    );
  }
}
