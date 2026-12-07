import 'dart:io';

import 'package:flettra_mobile/src/utils/expense_report_pdf.dart';
import 'package:flettra_mobile/src/utils/expenses.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

void main() {
  const members = [
    TripMember('s', 'Sathya Prakash'),
    TripMember('g', 'Gowtham'),
    TripMember('k', 'Karthik R'),
  ];

  group('who is on the trip', () {
    test('organiser first, each rider once', () {
      final found = tripMembersOf({
        'driver': {'id': 's', 'name': 'Sathya Prakash'},
        'passengers': [
          {'id': 'g', 'firstName': 'Gowtham'},
          {'id': 's', 'name': 'Sathya Prakash'},
          null,
        ],
      });
      expect(found.map((m) => m.id), ['s', 'g']);
      expect(found.first.firstName, 'Sathya');
    });
  });

  group('money', () {
    test('shows paise only when there are some', () {
      expect(rupees(1200), '₹1,200');
      expect(rupees(1200.5), '₹1,200.50');
      expect(rupees(0), '₹0');
    });

    test('each share', () {
      expect(eachShareLabel(600, 4), '₹150 each across 4');
      expect(eachShareLabel(100, 3), '₹33.33 each across 3');
      expect(eachShareLabel(0, 3), '');
      expect(eachShareLabel(500, 1), 'Not split: one rider covers it');
    });
  });

  group('an expense row', () {
    test('says who paid and who shares it', () {
      expect(
        expenseSubtitle({'payer': {'name': 'Sathya Prakash'}, 'splitAmong': null}, members),
        'Sathya paid · everyone',
      );
      expect(
        expenseSubtitle({'payer': {'name': 'Gowtham'}, 'splitAmong': ['s', 'g']}, members),
        'Gowtham paid · 2 riders',
      );
      expect(
        expenseSubtitle({'payer': {'name': 'Gowtham'}, 'splitAmong': ['k']}, members),
        'Gowtham paid · only Karthik',
      );
    });

    test('can be changed by who entered it, who paid it, or the organiser', () {
      const expense = {'createdById': 'g', 'payerId': 'k'};
      expect(canChangeExpense(expense, 'g', 's'), isTrue);
      expect(canChangeExpense(expense, 'k', 's'), isTrue);
      expect(canChangeExpense(expense, 's', 's'), isTrue);
      expect(canChangeExpense(expense, 'x', 's'), isFalse);
      expect(canChangeExpense(expense, null, 's'), isFalse);
    });
  });

  group('categories', () {
    test('an unknown id is "other"', () {
      expect(ExpenseCategory.of('fuel'), ExpenseCategory.fuel);
      expect(ExpenseCategory.of('spaceship'), ExpenseCategory.other);
      expect(ExpenseCategory.of(null), ExpenseCategory.other);
    });

    test('are guessed from what was typed', () {
      expect(guessExpenseCategory('Petrol at Krishnagiri'), ExpenseCategory.fuel);
      expect(guessExpenseCategory('Lunch'), ExpenseCategory.food);
      expect(guessExpenseCategory('Rooms for 2 nights'), ExpenseCategory.stay);
      expect(guessExpenseCategory('misc'), ExpenseCategory.other);
    });

    test('are summed biggest first', () {
      final spend = spendByCategory([
        {'category': 'food', 'amount': '500.00'},
        {'category': 'fuel', 'amount': '1500.00'},
        {'category': 'food', 'amount': '250.00'},
      ]);
      expect(spend.map((s) => (s.category, s.amount, s.count)), [
        (ExpenseCategory.fuel, 1500.0, 1),
        (ExpenseCategory.food, 750.0, 2),
      ]);
    });

    test('percentages always add up to 100', () {
      expect(wholePercents([1, 1, 1]), [34, 33, 33]);
      expect(wholePercents([45, 30, 17, 8]), [45, 30, 17, 8]);
      expect(wholePercents([]), isEmpty);
      expect(wholePercents([0, 0]), [0, 0]);
    });
  });

  group('settle up', () {
    test('reads who pays whom', () {
      final lines = settlementsOf({
        'settlements': [
          {'fromName': 'Gowtham', 'toName': 'Karthik R', 'amount': 1000},
          {'fromName': 'Prabhu', 'toName': 'Sathya Prakash', 'amount': 1200},
        ],
      });
      expect(lines.map((l) => '${l.who} ${rupees(l.amount)}'), [
        'Gowtham → Karthik ₹1,000',
        'Prabhu → Sathya ₹1,200',
      ]);
    });

    test('tells apart two riders who share a first name', () {
      final lines = settlementsOf({
        'balances': [
          {'userName': 'Karthik Raja'},
          {'userName': 'Karthik Mohan'},
          {'userName': 'Gowtham S'},
        ],
        'settlements': [
          {'fromName': 'Karthik Raja', 'toName': 'Gowtham S', 'amount': 500},
          {'fromName': 'Gowtham S', 'toName': 'Karthik Mohan', 'amount': 200},
        ],
      });
      expect(lines.map((l) => l.who), ['Karthik R. → Gowtham', 'Gowtham → Karthik M.']);
    });

    test('a namesake who is square still makes the first name ambiguous', () {
      final lines = settlementsOf({
        'balances': [
          {'userName': 'Karthik Raja'},
          {'userName': 'Karthik Mohan'},
        ],
        'settlements': [
          {'fromName': 'Gowtham', 'toName': 'Karthik Raja', 'amount': 500},
        ],
      });
      expect(lines.single.who, 'Gowtham → Karthik R.');
    });

    test('is empty when nobody owes anything', () {
      expect(settlementsOf(null), isEmpty);
      expect(settlementsOf({'settlements': []}), isEmpty);
    });
  });

  test('spend by day is in trip order', () {
    final days = spendByDay([
      {'createdAt': '2026-12-02T10:00:00', 'amount': 300},
      {'createdAt': '2026-12-01T09:00:00', 'amount': 100},
      {'createdAt': '2026-12-02T18:00:00', 'amount': 200},
      {'createdAt': 'nonsense', 'amount': 999},
    ]);
    expect(days.map((d) => (d.day.day, d.amount)), [(1, 100.0), (2, 500.0)]);
  });

  group('the PDF report', () {
    test('builds with the app font, rupee sign included', () async {
      pw.Font font(String name) =>
          pw.Font.ttf(File('assets/fonts/$name.ttf').readAsBytesSync().buffer.asByteData());

      final bytes = await buildExpenseReportPdf(
        ExpenseReport(
          tripName: 'Chennai → Pondicherry',
          route: 'Chennai → Pondicherry',
          members: members,
          madeAt: DateTime(2026, 12, 7),
          expenses: [
            {
              'description': 'Lunch',
              'amount': '600.00',
              'category': 'food',
              'payer': {'name': 'Sathya Prakash'},
              'splitAmong': null,
              'createdAt': '2026-12-01T13:00:00',
            },
            {
              'description': 'Petrol',
              'amount': '1500.00',
              'category': 'fuel',
              'payer': {'name': 'Karthik R'},
              'splitAmong': ['s', 'k'],
              'createdAt': '2026-12-01T09:00:00',
            },
          ],
          balances: {
            'total': 2100,
            'balances': [
              {'userName': 'Sathya Prakash', 'paid': 600, 'share': 950, 'balance': -350},
              {'userName': 'Gowtham', 'paid': 0, 'share': 200, 'balance': -200},
              {'userName': 'Karthik R', 'paid': 1500, 'share': 950, 'balance': 550},
            ],
            'settlements': [
              {'fromName': 'Sathya Prakash', 'toName': 'Karthik R', 'amount': 350},
              {'fromName': 'Gowtham', 'toName': 'Karthik R', 'amount': 200},
            ],
          },
        ),
        regular: font('DMSans-Regular'),
        bold: font('DMSans-Bold'),
      );

      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(bytes.length, greaterThan(2000));
      File('${Directory.systemTemp.path}/flettra-expense-report-test.pdf').writeAsBytesSync(bytes);
    });

    test('names its file plainly', () {
      expect(expenseReportFileName('Chennai → Pondicherry'), 'flettra-expenses-chennai-pondicherry.pdf');
      expect(expenseReportFileName('  '), 'flettra-expenses-trip.pdf');
    });
  });
}
