import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../utils/api_errors.dart';
import '../utils/live_route.dart';
import '../utils/polyline.dart';
import '../utils/road_hazard.dart';
import 'api_hazards.dart';
import 'offline_outbox.dart';

/// How a tap on a report's card ended.
enum HazardResult {
  /// Saved; the report is still on the map.
  done,

  /// The report came off the map: my "Cleared" tipped it, or I removed it.
  cleared,

  /// It was gone already: cleared by others, or run out.
  gone,

  /// Not saved. The card is back as it was.
  failed,
}

/// A [HazardResult] with the words to show for it, if any.
typedef HazardOutcome = ({HazardResult result, String? message});

/// The road hazards along one ride: read from the server when the ride comes
/// up, when the map opens and when the app comes back, kept current by the ride's live room, and
/// changed by the rider's own taps before the server answers.
///
/// It never touches location: what is ahead is worked out from a position
/// handed in.
class RideHazards extends ChangeNotifier {
  RideHazards({required this.rideId, HazardApi? api, DateTime Function()? clock})
      : _api = api ?? HazardApi.real,
        _clock = clock ?? DateTime.now;

  final String rideId;
  final HazardApi _api;
  final DateTime Function() _clock;

  final Map<String, RoadHazard> _byId = {};
  final Set<String> _dismissed = {};
  final Set<String> _busy = {};
  Future<void>? _loading;
  bool _loaded = false;
  bool _refused = false;
  bool _disposed = false;

  /// Bumped by every change from a tap or the room, so an older answer from
  /// the server does not undo it.
  int _edits = 0;

  /// True once the server has answered at least once.
  bool get loaded => _loaded;

  /// The server said these are not mine to read (not on the ride).
  bool get refused => _refused;

