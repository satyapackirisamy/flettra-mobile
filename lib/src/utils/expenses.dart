/// The trip expense tracker's own sums and words, kept apart from its screens
/// so they can be tested without one.
library;

import 'package:flutter/material.dart';

import '../theme/flettra_colors.dart';
import 'money.dart';
import 'user_display.dart';

/// What a trip's money goes on. The ids are the server's.
enum ExpenseCategory {
  fuel('fuel', 'Fuel', Icons.local_gas_station_rounded),
  food('food', 'Food', Icons.restaurant_rounded),
  stay('stay', 'Stay', Icons.hotel_rounded),
  tolls('tolls', 'Tolls', Icons.toll_rounded),
  repairs('repairs', 'Repairs', Icons.build_rounded),
  activities('activities', 'Activities', Icons.confirmation_number_rounded),
  other('other', 'Other', Icons.receipt_long_rounded);

  const ExpenseCategory(this.id, this.label, this.icon);

  final String id;
  final String label;
  final IconData icon;

  /// The category the server sent. Anything unknown, from a newer server or an
  /// older expense, is [other].
  static ExpenseCategory of(Object? id) {
    final wanted = id?.toString();
    for (final category in values) {
      if (category.id == wanted) return category;
    }
    return other;
  }

  /// One colour per category for charts, all from the app's own palette.
  /// [other] is the quiet one, so the named categories carry the chart.
  Color color(FlettraColors c) => switch (this) {
        fuel => c.brand,
        // In Nightshift the brand is the lime too, so Stay takes a deeper
        // tone of it there or the two slices could not be told apart.
        stay => c.brand == c.highlight
            ? Color.lerp(c.highlight, c.onHighlight, 0.5)!
            : c.highlight,
        food => c.route,
        tolls => c.warn,
        repairs => c.bad,
        activities => c.ok,
        other => c.ink3,
      };
}

/// Someone on the trip: the organiser or a rider who joined.
class TripMember {
  const TripMember(this.id, this.name);

  final String id;
  final String name;

  /// "Sathya" from "Sathya Prakash": what a chip or a settle-up line shows.
  String get firstName => firstNameOf(name);
}

String firstNameOf(String name) {
  final first = name.trim().split(RegExp(r'\s+')).first;
  return first.isEmpty ? name : first;
}

/// Everyone an expense on [ride] can be paid by or split among, organiser first.
List<TripMember> tripMembersOf(Map<String, dynamic> ride) {
  final members = <TripMember>[];
  final seen = <String>{};
  void add(Object? person) {
    if (person is! Map || person['id'] == null) return;
    final id = person['id'].toString();
    if (seen.add(id)) members.add(TripMember(id, userName(person, fallback: 'Rider')));
  }

  add(ride['driver']);
  for (final passenger in (ride['passengers'] as List?) ?? const []) {
    add(passenger);
  }
  return members;
}

double amountOf(Object? raw) => double.tryParse('${raw ?? ''}') ?? 0;

/// `₹1,200`, or `₹1,200.50` when there are paise to show.
String rupees(num value) {
  final paise = (value.abs() * 100).round() % 100;
  final whole = '₹${formatRupees(value)}';
  return paise == 0 ? whole : '$whole.${paise.toString().padLeft(2, '0')}';
}

/// The ids an expense is shared by. No list on the expense means everyone.
List<String> splitIdsOf(Map expense, List<TripMember> members) {
  final listed = (expense['splitAmong'] as List?)?.map((id) => id.toString()).toList();
  if (listed == null || listed.isEmpty) return members.map((m) => m.id).toList();
  return listed;
}

/// "Sathya paid · everyone" or "Sathya paid · 3 riders".
String expenseSubtitle(Map expense, List<TripMember> members) {
  final payer = firstNameOf(userName(expense['payer'], fallback: 'Rider'));
  final among = splitIdsOf(expense, members);
  final everyone = among.length >= members.length && members.every((m) => among.contains(m.id));
  final who = everyone
      ? 'everyone'
      : among.length == 1
          ? 'only ${_firstNameFor(among.first, members)}'
          : '${among.length} riders';
  return '$payer paid · $who';
}

String _firstNameFor(String id, List<TripMember> members) {
  for (final member in members) {
    if (member.id == id) return member.firstName;
  }
  return '1 rider';
}

/// Whether [userId] may change or remove [expense]: the rider who entered it,
/// the one who paid it, or the trip's organiser. The server holds the same rule.
bool canChangeExpense(Map expense, String? userId, Object? organiserId) {
  if (userId == null) return false;
  return expense['createdById']?.toString() == userId ||
      expense['payerId']?.toString() == userId ||
      organiserId?.toString() == userId;
}

/// "₹150 each across 4", for under the split chips.
String eachShareLabel(double amount, int people) {
  if (amount <= 0 || people <= 0) return '';
  if (people == 1) return 'Not split: one rider covers it';
  return '${rupees((amount / people * 100).round() / 100)} each across $people';
}

/// One payment that settles up: [from] pays [to] [amount].
class Settlement {
  const Settlement({required this.from, required this.to, required this.amount, String? fromShort, String? toShort})
      : _fromShort = fromShort,
        _toShort = toShort;

  final String from;
  final String to;
  final double amount;
  final String? _fromShort;
  final String? _toShort;

  /// "Gowtham → Karthik"
  String get who => '${_fromShort ?? firstNameOf(from)} → ${_toShort ?? firstNameOf(to)}';
}

