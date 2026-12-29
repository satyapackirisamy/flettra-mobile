import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
// For onConnect and onConnectError.
import 'package:socket_io_client/socket_io_client.dart';

import '../utils/api_errors.dart';
import 'api_service.dart';
import 'live_socket.dart';
import 'offline_rides.dart';

/// What a rider did with no signal that waits to be sent.
enum OutboxKind {
  chat('chat message', 'chat messages'),
  hazard('hazard report', 'hazard reports'),
  packingTick('packing list tick', 'packing list ticks');

  const OutboxKind(this.one, this.many);
  final String one;
  final String many;

  /// "2 chat messages", "1 hazard report".
  String count(int n) => '$n ${n == 1 ? one : many}';
}

/// One thing waiting to go out.
class OutboxEntry {
  const OutboxEntry({
    required this.id,
    required this.kind,
    required this.rideId,
    required this.at,
    required this.data,
  });

  final String id;
  final OutboxKind kind;
  final String rideId;

  /// When the rider did it.
  final DateTime at;
  final Map<String, dynamic> data;

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'rideId': rideId,
        'at': at.toUtc().toIso8601String(),
        'data': data,
      };

  static OutboxEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = OutboxKind.values.where((k) => k.name == raw['kind']).firstOrNull;
    final at = DateTime.tryParse('${raw['at'] ?? ''}');
    final data = raw['data'];
    final id = '${raw['id'] ?? ''}';
    final rideId = '${raw['rideId'] ?? ''}';
    if (kind == null || at == null || data is! Map || id.isEmpty || rideId.isEmpty) {
      return null;
    }
    return OutboxEntry(
      id: id,
      kind: kind,
      rideId: rideId,
      at: at.toLocal(),
      data: Map<String, dynamic>.from(data),
    );
  }
}

/// How sending one entry went.
enum OutboxSend {
  sent,

  /// The server said no (the ride ended, the rider was removed): it will
  /// never go, and is dropped.
  refused,

  /// Still no connection: it stays for the next try.
  waiting,
}

/// What went out when the connection came back, for the banner.
class OutboxReport {
  const OutboxReport({required this.sent, this.refused = 0});

  /// How many of each kind went out.
  final Map<OutboxKind, int> sent;

  /// How many the server would not take.
  final int refused;

  int get total => sent.values.fold(0, (a, b) => a + b);

  /// "Back online. 4 things sent."
  String get headline =>
      total == 1 ? 'Back online. 1 thing sent.' : 'Back online. $total things sent.';

  /// "2 chat messages", "1 hazard report", in the order of [OutboxKind].
  List<String> get lines => [
        for (final kind in OutboxKind.values)
          if ((sent[kind] ?? 0) > 0) kind.count(sent[kind]!),
      ];
}

/// Things a rider did with no signal, kept on the phone and sent once the
/// server can be reached: ride chat messages, hazard reports and packing
/// list ticks.
///
/// An SOS never waits here: by the time it went out it would mislead the
/// group. Ride talk and live positions do not wait either.
class OfflineOutbox {
  OfflineOutbox._();
  static final OfflineOutbox instance = OfflineOutbox._();

  /// The id a hazard report carries on the map while it waits here.
  static const String waitingPrefix = 'waiting-';

  static const String _fileName = 'outbox.json';

  /// At most this many wait; past it the oldest is dropped.
  static const int maxWaiting = 60;

  /// Lets a test send without a server.
  @visibleForTesting
  static Future<OutboxSend> Function(OutboxEntry entry)? debugSender;

  OfflineStorage get _storage => OfflineRides.storage();

  List<OutboxEntry>? _entries;
  Future<void>? _loading;
  bool _flushing = false;
  int _seq = 0;

  /// How many are waiting.
  final ValueNotifier<int> waiting = ValueNotifier<int>(0);

  /// The last batch that went out. A screen shows it once, then calls
  /// [acknowledge].
  final ValueNotifier<OutboxReport?> lastSent = ValueNotifier<OutboxReport?>(null);

  void acknowledge() => lastSent.value = null;

  Future<void> _ready() => _loading ??= _load();

  Future<void> _load() async {
    final list = <OutboxEntry>[];
    try {
      final text = await _storage.read(_fileName);
      final json = text == null ? null : jsonDecode(text);
      if (json is List) {
        for (final raw in json) {
          final entry = OutboxEntry.fromJson(raw);
          if (entry != null) list.add(entry);
        }
      }
    } catch (_) {
      // Nothing readable is nothing waiting.
    }
    _entries = list;
    waiting.value = list.length;
  }

  Future<void> _save() async {
    try {
      await _storage.write(
          _fileName, jsonEncode([for (final e in _entries!) e.toJson()]));
    } catch (_) {}
  }

  /// Holds one thing to send later. [replaces] names an earlier entry this
  /// one makes pointless (the same packing item ticked again): that one goes.
  /// Returns the id it waits under.
  Future<String> add(
    OutboxKind kind,
    String rideId,
    Map<String, dynamic> data, {
    bool Function(OutboxEntry earlier)? replaces,
    DateTime? now,
  }) async {
    await _ready();
    final at = now ?? DateTime.now();
    final id = '${at.microsecondsSinceEpoch}-${_seq++}';
    final entries = _entries!;
    if (replaces != null) {
      entries.removeWhere((e) => e.kind == kind && e.rideId == rideId && replaces(e));
    }
    entries.add(OutboxEntry(id: id, kind: kind, rideId: rideId, at: at, data: data));
    while (entries.length > maxWaiting) {
      entries.removeAt(0);
    }
    waiting.value = entries.length;
    await _save();
    // Goes out as soon as the server answers, asked for or not.
    OfflineRides.instance.watchForServer();
    return id;
  }

