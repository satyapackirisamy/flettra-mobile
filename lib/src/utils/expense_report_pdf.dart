import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../services/api_settle.dart';
import 'expenses.dart';
import 'user_display.dart';

/// Everything the trip expense report prints.
class ExpenseReport {
  const ExpenseReport({
    required this.tripName,
    required this.route,
    required this.expenses,
    required this.balances,
    required this.members,
    required this.madeAt,
    this.settleUp,
  });

  /// The ride's own name, or its route when it has none.
  final String tripName;

  /// "Chennai → Pondicherry".
  final String route;
  final List<dynamic> expenses;
  final Map<String, dynamic> balances;
  final List<TripMember> members;
  final DateTime madeAt;

  /// Who pays whom, with what has been paid. Null when it could not be
  /// loaded: the Settle up section is then left out rather than printing
  /// debts that may already be paid.
  final SettleUp? settleUp;
}

/// The Settle up table's rows: who pays whom, how much, and where it stands.
List<List<String>> settleUpReportRows(SettleUp settle) => [
      for (final t in settle.transfers)
        [
          '${t.from.fullName} → ${t.to.fullName}',
          switch (t.status) {
            TransferStatus.due => 'Owed',
            TransferStatus.claimed => 'Marked paid, waiting for confirmation',
            TransferStatus.settled => 'Settled',
          },
          rupees(t.amount),
        ],
    ];

const _ink = PdfColor.fromInt(0xFF12140F);
const _ink2 = PdfColor.fromInt(0xFF5C6156);
const _rule = PdfColor.fromInt(0xFFE2E4DA);
const _wash = PdfColor.fromInt(0xFFF3F4EF);
const _brand = PdfColor.fromInt(0xFF43600A);

