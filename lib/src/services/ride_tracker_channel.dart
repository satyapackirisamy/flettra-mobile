import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../utils/ride_tracker_state.dart';

/// The phone's lock-screen ride tracker (an iOS Live Activity).
///
/// Every call answers false (or nothing) where there is no tracker, and
/// never throws: nothing here may get in the way of a ride.
abstract class RideTrackerPlatform {
  /// Whether this phone can show the tracker now: iOS with Live Activities
  /// allowed.
  Future<bool> isSupported();

  /// Shows the tracker for [rideId]. Only works with the app in front.
  Future<bool> start(String rideId, RideTrackerState state);

  /// New content for the tracker already shown.
  Future<bool> update(RideTrackerState state);

  /// Takes the tracker away; [immediate] removes it from the lock screen at
  /// once instead of leaving the last content up for a while.
  Future<void> end({bool immediate = true});

  /// Ride ids whose tracker the rider tapped on the lock screen.
  Stream<String> get opened;
}

/// [RideTrackerPlatform] over `MethodChannel('flettra/ride_tracker')`.
///
/// Dart to native: `isSupported` (no arguments, answers a bool), `start`
/// (`{rideId, state}`, bool), `update` (`{state}`, bool) and `end`
/// (`{immediate}`, nothing). Native to Dart: `opened` with `{rideId}`.
/// `state` is [RideTrackerState.toMap].
class MethodChannelRideTracker implements RideTrackerPlatform {
  MethodChannelRideTracker({MethodChannel? channel, bool? enabled})
      : _channel = channel ?? const MethodChannel(channelName),
        _enabled = enabled ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
    if (_enabled) _channel.setMethodCallHandler(_onCall);
  }

  static const String channelName = 'flettra/ride_tracker';

  final MethodChannel _channel;

  /// iOS only: everywhere else each call is a no-op answering false.
  final bool _enabled;

  final StreamController<String> _opened = StreamController<String>.broadcast();

  @override
  Stream<String> get opened => _opened.stream;

  Future<dynamic> _onCall(MethodCall call) async {
    if (call.method != 'opened') return null;
    final args = call.arguments;
    final id = args is Map ? '${args['rideId'] ?? ''}'.trim() : '';
    if (id.isNotEmpty) _opened.add(id);
    return null;
  }

  Future<bool> _ask(String method, [Object? args]) async {
    if (!_enabled) return false;
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('[RideTracker] $method failed: ${e.code}');
      return false;
    } catch (e) {
      debugPrint('[RideTracker] $method failed: $e');
      return false;
    }
  }

  @override
  Future<bool> isSupported() => _ask('isSupported');

  @override
  Future<bool> start(String rideId, RideTrackerState state) =>
      _ask('start', {'rideId': rideId, 'state': state.toMap()});

  @override
  Future<bool> update(RideTrackerState state) =>
      _ask('update', {'state': state.toMap()});

  @override
  Future<void> end({bool immediate = true}) async {
    if (!_enabled) return;
    try {
      await _channel.invokeMethod<void>('end', {'immediate': immediate});
    } on MissingPluginException {
      // No tracker on this build.
    } catch (e) {
      debugPrint('[RideTracker] end failed: $e');
    }
  }
}