  /// Holds ride chat messages written with no signal, when [rideId] is a
  /// ride saved for offline. Each of [messages] is what the chat would have
  /// sent: `content`, and `mentions` when there are any. False when the
  /// ride is not saved, and nothing was held.
  Future<bool> holdRideChat(
      String? rideId, List<Map<String, dynamic>> messages) async {
    if (rideId == null || messages.isEmpty) return false;
    if (!await OfflineRides.instance.isKept(rideId)) return false;
    for (final fields in messages) {
      await add(OutboxKind.chat, rideId, {
        'content': fields['content'],
        if (fields['mentions'] != null) 'mentions': fields['mentions'],
      });
    }
    return true;
  }

  /// What waits for [rideId], oldest first.
  Future<List<OutboxEntry>> waitingFor(String rideId) async {
    await _ready();
    return [for (final e in _entries!) if (e.rideId == rideId) e];
  }

  /// The server just answered something: send what waits. The first answer
  /// of a launch is also what reads the list from the phone.
  void serverReached() {
    if (_entries == null || waiting.value > 0) unawaited(flush());
  }

  /// Sends everything waiting, oldest first. Stops at the first one that
  /// still cannot reach the server.
  Future<OutboxReport?> flush() async {
    if (_flushing) return null;
    _flushing = true;
    try {
      await _ready();
      final entries = _entries!;
      if (entries.isEmpty) return null;
      final sent = <OutboxKind, int>{};
      var refused = 0;
      while (entries.isNotEmpty) {
        final entry = entries.first;
        final OutboxSend out;
        try {
          out = await (debugSender ?? _send)(entry);
        } catch (_) {
          break;
        }
        if (out == OutboxSend.waiting) break;
        entries.remove(entry);
        if (out == OutboxSend.sent) {
          sent[entry.kind] = (sent[entry.kind] ?? 0) + 1;
        } else {
          refused++;
        }
        waiting.value = entries.length;
        await _save();
      }
      if (sent.isEmpty && refused == 0) return null;
      final report = OutboxReport(sent: sent, refused: refused);
      if (sent.isNotEmpty) lastSent.value = report;
      return report;
    } finally {
      _flushing = false;
    }
  }

  /// Removes everything waiting. Called at sign-out.
  Future<void> clear() async {
    await _ready();
    _entries!.clear();
    waiting.value = 0;
    lastSent.value = null;
    try {
      await _storage.delete(_fileName);
    } catch (_) {}
  }

  // ─── Sending ───────────────────────────────────────────────────────────────

  static Future<OutboxSend> _send(OutboxEntry entry) async {
    switch (entry.kind) {
      case OutboxKind.packingTick:
        return _request(() => ApiService().client.put(
              '/rides/${entry.rideId}/packing/${entry.data['itemId']}/check',
              data: {'checked': entry.data['checked'] == true},
            ));
      case OutboxKind.hazard:
        final note = '${entry.data['note'] ?? ''}'.trim();
        return _request(() => ApiService().client.post('/road-hazards', data: {
              'kind': entry.data['kind'],
              'lat': entry.data['lat'],
              'lng': entry.data['lng'],
              if (note.isNotEmpty) 'note': note,
              'rideId': entry.rideId,
            }));
      case OutboxKind.chat:
        return _sendChat(entry);
    }
  }

  static Future<OutboxSend> _request(Future<Object?> Function() call) async {
    try {
      await call();
      return OutboxSend.sent;
    } catch (e) {
      return isServerUnreachable(e) ? OutboxSend.waiting : OutboxSend.refused;
    }
  }

  /// A ride chat message goes over the live connection, as it would from the
  /// chat itself. Once it has left on a connection that is up it counts as
  /// sent: asking again after a slow answer would post it twice.
  static Future<OutboxSend> _sendChat(OutboxEntry entry) async {
    final live = await LiveSocket.open();
    if (live == null) return OutboxSend.refused; // signed out
    final connected = Completer<bool>();
    live.socket.onConnect((_) {
      if (!connected.isCompleted) connected.complete(true);
    });
    live.socket.onConnectError((_) {
      if (!connected.isCompleted) connected.complete(false);
    });
    try {
      live.socket.connect();
      final up = await connected.future
          .timeout(const Duration(seconds: 12), onTimeout: () => false);
      if (!up) return OutboxSend.waiting;
      // The server says nothing when it takes a message, and sends `error`
      // when it will not (no longer on the ride).
      final refused = Completer<bool>();
      live.socket.on('error', (_) {
        if (!refused.isCompleted) refused.complete(true);
      });
      live.socket.emit('sendRideMessage', {
        'rideId': entry.rideId,
        'content': entry.data['content'],
        if (entry.data['mentions'] != null) 'mentions': entry.data['mentions'],
      });
      final no = await refused.future
          .timeout(const Duration(seconds: 2), onTimeout: () => false);
      return no ? OutboxSend.refused : OutboxSend.sent;
    } finally {
      live.close();
    }
  }

  /// Forgets what is in memory, so a test starts clean.
  @visibleForTesting
  void debugReset() {
    _entries = null;
    _loading = null;
    _flushing = false;
    waiting.value = 0;
    lastSent.value = null;
  }
}
