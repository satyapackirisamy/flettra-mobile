import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/api_account.dart';
import '../../services/api_live.dart';
import '../../services/api_service.dart';
import '../../services/live_ride_session.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/api_errors.dart';
import '../motion.dart';

/// The text for the emergency contact. The link is left out when the
/// position is not known.
String sosSmsText(String rideName, LivePoint? at) {
  final base = "SOS. I need help. I'm on a Flettra ride ($rideName).";
  if (at == null) return base;
  return '$base My position: https://maps.google.com/?q='
      '${at.lat.toStringAsFixed(6)},${at.lng.toStringAsFixed(6)}';
}

/// An `sms:` link that opens the messages app with [text] filled in. iOS
/// reads the body after `&`, Android after `?`.
Uri sosSmsUri(String phone, String text, {bool? ios}) {
  final number = phone.replaceAll(RegExp(r'[^0-9+]'), '');
  final sep = (ios ?? (!kIsWeb && Platform.isIOS)) ? '&' : '?';
  return Uri.parse('sms:$number${sep}body=${Uri.encodeComponent(text)}');
}

/// What the sheet does to the outside world, so a test can stand in for it.
class SosActions {
  const SosActions({
    required this.send,
    required this.contact,
    required this.launch,
  });

  /// Sends the SOS; returns how many riders were told.
  final Future<int> Function(String rideId, {double? lat, double? lng}) send;

  /// The saved emergency contact, or null.
  final Future<EmergencyContact?> Function() contact;

  /// Opens a `tel:` or `sms:` link; false when nothing could.
  final Future<bool> Function(Uri uri) launch;

  static Future<bool> _launch(Uri uri) async {
    // Never canLaunchUrl: that needs query entries in the platform manifests.
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  static final SosActions real = SosActions(
    send: (rideId, {lat, lng}) => ApiService().sendSos(rideId, lat: lat, lng: lng),
    contact: () async => (await ApiService().getAccount()).emergencyContact,
    launch: _launch,
  );
}

/// A position older than this is not sent with an SOS as if it were where
/// the rider is now.
const Duration sosMaxPositionAge = Duration(minutes: 2);

/// Opens the SOS sheet for [rideId]. [position] is my last fix with its
/// time, read at the moment of sending.
Future<void> showSosSheet(
  BuildContext context, {
  required String rideId,
  required String rideName,
  required LiveFix? Function() position,
  SosActions? actions,
}) {
  final c = context.c;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // Holding the button must not drag the sheet away.
    enableDrag: false,
    backgroundColor: c.surfaceRaised,
    shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetR),
    builder: (_) => SosSheet(
      rideId: rideId,
      rideName: rideName,
      position: position,
      actions: actions ?? SosActions.real,
    ),
  );
}

enum _Stage { ready, sending, sent, failed }

class SosSheet extends StatefulWidget {
  const SosSheet({
    super.key,
    required this.rideId,
    required this.rideName,
    required this.position,
    required this.actions,
    this.clock = DateTime.now,
  });

  final String rideId;
  final String rideName;
  final LiveFix? Function() position;
  final SosActions actions;
  final DateTime Function() clock;

  static const Duration holdFor = Duration(seconds: 2);

  @override
  State<SosSheet> createState() => _SosSheetState();
}

