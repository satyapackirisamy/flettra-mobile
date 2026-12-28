import 'dart:async';

import 'package:flutter/foundation.dart';

import '../utils/api_errors.dart';
import '../utils/polyline.dart';
import '../utils/signal_models.dart';
import 'api_signals.dart';

/// Where my own signal is on its way out.
enum SignalOut {
  /// Nothing on its way.
  idle,

  /// Tapped, and held for a moment so "Undo" can take it back.
  waiting,

  /// Going to the server.
  sending,

  /// With the group.
  sent,

  /// The server turned it down, or could not be reached.
  failed,
}

/// The quick signals of one ride, for its live map: the banner for a signal
/// from someone else, and my own on its way out with who has answered.
///
/// The live room keeps it current ([receive], [receiveAck]); [refresh] reads
/// the last half hour when the map opens or comes back.
class RideSignalFeed extends ChangeNotifier {
  RideSignalFeed({
    required this.rideId,
    SignalApi? api,
    DateTime Function()? clock,
    this.position,
    this.onFresh,
  })  : _api = api ?? SignalApi.real,
        _clock = clock ?? DateTime.now;

  final String rideId;
  final SignalApi _api;
  final DateTime Function() _clock;

  /// Where I am, to send with my signal. Null when it is not known.
  final RoutePoint? Function()? position;

  /// A signal from someone else has just come in, to be read aloud.
  final void Function(RideSignal signal)? onFresh;

  /// "Undo" is there for this long; nothing is sent until it has passed.
  static const Duration undoFor = Duration(seconds: 3);

  /// The server takes one signal per rider in this time.
  static const Duration sendGap = Duration(seconds: 10);

  /// A banner goes away by itself after this long.
  static const Duration bannerFor = Duration(seconds: 60);

  /// A signal read when the map opens still gets a banner if it is no older
  /// than this.
  static const Duration bannerMaxAge = Duration(minutes: 10);

  /// A signal is read aloud only this soon after it was sent.
  static const Duration spokenWithin = Duration(seconds: 60);

  /// My last signal stays on the sheet for this long.
  static const Duration mineShownFor = Duration(minutes: 10);

  final Map<String, RideSignal> _byId = {};

  /// When this phone first learned of each signal, on its own clock.
  final Map<String, DateTime> _seenAt = {};
  final Set<String> _putAway = {};
  Timer? _bannerTimer;
  bool _disposed = false;

  SignalOut _out = SignalOut.idle;
  SignalKind? _outKind;
  DateTime? _outAt;
  String? _outId;
  String? _outError;
  Timer? _outTimer;
  DateTime? _lastSentAt;

  // ── Reading ──────────────────────────────────────────────────────────────

  /// The time by the feed's clock, for "2 min ago" beside what it holds.
  DateTime get now => _clock();

  /// The signal to show over the map: the newest from someone else, unless
  /// I have answered it, for [bannerFor] from when this phone learned of it.
  /// One that a newer signal took the place of does not come back.
  RideSignal? get banner {
    RideSignal? newest;
    for (final s in _byId.values) {
      if (s.mine || !_seenAt.containsKey(s.id)) continue;
      if (newest == null || s.at.isAfter(newest.at)) newest = s;
    }
    if (newest == null || newest.acked || _putAway.contains(newest.id)) {
      return null;
    }
    return _clock().difference(_seenAt[newest.id]!) >= bannerFor ? null : newest;
  }

  SignalOut get out => _out;

  /// The signal on its way out, or just sent.
  SignalKind? get outKind => _outKind;

  /// When a waiting signal goes.
  DateTime? get outAt => _outAt;
  String? get outError => _outError;

  /// My signal once it is with the group, with who has answered so far.
  RideSignal? get sent => _outId == null ? null : _byId[_outId];

  /// My newest signal of the last [mineShownFor].
  RideSignal? get lastMine {
    final now = _clock();
    RideSignal? best;
    for (final s in _byId.values) {
      if (!s.mine || now.difference(s.at) > mineShownFor) continue;
      if (best == null || s.at.isAfter(best.at)) best = s;
    }
    return best;
  }

  RideSignal? byId(String id) => _byId[id];

  // ── From the server ──────────────────────────────────────────────────────

  /// The last half hour, as the map opens or comes back.
  Future<void> refresh() async {
    List<RideSignal> list;
    try {
      list = await _api.recent(rideId);
    } catch (_) {
      // Offline: keep what the map has.
      return;
    }
    if (_disposed) return;
    final now = _clock();
    for (final s in list) {
      _take(s, now, live: false);
    }
    _changed();
  }

  /// A `rideSignal` from the live room.
  void receive(dynamic data) {
    final s = RideSignal.fromJson(data, clock: _clock);
    if (s == null || _disposed) return;
    if (s.rideId.isNotEmpty && s.rideId != rideId) return;
    _take(s, _clock(), live: true);
    _changed();
  }

