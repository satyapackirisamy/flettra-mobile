import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

/// Where saved rides are kept on the phone. A test passes its own.
abstract class OfflineStorage {
  Future<String?> read(String name);
  Future<void> write(String name, String text);
  Future<void> delete(String name);
  Future<List<String>> names();
}

/// Plain files in the app's own folder, which no other app can read and which
/// goes with the app when it is deleted.
/// Keeps nothing: what the store uses until the app turns it on.
class _NoStorage implements OfflineStorage {
  const _NoStorage();

  @override
  Future<String?> read(String name) async => null;

  @override
  Future<void> write(String name, String text) async {}

  @override
  Future<void> delete(String name) async {}

  @override
  Future<List<String>> names() async => const [];
}

class _FileStorage implements OfflineStorage {
  Directory? _dir;

  Future<Directory> _folder() async {
    final known = _dir;
    if (known != null) return known;
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/offline_rides');
    if (!await dir.exists()) await dir.create(recursive: true);
    return _dir = dir;
  }

  @override
  Future<String?> read(String name) async {
    final file = File('${(await _folder()).path}/$name');
    return await file.exists() ? file.readAsString() : null;
  }

  @override
  Future<void> write(String name, String text) async {
    final dir = await _folder();
    // Written beside and moved over, so a phone that dies mid-write leaves
    // the last good copy.
    final tmp = File('${dir.path}/$name.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename('${dir.path}/$name');
  }

  @override
  Future<void> delete(String name) async {
    final file = File('${(await _folder()).path}/$name');
    if (await file.exists()) await file.delete();
  }

  @override
  Future<List<String>> names() async {
    final dir = await _folder();
    return [
      await for (final entry in dir.list())
        if (entry is File) entry.uri.pathSegments.last,
    ];
  }
}

/// One answer from the server, kept for when it cannot be asked.
class SavedPart {
  const SavedPart(this.at, this.data);

  /// When the server gave this answer.
  final DateTime at;
  final dynamic data;
}

/// The parts of a ride the phone keeps.
enum RidePart {
  ride('Route and halts'),
  packing('Packing list'),
  weather('Weather'),
  hazards('Hazards on the route'),
  signals('Quick signals'),
  chat('Ride chat');

  const RidePart(this.label);
  final String label;
}

/// What is saved for one ride, for the card on its page.
class SavedRideSummary {
  const SavedRideSummary({
    required this.parts,
    required this.bytes,
    required this.hasMedicalCard,
  });

  /// Each saved part and when the server gave it.
  final Map<RidePart, DateTime> parts;
  final int bytes;

  /// My own medical card is on the phone too.
  final bool hasMedicalCard;

  /// When the oldest of the saved parts was read: the copy is no newer.
  DateTime? get updatedAt {
    DateTime? oldest;
    for (final at in parts.values) {
      if (oldest == null || at.isBefore(oldest)) oldest = at;
    }
    return oldest;
  }

  /// Everything a ride page needs is here.
  bool get complete =>
      parts.containsKey(RidePart.ride) &&
      parts.containsKey(RidePart.packing) &&
      parts.containsKey(RidePart.weather);
}

/// Why the app is showing a saved copy.
enum OfflineReason {
  /// The phone has no connection at all.
  noSignal,

  /// There is a connection, and the server did not answer through it.
  unreachable,
}

/// Rides saved on the phone, so they still open with no signal.
///
/// A ride is kept once the person on it opens its page. From then on every
/// answer the server gives about that ride is written here as it passes, and
/// when the server cannot be reached the same request is answered from here.
/// Screens do not ask this class for data: they ask the server as always (see
/// the hooks in `ApiService`), which is what keeps the two from drifting.
///
/// Nothing here is sent anywhere. It is removed at sign-out ([clear]).
class OfflineRides {
  OfflineRides._();
  static final OfflineRides instance = OfflineRides._();

  /// Lets a test keep the saved rides in memory.
  @visibleForTesting
  static OfflineStorage? debugStorage;

  /// Lets a test stand in for the phone's secure storage.
  @visibleForTesting
  static ({
    Future<String?> Function() read,
    Future<void> Function(String) write,
    Future<void> Function() delete,
  })? debugSecure;

  static final OfflineStorage _files = _FileStorage();
  static const OfflineStorage _none = _NoStorage();
  OfflineStorage get _storage => storage();