class _SosSheetState extends State<SosSheet> with SingleTickerProviderStateMixin {
  late final AnimationController _hold =
      AnimationController(vsync: this, duration: SosSheet.holdFor)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _send();
        });

  _Stage _stage = _Stage.ready;
  int _sentTo = 0;
  String? _error;

  EmergencyContact? _contact;
  bool _contactKnown = false;

  /// The messages app would not open.
  bool _smsFailed = false;

  /// My position, when it is fresh enough to send as where I am.
  LivePoint? _fresh() {
    final f = widget.position();
    if (f == null || _stale(f)) return null;
    return (lat: f.lat, lng: f.lng);
  }

  bool _stale(LiveFix f) => widget.clock().difference(f.at) > sosMaxPositionAge;

  /// There is a position, but it is too old to send.
  bool get _tooOld {
    final f = widget.position();
    return f != null && _stale(f);
  }

  @override
  void initState() {
    super.initState();
    _loadContact();
  }

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  Future<void> _loadContact() async {
    try {
      final contact = await widget.actions.contact();
      if (!mounted) return;
      setState(() {
        _contact = contact;
        _contactKnown = true;
      });
    } catch (_) {
      // Unknown: say nothing about it rather than something wrong.
    }
  }

  void _down() {
    if (_stage != _Stage.ready && _stage != _Stage.failed) return;
    HapticFeedback.selectionClick();
    _hold.forward(from: 0);
  }

  void _up() {
    if (_hold.isCompleted) return;
    _hold.stop();
    _hold.value = 0;
  }

  /// For screen readers: a plain confirm instead of the hold.
  Future<void> _confirm() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Send an SOS?'),
        content: const Text('Everyone on this ride will be told, with your position.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Send SOS')),
        ],
      ),
    );
    if (yes == true && mounted) await _send();
  }

  Future<void> _send() async {
    if (_stage == _Stage.sending || _stage == _Stage.sent) return;
    Haptic.warning();
    final at = _fresh();
    setState(() {
      _stage = _Stage.sending;
      _error = null;
    });
    try {
      final n = await widget.actions.send(widget.rideId, lat: at?.lat, lng: at?.lng);
      if (!mounted) return;
      setState(() {
        _stage = _Stage.sent;
        _sentTo = n;
      });
      if (_contact != null) await _text();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.failed;
        _hold.value = 0;
        // An SOS never waits for a signal: by then it would mislead.
        _error = isServerUnreachable(e)
            ? 'No signal, so the SOS did not go out. Call 112.'
            : serverMessage(e,
                fallback: "Couldn't send the SOS. Check your connection.");
      });
    }
  }

  Future<void> _text() async {
    final contact = _contact;
    if (contact == null) return;
    final ok = await widget.actions.launch(
        sosSmsUri(contact.phone, sosSmsText(widget.rideName, _fresh())));
    if (mounted) setState(() => _smsFailed = !ok);
  }

  Future<void> _call() async {
    final ok = await widget.actions.launch(Uri(scheme: 'tel', path: '112'));
    if (!ok && mounted) {
      setState(() => _error = "Couldn't open the phone app. Dial 112.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final contact = _contact;
    final first = contact?.name.split(RegExp(r'\s+')).first;
    final accessible = MediaQuery.accessibleNavigationOf(context);

    Widget row(IconData icon, String text, {bool check = true, bool quiet = false}) =>
        Container(
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: c.ruleSoft))),
          child: Row(
            children: [
              Icon(icon, size: 18, color: c.ink2),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(text,
                    style: (quiet ? AppTypography.footnote : AppTypography.callout)
                        .copyWith(color: quiet ? c.ink2 : c.ink)),
              ),
              if (check) Icon(Icons.check_rounded, size: 18, color: c.ok),
            ],
          ),
        );

    final head = Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: c.badWash, shape: BoxShape.circle),
          child: Icon(Icons.sos_rounded, size: 22, color: c.bad),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Send an SOS',
                  style: AppTypography.heading.copyWith(color: c.ink)),
              Text(
                  _tooOld
                      ? 'Your last position is too old to send.'
                      : _fresh() == null
                          ? 'Tells everyone on this ride right away.'
                          : 'Sends your position right away.',
                  key: const Key('sos-position-line'),
                  style: AppTypography.footnote
                      .copyWith(color: _tooOld ? c.warn : c.ink2)),
            ],
          ),
        ),
      ],
    );

    final List<Widget> body;
    switch (_stage) {
      case _Stage.sent:
        body = [
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                Icon(Icons.check_circle_rounded, size: 22, color: c.ok),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'SOS sent to $_sentTo ${_sentTo == 1 ? 'rider' : 'riders'}',
                    style: AppTypography.heading.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
          ),
          if (_smsFailed) ...[
            const SizedBox(height: AppSpacing.xs),
            Text("Couldn't open your messages app.",
                style: AppTypography.footnote.copyWith(color: c.bad)),
          ],
          const SizedBox(height: AppSpacing.md),
          if (contact != null) ...[
            _PillButton(
              label: 'Text $first',
              icon: Icons.sms_outlined,
              onTap: _text,
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          Row(children: [
            Expanded(child: _PillButton(label: 'Call 112', icon: Icons.phone_rounded, onTap: _call)),
            const SizedBox(width: AppSpacing.xs),
            Expanded(child: _PillButton(label: 'Done', onTap: () => Navigator.maybePop(context))),
          ]),
        ];
      case _Stage.ready:
      case _Stage.sending:
      case _Stage.failed:
        body = [
          row(Icons.groups_outlined, 'Everyone on this ride'),
          if (_contactKnown)
            contact != null
                ? row(Icons.volunteer_activism_outlined,
                    '${contact.name}, your emergency contact')
                : row(Icons.volunteer_activism_outlined,
                    'No emergency contact yet. Add one in Settings, Account.',
                    check: false, quiet: true),
          if (_stage == _Stage.failed && _error != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Semantics(
              liveRegion: true,
              child: Text(_error!,
                  style: AppTypography.callout.copyWith(color: c.bad)),
            ),
            if (contact != null)
              Text('You can still call 112 or text $first.',
                  style: AppTypography.footnote.copyWith(color: c.ink2)),
          ],
          const SizedBox(height: AppSpacing.sm),
          _HoldButton(
            progress: _hold,
            sending: _stage == _Stage.sending,
            accessible: accessible,
            retry: _stage == _Stage.failed,
            onDown: _down,
            onUp: _up,
            onConfirm: _confirm,
          ),
          const SizedBox(height: AppSpacing.xs),
          if (_stage == _Stage.failed && contact != null) ...[
            _PillButton(label: 'Text $first', icon: Icons.sms_outlined, onTap: _text),
            const SizedBox(height: AppSpacing.xs),
          ],
          Row(children: [
            Expanded(child: _PillButton(label: 'Call 112', icon: Icons.phone_rounded, onTap: _call)),
            const SizedBox(width: AppSpacing.xs),
            Expanded(child: _PillButton(label: 'Cancel', onTap: () => Navigator.maybePop(context))),
          ]),
        ];
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.lg, AppSpacing.md, AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            head,
            const SizedBox(height: AppSpacing.sm),
            ...body,
          ],
        ),
      ),
    );
  }
}

