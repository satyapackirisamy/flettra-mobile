import 'dart:async';

import 'package:flutter/foundation.dart';

import '../utils/ride_schedule.dart';
import '../utils/ride_status.dart';
import 'api_service.dart';
import 'offline_rides.dart';

/// Fetches everything a ride needs with no signal, so [OfflineRides] holds
/// it. The answers are saved as they pass through `ApiService`; this only
/// makes sure each one has been asked for.
class OfflineRideSaver {
  OfflineRideSaver._();

  /// A ride that sets off within this long is saved in full by itself when
  /// its page is opened. Further out only the ride is kept: the weather and
  /// the chat would be stale by the day anyway.
  static const Duration soon = Duration(hours: 48);

  /// The same ride is not fetched in full again within this long, unless
  /// the rider asks.
  static const Duration restFor = Duration(minutes: 30);

  /// Rides being fetched right now, for the card's spinner.
  static final ValueNotifier<Set<String>> saving = ValueNotifier<Set<String>>({});

  static final Map<String, DateTime> _savedAt = {};

  /// The ride is over for this viewer: nothing to keep.
  static bool worthKeeping(Map ride) => !rideIsOver(ride);

  /// The ride is on the road, or sets off within [soon].
  static bool isSoon(Map ride, DateTime now) {
    if (rideIsOnRoad(ride)) return true;
    final day = rideCalendarDay(ride['departureDate']);
    if (day == null) return false;
    return day.difference(now) <= soon;
  }

  /// Called by the ride page once it knows the viewer is on the ride (host
  /// or accepted rider). Keeps the ride, and fetches the rest when it is
  /// [isSoon]. A ride that is over is dropped.
  static Future<void> opened(String rideId, Map ride, {DateTime? now}) async {
    if (!OfflineRides.active) return;
    final at = now ?? DateTime.now();
    if (!worthKeeping(ride)) {
      await OfflineRides.instance.forget(rideId);
      return;
    }
    await OfflineRides.instance.keep(rideId, ride, now: at);
    final last = _savedAt[rideId];
    if (isSoon(ride, at) && (last == null || at.difference(last) >= restFor)) {
      unawaited(save(rideId, now: at));
    }
  }

  /// Fetches every part of [rideId] now. True when the ride, its packing
  /// list and its weather all came from the server.
  static Future<bool> save(String rideId, {ApiService? api, DateTime? now}) async {
    if (saving.value.contains(rideId)) return false;
    saving.value = {...saving.value, rideId};
    try {
      if (!await OfflineRides.instance.isKept(rideId)) return false;
      final client = (api ?? ApiService()).client;

      Future<bool> fetch(String path) async {
        try {
          final res = await client.get(path);
          // An answer from the phone's own copy is not a fresh one.
          return res.extra[ApiService.savedAtKey] == null;
        } catch (_) {
          return false;
        }
      }

      final ride = await fetch('/rides/$rideId');
      if (!ride) return false; // No server: the rest would fail the same way.
      final results = await Future.wait([
        fetch('/rides/$rideId/packing'),
        fetch('/rides/$rideId/weather'),
        fetch('/rides/$rideId/hazards'),
        fetch('/rides/$rideId/signals'),
        fetch('/chat/ride/$rideId'),
        fetch('/rides/my-rides'),
        fetch('/users/me/medical-card'),
      ]);
      final ok = results[0] && results[1];
      if (ok) _savedAt[rideId] = now ?? DateTime.now();
      return ok;
    } finally {
      saving.value = {...saving.value}..remove(rideId);
    }
  }

  @visibleForTesting
  static void debugReset() {
    _savedAt.clear();
    saving.value = {};
  }
}
