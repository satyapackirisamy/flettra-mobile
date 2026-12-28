import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/api_medical_card.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../widgets/account/account_sheets.dart';
import '../widgets/motion.dart';
import '../widgets/settle/pill_button.dart';
import '../widgets/skeleton.dart';
import '../services/usage_data.dart';

/// Settings > Medical card: what the riders with you should know if something
/// goes wrong. Blood group, three short lines, the emergency contact, and a
/// switch that lets riders on the same ride open it.
///
/// Nothing is sent until Save, and Save sends only what changed. The
/// emergency contact is saved with the account, through its own sheet.
class MedicalCardScreen extends StatefulWidget {
  const MedicalCardScreen({super.key, this.source});

  /// Where the card is read and saved. Null uses the server; a test passes
  /// its own.
  final MedicalCardSource? source;

  static const String intro = 'For the riders with you if something goes wrong.';
  static const String shareTitle = 'Show to riders on my rides';
  static const String shareNote = 'Only from the day before a ride until it ends';
  static const String emptyShareNote =
      'Add your blood group or a line above, so there is something to show.';
  static const String loadFailed = "Couldn't load your medical card.";
  static const String saveFailed = "Couldn't save your medical card. Please try again.";
  static const String saved = 'Medical card saved';

  @override
  State<MedicalCardScreen> createState() => _MedicalCardScreenState();
}

class _MedicalCardScreenState extends State<MedicalCardScreen> {
  late final MedicalCardSource _source = widget.source ?? MedicalCardSource.api();

  final TextEditingController _allergies = TextEditingController();
  final TextEditingController _conditions = TextEditingController();
  final TextEditingController _medicines = TextEditingController();

  /// The card as the server holds it.
  MedicalCard _saved = const MedicalCard();
  String? _group;
  bool _shared = false;

  bool _loading = true;
  bool _failed = false;
  bool _saving = false;

