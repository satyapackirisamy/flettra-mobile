import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_service.dart';
import '../services/api_settle.dart';
import '../services/session.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../utils/expenses.dart' show rupees;
import '../utils/snackbar_helper.dart';
import '../widgets/motion.dart';
import '../widgets/settle/pill_button.dart';
import '../widgets/settle/settle_row.dart';
import '../widgets/settle/settle_sheets.dart';
import '../widgets/skeleton.dart';
import '../services/usage_data.dart';

/// Who pays whom to settle a ride: bookkeeping only.
///
/// Riders pay each other outside Flettra. Flettra never moves, holds or
/// requests money: the payer marks a payment as paid here, and it waits until
/// the payee confirms the money arrived.
class SettleUpScreen extends StatefulWidget {
  const SettleUpScreen({
    super.key,
    required this.rideId,
    this.myId,
    this.rideName,
    this.api,
  });

  final String rideId;

  /// The signed-in rider. Null reads it from the stored session, so a
  /// notification can open the screen with only the ride id.
  final String? myId;

  /// "Coorg weekend" or "Chennai to Wayanad": for the summary card.
  /// Null loads it from the ride.
  final String? rideName;

  /// Null builds one. Tests answer its requests with `ApiService.debugAdapter`.
  final ApiService? api;

  @override
  State<SettleUpScreen> createState() => _SettleUpScreenState();
}

/// What an earlier version saved while a payment app was open. Payments now
/// happen outside Flettra, so any stored value is deleted unread.
@visibleForTesting
const String retiredPendingPaymentKey = 'flettra.pendingUpiPayment';

class _SettleUpScreenState extends State<SettleUpScreen> {
  late final ApiService _api = widget.api ?? ApiService();

  SettleUp? _data;
  String? _myId;
  late String _rideName = widget.rideName ?? '';
  bool _loading = true;
  String? _error;

  /// The row a request is running on, and which one: 'pay', 'confirm',
  /// 'reject' or 'remind'.
  final Map<String, String> _busy = {};

