import 'dart:math' as math;

import 'package:flutter/animation.dart';

import '../../theme/flettra_colors.dart';

/// The launch sequence ("logo drops and splashes") as plain numbers.
///
/// Everything here is a pure function of the seconds since the first frame,
/// read off the owner's design (splash-login-spec.md). One 4.8 s controller
/// drives the whole sequence through these, so no part can drift from another.
/// Positions are in points for a 390 × 844 mockup; the widgets scale them.

/// Colours that belong to this scene only. They are deliberately not theme
/// tokens: the splash is drawn on the light launch canvas in every theme.
abstract final class LaunchColors {
  /// Native launch screen, splash canvas and the Daylight sign-in page.
  static const background = Color(0xFFFBFBF8);
  static const pool = Color(0xFFEAF3D2);
  static const lime = Color(0xFFD4F06A);
  static const leaf = Color(0xFFA9C63A);
  static const moss = Color(0xFF3D5A1E);
  /// The rider's ink. The spec's #14140F is Daylight's ink to within 2/255,
  /// and the scene always sits on a light sky, so it uses that token rather
  /// than a near-black literal (which the dark-canvas guard rightly bans).
  static final ink = FlettraColors.light.ink;
}

/// The logo's transform at one instant, relative to its resting place in the
/// header. [toCentre] is how much of the way from the resting place to the
/// screen centre it is (1 = centred); [lift] is an extra vertical offset in
/// points (negative is up); the scales are around the tile's own centre.
class LogoPose {
  const LogoPose(this.toCentre, this.lift, this.scaleX, this.scaleY);

  final double toCentre;
  final double lift;
  final double scaleX;
  final double scaleY;

  static const rest = LogoPose(0, 0, 1, 1);

  bool get isRest => toCentre == 0 && lift == 0 && scaleX == 1 && scaleY == 1;

  /// Translation for a tile resting with its centre at [rest] on a screen
  /// whose centre is [centre].
  Offset translation(Offset rest, Offset centre) =>
      (centre - rest) * toCentre + Offset(0, lift);

  @override
  String toString() => 'LogoPose(toCentre: $toCentre, lift: $lift, '
      'scale: $scaleX × $scaleY)';
}

/// One droplet of the splash: size, colour and where it lands (from the
/// screen centre, before scaling to the screen width).
class Droplet {
  const Droplet(this.size, this.color, this.dx, this.dy);
  final double size;
  final Color color;
  final double dx;
  final double dy;
}

abstract final class LaunchTimeline {
  /// The whole sequence, splash and arrival, in seconds.
  static const double total = 4.8;
  static const Duration duration = Duration(milliseconds: 4800);

  // ── Curves (CSS cubic-beziers from the mockup) ──────────────────────────
  static const Cubic fall = Cubic(.6, 0, .9, .5);
  static const Cubic glide = Cubic(.6, 0, .2, 1);
  static const Cubic overshoot = Cubic(.2, 1.6, .4, 1);
  static const Cubic burst = Cubic(.1, .7, .3, 1);
  static const Cubic rise = Cubic(.2, .8, .2, 1);

  /// CSS `ease-out`.
  static const Cubic easeOut = Cubic(0, 0, .58, 1);

  /// CSS `ease-in-out`.
  static const Cubic easeInOut = Cubic(.42, 0, .58, 1);

  // ── Logo ─────────────────────────────────────────────────────────────────
  static const double landAt = 0.55;
  static const double squashAt = 0.68;
  static const double reboundAt = 0.95;
  static const double settleAt = 1.25;
  static const double liftOffAt = 2.50;
  static const double arriveAt = 3.40;

  /// Scale of the tile while it sits in the middle (about 114 pt).
  static const double centreScale = 2.6;

  /// How far above the screen centre the logo starts, in the mockup.
  static const double dropHeight = 596;

