import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/api_settle.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/expenses.dart';
import '../widgets/expense_editor_sheet.dart';
import '../widgets/motion.dart';
import '../widgets/skeleton.dart';
import '../widgets/voice_expense_sheet.dart';
import 'expense_analytics_screen.dart';
import 'settle_up_screen.dart';
import '../services/usage_data.dart';

/// A trip's shared expenses: what was spent, who paid, and who pays whom to
/// settle up.
class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({
    super.key,
    required this.ride,
    required this.rideId,
    required this.myId,
    required this.canEdit,
    this.canSettle,
  });

  final Map<String, dynamic> ride;
  final String rideId;

  /// The signed-in rider.
  final String myId;

  /// False once the rider can only look: they are not on the trip.
  final bool canEdit;

  /// Whether Settle up is offered. Null follows [canEdit]. True with
  /// [canEdit] false is a rider who left the trip with expenses still in its
  /// sums: they add nothing more, and can still see and pay what they owe.
  final bool? canSettle;

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  final ApiService _api = ApiService();
  List<dynamic> _expenses = [];
  Map<String, dynamic>? _balances;
  bool _isLoading = true;
  bool _failed = false;

  /// Who owes whom, from the settle-up endpoint. Null until it answers (or
  /// when it could not); the expenses still show either way.
  SettleUp? _settle;

  late final List<TripMember> _members = tripMembersOf(widget.ride);

  bool get _canSettle => widget.canSettle ?? widget.canEdit;

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.expenses);
    _load();
  }

  Future<void> _load({bool showSkeleton = true}) async {
    if (showSkeleton) setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        _api.getExpenses(widget.rideId),
        _api.getBalances(widget.rideId),
      ]);
      if (!mounted) return;
      setState(() {
        // Newest first: the one just added is the one to check.
        _expenses = ((results[0].data as List?) ?? []).reversed.toList();
        _balances = results[1].data is Map ? Map<String, dynamic>.from(results[1].data) : null;
        _isLoading = false;
        _failed = false;
      });
      _loadSettleUp();
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _failed = _expenses.isEmpty;
        });
      }
    }
  }

  Future<void> _loadSettleUp() async {
    try {
      final settle = await _api.getSettleUp(widget.rideId);
      if (mounted) setState(() => _settle = settle);
    } catch (_) {
      // The settle-up row still opens the screen, which says what went wrong.
    }
  }

  Future<SettleUp?> _freshSettleUp() async {
    try {
      return await _api.getSettleUp(widget.rideId);
    } catch (_) {
      return null;
    }
  }

  String get _rideName {
    final name = '${widget.ride['name'] ?? ''}'.trim();
    if (name.isNotEmpty) return name;
    final from = '${widget.ride['origin'] ?? ''}'.split(',').first.trim();
    final to = '${widget.ride['destination'] ?? ''}'.split(',').first.trim();
    if (from.isEmpty || to.isEmpty) return '$from$to';
    return '$from to $to';
  }

  Future<void> _openSettleUp() async {
    await Navigator.push(
      context,
      fadeThroughRoute(SettleUpScreen(
        rideId: widget.rideId,
        myId: widget.myId,
        rideName: _rideName,
        api: _api,
      )),
    );
    if (mounted) _loadSettleUp();
  }

  Future<void> _add({ExpenseDraft? draft}) async {
    final saved = await showExpenseEditor(
      context,
      rideId: widget.rideId,
      members: _members,
      myId: widget.myId,
      draft: draft,
    );
    if (saved) _load(showSkeleton: false);
  }

  Future<void> _edit(Map expense) async {
    final saved = await showExpenseEditor(
      context,
      rideId: widget.rideId,
      members: _members,
      myId: widget.myId,
      expense: expense,
    );
    if (saved) _load(showSkeleton: false);
  }

  Future<void> _speak() async {
    final result = await showVoiceExpenseSheet(
      context,
      rideId: widget.rideId,
      members: _members,
      myId: widget.myId,
    );
    if (result == null || !mounted) return;
    if (result.saved) {
      _load(showSkeleton: false);
    } else if (result.edit != null) {
      _add(draft: result.edit);
    }
  }

  void _openAnalytics() {
    Navigator.push(
      context,
      fadeThroughRoute(ExpenseAnalyticsScreen(
        ride: widget.ride,
        expenses: _expenses,
        balances: _balances ?? const {},
        members: _members,
        onSettleUp: _canSettle ? _openSettleUp : null,
        loadSettleUp: _canSettle ? _freshSettleUp : null,
      )),
    );
  }

  double get _total =>
      _balances == null ? _expenses.fold<double>(0, (s, e) => s + amountOf(e['amount'])) : amountOf(_balances!['total']);

  Map? get _mine {
    for (final row in (_balances?['balances'] as List?) ?? const []) {
      if (row is Map && '${row['userId']}' == widget.myId) return row;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        title: const Text('Trip expenses'),
        actions: [
          if (widget.canEdit) ...[
            _RoundAction(
              icon: Icons.mic_rounded,
              label: 'Add an expense by voice',
              fill: c.strong,
              ink: c.highlight,
              onTap: _speak,
            ),
            _RoundAction(
              icon: Icons.add_rounded,
              label: 'Add an expense',
              fill: c.brand,
              ink: c.onBrand,
              onTap: () => _add(),
            ),
            const SizedBox(width: AppSpacing.xs),
          ],
        ],
      ),
      body: StateSwitcher(
        child: _isLoading
            ? const Padding(
                key: ValueKey('loading'),
                padding: EdgeInsets.only(top: AppSpacing.md),
                child: ListSkeleton(count: 4),
              )
            : RouteRefresh(
                key: const ValueKey('content'),
                onRefresh: () => _load(showSkeleton: false),
                color: c.brand,
                backgroundColor: c.surfaceRaised,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xxxl),
                  children: [
                    _totalCard(context),
                    if (_failed) _notice(context, "Couldn't load the expenses. Pull down to try again."),
                    ..._settleUp(context),
                    ..._list(context),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _totalCard(BuildContext context) {
    final c = context.c;
    final mine = _mine;
    final soft = c.onBrand.withValues(alpha: 0.72);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(color: c.brand, borderRadius: AppRadius.panelR),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Total trip spend', style: AppTypography.footnote.copyWith(color: soft)),
                    const SizedBox(height: AppSpacing.xxs),
                    AnimatedCount(
                      value: _total,
                      builder: (_, v) => Text(
                        rupees(v.round()),
                        style: AppTypography.hero.copyWith(color: c.onBrand),
                      ),
                    ),
                  ],
                ),
              ),
              if (_expenses.isNotEmpty)
                Semantics(
                  button: true,
                  label: 'Open analytics',
                  excludeSemantics: true,
                  child: Pressable(
                    onTap: _openAnalytics,
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                      decoration: BoxDecoration(color: c.highlight, borderRadius: AppRadius.pillR),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.donut_large_rounded, size: 16, color: c.onHighlight),
                          const SizedBox(width: AppSpacing.xxs),
                          Text(
                            'Analytics',
                            style: AppTypography.callout
                                .copyWith(color: c.onHighlight, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Container(height: AppElevation.hairline, color: c.onBrand.withValues(alpha: 0.24)),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              _stat('Your share', rupees(amountOf(mine?['share']).round()), soft, c.onBrand),
              _stat('You paid', rupees(amountOf(mine?['paid']).round()), soft, c.onBrand),
              _stat('Expenses', '${_expenses.length}', soft, c.onBrand),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value, Color soft, Color strong) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppTypography.caption.copyWith(color: soft)),
            const SizedBox(height: AppSpacing.xxs),
            Text(value, style: AppTypography.heading.copyWith(color: strong)),
          ],
        ),
      );

  Widget _notice(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.md),
        child: Text(text, style: AppTypography.callout.copyWith(color: context.c.ink2)),
      );

  /// One way into the settle-up screen, which is where who-owes-whom lives:
  /// what each rider pays, what has been paid, and the buttons to pay.
  List<Widget> _settleUp(BuildContext context) {
    if (_expenses.isEmpty || !_canSettle) return const [];
    return [
      const SizedBox(height: AppSpacing.md),
      SettleUpEntry(settle: _settle, onTap: _openSettleUp),
    ];
  }

  List<Widget> _list(BuildContext context) {
    final c = context.c;
    if (_expenses.isEmpty) {
      if (_failed) return const [];
      return [
        const SizedBox(height: AppSpacing.xxxl),
        Icon(Icons.receipt_long_rounded, size: 40, color: c.ink3),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'No expenses yet',
          textAlign: TextAlign.center,
          style: AppTypography.heading.copyWith(color: c.ink),
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          widget.canEdit
              ? 'Add one with the plus, or say it with the mic.'
              : 'Nothing has been added to this trip.',
          textAlign: TextAlign.center,
          style: AppTypography.callout.copyWith(color: c.ink2),
        ),
      ];
    }

    final organiserId = widget.ride['driver'] is Map ? widget.ride['driver']['id'] : null;
    return [
      const SizedBox(height: AppSpacing.xl),
      const _SectionTitle('Expenses'),
      Container(
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          borderRadius: AppRadius.cardR,
          border: Border.all(color: c.rule),
        ),
        child: Column(
          children: [
            for (var i = 0; i < _expenses.length; i++)
              FadeSlideIn(
                index: i.clamp(0, 8),
                child: _ExpenseRow(
                  expense: _expenses[i] as Map,
                  members: _members,
                  last: i == _expenses.length - 1,
                  onEdit: widget.canEdit && canChangeExpense(_expenses[i] as Map, widget.myId, organiserId)
                      ? () => _edit(_expenses[i] as Map)
                      : null,
                ),
              ),
          ],
        ),
      ),
    ];
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
        child: Text(text, style: AppTypography.heading.copyWith(color: context.c.ink)),
      );
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.label,
    required this.fill,
    required this.ink,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color fill;
  final Color ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.92,
        child: SizedBox(
          width: AppTouch.min,
          height: AppTouch.min,
          child: Center(
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
              child: Icon(icon, size: 20, color: ink),
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpenseRow extends StatelessWidget {
  const _ExpenseRow({
    required this.expense,
    required this.members,
    required this.last,
    this.onEdit,
  });

  final Map expense;
  final List<TripMember> members;
  final bool last;

  /// Null when this rider may not change the expense.
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final category = ExpenseCategory.of(expense['category']);
    final what = '${expense['description'] ?? 'Expense'}';

    final row = Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: c.ruleSoft)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: c.brandWash, borderRadius: AppRadius.cardR),
            child: Icon(category.icon, color: c.brand, size: 20),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  what,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodyStrong.copyWith(color: c.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  expenseSubtitle(expense, members),
                  style: AppTypography.footnote.copyWith(color: c.ink2),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(rupees(amountOf(expense['amount'])), style: AppTypography.bodyStrong.copyWith(color: c.ink)),
          if (onEdit != null) ...[
            const SizedBox(width: AppSpacing.xs),
            Icon(Icons.edit_outlined, size: 18, color: c.brand),
          ],
        ],
      ),
    );

    if (onEdit == null) return row;
    return Semantics(
      button: true,
      label: 'Edit $what, ${rupees(amountOf(expense['amount']))}',
      excludeSemantics: true,
      child: Pressable(onTap: onEdit, scale: 0.985, child: row),
    );
  }
}

