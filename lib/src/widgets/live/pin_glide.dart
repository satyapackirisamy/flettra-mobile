import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../../services/live_ride_session.dart';

/// Rider pins that glide on the live maps instead of jumping.
///
/// A rider's position arrives every few seconds. Moving the pin straight to
/// each new fix makes the map stutter; [PinGlider] slides it from where it is
/// drawn now to the new fix over about the gap between fixes (at most
/// [maxGlide], easing out), and snaps instead when the pin is new, the jump is
/// too long to be a ride ([snapMeters]), or the platform asks for reduced
/// motion. One ticker serves every pin on a map, and it stops as soon as
/// nothing is moving. Only positions change: the caller keeps its pin
/// bitmaps and redraws the markers at [PinGlider.positionOf].

/// The longest a pin takes to reach a new fix.
const Duration maxGlide = Duration(seconds: 1);

/// A jump longer than this is a fresh fix after a gap, not riding: snap.
const double snapMeters = 500;

/// Metres between [a] and [b] along the ground.
double glideMeters(LivePoint a, LivePoint b) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(b.lat - a.lat);
  final dLng = rad(b.lng - a.lng);
  final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad(a.lat)) *
          math.cos(rad(b.lat)) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return 2 * r * math.asin(math.min(1.0, math.sqrt(h)));
}

/// How long a pin should take from [from] to [to], or null to snap.
///
/// [sinceLast] is the time since this rider's previous fix, null for a pin
/// that is new on the map.
Duration? glideDuration({
  required LivePoint from,
  required LivePoint to,
  required Duration? sinceLast,
  bool reduced = false,
}) {
  if (reduced || sinceLast == null || sinceLast <= Duration.zero) return null;
  if (from == to) return null;
  if (glideMeters(from, to) > snapMeters) return null;
  return sinceLast > maxGlide ? maxGlide : sinceLast;
}

/// Where a pin gliding from [from] to [to] is drawn at [t] (0 to 1) of its
/// glide, eased out so it settles gently on the fix.
LivePoint glidePoint(LivePoint from, LivePoint to, double t) {
  if (t <= 0) return from;
  if (t >= 1) return to;
  final e = Curves.easeOutCubic.transform(t);
  return (
    lat: from.lat + (to.lat - from.lat) * e,
    lng: from.lng + (to.lng - from.lng) * e,
  );
}

class _Glide {
  _Glide(this.from, this.to, this.start, this.length);

  final LivePoint from;
  final LivePoint to;
  final Duration start;
  final Duration length;

  LivePoint at(Duration now) {
    if (length <= Duration.zero) return to;
    final t = (now - start).inMicroseconds / length.inMicroseconds;
    return glidePoint(from, to, t);
  }

  bool doneAt(Duration now) => now - start >= length;
}

/// Moves the pins of one map. Notifies its listeners at most about 30 times a
/// second while a pin is moving, and once more when the last one lands.
class PinGlider extends ChangeNotifier {
  PinGlider({required TickerProvider vsync, Duration Function()? clock})
      : _clock = clock ?? _stopwatchClock() {
    _ticker = vsync.createTicker(_onTick);
  }

  static Duration Function() _stopwatchClock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  /// Frames closer together than this are skipped: each one sends every
  /// marker over the platform channel.
  static const Duration frameGap = Duration(milliseconds: 32);

  final Duration Function() _clock;
  late final Ticker _ticker;

  /// Where each pin is headed (or rests).
  final Map<String, LivePoint> _targets = {};

  /// When each pin's latest fix came in.
  final Map<String, Duration> _fixAt = {};

  final Map<String, _Glide> _glides = {};
  Duration? _lastFrame;

  /// True while a pin is on its way somewhere.
  bool get moving => _glides.isNotEmpty;

  /// Where to draw pin [id] now; [fallback] for a pin it has not been told of.
  LivePoint positionOf(String id, LivePoint fallback) {
    final g = _glides[id];
    if (g != null) return g.at(_clock());
    return _targets[id] ?? fallback;
  }

  /// The pins on the map now and where each one is. A pin whose fix has not
  /// changed keeps going where it was going; pins not listed are forgotten.
  void retarget(Map<String, LivePoint> targets, {required bool reduced}) {
    final now = _clock();
    _targets.removeWhere((id, _) => !targets.containsKey(id));
    _fixAt.removeWhere((id, _) => !targets.containsKey(id));
    _glides.removeWhere((id, _) => !targets.containsKey(id));
    targets.forEach((id, to) {
      final was = _targets[id];
      if (was == to) {
        if (reduced) _glides.remove(id);
        return;
      }
      final from = was == null ? to : positionOf(id, to);
      final last = _fixAt[id];
      final length = glideDuration(
        from: from,
        to: to,
        sinceLast: last == null ? null : now - last,
        reduced: reduced,
      );
      _targets[id] = to;
      _fixAt[id] = now;
      if (length == null) {
        _glides.remove(id);
      } else {
        _glides[id] = _Glide(from, to, now, length);
      }
    });
    if (_glides.isEmpty) {
      if (_ticker.isActive) _ticker.stop();
    } else if (!_ticker.isActive) {
      _lastFrame = null;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final now = _clock();
    _glides.removeWhere((_, g) => g.doneAt(now));
    if (_glides.isEmpty) {
      _ticker.stop();
      notifyListeners();
      return;
    }
    final last = _lastFrame;
    if (last != null && elapsed - last < frameGap) return;
    _lastFrame = elapsed;
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}
