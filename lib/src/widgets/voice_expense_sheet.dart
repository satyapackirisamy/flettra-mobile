import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/expenses.dart';
import '../utils/snackbar_helper.dart';
import 'avatar.dart';
import 'expense_editor_sheet.dart';
import 'motion.dart';

/// How the voice sheet ended: an expense was [saved], or the rider wants to
/// correct the reading by hand and [edit] holds it.
class VoiceExpenseResult {
  const VoiceExpenseResult.saved()
      : saved = true,
        edit = null;
  const VoiceExpenseResult.edit(ExpenseDraft draft)
      : saved = false,
        edit = draft;

  final bool saved;
  final ExpenseDraft? edit;
}

/// Opens the mic. The rider says an expense, the server reads it, and the
/// reading is shown for them to confirm. Nothing is saved until they press Add.
Future<VoiceExpenseResult?> showVoiceExpenseSheet(
  BuildContext context, {
  required String rideId,
  required List<TripMember> members,
  required String myId,
}) {
  return showModalBottomSheet<VoiceExpenseResult>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _VoiceExpense(rideId: rideId, members: members, myId: myId),
  );
}

enum _Stage { starting, listening, typing, reading, confirming }

class _VoiceExpense extends StatefulWidget {
  const _VoiceExpense({required this.rideId, required this.members, required this.myId});

  final String rideId;
  final List<TripMember> members;
  final String myId;

  @override
  State<_VoiceExpense> createState() => _VoiceExpenseState();
}

class _VoiceExpenseState extends State<_VoiceExpense> {
  final ApiService _api = ApiService();
  final SpeechToText _speech = SpeechToText();
  final TextEditingController _typed = TextEditingController();

  _Stage _stage = _Stage.starting;
  String _heard = '';