/// What to call each rider in a short line: the first name, or "Karthik R."
/// when two riders on the trip share one, so "Karthik → Karthik" never appears
/// for two different people who can be told apart.
Map<String, String> shortNamesOf(Iterable<String> fullNames) {
  final names = fullNames.map((n) => n.trim()).toSet();
  final sharing = <String, int>{};
  for (final name in names) {
    final first = firstNameOf(name).toLowerCase();
    sharing[first] = (sharing[first] ?? 0) + 1;
  }
  return {
    for (final name in names) name: _shortName(name, (sharing[firstNameOf(name).toLowerCase()] ?? 1) > 1),
  };
}

String _shortName(String name, bool shared) {
  final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (!shared || words.length < 2) return firstNameOf(name);
  return '${words.first} ${words.last[0].toUpperCase()}.';
}

List<Settlement> settlementsOf(Map<String, dynamic>? balances) {
  final rows = ((balances?['settlements'] as List?) ?? const []).whereType<Map>().toList();
  // Everyone on the trip, not only those who owe: a rider who is square still
  // makes a namesake's first name ambiguous.
  final short = shortNamesOf([
    for (final row in (balances?['balances'] as List?) ?? const [])
      if (row is Map) '${row['userName'] ?? ''}',
    for (final row in rows) ...['${row['fromName'] ?? 'Rider'}', '${row['toName'] ?? 'Rider'}'],
  ]);
  return [
    for (final row in rows)
      Settlement(
        from: '${row['fromName'] ?? 'Rider'}',
        to: '${row['toName'] ?? 'Rider'}',
        amount: amountOf(row['amount']),
        fromShort: short['${row['fromName'] ?? 'Rider'}'.trim()],
        toShort: short['${row['toName'] ?? 'Rider'}'.trim()],
      ),
  ];
}

/// A slice of the trip's spend.
class CategorySpend {
  const CategorySpend(this.category, this.amount, this.count);

  final ExpenseCategory category;
  final double amount;
  final int count;
}

/// Spend by category, biggest first. Read from the expenses themselves so the
/// chart and the list beside it can never disagree.
List<CategorySpend> spendByCategory(List<dynamic> expenses) {
  final sums = <ExpenseCategory, double>{};
  final counts = <ExpenseCategory, int>{};
  for (final expense in expenses) {
    if (expense is! Map) continue;
    final category = ExpenseCategory.of(expense['category']);
    sums[category] = (sums[category] ?? 0) + amountOf(expense['amount']);
    counts[category] = (counts[category] ?? 0) + 1;
  }
  final rows = [
    for (final entry in sums.entries) CategorySpend(entry.key, entry.value, counts[entry.key] ?? 0),
  ]..sort((a, b) => b.amount.compareTo(a.amount));
  return rows;
}

/// A day of the trip and what was spent on it.
class DaySpend {
  const DaySpend(this.day, this.amount);

  final DateTime day;
  final double amount;
}

/// Spend per calendar day, oldest first, in the phone's own time.
List<DaySpend> spendByDay(List<dynamic> expenses) {
  final sums = <DateTime, double>{};
  for (final expense in expenses) {
    if (expense is! Map) continue;
    final at = DateTime.tryParse('${expense['createdAt'] ?? ''}')?.toLocal();
    if (at == null) continue;
    final day = DateTime(at.year, at.month, at.day);
    sums[day] = (sums[day] ?? 0) + amountOf(expense['amount']);
  }
  final days = sums.keys.toList()..sort();
  return [for (final day in days) DaySpend(day, sums[day]!)];
}

/// Whole percentages that add up to exactly 100, largest remainders first, so
/// a legend never reads 99% or 101%.
List<int> wholePercents(List<double> amounts) {
  final total = amounts.fold<double>(0, (sum, a) => sum + a);
  if (total <= 0) return List.filled(amounts.length, 0);

  final exact = [for (final a in amounts) a / total * 100];
  final floors = [for (final e in exact) e.floor()];
  var left = 100 - floors.fold<int>(0, (sum, f) => sum + f);
  final order = List.generate(amounts.length, (i) => i)
    ..sort((a, b) => (exact[b] - floors[b]).compareTo(exact[a] - floors[a]));
  for (final i in order) {
    if (left <= 0) break;
    floors[i] += 1;
    left -= 1;
  }
  return floors;
}

final List<(ExpenseCategory, RegExp)> _categoryWords = [
  (ExpenseCategory.fuel, RegExp(r'\b(fuel|petrol|diesel|gas|refill|refuel|bunk|cng|charging)\b')),
  (ExpenseCategory.food, RegExp(r'\b(food|lunch|dinner|breakfast|brunch|snacks?|tea|chai|coffee|tiffin|meals?|restaurant|dhaba|biryani|juice|water|drinks?)\b')),
  (ExpenseCategory.stay, RegExp(r'\b(stay|hotel|rooms?|lodge|lodging|resort|homestay|hostel|airbnb|villa|camp|camping|tent|cottage)\b')),
  (ExpenseCategory.tolls, RegExp(r'\b(tolls?|fastag|parking|permit|checkpost|ferry)\b')),
  (ExpenseCategory.repairs, RegExp(r'\b(repairs?|puncture|service|mechanic|tyre|tire|tube|chain|oil|spares?|brake|clutch|towing|tow)\b')),
  (ExpenseCategory.activities, RegExp(r'\b(tickets?|entry|entrance|safari|boating|boat|trek|trekking|rafting|museum|guide|activity|activities)\b')),
];

/// The category a description most likely belongs to, so the editor can pick
/// one as the rider types. The server guesses the same way when none is sent.
ExpenseCategory guessExpenseCategory(String description) {
  final text = description.toLowerCase();
  for (final (category, words) in _categoryWords) {
    if (words.hasMatch(text)) return category;
  }
  return ExpenseCategory.other;
}