  /// A `rideSignalAck` from the live room: someone tapped "Got it" on my
  /// signal, or I did on another phone.
  void receiveAck(dynamic data) {
    if (data is! Map || _disposed) return;
    if ('${data['rideId'] ?? rideId}' != rideId) return;
    final s = _byId['${data['signalId'] ?? ''}'];
    final ack = SignalAck.fromJson(data, clock: _clock);
    if (s == null || ack == null) return;
    if (!s.mine) {
      // The server tells only the sender and the rider who answered.
      _byId[s.id] = s.copyWith(acked: true);
      _changed();
      return;
    }
    final recipients = (data['recipients'] as num?)?.toInt();
    _byId[s.id] = s.copyWith(
      acks: s.acks.any((a) => a.userId == ack.userId) ? null : [...s.acks, ack],
      recipients: recipients,
    );
    _changed();
  }

  void _take(RideSignal s, DateTime now, {required bool live}) {
    final known = _byId[s.id];
    _byId[s.id] = s;
    if (known != null || s.mine) return;
    // A little clock difference between phone and server must not hide it.
    final age = now.difference(s.at);
    if (!live && age > bannerMaxAge) return;
    _seenAt[s.id] = now;
    // One from the live room has only just been sent, whatever the clocks say.
    if (!s.acked && (live || age <= spokenWithin)) onFresh?.call(s);
  }

  // ── Answering ────────────────────────────────────────────────────────────

  /// "Got it": the banner goes at once; the server hears in its own time.
  Future<void> gotIt(String id) async {
    if (!_putAway.add(id)) return;
    _changed();
    try {
      final s = await _api.ack(rideId, id);
      if (_disposed) return;
      _byId[s.id] = s;
      _changed();
    } catch (_) {
      // It may have passed, or the phone is offline. The banner stays away.
    }
  }

  /// Puts a banner away without answering it.
  void dismiss(String id) {
    if (_putAway.add(id)) _changed();
  }

  // ── Sending ──────────────────────────────────────────────────────────────

  /// A tap on a signal: it goes after [undoFor], unless [undo] comes first.
  /// One sent just before holds the next back until the server will take it.
  void queue(SignalKind kind) {
    if (_out == SignalOut.waiting || _out == SignalOut.sending) return;
    final now = _clock();
    var at = now.add(undoFor);
    final last = _lastSentAt;
    if (last != null && last.add(sendGap).isAfter(at)) at = last.add(sendGap);
    _out = SignalOut.waiting;
    _outKind = kind;
    _outAt = at;
    _outId = null;
    _outError = null;
    _outTimer?.cancel();
    _outTimer = Timer(at.difference(now), () => unawaited(_send()));
    _changed();
  }

  /// Takes back a signal that has not gone yet. Nothing is sent.
  void undo() {
    if (_out != SignalOut.waiting) return;
    _outTimer?.cancel();
    _outTimer = null;
    _out = SignalOut.idle;
    _outKind = null;
    _outAt = null;
    _changed();
  }

  /// Back to choosing: after one is sent, or after one failed.
  void another() {
    if (_out == SignalOut.waiting || _out == SignalOut.sending) return;
    _out = SignalOut.idle;
    _outKind = null;
    _outAt = null;
    _outId = null;
    _outError = null;
    _changed();
  }

  Future<void> _send() async {
    final kind = _outKind;
    if (kind == null || _out != SignalOut.waiting) return;
    _outTimer?.cancel();
    _outTimer = null;
    _out = SignalOut.sending;
    _changed();
    final at = position?.call();
    try {
      final s = await _api.send(rideId, kind, lat: at?.lat, lng: at?.lng);
      _lastSentAt = _clock();
      if (_disposed) return;
      _byId[s.id] = s;
      _outId = s.id;
      _out = SignalOut.sent;
    } catch (e) {
      if (_disposed) return;
      _out = SignalOut.failed;
      _outError = isServerUnreachable(e)
          ? 'Not sent. Check your connection and try again.'
          : serverMessage(e, fallback: 'Not sent. Try again.');
    }
    _changed();
  }

  // ── Inside ───────────────────────────────────────────────────────────────

  void _changed() {
    if (_disposed) return;
    _armBanner();
    notifyListeners();
  }

  /// Wakes the map when the banner's minute is up.
  void _armBanner() {
    _bannerTimer?.cancel();
    _bannerTimer = null;
    final b = banner;
    if (b == null) return;
    final left = bannerFor - _clock().difference(_seenAt[b.id]!);
    _bannerTimer = Timer(left.isNegative ? Duration.zero : left, _changed);
  }

  /// The map is closing. A signal still inside its "Undo" moment goes now:
  /// the rider tapped it and put the phone away.
  @override
  void dispose() {
    _bannerTimer?.cancel();
    _outTimer?.cancel();
    if (_out == SignalOut.waiting && _outKind != null) {
      final at = position?.call();
      unawaited(_api
          .send(rideId, _outKind!, lat: at?.lat, lng: at?.lng)
          .then<void>((_) {}, onError: (_) {}));
    }
    _disposed = true;
    super.dispose();
  }
}
