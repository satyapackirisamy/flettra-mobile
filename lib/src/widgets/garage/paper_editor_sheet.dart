import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/api_errors.dart';
import '../../utils/vehicle_papers.dart';
import '../motion.dart';
import 'papers_source.dart';

/// The icon for a kind of paper.
IconData paperIcon(PaperKind kind) => switch (kind) {
      PaperKind.insurance => Icons.verified_user_outlined,
      PaperKind.puc => Icons.eco_outlined,
      PaperKind.service => Icons.build_outlined,
      PaperKind.licence => Icons.badge_outlined,
    };

/// What the sheet did: [paper] as saved, or null when it was removed.
class PaperChange {
  const PaperChange(this.kind, this.paper);

  final PaperKind kind;
  final VehiclePaper? paper;
}

/// Opens the add-or-edit sheet for a paper. Resolves to what changed, or null
/// when the sheet was closed without saving.
///
/// [vehicleId] is null for the driving licence. With more than one of [kinds]
/// the sheet starts with a picker ("Add a document"); with one it edits that
/// paper. [current] answers the paper already saved for a kind, so picking a
/// kind that is set opens it for editing rather than starting over.
Future<PaperChange?> showPaperEditor(
  BuildContext context, {
  required PapersSource source,
  required String subject,
  required List<PaperKind> kinds,
  required VehiclePaper? Function(PaperKind kind) current,
  String? vehicleId,
  PaperKind? initialKind,
  int? odometerKm,
}) {
  assert(kinds.isNotEmpty);
  return showModalBottomSheet<PaperChange>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _PaperEditor(
      source: source,
      subject: subject,
      kinds: kinds,
      current: current,
      vehicleId: vehicleId,
      initialKind: initialKind ?? kinds.first,
      odometerKm: odometerKm,
    ),
  );
}

class _PaperEditor extends StatefulWidget {
  const _PaperEditor({
    required this.source,
    required this.subject,
    required this.kinds,
    required this.current,
    required this.initialKind,
    this.vehicleId,
    this.odometerKm,
  });

  final PapersSource source;
  final String subject;
  final List<PaperKind> kinds;
  final VehiclePaper? Function(PaperKind kind) current;
  final PaperKind initialKind;
  final String? vehicleId;
  final int? odometerKm;

  @override
  State<_PaperEditor> createState() => _PaperEditorState();
}

class _PaperEditorState extends State<_PaperEditor> {
  final TextEditingController _km = TextEditingController();
  late PaperKind _kind;
  DateTime? _date;

  bool _busy = false;
  bool _confirmingRemove = false;
  String? _error;
  PaperChange? _change;

  late final DateTime _today = widget.source.today;

  bool get _picking => widget.kinds.length > 1;
  VehiclePaper? get _saved => widget.current(_kind);

  @override
  void initState() {
    super.initState();
    _km.addListener(() => setState(() => _error = null));
    _open(widget.initialKind);
  }

  @override
  void dispose() {
    _km.dispose();
    super.dispose();
  }

  /// Shows [kind] with what is saved for it, if anything.
  void _open(PaperKind kind) {
    _kind = kind;
    final saved = widget.current(kind);
    _date = saved?.expiresOn;
    _km.text = saved?.dueKm?.toString() ?? '';
    _confirmingRemove = false;
    _error = null;
  }

  bool get _ready =>
      !_busy && paperReady(_kind, expiresOn: _date, dueKm: _km.text);

  Future<void> _pickDate() async {
    FocusScope.of(context).unfocus();
    final picked = await showDatePicker(
      context: context,
      initialDate: initialPaperDate(_kind, _today, _date),
      firstDate: PaperLimits.firstDate(_today),
      lastDate: PaperLimits.lastDate(_kind, _today),
      // The calendar's own "today" follows the same clock as the chips.
      currentDate: _today,
      helpText: _dateHelp,
      // Calendar only: typed entry would ask for MM/DD/YYYY, and riders in
      // India write the day first. The header reads "Sun, 20 Dec" too.
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      builder: (context, child) => Localizations.override(
        context: context,
        delegates: const [DayFirstDatesDelegate()],
        child: child,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = dateOnly(picked);
      _error = null;
    });
  }