/// The trip's expenses as a PDF: the settle-up first, since that is what the
/// report is opened for, then who paid, where the money went and every expense.
///
/// The fonts are passed in rather than loaded here so this can run in a test.
/// They must carry the rupee sign, which the PDF built-in fonts do not.
Future<Uint8List> buildExpenseReportPdf(
  ExpenseReport report, {
  required pw.Font regular,
  required pw.Font bold,
}) async {
  final doc = pw.Document(
    title: 'Trip expenses, ${report.tripName}',
    author: 'Flettra',
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
  );

  final settle = report.settleUp;
  final balanceRows = ((report.balances['balances'] as List?) ?? const []).whereType<Map>().toList();
  final categories = spendByCategory(report.expenses);
  final percents = wholePercents([for (final c in categories) c.amount]);
  final total = amountOf(report.balances['total']);
  // Oldest first on paper, the order the trip happened in.
  final expenses = report.expenses.whereType<Map>().toList()
    ..sort((a, b) => '${a['createdAt']}'.compareTo('${b['createdAt']}'));
  final day = DateFormat('d MMM');

  pw.Widget heading(String text) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 18, bottom: 6),
        child: pw.Text(text, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: _ink)),
      );

  pw.Widget table(List<String> headers, List<List<String>> rows, {Set<int> right = const {}, Map<int, pw.TableColumnWidth>? widths}) {
    return pw.TableHelper.fromTextArray(
      headers: headers,
      data: rows,
      columnWidths: widths,
      border: null,
      headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _ink2),
      headerDecoration: const pw.BoxDecoration(color: _wash),
      cellStyle: const pw.TextStyle(fontSize: 9.5, color: _ink),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _rule, width: 0.5))),
      cellAlignments: {
        for (var i = 0; i < headers.length; i++)
          i: right.contains(i) ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
      },
    );
  }

  pw.Widget figure(String label, String value, {bool last = false}) => pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.all(10),
          margin: pw.EdgeInsets.only(right: last ? 0 : 8),
          decoration: pw.BoxDecoration(color: _wash, borderRadius: pw.BorderRadius.circular(6)),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(label, style: const pw.TextStyle(fontSize: 8.5, color: _ink2)),
              pw.SizedBox(height: 3),
              pw.Text(value, style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: _ink)),
            ],
          ),
        ),
      );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(36, 36, 36, 40),
      footer: (context) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('Flettra · flettra.com', style: const pw.TextStyle(fontSize: 8, color: _ink2)),
          pw.Text('Page ${context.pageNumber} of ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: _ink2)),
        ],
      ),
      build: (context) => [
        pw.Text('TRIP EXPENSES',
            style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _brand, letterSpacing: 1)),
        pw.SizedBox(height: 4),
        pw.Text(report.tripName, style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: _ink)),
        pw.SizedBox(height: 2),
        pw.Text(
          [
            if (report.route.isNotEmpty && report.route != report.tripName) report.route,
            'Made ${DateFormat('d MMM yyyy').format(report.madeAt)}',
          ].join('  ·  '),
          style: const pw.TextStyle(fontSize: 9.5, color: _ink2),
        ),
        pw.SizedBox(height: 14),
        pw.Row(children: [
          figure('Total spend', rupees(total)),
          figure('Riders', '${report.members.length}'),
          figure('Expenses', '${expenses.length}', last: true),
        ]),

        if (settle != null) ...[
          heading('Settle up'),
          if (settle.transfers.isEmpty)
            pw.Text('Nobody owes anybody on this trip.', style: const pw.TextStyle(fontSize: 9.5, color: _ink2))
          else
            table(
              ['Who pays whom', 'Status', 'Amount'],
              settleUpReportRows(settle),
              right: {2},
            ),
        ],

        heading('Who paid'),
        table(
          ['Rider', 'Paid', 'Share', 'Balance'],
          [
            for (final row in balanceRows)
              [
                '${row['userName'] ?? 'Rider'}',
                rupees(amountOf(row['paid'])),
                rupees(amountOf(row['share'])),
                _signed(amountOf(row['balance'])),
              ],
          ],
          right: {1, 2, 3},
        ),

        heading('Where it went'),
        table(
          ['Category', 'Expenses', 'Amount', 'Of total'],
          [
            for (var i = 0; i < categories.length; i++)
              [
                categories[i].category.label,
                '${categories[i].count}',
                rupees(categories[i].amount),
                '${percents[i]}%',
              ],
          ],
          right: {1, 2, 3},
        ),

        heading('Every expense'),
        table(
          ['Date', 'What for', 'Category', 'Paid by', 'Split among', 'Amount'],
          [
            for (final e in expenses)
              [
                _dayOf(e, day),
                '${e['description'] ?? 'Expense'}',
                ExpenseCategory.of(e['category']).label,
                firstNameOf(userName(e['payer'], fallback: 'Rider')),
                _splitLabel(e, report.members),
                rupees(amountOf(e['amount'])),
              ],
          ],
          right: {5},
          widths: const {
            0: pw.FixedColumnWidth(44),
            1: pw.FlexColumnWidth(3),
            2: pw.FixedColumnWidth(58),
            3: pw.FlexColumnWidth(1.6),
            4: pw.FlexColumnWidth(2.4),
            5: pw.FixedColumnWidth(62),
          },
        ),
      ],
    ),
  );

  return doc.save();
}

/// "+₹750" is owed money, "−₹750" owes it.
String _signed(double value) {
  if (value.abs() < 0.005) return rupees(0);
  return '${value > 0 ? '+' : '−'}${rupees(value.abs())}';
}

String _dayOf(Map expense, DateFormat format) {
  final at = DateTime.tryParse('${expense['createdAt'] ?? ''}')?.toLocal();
  return at == null ? '' : format.format(at);
}

String _splitLabel(Map expense, List<TripMember> members) {
  final ids = splitIdsOf(expense, members);
  if (ids.length >= members.length && members.every((m) => ids.contains(m.id))) return 'Everyone';
  final names = [
    for (final m in members)
      if (ids.contains(m.id)) m.firstName,
  ];
  return names.isEmpty ? '${ids.length} riders' : names.join(', ');
}

/// A file name the share sheet and a Files folder can both live with.
String expenseReportFileName(String tripName) {
  final safe = tripName
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return 'flettra-expenses-${safe.isEmpty ? 'trip' : safe}.pdf';
}