  /// Where the logo is at [t] seconds. [dropFrom] is the starting height
  /// above the centre (the mockup's 596 pt, raised on tall screens so the
  /// first frame is still empty).
  static LogoPose logo(double t, {double dropFrom = dropHeight}) {
    if (t <= 0) return LogoPose(1, -dropFrom, centreScale, centreScale);
    if (t < landAt) {
      final e = fall.transform(t / landAt);
      return LogoPose(1, -dropFrom * (1 - e), centreScale, centreScale);
    }
    if (t < squashAt) {
      final p = _p(t, landAt, squashAt);
      return LogoPose(1, _l(0, 10, p), _l(2.6, 3.1, p), _l(2.6, 2.1, p));
    }
    if (t < reboundAt) {
      final p = _p(t, squashAt, reboundAt);
      return LogoPose(1, _l(10, -6, p), _l(3.1, 2.45, p), _l(2.1, 2.8, p));
    }
    if (t < settleAt) {
      final p = _p(t, reboundAt, settleAt);
      return LogoPose(1, _l(-6, 0, p), _l(2.45, 2.6, p), _l(2.8, 2.6, p));
    }
    if (t < liftOffAt) return const LogoPose(1, 0, centreScale, centreScale);
    if (t < arriveAt) {
      final e = glide.transform(_p(t, liftOffAt, arriveAt));
      final s = _l(centreScale, 1, e);
      return LogoPose(1 - e, 0, s, s);
    }
    return LogoPose.rest;
  }

  // ── Pool ─────────────────────────────────────────────────────────────────
  static const double poolDiameter = 170;

  /// The pool's scale and how far it has travelled towards the header logo
  /// (0 = screen centre, 1 = the logo's resting centre).
  static ({double scale, double travel}) pool(double t) {
    if (t < 0.58) return (scale: 0, travel: 0);
    if (t < 0.95) {
      return (
        scale: 1.25 * overshoot.transform(_p(t, 0.58, 0.95)),
        travel: 0,
      );
    }
    if (t < 1.30) return (scale: _l(1.25, 1.1, _p(t, 0.95, 1.30)), travel: 0);
    if (t < liftOffAt) return (scale: 1.1, travel: 0);
    if (t < 3.30) {
      final e = glide.transform(_p(t, liftOffAt, 3.30));
      return (scale: 1.1 * (1 - e), travel: e);
    }
    return (scale: 0, travel: 1);
  }

  // ── Rings ────────────────────────────────────────────────────────────────
  static const double ringDiameter = 120;
  static const double ringLag = 0.18;

  /// Scale and opacity of a ring that starts [delay] seconds late.
  static ({double scale, double opacity}) ring(double t, {double delay = 0}) {
    final s = t - delay;
    if (s < 0.5995 || s >= 1.70) return (scale: 0.3, opacity: 0);
    if (s < 0.64) {
      return (scale: 0.3, opacity: 0.9 * easeOut.transform(_p(s, 0.5995, 0.64)));
    }
    final e = easeOut.transform(_p(s, 0.64, 1.70));
    return (scale: _l(0.3, 2.7, e), opacity: 0.9 * (1 - e));
  }

  // ── Droplets ─────────────────────────────────────────────────────────────
  static const List<Droplet> droplets = [
    Droplet(10, LaunchColors.lime, 111, -24),
    Droplet(10, LaunchColors.lime, 95, 20),
    Droplet(10, LaunchColors.lime, 105, 45),
    Droplet(10, LaunchColors.lime, 64, 72),
    Droplet(10, LaunchColors.moss, -5, 95),
    Droplet(12, LaunchColors.leaf, -31, 70),
    Droplet(16, LaunchColors.lime, -97, 61),
    Droplet(12, LaunchColors.leaf, -125, 35),
    Droplet(10, LaunchColors.lime, -152, -6),
    Droplet(16, LaunchColors.moss, -129, -63),
    Droplet(16, LaunchColors.lime, -92, -98),
    Droplet(12, LaunchColors.lime, -47, -136),
    Droplet(16, LaunchColors.moss, 3, -131),
    Droplet(10, LaunchColors.moss, 57, -151),
    Droplet(20, LaunchColors.moss, 80, -97),
    Droplet(16, LaunchColors.leaf, 130, -80),
  ];