  String get _dateHelp => switch (_kind) {
        PaperKind.insurance => 'Insurance valid till',
        PaperKind.puc => 'Pollution certificate valid till',
        PaperKind.service => 'Service due by',
        PaperKind.licence => 'Driving licence valid till',
      };

  Future<bool> _save() async {
    if (!_ready) return false;
    final kind = _kind;
    final body = paperPayload(kind, expiresOn: _date, dueKm: _km.text);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final vehicleId = widget.vehicleId;
      final answer = vehicleId == null
          ? await widget.source.setLicence(body)
          : await widget.source.setPaper(vehicleId, kind, body);
      // An answer the app could not read still means it was saved: show
      // what was sent.
      _change = PaperChange(
        kind,
        answer ??
            VehiclePaper(
              kind: kind,
              expiresOn: _date,
              dueKm: kind == PaperKind.service
                  ? int.tryParse(_km.text.trim())
                  : null,
            ),
      );
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        _busy = false;
        _error = serverMessage(e, fallback: "Couldn't save. Try again.");
      });
      return false;
    }
  }

  Future<void> _remove() async {
    final kind = _kind;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final vehicleId = widget.vehicleId;
      if (vehicleId == null) {
        await widget.source.clearLicence();
      } else {
        await widget.source.clearPaper(vehicleId, kind);
      }
      if (mounted) Navigator.pop(context, PaperChange(kind, null));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _confirmingRemove = false;
        _error = serverMessage(e, fallback: "Couldn't remove it. Try again.");
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final saved = _saved;
    final error = _error;
    final service = _kind == PaperKind.service;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        _picking ? 'Add a document' : _kind.label,
                        style: AppTypography.title.copyWith(color: c.ink),
                      ),
                    ),
                  ),
                  if (saved != null && !_confirmingRemove)
                    TextButton.icon(
                      key: const Key('paper-remove'),
                      onPressed: _busy
                          ? null
                          : () => setState(() => _confirmingRemove = true),
                      style: TextButton.styleFrom(foregroundColor: c.bad),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Remove'),
                    ),
                ],
              ),
              Text(widget.subject,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.callout.copyWith(color: c.ink2)),
              if (_confirmingRemove) ...[
                const SizedBox(height: AppSpacing.sm),
                _RemoveConfirm(
                  question: 'Remove this reminder?',
                  busy: _busy,
                  onKeep: () => setState(() => _confirmingRemove = false),
                  onRemove: _remove,
                ),
              ],
              if (_picking) ...[
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final kind in widget.kinds)
                      _KindPill(
                        kind: kind,
                        selected: kind == _kind,
                        onTap: _busy ? null : () => setState(() => _open(kind)),
                      ),
                  ],
                ),
              ],
              if (service) ...[
                const _Label('Due at (odometer reading)'),
                TextField(
                  key: const Key('paper-due-km'),
                  controller: _km,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(7),
                  ],
                  style: AppTypography.body.copyWith(color: c.ink),
                  decoration: _fieldDecoration(c,
                      hint: 'e.g. 19000',
                      suffix: 'km',
                      error: checkKm(_km.text)),
                ),
                if (odometerLine(widget.odometerKm) case final String line) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(line,
                      style: AppTypography.footnote.copyWith(color: c.ink3)),
                ],
              ],
              _Label(service ? 'Or due by' : 'Valid till'),
              _DateField(
                date: _date,
                placeholder: 'Pick a date',
                semanticLabel: service ? 'Due by' : 'Valid till',
                onTap: _busy ? null : _pickDate,
                onClear: service && _date != null && !_busy
                    ? () => setState(() => _date = null)
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                service
                    ? 'Fill in either one, or both. We remind you before a '
                        'date; a reading shows here in the Garage.'
                    : "We'll remind you 30, 7 and 1 days before, and on the "
                        'day. Only the date is kept: no document number, no '
                        'photo.',
                style: AppTypography.footnote.copyWith(color: c.ink3),
              ),
              if (error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                _ErrorLine(error),
              ],
              const SizedBox(height: AppSpacing.lg),
              AnswerButton(
                key: const Key('paper-save'),
                label: 'Save',
                doneLabel: 'Saved',
                onPressed: _ready || _change != null ? _save : null,
                onDone: () {
                  if (mounted) Navigator.pop(context, _change);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the odometer sheet for one vehicle. Resolves to the new reading in
/// a record (null inside it when the reading was cleared), or null when the
/// sheet was closed without saving.
Future<({int? km})?> showOdometerEditor(
  BuildContext context, {
  required PapersSource source,
  required String vehicleId,
  required String subject,
  int? current,
}) {
  return showModalBottomSheet<({int? km})>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _OdometerEditor(
        source: source,
        vehicleId: vehicleId,
        subject: subject,
        current: current),
  );
}

class _OdometerEditor extends StatefulWidget {
  const _OdometerEditor({
    required this.source,
    required this.vehicleId,
    required this.subject,
    this.current,
  });

  final PapersSource source;
  final String vehicleId;
  final String subject;
  final int? current;

  @override
  State<_OdometerEditor> createState() => _OdometerEditorState();
}

class _OdometerEditorState extends State<_OdometerEditor> {
  late final TextEditingController _km =
      TextEditingController(text: widget.current?.toString() ?? '');
  bool _busy = false;
  String? _error;
  ({int? km})? _change;

  @override
  void initState() {
    super.initState();
    _km.addListener(() => setState(() => _error = null));
  }

  @override
  void dispose() {
    _km.dispose();
    super.dispose();
  }

  /// An empty field saves only when there is a reading to clear.
  bool get _ready {
    if (_busy || checkKm(_km.text, zeroAllowed: true) != null) return false;
    return _km.text.trim().isNotEmpty || widget.current != null;
  }

  Future<bool> _save() async {
    if (!_ready) return false;
    final km = int.tryParse(_km.text.trim());
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.source.setOdometer(widget.vehicleId, km);
      _change = (km: km);
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        _busy = false;
        _error = serverMessage(e, fallback: "Couldn't save. Try again.");
      });
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final error = _error;
    final clearing = _km.text.trim().isEmpty && widget.current != null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text('Odometer',
                    style: AppTypography.title.copyWith(color: c.ink)),
              ),
              Text(widget.subject,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.callout.copyWith(color: c.ink2)),
              const _Label('What it reads now'),
              TextField(
                key: const Key('odometer-km'),
                controller: _km,
                autofocus: true,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(7),
                ],
                style: AppTypography.body.copyWith(color: c.ink),
                decoration: _fieldDecoration(c,
                    hint: 'e.g. 18240',
                    suffix: 'km',
                    error: checkKm(_km.text, zeroAllowed: true)),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Update it now and then, and the next service counts down '
                'in km. Only you can see it.',
                style: AppTypography.footnote.copyWith(color: c.ink3),
              ),
              if (error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                _ErrorLine(error),
              ],
              const SizedBox(height: AppSpacing.lg),
              AnswerButton(
                key: const Key('odometer-save'),
                label: clearing ? 'Clear reading' : 'Save',
                doneLabel: clearing ? 'Cleared' : 'Saved',
                onPressed: _ready || _change != null ? _save : null,
                onDone: () {
                  if (mounted) Navigator.pop(context, _change);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Parts ───────────────────────────────────────────────────────────────────

InputDecoration _fieldDecoration(FlettraColors c,
        {required String hint, required String suffix, String? error}) =>
    InputDecoration(
      hintText: hint,
      hintStyle: AppTypography.body.copyWith(color: c.ink3),
      suffixText: suffix,
      suffixStyle: AppTypography.body.copyWith(color: c.ink2),
      errorText: error,
      errorMaxLines: 2,
      filled: true,
      fillColor: c.surfaceSunken,
      border: const OutlineInputBorder(
          borderRadius: AppRadius.cardR, borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.sm),
    );

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding:
            const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.xs),
        child: Text(text,
            style: AppTypography.footnote.copyWith(color: context.c.ink2)),
      );
}

