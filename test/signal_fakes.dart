import 'dart:async';

import 'package:flettra_mobile/src/services/api_signals.dart';
import 'package:flettra_mobile/src/services/signal_speech.dart';
import 'package:flettra_mobile/src/utils/signal_models.dart';

/// The server's side of quick signals, in memory.
class FakeSignals {
  FakeSignals({DateTime Function()? clock}) : clock = clock ?? DateTime.now;

  DateTime Function() clock;

  /// What `GET /rides/:id/signals` answers.
  List<RideSignal> recent = [];
  int reads = 0;

  /// Every signal sent: its kind and where from.
  final List<({SignalKind kind, double? lat, double? lng})> sent = [];
  final List<String> acked = [];

  /// Thrown by the next send, once.
  Object? sendError;

  /// Holds the next send until it is completed.
  Completer<void>? hold;

  /// How many riders a signal goes to.
  int recipients = 3;
  int _n = 0;

  SignalApi get api => SignalApi(
        recent: (rideId) async {
          reads++;
          return [...recent];
        },
        send: (rideId, kind, {lat, lng}) async {
          sent.add((kind: kind, lat: lat, lng: lng));
          await hold?.future;
          final error = sendError;
          if (error != null) {
            sendError = null;
            throw error;
          }
          return RideSignal(
            id: 'mine-${++_n}',
            rideId: rideId,
            kind: kind,
            senderId: 'me-1',
            senderName: 'Me',
            at: clock(),
            lat: lat,
            lng: lng,
            mine: true,
            recipients: recipients,
          );
        },
        ack: (rideId, signalId) async {
          acked.add(signalId);
          final s = recent.where((s) => s.id == signalId).firstOrNull ??
              fakeSignal(id: signalId, at: clock());
          return s.copyWith(acked: true);
        },
      );
}

/// A signal from Arjun unless said otherwise.
RideSignal fakeSignal({
  String id = 's-1',
  SignalKind kind = SignalKind.fuelStop,
  String senderId = 'host-1',
  String senderName = 'Arjun',
  DateTime? at,
  double? lat,
  double? lng,
  bool mine = false,
  bool acked = false,
  List<SignalAck> acks = const [],
  int recipients = 3,
}) =>
    RideSignal(
      id: id,
      rideId: 'ride-1',
      kind: kind,
      senderId: senderId,
      senderName: senderName,
      at: at ?? DateTime.now(),
      lat: lat,
      lng: lng,
      mine: mine,
      acked: acked,
      acks: acks,
      recipients: recipients,
    );

/// A signal as the server sends it, for socket events and API answers.
Map<String, dynamic> signalJson(RideSignal s) => {
      'id': s.id,
      'rideId': s.rideId,
      'kind': s.kind.wire,
      'label': s.kind.label,
      'senderId': s.senderId,
      'senderName': s.senderName,
      'lat': s.lat,
      'lng': s.lng,
      'at': s.at.toUtc().toIso8601String(),
      'mine': s.mine,
      'acked': s.acked,
      'acks': [
        for (final a in s.acks)
          {'userId': a.userId, 'name': a.name, 'at': a.at.toUtc().toIso8601String()},
      ],
      'recipients': s.recipients,
    };

/// A "Got it" as the live room sends it.
Map<String, dynamic> ackJson(String signalId, String userId, String name,
        {int recipients = 3, DateTime? at}) =>
    {
      'rideId': 'ride-1',
      'signalId': signalId,
      'userId': userId,
      'name': name,
      'at': (at ?? DateTime.now()).toUtc().toIso8601String(),
      'recipients': recipients,
    };

/// The phone's voice, written down instead of spoken.
class FakeSpeaker implements SignalSpeaker {
  final List<String> said = [];

  /// Whether each line was free to set the phone's audio up for itself.
  final List<bool> owned = [];
  int stops = 0;

  @override
  Future<void> say(String text, {bool ownsAudio = true}) async {
    said.add(text);
    owned.add(ownsAudio);
  }

  @override
  Future<void> stop() async => stops++;
}