/// "Settle up · You owe ₹1,240": the row on the expenses screen that opens
/// the settle-up screen.
class SettleUpEntry extends StatelessWidget {
  const SettleUpEntry({super.key, required this.settle, required this.onTap});

  /// Null while it loads, or when it could not.
  final SettleUp? settle;
  final VoidCallback onTap;

  /// The line under "Settle up".
  static String lineFor(SettleUp? settle) {
    if (settle == null) return 'See who pays whom, and mark payments';
    if (settle.youOwe > 0) return 'You owe ${rupees(settle.youOwe)}';
    if (settle.owedToYou > 0) return 'You are owed ${rupees(settle.owedToYou)}';
    if (settle.totalCount == 0) return 'Nobody owes anybody yet';
    if (settle.settledCount >= settle.totalCount) return 'All settled';
    return '${settle.settledCount} of ${settle.totalCount} payments settled';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final line = lineFor(settle);
    return Semantics(
      button: true,
      label: 'Settle up, $line',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.985,
        child: Container(
          key: const Key('settle-up-entry'),
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            borderRadius: AppRadius.cardR,
            border: Border.all(color: c.rule),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: c.surfaceSunken, shape: BoxShape.circle),
                child: Icon(Icons.handshake_outlined, size: 20, color: c.ink),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Settle up', style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                    const SizedBox(height: 2),
                    Text(line, style: AppTypography.footnote.copyWith(color: c.ink2)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.ink3),
            ],
          ),
        ),
      ),
    );
  }
}
