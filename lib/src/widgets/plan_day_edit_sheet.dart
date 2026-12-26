import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/ride_plan.dart';

/// Opens the sheet where the rider rewrites one day of a plan by hand: its
/// title and its notes. Answers with the day as they saved it, or null when
/// they closed the sheet without saving.
Future<PlanDay?> showPlanDayEditSheet(
  BuildContext context, {
  required PlanDay day,
}) {
  return showModalBottomSheet<PlanDay>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => PlanDayEditSheet(day: day),
  );
}

/// One note while it is being edited. Each holds its own two controllers, so
/// taking a note out never leaves its words in the row below.
class _NoteDraft {
  _NoteDraft({String time = '', String text = ''})
      : time = TextEditingController(text: time),
        text = TextEditingController(text: text);

  final TextEditingController time;
  final TextEditingController text;

  void dispose() {
    time.dispose();
    text.dispose();
  }
}

/// The day editor: a title, up to [maxPlanNotesPerDay] notes with an optional
/// hour each, and "Save". The limits are the server's, so nothing typed here
/// is cut off later.
class PlanDayEditSheet extends StatefulWidget {
  const PlanDayEditSheet({super.key, required this.day});

  final PlanDay day;

  /// The title field, keyed for tests.
  static const Key titleKey = ValueKey('plan-day-title');

  @override
  State<PlanDayEditSheet> createState() => _PlanDayEditSheetState();
}

