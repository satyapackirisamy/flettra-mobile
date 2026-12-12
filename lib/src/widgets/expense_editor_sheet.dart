import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/expenses.dart';
import '../utils/snackbar_helper.dart';
import 'motion.dart';

/// What the editor opens with when it is not opened on a saved expense: the
/// reading of a spoken sentence, for the rider to correct.
class ExpenseDraft {
  const ExpenseDraft({
    this.amount,
    this.description = '',
    this.category,
    this.payerId,
    this.splitIds,
  });

  final double? amount;
  final String description;
  final ExpenseCategory? category;
  final String? payerId;
  final Set<String>? splitIds;
}

/// Opens the add-or-edit sheet. Resolves true when an expense was saved or
/// removed, so the caller knows to reload.
///
/// Pass [expense] to change one that exists, or [draft] to start a new one
/// with some of it filled in.
Future<bool> showExpenseEditor(
  BuildContext context, {
  required String rideId,
  required List<TripMember> members,
  required String myId,
  Map? expense,
  ExpenseDraft? draft,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _ExpenseEditor(
      rideId: rideId,
      members: members,
      myId: myId,
      expense: expense,
      draft: draft,
    ),
  );
  return saved ?? false;
}

class _ExpenseEditor extends StatefulWidget {
  const _ExpenseEditor({
    required this.rideId,
    required this.members,
    required this.myId,
    this.expense,
    this.draft,
  });

  final String rideId;
  final List<TripMember> members;
  final String myId;
  final Map? expense;
  final ExpenseDraft? draft;

  @override
  State<_ExpenseEditor> createState() => _ExpenseEditorState();
}

class _ExpenseEditorState extends State<_ExpenseEditor> {
  final ApiService _api = ApiService();
  late final TextEditingController _amount;
  late final TextEditingController _what;

  late String _payerId;
  late Set<String> _splitIds;
  late ExpenseCategory _category;

  /// Until the rider picks a category themselves, it follows what they type.
  bool _categoryChosen = false;
  bool _saving = false;
  bool _confirmingDelete = false;

  bool get _editing => widget.expense != null;

  @override
  void initState() {
    super.initState();
    final expense = widget.expense;
    final draft = widget.draft;
    final everyone = widget.members.map((m) => m.id).toSet();
    final onTrip = everyone.contains;

    if (expense != null) {
      _amount = TextEditingController(text: _plain(amountOf(expense['amount'])));
      _what = TextEditingController(text: '${expense['description'] ?? ''}');
      _payerId = '${expense['payerId'] ?? widget.myId}';
      _splitIds = splitIdsOf(expense, widget.members).where(onTrip).toSet();
      _category = ExpenseCategory.of(expense['category']);
      _categoryChosen = true;
    } else {
      _amount = TextEditingController(text: draft?.amount == null ? '' : _plain(draft!.amount!));
      _what = TextEditingController(text: draft?.description ?? '');
      _payerId = draft?.payerId ?? widget.myId;
      _splitIds = (draft?.splitIds ?? everyone).where(onTrip).toSet();
      _category = draft?.category ?? guessExpenseCategory(_what.text);
      _categoryChosen = draft?.category != null;
    }
    if (!onTrip(_payerId) && widget.members.isNotEmpty) _payerId = widget.members.first.id;
    if (_splitIds.isEmpty) _splitIds = everyone;

    _what.addListener(_followDescription);
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    _what.dispose();
    super.dispose();
  }

  /// "600" rather than "600.0"; paise only when there are some.
  static String _plain(double value) =>
      value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(2);

  void _followDescription() {
    if (_categoryChosen) return;
    final guess = guessExpenseCategory(_what.text);
    if (guess != _category) setState(() => _category = guess);
  }

  double get _amountValue => double.tryParse(_amount.text.trim()) ?? 0;

  bool get _ready => _amountValue >= 1 && _what.text.trim().isNotEmpty && !_saving;

  /// The save went through: the button shows its tick, then the sheet closes.
  bool _saved = false;

  Future<bool> _save() async {
    if (!_ready) return false;
    setState(() => _saving = true);

    final everyone = _splitIds.length == widget.members.length;
    final data = <String, dynamic>{
      'description': _what.text.trim(),
      'amount': (_amountValue * 100).round() / 100,
      'payerId': _payerId,
      // The whole trip is sent too: the server stores it as "everyone", which
      // an edit needs in order to widen a split back out.
      'splitAmong': everyone ? widget.members.map((m) => m.id).toList() : _splitIds.toList(),
      'category': _category.id,
    };

    try {
      if (_editing) {
        await _api.updateExpense('${widget.expense!['id']}', data);
      } else {
        await _api.createExpense({...data, 'rideId': widget.rideId});
      }
      if (mounted) setState(() => _saved = true);
      return true;
    } catch (_) {
      if (!mounted) return false;
      setState(() => _saving = false);
      showError(context, _editing ? "Couldn't save the change. Try again." : "Couldn't add the expense. Try again.");
      return false;
    }
  }

