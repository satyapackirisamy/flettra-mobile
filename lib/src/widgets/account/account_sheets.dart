import 'package:flutter/material.dart';

import '../../services/api_account.dart';
import '../../services/api_service.dart';
import '../../services/moderation_service.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/api_errors.dart';
import '../settle/pill_button.dart';
import 'account_checks.dart';

/// Where the Account screen reads and saves the rider's private details. The default talks to the server; a test passes
/// its own so no network is needed.
class AccountDetailsSource {
  const AccountDetailsSource({
    required this.load,
    required this.saveEmergencyContact,
    this.blockedRiders,
  });

  factory AccountDetailsSource.api([ApiService? api]) {
    final service = api ?? ApiService();
    return AccountDetailsSource(
      load: service.getAccount,
      saveEmergencyContact: service.saveEmergencyContact,
      blockedRiders: BlockedRidersSource.api(),
    );
  }

  /// Who this rider has blocked, for the Blocked riders row and its screen.
  /// Null leaves the row without a count.
  final BlockedRidersSource? blockedRiders;

  final Future<AccountInfo> Function() load;

  /// Null clears it.
  final Future<AccountInfo> Function(EmergencyContact? contact) saveEmergencyContact;
}

/// The emergency contact sheet. Answers what the server now holds, or null
/// when nothing changed.
Future<AccountInfo?> showEmergencyContactSheet(
  BuildContext context, {
  required EmergencyContact? current,
  required Future<AccountInfo> Function(EmergencyContact? contact) save,
}) {
  return showModalBottomSheet<AccountInfo>(
    context: context,
    isScrollControlled: true,
    builder: (_) => EmergencyContactSheet(current: current, save: save),
  );
}

class EmergencyContactSheet extends StatefulWidget {
  const EmergencyContactSheet({super.key, required this.current, required this.save});

  final EmergencyContact? current;
  final Future<AccountInfo> Function(EmergencyContact? contact) save;

  @override
  State<EmergencyContactSheet> createState() => _EmergencyContactSheetState();
}

class _EmergencyContactSheetState extends State<EmergencyContactSheet> {
  late final TextEditingController _name = TextEditingController(text: widget.current?.name ?? '');
  late final TextEditingController _phone = TextEditingController(text: widget.current?.phone ?? '');
  String? _nameError;
  String? _phoneError;
  String? _failed;
  String? _busy;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _run(String which, EmergencyContact? value) async {
    if (_busy != null) return;
    setState(() {
      _busy = which;
      _failed = null;
    });
    try {
      final saved = await widget.save(value);
      if (mounted) Navigator.of(context).pop(saved);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = null;
        _failed = serverMessage(e, fallback: "Couldn't save your emergency contact. Try again.");
      });
    }
  }

  void _save() {
    final nameProblem = contactNameError(_name.text);
    final phoneProblem = phoneError(_phone.text);
    setState(() {
      _nameError = nameProblem;
      _phoneError = phoneProblem;
    });
    if (nameProblem != null || phoneProblem != null) return;
    _run('save', EmergencyContact(name: _name.text.trim(), phone: normalisePhone(_phone.text)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final failed = _failed;
    return _SheetFrame(
      title: 'Emergency contact',
      subtitle: 'When you send an SOS, your phone opens a ready-to-send SMS to this person with your position.',
      children: [
        TextField(
          key: const Key('contact-name-field'),
          controller: _name,
          autofocus: widget.current == null,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          onChanged: (_) {
            if (_nameError != null) setState(() => _nameError = null);
          },
          style: AppTypography.body.copyWith(color: c.ink),
          decoration: InputDecoration(
            hintText: 'Name',
            hintStyle: AppTypography.body.copyWith(color: c.ink3),
            errorText: _nameError,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        TextField(
          key: const Key('contact-phone-field'),
          controller: _phone,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
          onChanged: (_) {
            if (_phoneError != null) setState(() => _phoneError = null);
          },
          style: AppTypography.body.copyWith(color: c.ink),
          decoration: InputDecoration(
            hintText: 'Phone number',
            hintStyle: AppTypography.body.copyWith(color: c.ink3),
            errorText: _phoneError,
          ),
        ),
        if (failed != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(failed, style: AppTypography.callout.copyWith(color: c.bad)),
        ],
        const SizedBox(height: AppSpacing.md),
        PillButton(label: 'Save', busy: _busy == 'save', onTap: _busy == null ? _save : null),
        if (widget.current != null)
          PillButton(
            label: 'Remove',
            style: PillStyle.text,
            danger: true,
            busy: _busy == 'remove',
            onTap: _busy == null ? () => _run('remove', null) : null,
          ),
      ],
    );
  }
}

/// Title, a line under it, then the sheet's own content, lifted above the
/// keyboard.
class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.title, required this.subtitle, required this.children});

  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: AppTypography.title.copyWith(color: c.ink)),
              const SizedBox(height: AppSpacing.xxs),
              Text(subtitle, style: AppTypography.callout.copyWith(color: c.ink2)),
              const SizedBox(height: AppSpacing.md),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}