  /// Whether the phone's own storage is in use. Off until [start], so that
  /// nothing reads or writes files (and no server call waits on a file)
  /// before the app says so: a screen under test stays off the disk.
  static bool _on = false;

  /// Turns saved rides on, on the phone's own storage. Called once as the
  /// app starts, before anything else reads the session.
  static void start() {
    if (_on) return;
    _on = true;
    instance
      .._kept = null
      .._loading = null;
  }

  /// Where saved rides live, for what else is kept beside them.
  static OfflineStorage storage() => debugStorage ?? (_on ? _files : _none);

  bool get _secureOn => debugSecure != null || _on;

  /// Whether rides are being saved at all: the app turned it on, or a test
  /// gave it somewhere to keep them. While off, nothing is kept, in memory
  /// or anywhere else, and every question is answered "nothing saved".
  static bool get active => _on || debugStorage != null;

  static const int _version = 1;
  static const String _mineName = 'mine.json';
  static const String _medicalKey = 'flettra.offline.medicalCard';

  /// At most this many rides are kept; the one saved longest ago goes first.
  static const int maxRides = 8;

  /// A ride nobody opened for this long is dropped.
  static const Duration keepFor = Duration(days: 30);

  /// Null while the server answers; otherwise why a saved copy is on screen.
  final ValueNotifier<OfflineReason?> serving = ValueNotifier<OfflineReason?>(null);

  /// Ticks whenever what is saved changes.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// ride id -> part name -> {at, data}. Loaded from disk once per ride.
  final Map<String, Map<String, dynamic>> _rides = {};
  Map<String, dynamic>? _mine;
  Set<String>? _kept;
  Future<void>? _loading;
  final Map<String, Future<void>> _writes = {};

  // ─── Which requests ────────────────────────────────────────────────────────

  static final RegExp _ridePath = RegExp(r'^/rides/([^/?]+)$');
  static final RegExp _ridePartPath =
      RegExp(r'^/rides/([^/?]+)/(packing|weather|hazards|signals)$');
  static final RegExp _chatPath = RegExp(r'^/chat/ride/([^/?]+)$');
  static const String _myRidesPath = '/rides/my-rides';
  static const String _medicalPath = '/users/me/medical-card';

  /// The ride and part a request path stands for, or null when the path is
  /// not one that is kept.
  static ({String rideId, RidePart part})? rideKey(String path) {
    if (path == _myRidesPath) return null;
    final part = _ridePartPath.firstMatch(path);
    if (part != null) {
      return (rideId: part.group(1)!, part: RidePart.values.byName(part.group(2)!));
    }
    final chat = _chatPath.firstMatch(path);
    if (chat != null) return (rideId: chat.group(1)!, part: RidePart.chat);
    final ride = _ridePath.firstMatch(path);
    if (ride != null) return (rideId: ride.group(1)!, part: RidePart.ride);
    return null;
  }

  static String _fileOf(String rideId) =>
      'ride_${rideId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.json';

  // ─── Loading ───────────────────────────────────────────────────────────────

  Future<void> _ready() => _loading ??= _load();

  Future<void> _load() async {
    final kept = <String>{};
    try {
      for (final name in await _storage.names()) {
        if (name == _mineName) {
          _mine = _decode(await _storage.read(name));
          continue;
        }
        if (!name.startsWith('ride_') || !name.endsWith('.json')) continue;
        final file = _decode(await _storage.read(name));
        final id = file?['rideId'];
        final parts = file?['parts'];
        if (id is! String || parts is! Map) {
          await _storage.delete(name);
          continue;
        }
        _rides[id] = Map<String, dynamic>.from(parts);
        kept.add(id);
      }
    } catch (_) {
      // No folder to read (a test, the web): nothing is saved, nothing breaks.
    }
    _kept = kept;
  }

  static Map<String, dynamic>? _decode(String? text) {
    if (text == null || text.isEmpty) return null;
    try {
      final json = jsonDecode(text);
      if (json is! Map || json['v'] != _version) return null;
      return Map<String, dynamic>.from(json);
    } catch (_) {
      return null;
    }
  }

  // ─── Keeping a ride ────────────────────────────────────────────────────────

  /// Whether this ride is saved on the phone.
  Future<bool> isKept(String rideId) async {
    await _ready();
    return _kept!.contains(rideId);
  }

