import 'package:flutter/material.dart';

import 'live_route.dart';
import 'polyline.dart';
import 'road_hazard.dart' show hazardOnRouteKm, hazardRiderOffRouteKm;

/// Quick signals on a live ride: what they are, and the words for them. No
/// network and no widgets here, so all of it is unit tested.
///
/// A signal is one tap to the whole group. "Need help" is a breakdown or a
/// puncture; an emergency is the SOS, which is its own thing.
enum SignalKind {
  fuelStop('fuel_stop', 'Fuel stop', Icons.local_gas_station_rounded),
  regroup('regroup', 'Regroup', Icons.groups_rounded),
  takeBreak('break', 'Break', Icons.local_cafe_rounded),
  slowDown('slow_down', 'Slow down', Icons.speed_rounded),
  allGood('all_good', 'All good', Icons.thumb_up_alt_rounded),
  needHelp('need_help', 'Need help', Icons.build_rounded);

  const SignalKind(this.wire, this.label, this.icon);

  /// The name the server knows it by.
  final String wire;

  /// What the group reads: "Fuel stop".
  final String label;
  final IconData icon;

  static SignalKind? fromWire(Object? value) {
    for (final k in values) {
      if (k.wire == value) return k;
    }
    return null;
  }

  /// What the phone says: "Arjun says fuel stop".
  String spoken(String name) {
    final who = name.trim().isEmpty ? 'A rider' : name.trim();
    return switch (this) {
      SignalKind.fuelStop => '$who says fuel stop',
      SignalKind.regroup => '$who says regroup',
      SignalKind.takeBreak => '$who says take a break',
      SignalKind.slowDown => '$who says slow down',
      SignalKind.allGood => '$who says all good',
      SignalKind.needHelp => '$who needs help',
    };
  }
}

/// One rider's "Got it".
class SignalAck {
  const SignalAck({required this.userId, required this.name, required this.at});

  final String userId;
  final String name;
  final DateTime at;

  static SignalAck? fromJson(Object? json, {DateTime Function()? clock}) {
    if (json is! Map) return null;
    final userId = '${json['userId'] ?? ''}';
    if (userId.isEmpty) return null;
    final name = '${json['name'] ?? ''}'.trim();
    return SignalAck(
      userId: userId,
      name: name.isEmpty ? 'A rider' : name,
      at: DateTime.tryParse('${json['at'] ?? ''}')?.toLocal() ??
          (clock ?? DateTime.now)(),
    );
  }
}

/// A signal as this rider sees it.
class RideSignal {
  const RideSignal({
    required this.id,
    required this.rideId,
    required this.kind,
    required this.senderId,
    required this.senderName,
    required this.at,
    this.lat,
    this.lng,
    this.mine = false,
    this.acked = false,
    this.acks = const [],
    this.recipients = 0,
  });

  final String id;
  final String rideId;
  final SignalKind kind;
  final String senderId;

  /// The sender's first name.
  final String senderName;

  /// Where the sender was, when their phone knew.
  final double? lat;
  final double? lng;
  final DateTime at;

  /// I sent it.
  final bool mine;

  /// I have tapped "Got it".
  final bool acked;
  final List<SignalAck> acks;

  /// How many riders it went to: everyone on the ride but the sender.
  final int recipients;

  RoutePoint? get position =>
      lat == null || lng == null ? null : (lat: lat!, lng: lng!);

  /// "Arjun: Fuel stop"
  String get title => '$senderName: ${kind.label}';

  RideSignal copyWith({bool? acked, List<SignalAck>? acks, int? recipients}) =>
      RideSignal(
        id: id,
        rideId: rideId,
        kind: kind,
        senderId: senderId,
        senderName: senderName,
        at: at,
        lat: lat,
        lng: lng,
        mine: mine,
        acked: acked ?? this.acked,
        acks: acks ?? this.acks,
        recipients: recipients ?? this.recipients,
      );