class _PlanDayEditSheetState extends State<PlanDayEditSheet> {
  // A day with no title of its own shows as "Day 2"; that is not a title to
  // edit, so the box opens empty.
  late final TextEditingController _title = TextEditingController(
    text: widget.day.title == 'Day ${widget.day.day}' ? '' : widget.day.title,
  );
  late final List<_NoteDraft> _notes = [
    for (final note in widget.day.notes.take(maxPlanNotesPerDay))
      _NoteDraft(time: note.time, text: note.text),
  ];
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    for (final note in _notes) {
      note.dispose();
    }
    super.dispose();
  }

  void _clearError() {
    if (_error != null) setState(() => _error = null);
  }

  void _addNote() {
    if (_notes.length >= maxPlanNotesPerDay) return;
    setState(() {
      _notes.add(_NoteDraft());
      _error = null;
    });
  }

  void _removeNote(_NoteDraft note) {
    setState(() {
      _notes.remove(note);
      _error = null;
    });
    // After this frame, once the row that used the controllers is gone.
    WidgetsBinding.instance.addPostFrameCallback((_) => note.dispose());
  }

  void _save() {
    final title = cleanPlanText(_title.text);
    final notes = <PlanNote>[];
    for (final draft in _notes) {
      final text = cleanPlanText(draft.text.text);
      final time = cleanPlanText(draft.time.text);
      if (text.isEmpty) {
        // An empty row is simply left out. An hour with no words is not.
        if (time.isEmpty) continue;
        setState(() =>
            _error = 'Say what happens at $time, or remove that note.');
        return;
      }
      notes.add(PlanNote(time: time, text: text));
    }
    if (title.isEmpty && notes.isEmpty) {
      setState(() => _error = 'Give the day a title or at least one note.');
      return;
    }
    Navigator.of(context).pop(widget.day.edited(title: title, notes: notes));
  }

  InputDecoration _field(FlettraColors c, String hint) {
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: AppRadius.chipR,
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      hintText: hint,
      hintStyle: AppTypography.body.copyWith(color: c.ink3),
      counterText: '',
      filled: true,
      fillColor: c.surfaceSunken,
      contentPadding: const EdgeInsets.all(AppSpacing.sm),
      border: border(c.rule),
      enabledBorder: border(c.rule),
      focusedBorder: border(c.brand, 1.5),
    );
  }

  /// One note: its hour, its words and the button that takes it out, on one
  /// line. Where that would squeeze the words into a sliver (a narrow phone
  /// at a large text size) the words get a line of their own underneath.
  Widget _noteRow(FlettraColors c, TextStyle style, int i, double timeWidth) {
    final note = _notes[i];
    final time = SizedBox(
      width: timeWidth,
      child: Semantics(
        label: 'Time for note ${i + 1}, optional',
        child: TextField(
          controller: note.time,
          style: style,
          maxLength: maxPlanNoteTimeLength,
          textInputAction: TextInputAction.next,
          onChanged: (_) => _clearError(),
          decoration: _field(c, 'Time'),
        ),
      ),
    );
    final words = Semantics(
      label: 'Note ${i + 1}',
      child: TextField(
        controller: note.text,
        style: style,
        maxLength: maxPlanNoteLength,
        // Wraps as it grows, but stays one line of text: Return moves on
        // instead of adding a line.
        minLines: 1,
        maxLines: null,
        keyboardType: TextInputType.text,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onChanged: (_) => _clearError(),
        decoration: _field(c, 'What happens'),
      ),
    );
    final remove = IconButton(
      tooltip: 'Remove note ${i + 1}',
      onPressed: () => _removeNote(note),
      icon: Icon(Icons.close_rounded, color: c.ink2),
    );

    return LayoutBuilder(builder: (context, row) {
      final forWords =
          row.maxWidth - timeWidth - AppSpacing.xs - AppTouch.min;
      if (forWords < _minWordsWidth) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [time, const Spacer(), remove]),
            const SizedBox(height: AppSpacing.xxs),
            words,
            // A little more air before the next note's hour.
            const SizedBox(height: AppSpacing.xs),
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          time,
          const SizedBox(width: AppSpacing.xs),
          Expanded(child: words),
          remove,
        ],
      );
    });
  }

  /// The narrowest a note's words are drawn beside its hour.
  static const double _minWordsWidth = 140;

  Widget _label(FlettraColors c, String text) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.xxs + 2),
        child: Text(
          text,
          style: AppTypography.footnote.copyWith(color: c.ink2),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final style = AppTypography.body.copyWith(color: c.ink);
    final error = _error;
    final full = _notes.length >= maxPlanNotesPerDay;
    // Room for "12:30 pm": a little wider at a large text size, but never so
    // wide that the note beside it has no room on a narrow phone.
    final timeWidth =
        MediaQuery.textScalerOf(context).scale(88).clamp(88.0, 116.0);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Edit day ${widget.day.day}',
                  style: AppTypography.title.copyWith(color: c.ink),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              _label(c, 'Day title'),
              Semantics(
                label: 'Day title',
                child: TextField(
                  key: PlanDayEditSheet.titleKey,
                  controller: _title,
                  style: style,
                  maxLength: maxPlanDayTitleLength,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => _clearError(),
                  decoration: _field(c, 'Chennai to Dindigul'),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              _label(c, 'Notes'),
              for (var i = 0; i < _notes.length; i++)
                Padding(
                  // Keyed by the note, not its place, so a row keeps its own
                  // words and its cursor when one above it is removed.
                  key: ObjectKey(_notes[i]),
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: _noteRow(c, style, i, timeWidth),
                ),
              if (full)
                Text(
                  'A day holds up to $maxPlanNotesPerDay notes.',
                  style: AppTypography.footnote.copyWith(color: c.ink2),
                )
              else
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: _addNote,
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text('Add a note'),
                  ),
                ),
              if (error != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Semantics(
                  liveRegion: true,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.error_outline_rounded, size: 16, color: c.bad),
                      const SizedBox(width: AppSpacing.xxs),
                      Expanded(
                        child: Text(
                          error,
                          style:
                              AppTypography.footnote.copyWith(color: c.bad),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                onPressed: _save,
                style: FilledButton.styleFrom(
                  backgroundColor: c.brand,
                  foregroundColor: c.onBrand,
                  minimumSize: const Size.fromHeight(AppTouch.min),
                  shape: const RoundedRectangleBorder(
                    borderRadius: AppRadius.pillR,
                  ),
                ),
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