  /// Starts keeping [rideId], with [ride] as the server just gave it.
  Future<void> keep(String rideId, Object? ride, {DateTime? now}) async {
    if (!active) return;
    await _ready();
    final at = now ?? DateTime.now();
    final added = _kept!.add(rideId);
    final parts = _rides.putIfAbsent(rideId, () => <String, dynamic>{});
    if (ride is Map) parts[RidePart.ride.name] = _part(at, ride);
    await _writeRide(rideId);
    if (added) await _prune(at, keeping: rideId);
    revision.value++;
  }

  /// Stops keeping [rideId] and removes what was saved for it.
  Future<void> forget(String rideId) async {
    await _ready();
    if (!_kept!.remove(rideId)) return;
    _rides.remove(rideId);
    try {
      await _storage.delete(_fileOf(rideId));
    } catch (_) {}
    revision.value++;
  }

  /// Drops rides that ended, were not opened for [keepFor], or are over the
  /// count, oldest first. [keeping] is never dropped.
  Future<void> _prune(DateTime now, {required String keeping}) async {
    DateTime savedAt(String id) =>
        DateTime.tryParse('${(_rides[id]?[RidePart.ride.name] as Map?)?['at'] ?? ''}') ??
        DateTime.fromMillisecondsSinceEpoch(0);

    final others = _kept!.where((id) => id != keeping).toList()
      ..sort((a, b) => savedAt(a).compareTo(savedAt(b)));
    final drop = <String>[];
    for (final id in others) {
      final ride = (_rides[id]?[RidePart.ride.name] as Map?)?['data'];
      final status = ride is Map ? '${ride['status'] ?? ''}'.toLowerCase() : '';
      final over = status == 'completed' || status == 'cancelled';
      if (over || now.difference(savedAt(id)) > keepFor) drop.add(id);
    }
    final left = others.where((id) => !drop.contains(id)).toList();
    while (left.length + 1 > maxRides) {
      drop.add(left.removeAt(0));
    }
    for (final id in drop) {
      await forget(id);
    }
  }

  static Map<String, dynamic> _part(DateTime at, Object? data) =>
      {'at': at.toUtc().toIso8601String(), 'data': data};

  Future<void> _writeRide(String rideId) {
    final name = _fileOf(rideId);
    final before = _writes[name] ?? Future<void>.value();
    final next = before.then((_) async {
      final parts = _rides[rideId];
      if (parts == null) return;
      try {
        await _storage.write(
            name, jsonEncode({'v': _version, 'rideId': rideId, 'parts': parts}));
      } catch (_) {
        // The phone is full or the folder is gone: the ride still works online.
      }
    });
    _writes[name] = next;
    return next;
  }

  // ─── What the server said ──────────────────────────────────────────────────

  /// Keeps [data], the server's answer to a GET of [path], when it is about a
  /// ride that is kept.
  Future<void> noteAnswer(String path, Object? data, {DateTime? now}) async {
    if (!active) return;
    if (path != _myRidesPath && path != _medicalPath && rideKey(path) == null) {
      return;
    }
    try {
      await _ready();
      if (_kept!.isEmpty) return;
      final at = now ?? DateTime.now();
      if (path == _myRidesPath) {
        _mine = {'v': _version, 'myRides': _part(at, data)};
        await _storage.write(_mineName, jsonEncode(_mine));
        return;
      }
      if (path == _medicalPath) {
        await _writeSecure(jsonEncode(_part(at, data)));
        revision.value++;
        return;
      }
      final key = rideKey(path);
      if (key == null || !_kept!.contains(key.rideId)) return;
      _rides[key.rideId]![key.part.name] = _part(at, data);
      await _writeRide(key.rideId);
      revision.value++;
    } catch (_) {
      // Saving is a courtesy: it never breaks the request it rides on.
    }
  }

  /// The saved answer to a GET of [path], or null.
  Future<SavedPart?> saved(String path) async {
    if (!active) return null;
    if (path != _myRidesPath && path != _medicalPath && rideKey(path) == null) {
      return null;
    }
    try {
      await _ready();
      Object? raw;
      if (path == _myRidesPath) {
        raw = _mine?['myRides'];
      } else if (path == _medicalPath) {
        final text = await _readSecure();
        raw = text == null ? null : jsonDecode(text);
      } else {
        final key = rideKey(path);
        if (key == null) return null;
        raw = _rides[key.rideId]?[key.part.name];
      }
      if (raw is! Map) return null;
      final at = DateTime.tryParse('${raw['at'] ?? ''}');
      if (at == null) return null;
      return SavedPart(at.toLocal(), raw['data']);
    } catch (_) {
      return null;
    }
  }

