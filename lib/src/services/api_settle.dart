import 'package:dio/dio.dart';

import 'api_service.dart';
import '../utils/user_display.dart';

/// Where a payment between two riders stands.
enum TransferStatus {
  /// Still owed.
  due,

  /// The payer says they paid; the payee has not confirmed yet.
  claimed,

  /// The payee confirmed the money arrived.
  settled;

  static TransferStatus of(Object? raw) => switch ('$raw') {
        'claimed' => claimed,
        'settled' => settled,
        _ => due,
      };
}

/// How the payer says they paid.
enum PayMethod {
  /// Paid outside Flettra. The only method the app sends: riders pay each
  /// other however they like and mark it here.
  other('other');

  const PayMethod(this.id);

  final String id;

  static PayMethod? of(Object? raw) => switch ('$raw') {
        'other' => other,
        _ => null,
      };
}

/// Someone on the ride, as the settle-up rows name them.
class SettlePerson {
  const SettlePerson({required this.id, required this.firstName, this.lastName = '', this.profilePicture});

  final String id;
  final String firstName;
  final String lastName;
  final String? profilePicture;

  String get fullName => userName({'firstName': firstName, 'lastName': lastName}, fallback: 'Rider');

  /// The first name, or "Rider" when the server sent none.
  String get shortName => firstName.trim().isEmpty ? 'Rider' : firstName.trim();

  static SettlePerson fromJson(Object? json) {
    if (json is! Map) return const SettlePerson(id: '', firstName: 'Rider');
    final picture = json['profilePicture'];
    return SettlePerson(
      id: '${json['id'] ?? ''}',
      firstName: '${json['firstName'] ?? ''}'.trim(),
      lastName: '${json['lastName'] ?? ''}'.trim(),
      profilePicture: picture is String && picture.trim().isNotEmpty ? picture : null,
    );
  }
}

/// One payment that settles the ride: [from] pays [to] [amount].
class SettleTransfer {
  const SettleTransfer({
    required this.key,
    required this.from,
    required this.to,
    required this.amount,
    required this.status,
    this.settlementId,
    this.method,
    this.claimedAt,
    this.settledAt,
    this.note = '',
  });

  final String key;
  final SettlePerson from;
  final SettlePerson to;
  final double amount;
  final TransferStatus status;

  /// Set once the payer has marked it paid.
  final String? settlementId;
  final PayMethod? method;
  final DateTime? claimedAt;
  final DateTime? settledAt;


  /// What the debt is for, e.g. "Fuel and stay". May be empty.
  final String note;

  bool involves(String userId) => from.id == userId || to.id == userId;

  static SettleTransfer fromJson(Map json) {
    return SettleTransfer(
      key: '${json['key'] ?? ''}',
      from: SettlePerson.fromJson(json['from']),
      to: SettlePerson.fromJson(json['to']),
      amount: _amount(json['amount']),
      status: TransferStatus.of(json['status']),
      settlementId: json['settlementId'] == null ? null : '${json['settlementId']}',
      method: PayMethod.of(json['method']),
      claimedAt: _time(json['claimedAt']),
      settledAt: _time(json['settledAt']),
      note: json['note'] is String ? (json['note'] as String).trim() : '',
    );
  }
}

/// `GET /expenses/ride/:rideId/settle-up`: everything the settle-up screen shows.
class SettleUp {
  const SettleUp({
    this.totalSpend = 0,
    this.youOwe = 0,
    this.owedToYou = 0,
    this.settledCount = 0,
    this.totalCount = 0,
    this.transfers = const [],
  });

  final double totalSpend;

  /// The sum of my `due` payments.
  final double youOwe;

  /// The sum of `due` and `claimed` payments to me.
  final double owedToYou;
  final int settledCount;
  final int totalCount;
  final List<SettleTransfer> transfers;

  static SettleUp fromJson(Object? json) {
    if (json is! Map) return const SettleUp();
    return SettleUp(
      totalSpend: _amount(json['totalSpend']),
      youOwe: _amount(json['youOwe']),
      owedToYou: _amount(json['owedToYou']),
      settledCount: _count(json['settledCount']),
      totalCount: _count(json['totalCount']),
      transfers: [
        for (final row in (json['transfers'] as List?) ?? const [])
          if (row is Map) SettleTransfer.fromJson(row),
      ],
    );
  }

  /// My payments still to make or waiting for the payee: "You pay".
  List<SettleTransfer> youPay(String me) =>
      [for (final t in transfers) if (t.from.id == me && t.status != TransferStatus.settled) t];

  /// Payments to me still to come or to confirm: "Pays you".
  List<SettleTransfer> paysYou(String me) =>
      [for (final t in transfers) if (t.to.id == me && t.status != TransferStatus.settled) t];

  /// Open payments that do not involve me, shown read-only.
  List<SettleTransfer> betweenOthers(String me) =>
      [for (final t in transfers) if (!t.involves(me) && t.status != TransferStatus.settled) t];

  List<SettleTransfer> settled() => [for (final t in transfers) if (t.status == TransferStatus.settled) t];
}

double _amount(Object? raw) => raw is num ? raw.toDouble() : double.tryParse('${raw ?? ''}') ?? 0;

int _count(Object? raw) => raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}') ?? 0;

DateTime? _time(Object? raw) => raw == null ? null : DateTime.tryParse('$raw')?.toLocal();

/// The settle-up endpoints. Every POST except [remindToPay] answers with the
/// whole settle-up, so the screen redraws from what the server now holds.
extension SettleApi on ApiService {
  Future<SettleUp> getSettleUp(String rideId) async {
    // Always ask the server: a confirmation by the other rider must show on
    // the next pull to refresh, never an earlier copy kept along the way.
    final res = await client.get('/expenses/ride/$rideId/settle-up',
        options: Options(headers: {'Cache-Control': 'no-cache'}));
    return SettleUp.fromJson(res.data);
  }

  /// I say I paid [toUserId] [amount]. It stays "waiting" until they confirm.
  Future<SettleUp> markPaid(String rideId, {required String toUserId, required double amount, required PayMethod method}) async {
    final res = await client.post('/expenses/ride/$rideId/settlements', data: {
      'toUserId': toUserId,
      'amount': double.parse(amount.toStringAsFixed(2)),
      'method': method.id,
    });
    return SettleUp.fromJson(res.data);
  }

  /// The money reached me.
  Future<SettleUp> confirmSettlement(String settlementId) async {
    final res = await client.post('/expenses/settlements/$settlementId/confirm');
    return SettleUp.fromJson(res.data);
  }

  /// The money did not reach me: the debt is due again.
  Future<SettleUp> rejectSettlement(String settlementId) async {
    final res = await client.post('/expenses/settlements/$settlementId/reject');
    return SettleUp.fromJson(res.data);
  }

  /// Nudges [userId], who owes me, to pay.
  Future<void> remindToPay(String rideId, String userId) async {
    await client.post('/expenses/ride/$rideId/remind', data: {'userId': userId});
  }
}