  /// What the last save came to, said in a line above the button so it never
  /// covers it: (the words, whether it failed). Cleared by the next change.
  (String, bool)? _notice;

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.medicalCard);
    _load();
  }

  @override
  void dispose() {
    _allergies.dispose();
    _conditions.dispose();
    _medicines.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_loading) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final card = await _source.load();
      if (!mounted) return;
      setState(() {
        _take(card);
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  /// Fills the form from what the server holds.
  void _take(MedicalCard card) {
    _saved = card;
    _group = card.bloodGroup;
    _shared = card.shared;
    _allergies.text = card.allergies ?? '';
    _conditions.text = card.conditions ?? '';
    _medicines.text = card.medicines ?? '';
  }

  /// The card as the form reads now.
  MedicalCard get _draft => _saved.copyWith(
        bloodGroup: _group,
        allergies: _allergies.text,
        conditions: _conditions.text,
        medicines: _medicines.text,
        shared: _shared,
      );

  Map<String, dynamic> get _changes => medicalCardChanges(_saved, _draft);

  Future<void> _save() async {
    final changes = _changes;
    if (_saving || changes.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      final card = await _source.save(changes);
      if (!mounted) return;
      setState(() {
        _take(card);
        _saving = false;
        _notice = (MedicalCardScreen.saved, false);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _notice = (
          isServerUnreachable(e)
              ? serverUnreachableMessage
              : MedicalCardScreen.saveFailed,
          true
        );
      });
    }
  }

  /// Something on the form moved: redraw, and drop the last save's line.
  void _edited([VoidCallback? change]) => setState(() {
        change?.call();
        _notice = null;
      });

  Future<void> _editContact() async {
    final info = await showEmergencyContactSheet(context,
        current: _saved.emergencyContact, save: _source.saveEmergencyContact);
    if (info == null || !mounted) return;
    // Only the contact moves: what is typed on the card stays as it is.
    setState(() => _saved = _saved.copyWith(emergencyContact: info.emergencyContact));
  }

  Future<void> _askToLeave() async {
    final c = context.c;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: c.surfaceRaised,
        title: Text('Leave without saving?',
            style: AppTypography.title.copyWith(color: c.ink)),
        content: Text('Your changes to the medical card are not saved yet.',
            style: AppTypography.body.copyWith(color: c.ink2)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text('Keep editing',
                style: AppTypography.bodyStrong.copyWith(color: c.ink)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text('Leave',
                style: AppTypography.bodyStrong.copyWith(color: c.bad)),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ready = !_loading && !_failed;
    final dirty = ready && _changes.isNotEmpty;
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _askToLeave();
      },
      child: Scaffold(
        backgroundColor: c.surfaceSunken,
        appBar: AppBar(
          backgroundColor: c.surfaceSunken,
          title: Text('Medical card',
              style: AppTypography.title.copyWith(color: c.ink)),
        ),
        body: SafeArea(
          top: false,
          child: _loading
              ? const _Loading()
              : _failed
                  ? _LoadFailed(onRetry: _load)
                  : Column(
                      children: [
                        Expanded(child: _form(c)),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(AppSpacing.md,
                              AppSpacing.xs, AppSpacing.md, AppSpacing.sm),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_notice case (final words, final failed))
                                Padding(
                                  padding: const EdgeInsets.only(
                                      bottom: AppSpacing.xs),
                                  child: Semantics(
                                    liveRegion: true,
                                    child: Text(words,
                                        textAlign: TextAlign.center,
                                        style: AppTypography.callout.copyWith(
                                            color: failed ? c.bad : c.ok,
                                            fontWeight: FontWeight.w700)),
                                  ),
                                ),
                              PillButton(
                                key: const Key('medical-save'),
                                label: 'Save',
                                busy: _saving,
                                onTap: dirty && !_saving ? _save : null,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
        ),
      ),
    );
  }

  Widget _form(FlettraColors c) {
    final contact = _saved.emergencyContact;
    // A short form, built whole: every part can be reached by a screen reader
    // and scrolled to, whatever the text size.
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        Text(MedicalCardScreen.intro,
            style: AppTypography.callout.copyWith(color: c.ink2)),
        const SizedBox(height: AppSpacing.sm),
        _Card(
          children: [
            const _Label('Blood group'),
            const SizedBox(height: AppSpacing.xs),
            // Two rows of four, each chip the same width: A and B above,
            // AB and O below.
            for (var row = 0; row < bloodGroups.length; row += 4) ...[
              if (row > 0) const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  for (var i = row; i < row + 4; i++) ...[
                    if (i > row) const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: _GroupChip(
                        group: bloodGroups[i],
                        selected: _group == bloodGroups[i],
                        // Tapping the chosen one again clears it.
                        onTap: () => _edited(() => _group =
                            _group == bloodGroups[i] ? null : bloodGroups[i]),
                      ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            _LineField(
              fieldKey: const Key('medical-allergies'),
              label: 'Allergies',
              hint: 'For example, penicillin',
              controller: _allergies,
              onChanged: _edited,
            ),
            const SizedBox(height: AppSpacing.sm),
            _LineField(
              fieldKey: const Key('medical-conditions'),
              label: 'Health conditions',
              hint: 'For example, asthma',
              controller: _conditions,
              onChanged: _edited,
            ),
            const SizedBox(height: AppSpacing.sm),
            _LineField(
              fieldKey: const Key('medical-medicines'),
              label: 'Medicines I carry',
              hint: 'For example, an inhaler in the tank bag',
              controller: _medicines,
              onChanged: _edited,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        _Card(
          children: [
            const _Label('Call in an emergency'),
            const SizedBox(height: AppSpacing.xxs),
            Semantics(
              button: true,
              label: contact == null
                  ? 'Add an emergency contact'
                  : 'Emergency contact: ${contact.name}, ${contact.phone}. Change',
              excludeSemantics: true,
              child: Pressable(
                key: const Key('medical-contact'),
                onTap: _editContact,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: AppTouch.min),
                  child: Row(
                    children: [
                      if (contact == null) ...[
                        Icon(Icons.add_rounded, size: 20, color: c.brand),
                        const SizedBox(width: AppSpacing.xs),
                      ],
                      Expanded(
                        child: Text(
                          contact == null
                              ? 'Add an emergency contact'
                              : '${contact.name} · ${contact.phone}',
                          style: AppTypography.bodyStrong.copyWith(
                              color: contact == null ? c.brand : c.ink),
                        ),
                      ),
                      if (contact != null) ...[
                        const SizedBox(width: AppSpacing.xs),
                        Text('Change',
                            style: AppTypography.callout.copyWith(
                                color: c.brand, fontWeight: FontWeight.w700)),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Text('The same person an SOS texts.',
                style: AppTypography.footnote.copyWith(color: c.ink3)),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        _Card(
          children: [
            MergeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(MedicalCardScreen.shareTitle,
                            style: AppTypography.bodyStrong
                                .copyWith(color: c.ink)),
                        const SizedBox(height: 2),
                        Text(MedicalCardScreen.shareNote,
                            style: AppTypography.footnote
                                .copyWith(color: c.ink2)),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Switch(
                    key: const Key('medical-share'),
                    value: _shared,
                    onChanged: (v) => _edited(() => _shared = v),
                  ),
                ],
              ),
            ),
            if (_shared && _draft.isEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(MedicalCardScreen.emptyShareNote,
                  style: AppTypography.footnote.copyWith(color: c.ink2)),
            ],
          ],
        ),
        ],
      ),
    );
  }
}

/// A white card on the page's sunken ground.
class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: context.c.surface,
        borderRadius: AppRadius.panelR,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(text,
      style: AppTypography.footnote.copyWith(color: context.c.ink2));
}

class _GroupChip extends StatelessWidget {
  const _GroupChip({
    required this.group,
    required this.selected,
    required this.onTap,
  });

  final String group;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Blood group ${bloodGroupSpoken(group)}',
      excludeSemantics: true,
      child: Pressable(
        key: Key('blood-$group'),
        onTap: onTap,
        scale: 0.94,
        child: AnimatedContainer(
          duration: prefersReducedMotion(context)
              ? Duration.zero
              : AppDuration.fast,
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            // Lime as a fill, with its own dark text on it.
            color: selected ? c.highlight : c.surfaceSunken,
            borderRadius: AppRadius.pillR,
          ),
          // Shrinks before it wraps, at the largest text sizes.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              bloodGroupLabel(group),
              maxLines: 1,
              style: AppTypography.bodyStrong.copyWith(
                color: selected ? c.onHighlight : c.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LineField extends StatelessWidget {
  const _LineField({
    required this.fieldKey,
    required this.label,
    required this.hint,
    required this.controller,
    required this.onChanged,
  });

  final Key fieldKey;
  final String label;
  final String hint;
  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(label),
        const SizedBox(height: AppSpacing.xxs + 2),
        TextField(
          key: fieldKey,
          controller: controller,
          minLines: 1,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: [
            LengthLimitingTextInputFormatter(medicalLineMax),
          ],
          onChanged: (_) => onChanged(),
          style: AppTypography.body.copyWith(color: c.ink),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: AppTypography.body.copyWith(color: c.ink3),
            semanticCounterText: '',
          ),
        ),
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget block(double height) => Container(
          height: height,
          decoration:
              BoxDecoration(color: c.surface, borderRadius: AppRadius.panelR),
        );
    return Semantics(
      label: 'Loading your medical card',
      child: SkeletonGroup(
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
          children: [
            const SkeletonLine(widthFactor: 0.8),
            const SizedBox(height: AppSpacing.sm),
            block(300),
            const SizedBox(height: AppSpacing.sm),
            block(96),
            const SizedBox(height: AppSpacing.sm),
            block(80),
          ],
        ),
      ),
    );
  }
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 32, color: c.ink3),
            const SizedBox(height: AppSpacing.sm),
            Text(MedicalCardScreen.loadFailed,
                textAlign: TextAlign.center,
                style: AppTypography.body.copyWith(color: c.ink2)),
            const SizedBox(height: AppSpacing.sm),
            PillButton(
              label: 'Try again',
              style: PillStyle.outline,
              compact: true,
              onTap: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}