  /// True while the "Did you pay …?" sheet is up, so two quick taps cannot
  /// stack two of them.
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.settleUp);
    _start();
    _forgetRetiredPendingPayment();
    if (widget.rideName == null) _loadRideName();
  }

  Future<void> _start() async {
    _myId = widget.myId ?? await _storedUserId();
    await _load();
  }

  static Future<void> _forgetRetiredPendingPayment() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(retiredPendingPaymentKey)) await prefs.remove(retiredPendingPaymentKey);
    } catch (_) {
      // Nothing to lose: the value is never read.
    }
  }

  static Future<String?> _storedUserId() async {
    try {
      return await const FlutterSecureStorage().read(key: Session.userIdKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadRideName() async {
    try {
      final res = await _api.getRideDetails(widget.rideId);
      final ride = res.data;
      if (ride is! Map || !mounted) return;
      final name = '${ride['name'] ?? ''}'.trim();
      final from = '${ride['origin'] ?? ''}'.split(',').first.trim();
      final to = '${ride['destination'] ?? ''}'.split(',').first.trim();
      setState(() {
        _rideName = name.isNotEmpty ? name : (from.isEmpty || to.isEmpty ? '$from$to' : '$from to $to');
      });
    } catch (_) {
      // The card simply leaves the name out.
    }
  }

  /// Numbers every request that answers with the whole settle-up, so an
  /// older answer that arrives late (a reload after a failed action, say)
  /// can never paint over a newer one, such as a pull to refresh.
  int _asked = 0;
  int _shown = 0;

  bool _isLatest(int ticket) {
    if (ticket < _shown) return false;
    _shown = ticket;
    return true;
  }

  /// [report] shows a refresh failure as a message; a reload after a failed
  /// action has already said what went wrong.
  Future<void> _load({bool quiet = false, bool report = true}) async {
    final ticket = ++_asked;
    if (!quiet) {
      setState(() {
        _loading = _data == null;
        _error = null;
      });
    }
    try {
      final data = await _api.getSettleUp(widget.rideId);
      if (!mounted || !_isLatest(ticket)) return;
      setState(() {
        _data = data;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_data == null) {
          _error = serverMessage(e, fallback: "Couldn't load who owes whom. Pull down to try again.");
        }
      });
      if (_data != null && report) showError(context, serverMessage(e, fallback: "Couldn't refresh. Try again."));
    }
  }

  /// Runs [request] on [t]'s row and redraws from what it answers.
  Future<bool> _onRow(SettleTransfer t, String action, Future<SettleUp?> Function() request,
      {required String fallback}) async {
    if (_busy.containsKey(t.key)) return false;
    setState(() => _busy[t.key] = action);
    final ticket = ++_asked;
    try {
      final data = await request();
      if (!mounted) return false;
      final fresh = data != null && _isLatest(ticket);
      setState(() {
        if (fresh) _data = data;
        _busy.remove(t.key);
      });
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _busy.remove(t.key));
      showError(context, serverMessage(e, fallback: fallback));
      // The row may be stale (already confirmed, re-paired, paid by someone
      // else): redraw from what the server holds so it is not tried again.
      _load(quiet: true, report: false);
      return false;
    }
  }

  // ── Paying ────────────────────────────────────────────────────────────────

  /// "Mark as paid": asks first, then records it with method `other`. Only
  /// the rider's own "Yes" records anything.
  Future<void> _markAsPaid(SettleTransfer t) async {
    if (_asking || _busy.containsKey(t.key)) return;
    _asking = true;
    // The sheet's "Yes" records it there and then, so its button can show
    // the progress and the tick before the sheet closes.
    var done = false;
    try {
      await showPaidConfirmSheet(
        context,
        transfer: t,
        onRecord: () async {
          if (!mounted) return false;
          done = await _onRow(
            t,
            'pay',
            () => _api.markPaid(widget.rideId, toUserId: t.to.id, amount: t.amount, method: PayMethod.other),
            fallback: "Couldn't mark it as paid. Try again.",
          );
          return done;
        },
      );
    } finally {
      _asking = false;
    }
    if (done && mounted) showSuccess(context, 'Marked as paid. ${t.to.shortName} will be asked to confirm.');
  }

  // ── Being paid ────────────────────────────────────────────────────────────

  Future<void> _confirm(SettleTransfer t) async {
    final id = t.settlementId;
    if (id == null) return;
    final done = await _onRow(t, 'confirm', () => _api.confirmSettlement(id), fallback: "Couldn't confirm it. Try again.");
    if (done) Haptic.success();
  }

  void _reject(SettleTransfer t) {
    final id = t.settlementId;
    if (id == null) return;
    _onRow(t, 'reject', () => _api.rejectSettlement(id), fallback: "Couldn't update it. Try again.");
  }

  Future<void> _remind(SettleTransfer t) async {
    final done = await _onRow(
      t,
      'remind',
      () async {
        await _api.remindToPay(widget.rideId, t.from.id);
        return null;
      },
      fallback: "Couldn't send the reminder. Try again.",
    );
    if (done && mounted) showSuccess(context, 'Reminder sent to ${t.from.shortName}');
  }

  // ── Words ─────────────────────────────────────────────────────────────────

  static String _when(DateTime? at) {
    if (at == null) return '';
    final now = DateTime.now();
    final today = at.year == now.year && at.month == now.month && at.day == now.day;
    return today ? DateFormat('h:mm a').format(at) : DateFormat('d MMM').format(at);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final Widget body;
    if (_loading) {
      body = const Padding(
        key: ValueKey('loading'),
        padding: EdgeInsets.only(top: AppSpacing.md),
        child: ListSkeleton(count: 4, avatarSize: 36),
      );
    } else if (_error != null) {
      body = _ErrorView(key: const ValueKey('error'), message: _error!, onRetry: () => _load());
    } else {
      body = KeyedSubtree(key: const ValueKey('content'), child: _content(context, _data ?? const SettleUp()));
    }

    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(title: const Text('Settle up')),
      body: RouteRefresh(
        onRefresh: () => _load(quiet: true),
        color: c.brand,
        backgroundColor: c.surfaceRaised,
        child: StateSwitcher(child: body),
      ),
    );
  }

  Widget _content(BuildContext context, SettleUp data) {
    final me = _myId ?? '';
    final youPay = data.youPay(me);
    final paysYou = data.paysYou(me);
    final others = data.betweenOthers(me);
    final settled = data.settled();

    var i = 0;
    Widget staggered(Widget child) => FadeSlideIn(index: (i++).clamp(0, 8), child: child);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xxxl),
      children: [
        _SummaryCard(data: data, rideName: _rideName, myId: me),
        if (data.transfers.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xl),
            child: Text(
              'Nobody owes anybody on this ride.',
              textAlign: TextAlign.center,
              style: AppTypography.callout.copyWith(color: context.c.ink2),
            ),
          ),
        if (youPay.isNotEmpty) ...[
          const _SectionTitle('You pay'),
          for (var k = 0; k < youPay.length; k++) staggered(_youPayRow(youPay[k], first: k == 0)),
        ],
        if (paysYou.isNotEmpty) ...[
          const _SectionTitle('Pays you'),
          for (var k = 0; k < paysYou.length; k++) staggered(_paysYouRow(paysYou[k], first: k == 0)),
        ],
        if (others.isNotEmpty) ...[
          const _SectionTitle('Between others'),
          for (var k = 0; k < others.length; k++) staggered(_otherRow(others[k], first: k == 0)),
        ],
        if (settled.isNotEmpty) ...[
          const _SectionTitle('Settled'),
          for (var k = 0; k < settled.length; k++) staggered(_settledRow(settled[k], first: k == 0)),
        ],
      ],
    );
  }

  Widget _youPayRow(SettleTransfer t, {required bool first}) {
    final claimed = t.status == TransferStatus.claimed;
    return SettleRow(
      key: Key('settle-row-${t.key}'),
      person: t.to,
      title: t.to.shortName,
      subtitle: claimed
          ? 'Waiting for ${t.to.shortName} to confirm'
          : (t.note.isNotEmpty ? t.note : 'Not paid yet'),
      amount: t.amount,
      first: first,
      trailingLabel: 'Mark as paid',
      trailing: claimed
          ? null
          : PillButton(
              key: Key('pay-${t.key}'),
              label: 'Mark as paid',
              compact: true,
              busy: _busy[t.key] == 'pay',
              onTap: _busy.containsKey(t.key) ? null : () => _markAsPaid(t),
            ),
    );
  }

  Widget _paysYouRow(SettleTransfer t, {required bool first}) {
    final claimed = t.status == TransferStatus.claimed;
    final busy = _busy[t.key];
    final locked = busy != null;
    if (!claimed) {
      return SettleRow(
        key: Key('settle-row-${t.key}'),
        person: t.from,
        title: t.from.shortName,
        subtitle: 'Not paid yet',
        amount: t.amount,
        first: first,
        trailingLabel: 'Remind',
        trailing: PillButton(
          key: Key('remind-${t.key}'),
          label: 'Remind',
          style: PillStyle.outline,
          compact: true,
          busy: busy == 'remind',
          onTap: locked ? null : () => _remind(t),
        ),
      );
    }
    final when = _when(t.claimedAt);
    return SettleRow(
      key: Key('settle-row-${t.key}'),
      person: t.from,
      title: t.from.shortName,
      subtitle: when.isEmpty ? 'Says paid' : 'Says paid, $when',
      amount: t.amount,
      first: first,
      trailingLabel: 'Confirm',
      trailing: PillButton(
        key: Key('confirm-${t.key}'),
        label: 'Confirm',
        compact: true,
        busy: busy == 'confirm',
        onTap: locked ? null : () => _confirm(t),
      ),
      below: PillButton(
        key: Key('reject-${t.key}'),
        label: "I didn't get it",
        style: PillStyle.text,
        compact: true,
        busy: busy == 'reject',
        onTap: locked ? null : () => _reject(t),
      ),
    );
  }

  Widget _otherRow(SettleTransfer t, {required bool first}) {
    final claimed = t.status == TransferStatus.claimed;
    return SettleRow(
      key: Key('settle-row-${t.key}'),
      person: t.from,
      title: '${t.from.shortName} pays ${t.to.shortName}',
      subtitle: claimed ? 'Says paid, waiting for ${t.to.shortName} to confirm' : t.note,
      amount: t.amount,
      first: first,
      quiet: true,
    );
  }

  Widget _settledRow(SettleTransfer t, {required bool first}) {
    final me = _myId ?? '';
    final String title;
    final SettlePerson face;
    if (t.from.id == me) {
      title = 'You paid ${t.to.shortName}';
      face = t.to;
    } else if (t.to.id == me) {
      title = '${t.from.shortName} paid you';
      face = t.from;
    } else {
      title = '${t.from.shortName} paid ${t.to.shortName}';
      face = t.from;
    }
    final at = t.settledAt;
    return SettleRow(
      key: Key('settle-row-${t.key}'),
      person: face,
      title: title,
      subtitle: at == null ? '' : DateFormat('d MMM').format(at),
      amount: t.amount,
      first: first,
      quiet: true,
      trailingLabel: 'Settled',
      trailing: const SettledChip(),
    );
  }
}