  /// Null for anything that is not a signal this app knows: a kind added
  /// later must not show as a blank banner.
  static RideSignal? fromJson(Object? json, {DateTime Function()? clock}) {
    if (json is! Map) return null;
    final id = '${json['id'] ?? ''}';
    final kind = SignalKind.fromWire(json['kind']);
    if (id.isEmpty || kind == null) return null;
    final name = '${json['senderName'] ?? ''}'.trim();
    final rawAcks = json['acks'];
    return RideSignal(
      id: id,
      rideId: '${json['rideId'] ?? ''}',
      kind: kind,
      senderId: '${json['senderId'] ?? ''}',
      senderName: name.isEmpty ? 'A rider' : name.split(RegExp(r'\s+')).first,
      at: DateTime.tryParse('${json['at'] ?? ''}')?.toLocal() ??
          (clock ?? DateTime.now)(),
      lat: (json['lat'] as num?)?.toDouble(),
      lng: (json['lng'] as num?)?.toDouble(),
      mine: json['mine'] == true,
      acked: json['acked'] == true,
      acks: [
        if (rawAcks is List)
          for (final a in rawAcks)
            if (SignalAck.fromJson(a, clock: clock) case final SignalAck ack) ack,
      ],
      recipients: (json['recipients'] as num?)?.toInt() ?? 0,
    );
  }

  static List<RideSignal> listFromJson(Object? json) => [
        if (json is List)
          for (final s in json)
            if (RideSignal.fromJson(s) case final RideSignal signal) signal,
      ];
}

/// What to say for a signal that came as a push while the app is open:
/// "Arjun says fuel stop". Null when the push names no signal this app knows.
String? signalSpokenFor(Map<String, dynamic> data) {
  final kind = SignalKind.fromWire(data['kind']?.toString());
  if (kind == null) return null;
  return kind.spoken('${data['senderName'] ?? ''}'.split(RegExp(r'\s+')).first);
}

/// Where the sender is from me: "2 km ahead of you", "1.5 km behind you",
/// "With you". Ahead and behind are along [line], and only when both of us
/// are on it; otherwise it is the straight distance, "3 km away". Null when
/// either position is missing: never a guess.
String? signalWhere({
  required RoutePoint? me,
  required RoutePoint? sender,
  required RouteLine? line,
}) {
  if (me == null || sender == null) return null;
  if (line != null) {
    final mine = line.locate(me.lat, me.lng);
    final theirs = line.locate(sender.lat, sender.lng);
    if (mine.offKm <= hazardRiderOffRouteKm && theirs.offKm <= hazardOnRouteKm) {
      final gap = theirs.alongKm - mine.alongKm;
      if (gap.abs() < 0.05) return 'With you';
      return gap > 0
          ? '${signalKm(gap)} ahead of you'
          : '${signalKm(-gap)} behind you';
    }
  }
  final km = kmBetweenPoints(me.lat, me.lng, sender.lat, sender.lng);
  if (km < 0.05) return 'With you';
  return '${signalKm(km)} away';
}

/// "800 m", "1.5 km", "2 km", "14 km": one decimal under ten kilometres,
/// dropped when it is a zero.
String signalKm(double km) {
  if (km < 1) return formatKm(km);
  if (km >= 10) return '${km.round()} km';
  final tenths = (km * 10).round();
  return tenths % 10 == 0 ? '${tenths ~/ 10} km' : '${tenths / 10} km';
}

/// "Just now", "40 sec ago", "4 min ago".
String signalAgo(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inSeconds < 20) return 'Just now';
  if (d.inSeconds < 60) return '${(d.inSeconds ~/ 10) * 10} sec ago';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  return '${d.inHours} h ago';
}

/// Who has tapped "Got it", for the sender: "Priya, Karthik · 1 not yet".
String signalAckLine(RideSignal signal) {
  final n = signal.recipients;
  final names = [for (final a in signal.acks) a.name];
  if (names.isEmpty) {
    if (n <= 0) return 'No one else is on this ride yet';
    return n == 1 ? 'Waiting for 1 rider' : 'Waiting for $n riders';
  }
  final shown = names.length <= 3
      ? names.join(', ')
      : '${names.take(3).join(', ')} +${names.length - 3}';
  final left = n - names.length;
  return left > 0 ? '$shown · $left not yet' : '$shown · everyone has it';
}