/// "Hold for 2 seconds to send", filling as it is held. Letting go early
/// cancels. With a screen reader on it is a plain button with a confirm.
class _HoldButton extends StatelessWidget {
  const _HoldButton({
    required this.progress,
    required this.sending,
    required this.accessible,
    required this.retry,
    required this.onDown,
    required this.onUp,
    required this.onConfirm,
  });

  final Animation<double> progress;
  final bool sending;
  final bool accessible;
  final bool retry;
  final VoidCallback onDown;
  final VoidCallback onUp;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final face = AnimatedBuilder(
      animation: progress,
      builder: (context, _) {
        final held = progress.value > 0;
        final label = sending
            ? 'Sending…'
            : accessible
                ? 'Send SOS'
                : held
                    ? 'Keep holding'
                    : retry
                        ? 'Hold for 2 seconds to try again'
                        : 'Hold for 2 seconds to send';
        return Container(
          height: AppTouch.min + AppSpacing.xxs,
          decoration: BoxDecoration(color: c.bad, borderRadius: AppRadius.pillR),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  key: const Key('sos-hold-progress'),
                  widthFactor: progress.value,
                  heightFactor: 1,
                  child: ColoredBox(color: c.onInk.withValues(alpha: 0.24)),
                ),
              ),
              Center(
                child: sending
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: c.onInk))
                    : Text(label,
                        style: AppTypography.bodyStrong.copyWith(color: c.onInk)),
              ),
            ],
          ),
        );
      },
    );

    if (accessible) {
      return Semantics(
        button: true,
        label: 'Send SOS',
        excludeSemantics: true,
        child: Pressable(onTap: sending ? null : onConfirm, child: face),
      );
    }
    return Semantics(
      button: true,
      label: 'Send SOS. Hold for 2 seconds',
      excludeSemantics: true,
      onTap: sending ? null : onConfirm,
      child: Listener(
        key: const Key('sos-hold'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: sending ? null : (_) => onDown(),
        onPointerUp: (_) => onUp(),
        onPointerCancel: (_) => onUp(),
        child: face,
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({required this.label, required this.onTap, this.icon});

  final String label;
  final IconData? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        borderRadius: AppRadius.pillR,
        child: Container(
          height: AppTouch.min,
          decoration: BoxDecoration(
            borderRadius: AppRadius.pillR,
            border: Border.all(color: c.rule),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: c.ink),
                const SizedBox(width: AppSpacing.xxs),
              ],
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.callout
                        .copyWith(color: c.ink, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