/// What went wrong, where the rider is looking: a snackbar would sit behind
/// the sheet.
class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
        decoration:
            BoxDecoration(color: c.badWash, borderRadius: AppRadius.cardR),
        child: Text(text,
            style: AppTypography.callout
                .copyWith(color: c.bad, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

/// One kind in the "Add a document" picker.
class _KindPill extends StatelessWidget {
  const _KindPill(
      {required this.kind, required this.selected, required this.onTap});

  final PaperKind kind;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ink = selected ? c.onBrand : c.ink2;
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: kind.label,
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        haptic: false,
        child: AnimatedContainer(
          duration: AppDuration.fast,
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          decoration: BoxDecoration(
            color: selected ? c.brand : c.surfaceSunken,
            borderRadius: AppRadius.pillR,
            border: Border.all(color: selected ? c.brand : c.rule),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(paperIcon(kind), size: 16, color: ink),
              const SizedBox(width: AppSpacing.xxs),
              Flexible(
                child: Text(kind.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.callout
                        .copyWith(color: ink, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The date as a field: tap to open the calendar, and a cross to clear it
/// where the date is optional.
class _DateField extends StatelessWidget {
  const _DateField({
    required this.date,
    required this.placeholder,
    required this.semanticLabel,
    required this.onTap,
    this.onClear,
  });

  final DateTime? date;
  final String placeholder;
  final String semanticLabel;
  final VoidCallback? onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final value = date;
    final clear = onClear;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            label: value == null
                ? '$semanticLabel, not set'
                : '$semanticLabel, ${paperDateLabel(value)}',
            excludeSemantics: true,
            onTap: onTap,
            child: Pressable(
              key: const Key('paper-date'),
              onTap: onTap,
              scale: 0.99,
              child: Container(
                constraints: const BoxConstraints(minHeight: AppTouch.min),
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                decoration: BoxDecoration(
                    color: c.surfaceSunken, borderRadius: AppRadius.cardR),
                child: Row(
                  children: [
                    Icon(Icons.event_rounded, size: 20, color: c.ink2),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        value == null ? placeholder : paperDateLabel(value),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.body
                            .copyWith(color: value == null ? c.ink3 : c.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (clear != null)
          IconButton(
            key: const Key('paper-date-clear'),
            tooltip: 'Clear the date',
            onPressed: clear,
            icon: Icon(Icons.close_rounded, color: c.ink2),
          ),
      ],
    );
  }
}

class _RemoveConfirm extends StatelessWidget {
  const _RemoveConfirm({
    required this.question,
    required this.busy,
    required this.onKeep,
    required this.onRemove,
  });

  final String question;
  final bool busy;
  final VoidCallback onKeep;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.sm, AppSpacing.xxs, AppSpacing.xxs, AppSpacing.xxs),
      decoration:
          BoxDecoration(color: c.badWash, borderRadius: AppRadius.cardR),
      child: Row(
        children: [
          Expanded(
            child: Text(
              question,
              style: AppTypography.callout
                  .copyWith(color: c.bad, fontWeight: FontWeight.w600),
            ),
          ),
          TextButton(
            onPressed: busy ? null : onKeep,
            style: TextButton.styleFrom(foregroundColor: c.ink2),
            child: const Text('Keep'),
          ),
          TextButton(
            key: const Key('paper-remove-confirm'),
            onPressed: busy ? null : onRemove,
            style: TextButton.styleFrom(foregroundColor: c.bad),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
  }
}

/// The app's English, with dates the way India writes them, day first:
/// "Sun, 20 Dec" in a date picker's header rather than "Sun, Dec 20". The
/// app ships no other locales, so this stands in for one.
class DayFirstMaterialLocalizations extends DefaultMaterialLocalizations {
  const DayFirstMaterialLocalizations();

  static const List<String> _days = [
    'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun', //
  ];
  static const List<String> _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// "Sun, 20 Dec".
  @override
  String formatMediumDate(DateTime date) =>
      '${_days[date.weekday - 1]}, ${date.day} ${_months[date.month - 1]}';

  /// "Sunday, 20 December 2026".
  @override
  String formatFullDate(DateTime date) =>
      '${_fullDay(date)}, ${date.day} '
      '${_fullMonth(date)} ${date.year}';

  String _fullDay(DateTime date) => const [
        'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', //
        'Saturday', 'Sunday',
      ][date.weekday - 1];

  String _fullMonth(DateTime date) => formatMonthYear(date).split(' ').first;
}

/// Puts [DayFirstMaterialLocalizations] under a date picker.
class DayFirstDatesDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const DayFirstDatesDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture(const DayFirstMaterialLocalizations());

  @override
  bool shouldReload(DayFirstDatesDelegate old) => false;
}