  /// Why the mic is not being used, when it is not. Shown above the text box.
  String? _micNote;
  ExpenseDraft? _reading;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _typed.addListener(() => setState(() {}));
    _startListening();
  }

  @override
  void dispose() {
    _speech.cancel();
    _typed.dispose();
    super.dispose();
  }

  // ── Listening ─────────────────────────────────────────────────────────────

  Future<void> _startListening() async {
    setState(() {
      _stage = _Stage.starting;
      _heard = '';
      _micNote = null;
    });

    bool ready = false;
    try {
      ready = await _speech.initialize(
        onStatus: _onStatus,
        onError: _onError,
      );
      // A rider who answered "Don't Allow" can still get a ready recogniser
      // back, which then hears nothing. Ask outright before claiming to listen.
      if (ready) ready = await _speech.hasPermission;
    } catch (_) {
      ready = false;
    }
    if (!mounted) return;
    if (!ready) {
      _typeInstead(_micOffNote);
      return;
    }

    setState(() => _stage = _Stage.listening);
    try {
      await _speech.listen(
        onResult: _onResult,
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: true,
          localeId: await _indianEnglish(),
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 3),
        ),
      );
    } catch (_) {
      if (mounted) _typeInstead("The mic couldn't start. Type it here instead.");
    }
  }

  /// Indian English hears rupee amounts and Indian names best. Falls back to
  /// the phone's own language when it is not installed.
  Future<String?> _indianEnglish() async {
    try {
      final locales = await _speech.locales();
      for (final locale in locales) {
        final id = locale.localeId.replaceAll('-', '_');
        if (id == 'en_IN') return locale.localeId;
      }
    } catch (_) {}
    return null;
  }

  void _onResult(SpeechRecognitionResult result) {
    if (!mounted || _stage != _Stage.listening) return;
    setState(() => _heard = result.recognizedWords);
    if (result.finalResult) _onStopped();
  }

  static const _micOffNote =
      "The mic is off for Flettra. Type it here, or allow the microphone and speech recognition in your phone's Settings.";

  /// The recogniser gave up. Being refused permission is worth saying plainly;
  /// anything else is treated as the mic having stopped.
  void _onError(SpeechRecognitionError error) {
    final why = error.errorMsg.toLowerCase();
    final refused = why.contains('permission') || why.contains('not_authorized') || why.contains('not_allowed') || why.contains('denied');
    if (refused && mounted && (_stage == _Stage.listening || _stage == _Stage.starting)) {
      _typeInstead(_micOffNote);
      return;
    }
    _onStopped();
  }

  void _onStatus(String status) {
    if (status == SpeechToText.doneStatus || status == SpeechToText.notListeningStatus) _onStopped();
  }

  /// The mic stopped, by itself or by the button. Read what was heard, or ask
  /// for it typed when nothing was.
  void _onStopped() {
    if (!mounted || _stage != _Stage.listening) return;
    final said = _heard.trim();
    if (said.isEmpty) {
      _typeInstead("Didn't catch that. Try the mic again, or type it.");
    } else {
      _read(said);
    }
  }

  void _typeInstead([String? note]) {
    _speech.cancel();
    setState(() {
      _stage = _Stage.typing;
      _micNote = note;
      if (_heard.trim().isNotEmpty) _typed.text = _heard.trim();
    });
  }

  // ── Reading ───────────────────────────────────────────────────────────────

  Future<void> _read(String said) async {
    _speech.stop();
    setState(() {
      _heard = said;
      _stage = _Stage.reading;
    });

    try {
      final response = await _api.understandExpense(widget.rideId, said);
      final data = response.data;
      if (!mounted) return;
      if (data is! Map) throw const FormatException('unexpected answer');

      final onTrip = widget.members.map((m) => m.id).toSet();
      final split = ((data['splitAmong'] as List?) ?? const [])
          .map((id) => id.toString())
          .where(onTrip.contains)
          .toSet();
      final payer = data['payerId']?.toString();
      final amount = data['amount'] == null ? null : amountOf(data['amount']);

      setState(() {
        _reading = ExpenseDraft(
          amount: amount != null && amount >= 1 ? amount : null,
          description: '${data['description'] ?? ''}'.trim(),
          category: ExpenseCategory.of(data['category']),
          payerId: payer != null && onTrip.contains(payer) ? payer : widget.myId,
          splitIds: split.isEmpty ? onTrip : split,
        );
        _stage = _Stage.confirming;
      });
    } catch (_) {
      if (!mounted) return;
      _typed.text = said;
      setState(() {
        _stage = _Stage.typing;
        _micNote = "Couldn't read that just now. Check it and try again.";
      });
    }
  }

  Future<void> _add() async {
    final reading = _reading;
    if (reading == null || reading.amount == null || _saving) return;
    setState(() => _saving = true);
    try {
      await _api.createExpense({
        'rideId': widget.rideId,
        'description': reading.description.isEmpty ? 'Expense' : reading.description,
        'amount': reading.amount,
        'payerId': reading.payerId,
        'splitAmong': reading.splitIds!.toList(),
        'category': (reading.category ?? ExpenseCategory.other).id,
      });
      if (mounted) Navigator.pop(context, const VoiceExpenseResult.saved());
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showError(context, "Couldn't add the expense. Try again.");
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
          child: StateSwitcher(
            child: KeyedSubtree(
              key: ValueKey(_stage),
              child: switch (_stage) {
                _Stage.starting || _Stage.listening => _listening(context),
                _Stage.typing => _typing(context),
                _Stage.reading => _readingView(context),
                _Stage.confirming => _confirming(context),
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _listening(BuildContext context) {
    final c = context.c;
    final live = _stage == _Stage.listening;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          live ? 'Listening…' : 'Starting the mic…',
          style: AppTypography.title.copyWith(color: c.ink),
        ),
        const SizedBox(height: AppSpacing.lg),
        Semantics(
          button: true,
          label: 'Stop listening',
          child: Pressable(
            onTap: live ? () => _speech.stop().then((_) => _onStopped()) : null,
            scale: 0.94,
            child: _MicPulse(active: live),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Text(
            _heard.isEmpty ? 'Say it like: "500 rupees paid by Sathya for lunch, for everyone"' : '"$_heard"',
            textAlign: TextAlign.center,
            style: _heard.isEmpty
                ? AppTypography.callout.copyWith(color: c.ink2)
                : AppTypography.bodyStrong.copyWith(color: c.ink),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        TextButton.icon(
          onPressed: () => _typeInstead(),
          icon: const Icon(Icons.keyboard_alt_outlined, size: 18),
          label: const Text('Type it instead'),
        ),
      ],
    );
  }

  Widget _typing(BuildContext context) {
    final c = context.c;
    final ready = _typed.text.trim().length >= 2;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Say it in a sentence', style: AppTypography.title.copyWith(color: c.ink)),
        const SizedBox(height: AppSpacing.xs),
        Text(
          _micNote ?? 'Who paid, how much, what for and who shares it.',
          style: AppTypography.callout.copyWith(color: c.ink2),
        ),
        const SizedBox(height: AppSpacing.sm),
        TextField(
          controller: _typed,
          autofocus: true,
          minLines: 2,
          maxLines: 4,
          maxLength: 300,
          textCapitalization: TextCapitalization.sentences,
          style: AppTypography.body.copyWith(color: c.ink),
          decoration: InputDecoration(
            hintText: '500 rupees paid by Sathya for lunch, for everyone',
            hintStyle: AppTypography.body.copyWith(color: c.ink3),
            counterText: '',
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _startListening,
                icon: const Icon(Icons.mic_none_rounded, size: 18),
                label: const Text('Use the mic'),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: FilledButton(
                onPressed: ready ? () => _read(_typed.text.trim()) : null,
                child: const Text('Read it'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _readingView(BuildContext context) {
    final c = context.c;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _YouSaid(_heard),
        const SizedBox(height: AppSpacing.lg),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: c.brand),
            ),
            const SizedBox(width: AppSpacing.xs),
            Text('Reading it…', style: AppTypography.callout.copyWith(color: c.ink2)),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
      ],
    );
  }

  Widget _confirming(BuildContext context) {
    final c = context.c;
    final reading = _reading!;
    final payer = widget.members.firstWhere(
      (m) => m.id == reading.payerId,
      orElse: () => widget.members.first,
    );
    final split = reading.splitIds ?? const <String>{};
    final everyone = split.length >= widget.members.length;
    final sharers = [
      for (final m in widget.members)
        if (split.contains(m.id)) m.id == widget.myId ? 'You' : m.firstName,
    ];
    final category = reading.category ?? ExpenseCategory.other;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _YouSaid(_heard),
        const SizedBox(height: AppSpacing.sm),
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            borderRadius: AppRadius.cardR,
            border: Border.all(color: c.rule),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Check before adding', style: AppTypography.heading.copyWith(color: c.ink)),
              const SizedBox(height: AppSpacing.xs),
              _Row(
                label: 'Amount',
                child: reading.amount == null
                    ? Text('Not heard', style: AppTypography.bodyStrong.copyWith(color: c.bad))
                    : Text(rupees(reading.amount!), style: AppTypography.bodyStrong.copyWith(color: c.ink)),
              ),
              _Row(
                label: 'Paid by',
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Avatar(size: 22, name: payer.name),
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(
                      child: Text(
                        payer.id == widget.myId ? 'You' : payer.name,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.body.copyWith(color: c.ink),
                      ),
                    ),
                  ],
                ),
              ),
              _Row(
                label: 'Split among',
                child: Text(
                  everyone ? 'Everyone (${widget.members.length})' : sharers.join(', '),
                  textAlign: TextAlign.end,
                  style: AppTypography.body.copyWith(color: c.ink),
                ),
              ),
              _Row(
                label: 'For',
                last: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(category.icon, size: 18, color: c.brand),
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(
                      child: Text(
                        '${reading.description.isEmpty ? 'Expense' : reading.description} · ${category.label}',
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.body.copyWith(color: c.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : () => Navigator.pop(context, VoiceExpenseResult.edit(reading)),
                child: const Text('Change'),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: reading.amount == null || _saving ? null : _add,
                child: _saving
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: c.onBrand),
                      )
                    : const Text('Add expense'),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          reading.amount == null
              ? 'No amount was heard. Press Change to enter it.'
              : 'Nothing is saved until you press Add.',
          textAlign: TextAlign.center,
          style: AppTypography.footnote.copyWith(color: c.ink2),
        ),
      ],
    );
  }
}

/// Lime on the dark ink of the light theme. In the dark theme ink is the pale
/// tone, where lime would vanish, so the plain on-ink colour is used.
Color _onInkAccent(BuildContext context) =>
    Theme.of(context).brightness == Brightness.light ? context.c.highlight : context.c.onInk;

/// The sentence as it was heard, on the app's dark ink so it reads as a quote
/// and not as a field.
class _YouSaid extends StatelessWidget {
  const _YouSaid(this.said);

  final String said;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final accent = _onInkAccent(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(color: c.ink, borderRadius: AppRadius.cardR),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.mic_rounded, size: 14, color: accent),
              const SizedBox(width: AppSpacing.xxs),
              Text('You said', style: AppTypography.caption.copyWith(color: accent)),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text('"$said"', style: AppTypography.body.copyWith(color: c.onInk)),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.child, this.last = false});

  final String label;
  final Widget child;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: c.ruleSoft)),
      ),
      child: Row(
        children: [
          Text(label, style: AppTypography.callout.copyWith(color: c.ink2)),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Align(alignment: Alignment.centerRight, child: child)),
        ],
      ),
    );
  }
}

/// The mic button, with a ring that breathes while it is listening. Still when
/// the phone asks for reduced motion.
class _MicPulse extends StatefulWidget {
  const _MicPulse({required this.active});

  final bool active;

  @override
  State<_MicPulse> createState() => _MicPulseState();
}

class _MicPulseState extends State<_MicPulse> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_MicPulse old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final still = MediaQuery.disableAnimationsOf(context);
    if (widget.active && !still) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (_, child) => Container(
        width: 104,
        height: 104,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: c.highlight.withValues(alpha: 0.18 + 0.22 * _pulse.value),
        ),
        child: child,
      ),
      child: Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(shape: BoxShape.circle, color: c.ink),
        child: Icon(
          widget.active ? Icons.stop_rounded : Icons.mic_rounded,
          size: 30,
          color: _onInkAccent(context),
        ),
      ),
    );
  }
}