  /// How far out every droplet is (0..1 of its offset), its size factor and
  /// its opacity.
  static ({double travel, double scale, double opacity}) droplet(double t) {
    if (t < 0.58) return (travel: 0, scale: 1, opacity: 0);
    if (t < 0.60) {
      return (travel: 0, scale: 1, opacity: burst.transform(_p(t, 0.58, 0.60)));
    }
    if (t >= 1.60) return (travel: 1, scale: 0.2, opacity: 0);
    final e = burst.transform(_p(t, 0.60, 1.60));
    final opacity =
        t < 1.30 ? 1.0 : 1 - burst.transform(_p(t, 1.30, 1.60));
    return (travel: e, scale: _l(1, 0.2, e), opacity: opacity);
  }

  // ── Splash background ────────────────────────────────────────────────────
  static const double fadeFrom = 2.70;
  static const double fadeTo = 3.20;

  static double backgroundOpacity(double t) =>
      t <= fadeFrom ? 1 : (t >= fadeTo ? 0 : 1 - _p(t, fadeFrom, fadeTo));

  /// True once the page underneath may be touched and focused.
  static bool interactive(double t) => t >= fadeFrom;

  // ── Sign-in page arrival ─────────────────────────────────────────────────
  static const double headerAt = 3.20;
  static const double headlineAt = 3.28;
  static const double taglineAt = 3.36;
  static const double windowAt = 3.40;
  static const double cardAt = 3.48;

  /// The card's contents arrive one after another from here, 0.07 s apart:
  /// title, email, password, "Forgot password?", button, "OR", biometric,
  /// "Create account" — whichever of them are present.
  static const double cardContentAt = 3.62;
  static const double cardContentStep = 0.07;

  static double cardItemAt(int index) => cardContentAt + cardContentStep * index;

  static const double pieceLength = 0.6;
  static const double pieceDrop = 14;
  static const double cardLength = 0.7;
  static const double cardDrop = 44;

  /// Opacity and downward offset of a piece that starts arriving at [start].
  static ({double opacity, double dy}) piece(double t, double start,
      {bool card = false}) {
    final length = card ? cardLength : pieceLength;
    final drop = card ? cardDrop : pieceDrop;
    if (t <= start) return (opacity: 0, dy: drop);
    if (t >= start + length) return (opacity: 1, dy: 0);
    final e = rise.transform(_p(t, start, start + length));
    return (opacity: e, dy: drop * (1 - e));
  }

  // ── Ambient drift ────────────────────────────────────────────────────────
  static const double driftHeight = 6;

  /// Vertical drift (0 to -6 pt and back) of an element floating with
  /// [period] seconds, started [lead] seconds early (a CSS negative delay).
  static double drift(double t, double period, {double lead = 0}) {
    final phase = ((t + lead) / period) % 1.0;
    final half = phase < 0.5
        ? easeInOut.transform(phase / 0.5)
        : 1 - easeInOut.transform((phase - 0.5) / 0.5);
    return -driftHeight * half;
  }

  static double _p(double t, double from, double to) =>
      ((t - from) / (to - from)).clamp(0.0, 1.0);
  static double _l(double a, double b, double p) => a + (b - a) * p;

  /// Positions scale with the screen width, within reason, so a small phone
  /// keeps the droplets on screen and a tablet does not crowd them.
  static double widthFactor(double width) =>
      (width / 390).clamp(0.82, 1.5).toDouble();

  /// The start height above the centre that keeps the first frame empty on
  /// any screen (the mockup's 596 pt is enough for a phone).
  static double dropFromFor(Size screen) =>
      math.max(dropHeight, screen.height / 2 + 44 * centreScale);
}