  Future<void> _delete() async {
    setState(() => _saving = true);
    try {
      await _api.deleteExpense('${widget.expense!['id']}');
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _confirmingDelete = false;
      });
      showError(context, "Couldn't delete the expense. Try again.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final share = eachShareLabel(_amountValue, _splitIds.length);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _editing ? 'Edit expense' : 'Add expense',
                      style: AppTypography.title.copyWith(color: c.ink),
                    ),
                  ),
                  if (_editing && !_confirmingDelete)
                    TextButton.icon(
                      onPressed: _saving ? null : () => setState(() => _confirmingDelete = true),
                      style: TextButton.styleFrom(foregroundColor: c.bad),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Delete'),
                    ),
                ],
              ),
              if (_confirmingDelete) ...[
                const SizedBox(height: AppSpacing.xs),
                _DeleteConfirm(
                  busy: _saving,
                  onCancel: () => setState(() => _confirmingDelete = false),
                  onDelete: _delete,
                ),
              ],
              const SizedBox(height: AppSpacing.sm),

              const _Label('Amount'),
              TextField(
                controller: _amount,
                autofocus: !_editing && widget.draft == null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,8}(\.\d{0,2})?'))],
                style: AppTypography.title.copyWith(color: c.ink),
                decoration: InputDecoration(
                  prefixText: '₹ ',
                  prefixStyle: AppTypography.title.copyWith(color: c.ink2),
                  hintText: '0',
                  hintStyle: AppTypography.title.copyWith(color: c.ink3),
                ),
              ),

              const _Label('What for'),
              TextField(
                controller: _what,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 120,
                style: AppTypography.body.copyWith(color: c.ink),
                decoration: InputDecoration(
                  hintText: 'Lunch, petrol, rooms…',
                  hintStyle: AppTypography.body.copyWith(color: c.ink3),
                  counterText: '',
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: ExpenseCategory.values.length,
                  separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.xs),
                  itemBuilder: (_, i) {
                    final category = ExpenseCategory.values[i];
                    return _Pill(
                      label: category.label,
                      icon: category.icon,
                      selected: category == _category,
                      onTap: () => setState(() {
                        _category = category;
                        _categoryChosen = true;
                      }),
                    );
                  },
                ),
              ),

              const _Label('Paid by'),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final member in widget.members)
                    _Pill(
                      label: member.id == widget.myId ? 'You' : member.firstName,
                      selected: member.id == _payerId,
                      onTap: () => setState(() => _payerId = member.id),
                    ),
                ],
              ),

              Row(
                children: [
                  const Expanded(child: _Label('Split among')),
                  if (_splitIds.length < widget.members.length)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xs),
                      child: TextButton(
                        onPressed: () => setState(
                          () => _splitIds = widget.members.map((m) => m.id).toSet(),
                        ),
                        child: const Text('Everyone'),
                      ),
                    ),
                ],
              ),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final member in widget.members)
                    _Pill(
                      label: member.id == widget.myId ? 'You' : member.firstName,
                      selected: _splitIds.contains(member.id),
                      addable: true,
                      onTap: () => setState(() {
                        if (!_splitIds.remove(member.id)) {
                          _splitIds.add(member.id);
                        } else if (_splitIds.isEmpty) {
                          // Somebody has to share it.
                          _splitIds.add(member.id);
                        }
                      }),
                    ),
                ],
              ),
              if (share.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(share, style: AppTypography.footnote.copyWith(color: c.ink2)),
              ],

              const SizedBox(height: AppSpacing.lg),
              AnswerButton(
                label: _editing ? 'Save changes' : 'Add expense',
                doneLabel: _editing ? 'Saved' : 'Added',
                onPressed: _ready || _saved ? _save : null,
                onDone: () {
                  if (mounted) Navigator.pop(context, true);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.xs),
        child: Text(text, style: AppTypography.footnote.copyWith(color: context.c.ink2)),
      );
}

/// A choice in a row of choices. [addable] ones show a plus while unselected,
/// which reads as "tap to include" where several can be on at once.
class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.addable = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final bool addable;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ink = selected ? c.onBrand : c.ink2;
    final lead = icon ?? (addable && !selected ? Icons.add_rounded : null);

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: AppDuration.fast,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          decoration: BoxDecoration(
            color: selected ? c.brand : c.surfaceSunken,
            borderRadius: AppRadius.pillR,
            border: Border.all(color: selected ? c.brand : c.rule),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (lead != null) ...[
                Icon(lead, size: 16, color: ink),
                const SizedBox(width: AppSpacing.xxs),
              ],
              Text(label, style: AppTypography.callout.copyWith(color: ink, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeleteConfirm extends StatelessWidget {
  const _DeleteConfirm({required this.busy, required this.onCancel, required this.onDelete});

  final bool busy;
  final VoidCallback onCancel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xxs, AppSpacing.xxs, AppSpacing.xxs),
      decoration: BoxDecoration(color: c.badWash, borderRadius: AppRadius.cardR),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Delete this expense for everyone?',
              style: AppTypography.callout.copyWith(color: c.bad, fontWeight: FontWeight.w600),
            ),
          ),
          TextButton(
            onPressed: busy ? null : onCancel,
            style: TextButton.styleFrom(foregroundColor: c.ink2),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: busy ? null : onDelete,
            style: TextButton.styleFrom(foregroundColor: c.bad),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}