  /// Changes the saved answer to a GET of [path] in place, for something the
  /// rider did with no signal (a packing tick). Returns the changed answer,
  /// or null when nothing is saved there.
  Future<Object?> changeSaved(String path, void Function(Object? data) change) async {
    await _ready();
    final key = rideKey(path);
    if (key == null) return null;
    final raw = _rides[key.rideId]?[key.part.name];
    if (raw is! Map) return null;
    change(raw['data']);
    await _writeRide(key.rideId);
    revision.value++;
    return raw['data'];
  }

  /// What is on the phone for [rideId], or null when it is not kept.
  Future<SavedRideSummary?> summary(String rideId) async {
    await _ready();
    final parts = _rides[rideId];
    if (parts == null || !_kept!.contains(rideId)) return null;
    final found = <RidePart, DateTime>{};
    for (final part in RidePart.values) {
      final raw = parts[part.name];
      final at = raw is Map ? DateTime.tryParse('${raw['at'] ?? ''}') : null;
      if (at != null) found[part] = at.toLocal();
    }
    var bytes = 0;
    try {
      bytes = utf8.encode(jsonEncode(parts)).length;
    } catch (_) {}
    var medical = false;
    try {
      medical = await _readSecure() != null;
    } catch (_) {}
    return SavedRideSummary(parts: found, bytes: bytes, hasMedicalCard: medical);
  }

  // ─── Reached, or not ───────────────────────────────────────────────────────

  /// Asks whether the server answers now, and says so to [reached] itself
  /// when it does. Set by `ApiService`; null in a test that has none.
  static Future<void> Function()? probe;

  /// How often the server is asked again while it cannot be reached. Null
  /// in a test that wants no timer.
  @visibleForTesting
  static Duration? probeEvery = const Duration(seconds: 30);

  Timer? _probing;

  /// The server answered.
  void reached() {
    _probing?.cancel();
    _probing = null;
    if (serving.value != null) serving.value = null;
  }

  /// A saved copy was shown because of [error].
  void servedSaved(Object error) {
    final none = error is DioException && error.type == DioExceptionType.connectionError;
    serving.value = none ? OfflineReason.noSignal : OfflineReason.unreachable;
    watchForServer();
  }

  /// Keeps asking for the server until it answers, so a saved copy is
  /// replaced and what waits on the phone goes out without the rider doing
  /// anything. Nothing else would ask: a page showing its saved copy is idle.
  void watchForServer() {
    final every = probeEvery;
    final ask = probe;
    if (_probing != null || every == null || ask == null) return;
    _probing = Timer.periodic(every, (_) => ask());
  }

  // ─── My medical card ───────────────────────────────────────────────────────

  // Health details go in the phone's encrypted store, not in a plain file.
  static const FlutterSecureStorage _secure = FlutterSecureStorage();

  Future<String?> _readSecure() async {
    if (!_secureOn) return null;
    return debugSecure?.read() ?? _secure.read(key: _medicalKey);
  }

  Future<void> _writeSecure(String text) async {
    if (!_secureOn) return;
    await (debugSecure?.write(text) ??
        _secure.write(key: _medicalKey, value: text));
  }

  Future<void> _deleteSecure() async {
    if (!_secureOn) return;
    await (debugSecure?.delete() ?? _secure.delete(key: _medicalKey));
  }

  // ─── Sign-out ──────────────────────────────────────────────────────────────

  /// Removes every saved ride. Called when the session ends: what was saved
  /// belongs to whoever was signed in.
  Future<void> clear() async {
    await _ready();
    _rides.clear();
    _kept!.clear();
    _mine = null;
    _probing?.cancel();
    _probing = null;
    serving.value = null;
    try {
      for (final name in await _storage.names()) {
        await _storage.delete(name);
      }
    } catch (_) {}
    try {
      await _deleteSecure();
    } catch (_) {}
    revision.value++;
  }

  /// Forgets what is in memory, so a test starts clean.
  @visibleForTesting
  void debugReset() {
    _rides.clear();
    _mine = null;
    _kept = null;
    _loading = null;
    _writes.clear();
    _probing?.cancel();
    _probing = null;
    serving.value = null;
  }
}
