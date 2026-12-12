import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../services/api_settle.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/expense_report_pdf.dart';
import '../utils/expenses.dart';
import '../utils/share_sheet.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/motion.dart';

/// Where a trip's money went: by category, by rider and by day, and the
/// payments that settle it. Opened from the expenses screen with what that
/// screen already loaded, so it shows the same figures.
class ExpenseAnalyticsScreen extends StatefulWidget {
  const ExpenseAnalyticsScreen({
    super.key,
    required this.ride,
    required this.expenses,
    required this.balances,
    required this.members,
    this.onSettleUp,
    this.loadSettleUp,
  });

  final Map<String, dynamic> ride;
  final List<dynamic> expenses;
  final Map<String, dynamic> balances;
  final List<TripMember> members;

  /// Opens the settle-up screen, which is where who-owes-whom lives. Null
  /// hides the row (riders not on the trip).
  final VoidCallback? onSettleUp;

  /// Fetches who pays whom for the PDF. Null, or an answer of null, leaves
  /// the PDF's Settle up section out.
  final Future<SettleUp?> Function()? loadSettleUp;

  @override
  State<ExpenseAnalyticsScreen> createState() => _ExpenseAnalyticsScreenState();
}

class _ExpenseAnalyticsScreenState extends State<ExpenseAnalyticsScreen> {
  bool _exporting = false;

  String get _route {
    final from = '${widget.ride['origin'] ?? ''}'.split(',').first.trim();
    final to = '${widget.ride['destination'] ?? ''}'.split(',').first.trim();
    if (from.isEmpty || to.isEmpty) return '$from$to';
    return '$from → $to';
  }

  String get _tripName {
    final name = '${widget.ride['name'] ?? ''}'.trim();
    return name.isNotEmpty ? name : (_route.isNotEmpty ? _route : 'Trip');
  }

  Future<void> _exportPdf(BuildContext button) async {
    if (_exporting) return;
    final origin = shareOriginOf(button);
    setState(() => _exporting = true);
    try {
      SettleUp? settle;
      try {
        settle = await widget.loadSettleUp?.call();
      } catch (_) {
        settle = null;
      }
      final bytes = await buildExpenseReportPdf(
        ExpenseReport(
          tripName: _tripName,
          route: _route,
          expenses: widget.expenses,
          balances: widget.balances,
          members: widget.members,
          madeAt: DateTime.now(),
          settleUp: settle,
        ),
        regular: pw.Font.ttf(await rootBundle.load('assets/fonts/DMSans-Regular.ttf')),
        bold: pw.Font.ttf(await rootBundle.load('assets/fonts/DMSans-Bold.ttf')),
      );
      final folder = await getTemporaryDirectory();
      final file = File('${folder.path}/${expenseReportFileName(_tripName)}');
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/pdf')],
        subject: 'Trip expenses, $_tripName',
        sharePositionOrigin: origin,
      );
    } catch (_) {
      if (mounted) showError(context, "Couldn't make the PDF. Try again.");
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final total = amountOf(widget.balances['total']);
    final categories = spendByCategory(widget.expenses);
    final days = spendByDay(widget.expenses);
    final riders = ((widget.balances['balances'] as List?) ?? const []).whereType<Map>().toList()
      ..sort((a, b) => amountOf(b['paid']).compareTo(amountOf(a['paid'])));

    Map? biggest;
    for (final e in widget.expenses.whereType<Map>()) {
      if (biggest == null || amountOf(e['amount']) > amountOf(biggest['amount'])) biggest = e;
    }

    final sections = <Widget>[
      _Figures(
        total: total,
        perRider: widget.members.isEmpty ? 0 : total / widget.members.length,
        biggest: biggest,
      ),
      if (categories.isNotEmpty) _Card(title: 'Where it went', child: _CategoryChart(categories: categories, total: total)),
      if (riders.isNotEmpty) _Card(title: 'Who paid', child: _WhoPaid(riders: riders)),
      if (days.length > 1) _Card(title: 'Day by day', child: _DayBars(days: days)),
      if (widget.onSettleUp != null && riders.isNotEmpty) _SettleUpLink(onTap: widget.onSettleUp!),
    ];

    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        title: const Text('Trip spend'),
        actions: [
          Builder(
            builder: (button) => Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: Center(
                child: Semantics(
                  button: true,
                  label: 'Export as PDF',
                  excludeSemantics: true,
                  child: Pressable(
                    onTap: _exporting ? null : () => _exportPdf(button),
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: c.surfaceSunken,
                        borderRadius: AppRadius.pillR,
                        border: Border.all(color: c.rule),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_exporting)
                            SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: c.brand),
                            )
                          else
                            Icon(Icons.picture_as_pdf_outlined, size: 16, color: c.ink),
                          const SizedBox(width: AppSpacing.xxs),
                          Text(
                            'Export PDF',
                            style: AppTypography.callout.copyWith(color: c.ink, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xxxl),
        itemCount: sections.length,
        separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.md),
        itemBuilder: (_, i) => FadeSlideIn(index: i, child: sections[i]),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.cardR,
        border: Border.all(color: c.rule),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppTypography.heading.copyWith(color: c.ink)),
          const SizedBox(height: AppSpacing.sm),
          child,
        ],
      ),
    );
  }
}