  /// The reports on the map now, oldest first. Ones that ran out are left
  /// out without a word from the server.
  List<RoadHazard> get active {
    final now = _clock();
    return [
      for (final h in _byId.values)
        if (h.activeAt(now)) h,
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  RoadHazard? byId(String id) {
    final h = _byId[id];
    return h != null && h.activeAt(_clock()) ? h : null;
  }

  /// A tap on [id]'s card is on its way to the server.
  bool busy(String id) => _busy.contains(id);

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Reads the ride's hazards. Calls made while one is on its way share it.
  /// Never throws: offline keeps what is known.
  Future<void> refresh() => _loading ??= _load().whenComplete(() => _loading = null);

  /// The least time between two reads asked for by [refreshIfStale].
  static const Duration minGap = Duration(seconds: 15);

  /// When the last read set off.
  DateTime? _askedAt;

  /// The live map opened, or the app came back to the front: reads again,
  /// unless a read set off less than [minGap] ago. Reports made meanwhile
  /// by other riders show up without a relaunch, and opening and closing
  /// the map does not hammer the server.
  Future<void> refreshIfStale() {
    final at = _askedAt;
    if (_loading == null &&
        at != null &&
        _clock().difference(at).abs() < minGap) {
      return Future<void>.value();
    }
    return refresh();
  }

  Future<void> _load() async {
    if (_refused) return;
    _askedAt = _clock();
    for (var attempt = 0; attempt < 3; attempt++) {
      final edits = _edits;
      List<RoadHazard> list;
      try {
        list = await _api.along(rideId);
      } on DioException catch (e) {
        // Not on this ride (or it is gone): nothing here to read, now or later.
        final status = e.response?.statusCode;
        if (status == 403 || status == 404) _refused = true;
        return;
      } catch (_) {
        return;
      }
      if (_disposed) return;
      // A tap or the room changed something while the list was on its way:
      // the list may be older than that. Read again.
      if (edits != _edits && attempt < 2) continue;
      // Reports of mine still waiting on the phone for a connection stay
      // pinned: the server has not heard of them yet.
      final waiting = <RoadHazard>[
        for (final h in _byId.values)
          if (h.id.startsWith(OfflineOutbox.waitingPrefix)) h,
      ];
      if (waiting.isNotEmpty) {
        final held = {
          for (final e in await OfflineOutbox.instance.waitingFor(rideId))
            '${OfflineOutbox.waitingPrefix}${e.id}',
        };
        waiting.removeWhere((h) => !held.contains(h.id));
        if (_disposed) return;
      }
      _loaded = true;
      _byId
        ..clear()
        ..addEntries([for (final h in list) MapEntry(h.id, h)])
        ..addEntries([for (final h in waiting) MapEntry(h.id, h)]);
      _dismissed.removeWhere((id) => !_byId.containsKey(id));
      _changed();
      return;
    }
  }

  /// A `roadHazard` event from the ride's live room. Events for another ride
  /// and anything malformed are ignored; the same event twice changes nothing.
  void receive(dynamic data) {
    if (data is! Map || _disposed) return;
    if ('${data['rideId'] ?? ''}' != rideId) return;
    switch ('${data['action'] ?? ''}') {
      case 'created':
      case 'updated':
        final h = RoadHazard.fromJson(data['hazard']);
        if (h == null || _byId[h.id] == h) return;
        // My own tap is on its way: its answer is the newer word.
        if (_busy.contains(h.id)) return;
        _edits++;
        _byId[h.id] = h;
        _changed();
      case 'cleared':
        final id = '${data['id'] ?? ''}';
        if (_byId.remove(id) == null) return;
        _edits++;
        _dismissed.remove(id);
        _changed();
    }
  }

  /// Reports a hazard at ([lat], [lng]) from this ride. Throws what the
  /// server refused with; the sheet says it.
  Future<HazardReported> report({
    required HazardKind kind,
    required double lat,
    required double lng,
    String? note,
  }) async {
    final out = await _api.report(
        kind: kind, lat: lat, lng: lng, note: note, rideId: rideId);
    if (!_disposed) {
      _edits++;
      _byId[out.hazard.id] = out.hazard;
      _changed();
    }
    return out;
  }

  /// "Still there" or "Cleared" on someone else's report. The card changes
  /// at once and goes back if the server says no.
  Future<HazardOutcome> vote(String id, HazardVote vote) async {
    final before = _byId[id];
    if (before == null) return (result: HazardResult.gone, message: _goneText);
    if (before.mine || _busy.contains(id)) {
      return (result: HazardResult.failed, message: null);
    }
    if (before.myVote == vote) return (result: HazardResult.done, message: null);
    _busy.add(id);
    _edits++;
    _byId[id] = before.withVote(vote);
    _changed();
    try {
      final after = vote == HazardVote.confirm
          ? await _api.confirm(id)
          : await _api.clear(id);
      _edits++;
      if (after == null) {
        _byId.remove(id);
        return (result: HazardResult.cleared, message: 'Cleared. Thanks for checking.');
      }
      _byId[id] = after;
      return (result: HazardResult.done, message: null);
    } catch (e) {
      _edits++;
      if (_isGone(e)) {
        _byId.remove(id);
        return (result: HazardResult.gone, message: _goneText);
      }
      // Back as it was, unless the room has said something newer since.
      if (_byId[id] == before.withVote(vote)) _byId[id] = before;
      return (
        result: HazardResult.failed,
        message: serverMessage(e,
            fallback: "Couldn't save that. Check your connection and try again."),
      );
    } finally {
      _busy.remove(id);
      _changed();
    }
  }

  /// Takes my own report off the map.
  Future<HazardOutcome> remove(String id) async {
    final before = _byId[id];
    if (before == null) return (result: HazardResult.gone, message: _goneText);
    if (!before.mine || _busy.contains(id)) {
      return (result: HazardResult.failed, message: null);
    }
    _busy.add(id);
    _edits++;
    _byId.remove(id);
    _changed();
    try {
      await _api.remove(id);
      return (result: HazardResult.cleared, message: 'Report removed');
    } catch (e) {
      _edits++;
      if (_isGone(e)) return (result: HazardResult.gone, message: _goneText);
      _byId.putIfAbsent(id, () => before);
      return (
        result: HazardResult.failed,
        message: serverMessage(e,
            fallback: "Couldn't remove it. Check your connection and try again."),
      );
    } finally {
      _busy.remove(id);
      _changed();
    }
  }

  static const String _goneText = 'This report is no longer on the map';

  static bool _isGone(Object e) {
    if (e is! DioException) return false;
    final status = e.response?.statusCode;
    return status == 404 || status == 410;
  }

  /// The banner for [id] was closed: it stays away for this report.
  void dismiss(String id) {
    if (_dismissed.add(id)) _changed();
  }

  bool dismissed(String id) => _dismissed.contains(id);

  /// The nearest hazard coming up within 5 km on [line] for a rider at [me],
  /// leaving out the ones dismissed. Null when there is none, or when it
  /// cannot be known.
  HazardAhead? ahead({required RoutePoint? me, required RouteLine? line}) =>
      nearestHazardAhead(_byId.values,
          me: me, line: line, now: _clock(), dismissed: _dismissed);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
