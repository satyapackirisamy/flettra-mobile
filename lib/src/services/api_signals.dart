import '../utils/signal_models.dart';
import 'api_service.dart';

/// The quick signal calls.
extension SignalsApi on ApiService {
  /// `GET /rides/:id/signals`. The ride's signals of the last 30 minutes,
  /// newest first, with who has tapped "Got it".
  Future<List<RideSignal>> rideSignals(String rideId) async {
    final res = await client.get('/rides/$rideId/signals');
    return RideSignal.listFromJson(res.data);
  }

  /// `POST /rides/:id/signals`. Tells everyone else on the ride.
  Future<RideSignal> sendRideSignal(String rideId, SignalKind kind,
      {double? lat, double? lng}) async {
    final res = await client.post('/rides/$rideId/signals', data: {
      'kind': kind.wire,
      if (lat != null && lng != null) ...{'lat': lat, 'lng': lng},
    });
    final signal = RideSignal.fromJson(res.data);
    if (signal == null) throw const FormatException('No signal in the answer');
    return signal;
  }

  /// `POST /rides/:id/signals/:signalId/ack`: "Got it".
  Future<RideSignal> ackRideSignal(String rideId, String signalId) async {
    final res = await client.post('/rides/$rideId/signals/$signalId/ack');
    final signal = RideSignal.fromJson(res.data);
    if (signal == null) throw const FormatException('No signal in the answer');
    return signal;
  }
}

/// The signal calls a ride's map makes, so a test can stand in for them.
class SignalApi {
  const SignalApi({required this.recent, required this.send, required this.ack});

  final Future<List<RideSignal>> Function(String rideId) recent;
  final Future<RideSignal> Function(String rideId, SignalKind kind,
      {double? lat, double? lng}) send;
  final Future<RideSignal> Function(String rideId, String signalId) ack;

  static final SignalApi real = SignalApi(
    recent: (rideId) => ApiService().rideSignals(rideId),
    send: (rideId, kind, {lat, lng}) =>
        ApiService().sendRideSignal(rideId, kind, lat: lat, lng: lng),
    ack: (rideId, signalId) => ApiService().ackRideSignal(rideId, signalId),
  );
}