/// The three numbers the page opens with.
class _Figures extends StatelessWidget {
  const _Figures({required this.total, required this.perRider, required this.biggest});

  final double total;
  final double perRider;
  final Map? biggest;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final soft = c.onBrand.withValues(alpha: 0.72);
    final what = biggest == null ? '' : '${biggest!['description'] ?? 'Expense'}';

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(color: c.brand, borderRadius: AppRadius.panelR),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Total trip spend', style: AppTypography.footnote.copyWith(color: soft)),
          const SizedBox(height: AppSpacing.xxs),
          AnimatedCount(
            value: total,
            builder: (_, v) => Text(rupees(v.round()), style: AppTypography.hero.copyWith(color: c.onBrand)),
          ),
          const SizedBox(height: AppSpacing.md),
          Container(height: AppElevation.hairline, color: c.onBrand.withValues(alpha: 0.24)),
          const SizedBox(height: AppSpacing.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Per rider', style: AppTypography.caption.copyWith(color: soft)),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(rupees(perRider.round()), style: AppTypography.heading.copyWith(color: c.onBrand)),
                  ],
                ),
              ),
              if (biggest != null)
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Biggest expense', style: AppTypography.caption.copyWith(color: soft)),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        '${rupees(amountOf(biggest!['amount']).round())} · $what',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.heading.copyWith(color: c.onBrand),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Where it went ───────────────────────────────────────────────────────────

class _CategoryChart extends StatelessWidget {
  const _CategoryChart({required this.categories, required this.total});

  final List<CategorySpend> categories;
  final double total;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final percents = wholePercents([for (final s in categories) s.amount]);
    final top = categories.first;

