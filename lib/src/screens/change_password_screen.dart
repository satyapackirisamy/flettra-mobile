import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/auth_service.dart';
import '../services/usage_data.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../widgets/account/account_checks.dart';
import '../widgets/settle/pill_button.dart';

/// What the Change password screen asks of the server. The default talks to
/// it; a test passes its own so no network is needed.
class PasswordSource {
  const PasswordSource({required this.change, this.sendResetLink});

  factory PasswordSource.api([AuthService? auth]) {
    final service = auth ?? AuthService();
    return PasswordSource(
      change: service.changePassword,
      sendResetLink: () async {
        final email = await service.signedInEmail();
        if (email == null) return false;
        await service.sendPasswordResetLink(email);
        return true;
      },
    );
  }

  /// Changes the password, given the one in use now and the new one.
  final Future<void> Function(String current, String next) change;

  /// Emails the rider a link for choosing a new password. Answers false when
  /// there is no address to send it to. Null leaves the link off the screen.
  final Future<bool> Function()? sendResetLink;
}

/// You > Settings > Account > Change password.
///
/// The rider proves who they are with the password in use now, and types the
/// new one twice. Nothing typed here is kept or shown again: after a change
/// the three fields are emptied.
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key, this.source});

  /// Null uses the server; a test passes its own.
  final PasswordSource? source;

  static const String title = 'Change password';
  static const String rowNote = 'The password you sign in with';
  static const String forgot = 'Forgot it? Email me a reset link';
  static const String otherDevices =
      'Your other phones and the website are signed out. This phone stays signed in.';
  static const String changed =
      'Password changed. Your other devices are signed out.';
  static const String failed =
      "Couldn't change your password. Please try again.";
  static const String linkSent =
      'Reset link sent. Check your email. It works for 1 hour.';
  static const String linkFailed =
      "Couldn't send the link. Please try again.";
  static const String noEmail =
      'This account has no email to send a link to. Sign in with a one-time code instead.';

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  late final PasswordSource _source = widget.source ?? PasswordSource.api();

  final TextEditingController _current = TextEditingController();
  final TextEditingController _next = TextEditingController();
  final TextEditingController _again = TextEditingController();
  final FocusNode _nextFocus = FocusNode();
  final FocusNode _againFocus = FocusNode();

  String? _currentError;
  String? _nextError;
  String? _againError;

  bool _saving = false;
  bool _sendingLink = false;

  /// What the last change came to, said in a line above the button:
  /// (the words, whether it failed). Cleared by the next keystroke.
  (String, bool)? _notice;

  /// What asking for a reset link came to, said under the link.
  (String, bool)? _linkNotice;

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.changePassword);
  }

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    _nextFocus.dispose();
    _againFocus.dispose();
    super.dispose();
  }

  Future<void> _change() async {
    if (_saving) return;
    final currentProblem =
        _current.text.isEmpty ? 'Enter your current password' : null;
    final nextProblem = newPasswordError(_next.text, current: _current.text);
    final againProblem = repeatPasswordError(_next.text, _again.text);
    setState(() {
      _currentError = currentProblem;
      _nextError = nextProblem;
      // One thing to fix at a time: no "do not match" under a password that
      // is itself refused.
      _againError = nextProblem == null ? againProblem : null;
      _notice = null;
    });
    if (currentProblem != null || nextProblem != null || againProblem != null) {
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await _source.change(_current.text, _next.text);
      if (!mounted) return;
      _current.clear();
      _next.clear();
      _again.clear();
      setState(() {
        _saving = false;
        _notice = (ChangePasswordScreen.changed, false);
      });
    } catch (e) {
      if (!mounted) return;
      final words = isServerUnreachable(e)
          ? serverUnreachableMessage
          : serverMessage(e, fallback: ChangePasswordScreen.failed);
      setState(() {
        _saving = false;
        // The server names the reason. Its own limit on wrong tries has plain
        // words; the general one does not, so it gets ours.
        _notice = (
          isTooManyTries(e) && !words.startsWith('Too many tries')
              ? tooManyTriesMessage
              : words,
          true
        );
      });
    }
  }

  Future<void> _sendLink() async {
    final send = _source.sendResetLink;
    if (send == null || _sendingLink) return;
    setState(() {
      _sendingLink = true;
      _linkNotice = null;
    });
    try {
      final sent = await send();
      if (!mounted) return;
      setState(() {
        _sendingLink = false;
        _linkNotice = sent
            ? (ChangePasswordScreen.linkSent, false)
            : (ChangePasswordScreen.noEmail, true);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sendingLink = false;
        _linkNotice = (
          isServerUnreachable(e)
              ? serverUnreachableMessage
              : isTooManyTries(e)
                  ? tooManyTriesMessage
                  : ChangePasswordScreen.linkFailed,
          true
        );
      });
    }
  }

  /// A field moved: drop its error and the last change's line.
  void _edited(VoidCallback clear) {
    if (_notice == null &&
        _currentError == null &&
        _nextError == null &&
        _againError == null) {
      return;
    }
    setState(() {
      clear();
      _notice = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        title: Text(ChangePasswordScreen.title,
            style: AppTypography.title.copyWith(color: c.ink)),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.md),
          // One group, so a password manager offers to save the new one.
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _PasswordField(
                  fieldKey: const Key('password-current'),
                  label: 'Current password',
                  controller: _current,
                  error: _currentError,
                  autofill: AutofillHints.password,
                  action: TextInputAction.next,
                  onSubmitted: _nextFocus.requestFocus,
                  onChanged: () => _edited(() => _currentError = null),
                ),
                if (_source.sendResetLink != null) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const Key('password-reset-link'),
                      onPressed: _sendingLink ? null : _sendLink,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(AppTouch.min, AppTouch.min),
                        alignment: Alignment.centerLeft,
                      ),
                      child: Text(
                        _sendingLink
                            ? 'Sending the link…'
                            : ChangePasswordScreen.forgot,
                        style: AppTypography.callout.copyWith(
                            color: c.brand, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  if (_linkNotice case (final words, final failed))
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(words,
                            style: AppTypography.callout
                                .copyWith(color: failed ? c.bad : c.ok)),
                      ),
                    ),
                ],
                const SizedBox(height: AppSpacing.sm),
                _PasswordField(
                  fieldKey: const Key('password-new'),
                  label: 'New password',
                  controller: _next,
                  focusNode: _nextFocus,
                  error: _nextError,
                  helper: 'At least $passwordMin characters',
                  autofill: AutofillHints.newPassword,
                  action: TextInputAction.next,
                  onSubmitted: _againFocus.requestFocus,
                  onChanged: () => _edited(() => _nextError = null),
                ),
                const SizedBox(height: AppSpacing.md),
                _PasswordField(
                  fieldKey: const Key('password-again'),
                  label: 'Type the new password again',
                  controller: _again,
                  focusNode: _againFocus,
                  error: _againError,
                  autofill: AutofillHints.newPassword,
                  action: TextInputAction.done,
                  onSubmitted: _change,
                  onChanged: () => _edited(() => _againError = null),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (_notice case (final words, final failed))
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(words,
                          key: const Key('password-notice'),
                          textAlign: TextAlign.center,
                          style: AppTypography.callout.copyWith(
                              color: failed ? c.bad : c.ok,
                              fontWeight: FontWeight.w700)),
                    ),
                  ),
                PillButton(
                  key: const Key('password-change'),
                  label: ChangePasswordScreen.title,
                  busy: _saving,
                  onTap: _saving ? null : _change,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(ChangePasswordScreen.otherDevices,
                    textAlign: TextAlign.center,
                    style: AppTypography.footnote.copyWith(color: c.ink2)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One password field: its label above, hidden as typed, with an eye to show
/// it.
class _PasswordField extends StatefulWidget {
  const _PasswordField({
    required this.fieldKey,
    required this.label,
    required this.controller,
    required this.error,
    required this.autofill,
    required this.action,
    required this.onSubmitted,
    required this.onChanged,
    this.focusNode,
    this.helper,
  });

  final Key fieldKey;
  final String label;
  final TextEditingController controller;
  final String? error;
  final String autofill;
  final TextInputAction action;
  final VoidCallback onSubmitted;
  final VoidCallback onChanged;
  final FocusNode? focusNode;
  final String? helper;

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The field says its own name to a screen reader.
        ExcludeSemantics(
          child: Text(widget.label,
              style: AppTypography.callout
                  .copyWith(color: c.ink2, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(height: AppSpacing.xxs + 2),
        Semantics(
          label: widget.label,
          child: TextField(
          key: widget.fieldKey,
          controller: widget.controller,
          focusNode: widget.focusNode,
          obscureText: _hidden,
          autocorrect: false,
          enableSuggestions: false,
          autofillHints: [widget.autofill],
          keyboardType: TextInputType.visiblePassword,
          textInputAction: widget.action,
          inputFormatters: [LengthLimitingTextInputFormatter(passwordMax)],
          onChanged: (_) => widget.onChanged(),
          onSubmitted: (_) => widget.onSubmitted(),
          style: AppTypography.body.copyWith(color: c.ink),
          decoration: InputDecoration(
            semanticCounterText: '',
            helperText: widget.helper,
            helperStyle: AppTypography.footnote.copyWith(color: c.ink2),
            errorText: widget.error,
            errorMaxLines: 2,
            suffixIcon: IconButton(
              tooltip: _hidden ? 'Show password' : 'Hide password',
              icon: Icon(
                _hidden
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                color: c.ink2,
              ),
              onPressed: () => setState(() => _hidden = !_hidden),
            ),
          ),
          ),
        ),
      ],
    );
  }
}