/// What the ride's settling-up comes to for me, and how far along everyone is.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.data, required this.rideName, required this.myId});

  final SettleUp data;
  final String rideName;
  final String myId;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final String label;
    final double? amount;
    final everySettled = data.transfers.every((t) => t.status == TransferStatus.settled);
    if (data.youOwe > 0) {
      label = 'You owe';
      amount = data.youOwe;
    } else if (data.owedToYou > 0) {
      label = 'You are owed';
      amount = data.owedToYou;
    } else if (everySettled) {
      label = 'All settled';
      amount = null;
    } else if (data.youPay(myId).isNotEmpty) {
      // Everything I owe is marked paid; the payees have yet to confirm.
      label = 'Waiting for confirmation';
      amount = null;
    } else {
      label = 'Nothing for you to pay';
      amount = null;
    }
    final shown = amount;
    final total = data.totalCount;
    final done = data.settledCount.clamp(0, total);
    final heading = [
      if (rideName.trim().isNotEmpty) rideName.trim(),
      'trip spend ${rupees(data.totalSpend)}',
    ].join(' · ');

    return Container(
      key: const Key('settle-summary'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(color: c.surfaceSunken, borderRadius: AppRadius.panelR),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(heading, style: AppTypography.footnote.copyWith(color: c.ink2)),
          const SizedBox(height: AppSpacing.sm),
          if (shown != null) ...[
            Text(label, style: AppTypography.callout.copyWith(color: c.ink)),
            AnimatedCount(
              value: shown,
              builder: (_, v) => Text(
                rupees(v >= shown - 0.005 ? shown : v.roundToDouble()),
                style: AppTypography.display.copyWith(color: c.ink),
              ),
            ),
          ] else
            Text(label, style: AppTypography.display.copyWith(color: c.ink)),
          if (total > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            ClipRRect(
              borderRadius: AppRadius.pillR,
              child: Container(
                height: 8,
                color: c.rule,
                alignment: Alignment.centerLeft,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: done / total),
                  duration: AppDuration.slow,
                  curve: Curves.easeOutCubic,
                  builder: (_, f, __) => FractionallySizedBox(
                    widthFactor: f,
                    child: Container(color: c.brand),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '$done of $total ${total == 1 ? 'payment' : 'payments'} settled',
              style: AppTypography.footnote.copyWith(color: c.ink2),
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xl, bottom: AppSpacing.xxs),
        child: Text(text, style: AppTypography.heading.copyWith(color: context.c.ink)),
      );
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.xxxl, AppSpacing.xl, AppSpacing.xxxl),
      children: [
        Icon(Icons.cloud_off_rounded, size: 40, color: c.ink3),
        const SizedBox(height: AppSpacing.sm),
        Text(message, textAlign: TextAlign.center, style: AppTypography.callout.copyWith(color: c.ink2)),
        const SizedBox(height: AppSpacing.md),
        Center(child: PillButton(label: 'Try again', style: PillStyle.outline, compact: true, onTap: onRetry)),
      ],
    );
  }
}