    final donut = SizedBox(
      width: 132,
      height: 132,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: prefersReducedMotion(context)
                ? CustomPaint(painter: _DonutPainter(_slices(c), 1, c.surfaceRaised))
                : TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (_, t, __) => CustomPaint(painter: _DonutPainter(_slices(c), t, c.surfaceRaised)),
                  ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(top.category.icon, size: 18, color: c.ink2),
              Text('${percents.first}%', style: AppTypography.title.copyWith(color: c.ink)),
              Text(top.category.label, style: AppTypography.caption.copyWith(color: c.ink2)),
            ],
          ),
        ],
      ),
    );

    return Semantics(
      label: 'Spend by category. '
          '${[for (var i = 0; i < categories.length; i++) '${categories[i].category.label} ${percents[i]} percent'].join(', ')}',
      child: ExcludeSemantics(
        child: Row(
          children: [
            donut,
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                children: [
                  for (var i = 0; i < categories.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: categories[i].category.color(c),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: Text(
                              categories[i].category.label,
                              style: AppTypography.callout.copyWith(color: c.ink),
                            ),
                          ),
                          Text(
                            '${percents[i]}%',
                            style: AppTypography.footnote.copyWith(color: c.ink2),
                          ),
                          SizedBox(
                            width: 68,
                            child: Text(
                              rupees(categories[i].amount.round()),
                              textAlign: TextAlign.end,
                              style: AppTypography.callout.copyWith(color: c.ink, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<(double, Color)> _slices(FlettraColors c) => [
        for (final s in categories) (total <= 0 ? 0.0 : s.amount / total, s.category.color(c)),
      ];
}

/// A ring of slices starting at twelve o'clock, drawn up to [progress] of the
/// way round. Slices are parted by a thin gap in the card's own colour.
class _DonutPainter extends CustomPainter {
  _DonutPainter(this.slices, this.progress, this.gap);

  final List<(double, Color)> slices;
  final double progress;
  final Color gap;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 18.0;
    final rect = Offset.zero & size;
    final ring = rect.deflate(stroke / 2);
    var start = -math.pi / 2;
    final limit = start + 2 * math.pi * progress;

    for (final (fraction, color) in slices) {
      final sweep = 2 * math.pi * fraction;
      final end = math.min(start + sweep, limit);
      if (end > start) {
        canvas.drawArc(
          ring,
          start,
          end - start,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..color = color,
        );
      }
      start += sweep;
    }

    if (slices.length < 2) return;
    final centre = rect.center;
    final outer = size.shortestSide / 2;
    var at = -math.pi / 2;
    final parting = Paint()
      ..color = gap
      ..strokeWidth = 2;
    for (final (fraction, _) in slices) {
      if (at <= limit) {
        final direction = Offset(math.cos(at), math.sin(at));
        canvas.drawLine(centre + direction * (outer - stroke - 1), centre + direction * (outer + 1), parting);
      }
      at += 2 * math.pi * fraction;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.progress != progress || old.slices != slices || old.gap != gap;
}

// ── Who paid ────────────────────────────────────────────────────────────────

class _WhoPaid extends StatelessWidget {
  const _WhoPaid({required this.riders});

  /// Balance rows from the server, biggest payer first.
  final List<Map> riders;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final most = riders.fold<double>(0, (m, r) => math.max(m, amountOf(r['paid'])));
    final short = shortNamesOf([for (final r in riders) '${r['userName'] ?? 'Rider'}']);

    return Column(
      children: [
        for (final rider in riders)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs - 2),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        short['${rider['userName'] ?? 'Rider'}'.trim()] ?? firstNameOf('${rider['userName'] ?? 'Rider'}'),
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.callout.copyWith(color: c.ink),
                      ),
                    ),
                    Text(
                      rupees(amountOf(rider['paid']).round()),
                      style: AppTypography.callout.copyWith(color: c.ink, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                _Bar(fraction: most <= 0 ? 0 : amountOf(rider['paid']) / most, color: c.brand),
                const SizedBox(height: AppSpacing.xxs),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Share ${rupees(amountOf(rider['share']).round())}',
                        style: AppTypography.footnote.copyWith(color: c.ink2),
                      ),
                    ),
                    _BalanceLabel(amountOf(rider['balance'])),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// "Gets back ₹750", "Owes ₹750" or "Settled". Words, not only a colour.
class _BalanceLabel extends StatelessWidget {
  const _BalanceLabel(this.balance);

  final double balance;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final settled = balance.abs() < 0.5;
    final text = settled
        ? 'Settled'
        : balance > 0
            ? 'Gets back ${rupees(balance.round())}'
            : 'Owes ${rupees(balance.abs().round())}';
    return Text(
      text,
      style: AppTypography.footnote.copyWith(color: settled ? c.ink2 : (balance > 0 ? c.ok : c.bad)),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.color});

  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final width = fraction.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: AppRadius.pillR,
      child: Container(
        height: 8,
        color: c.surfaceSunken,
        alignment: Alignment.centerLeft,
        child: prefersReducedMotion(context)
            ? FractionallySizedBox(widthFactor: width, child: Container(color: color))
            : TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: width),
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeOutCubic,
                builder: (_, w, __) => FractionallySizedBox(widthFactor: w, child: Container(color: color)),
              ),
      ),
    );
  }
}

// ── Day by day ──────────────────────────────────────────────────────────────

class _DayBars extends StatelessWidget {
  const _DayBars({required this.days});

  final List<DaySpend> days;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final most = days.fold<double>(0, (m, d) => math.max(m, d.amount));
    final label = DateFormat('d MMM');
    const height = 96.0;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final day in days)
            Semantics(
              label: '${label.format(day.day)}, ${rupees(day.amount.round())}',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.only(right: AppSpacing.md),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      rupees(day.amount.round()),
                      style: AppTypography.caption.copyWith(color: c.ink2),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Container(
                      width: 28,
                      height: math.max(4, most <= 0 ? 4 : height * day.amount / most),
                      decoration: BoxDecoration(
                        color: day.amount == most ? c.brand : c.brandWash,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.chip)),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(label.format(day.day), style: AppTypography.caption.copyWith(color: c.ink2)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Settle up": who pays whom lives on its own screen, so there is one
/// version of it.
class _SettleUpLink extends StatelessWidget {
  const _SettleUpLink({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'Settle up',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.985,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          decoration: BoxDecoration(color: c.surfaceSunken, borderRadius: AppRadius.cardR),
          child: Row(
            children: [
              Icon(Icons.handshake_outlined, size: 20, color: c.ink),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Settle up', style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                    Text('See who pays whom, and mark payments',
                        style: AppTypography.footnote.copyWith(color: c.ink2)),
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
