import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/passport_models.dart';
import '../motion.dart';

/// The picture on a stamp, by what it is for.
///
/// A mountain for a pass, trees for a hill station, a beach for the coast, a
/// road for the distance milestones. Anything the app does not know yet gets
/// the plain place pin rather than nothing.
IconData stampIcon(String kind, String key) {
  if (kind == milestoneKind) {
    if (key.startsWith('km_')) return Icons.route_rounded;
    if (key.startsWith('long_haul')) return Icons.linear_scale_rounded;
    if (key.startsWith('above_')) return Icons.height_rounded;
    if (key.endsWith('_states')) return Icons.map_rounded;
    return switch (key) {
      'first_ride' => Icons.flag_rounded,
      'pack_of_ten' => Icons.groups_rounded,
      'host_five' => Icons.sports_motorsports_rounded,
      'monsoon_rider' => Icons.water_drop_rounded,
      _ => Icons.verified_rounded,
    };
  }
  return switch (kind) {
    'pass' => Icons.terrain_rounded,
    'mountain' => Icons.landscape_rounded,
    'hill_station' => Icons.forest_rounded,
    'valley' => Icons.filter_hdr_rounded,
    'ghat' => Icons.swap_calls_rounded,
    'coast' => Icons.beach_access_rounded,
    'island' => Icons.sailing_rounded,
    'lake' => Icons.water_rounded,
    'desert' => Icons.wb_sunny_rounded,
    'heritage' => Icons.account_balance_rounded,
    _ => Icons.place_rounded,
  };
}

/// One round stamp.
///
/// Earned, it is the lime fill with a dashed dark edge and a dark icon, like
/// ink pressed on a page. Locked, it is grey with a lock, so the two never
/// differ by colour alone. The lime is only ever the fill here.
class StampBadge extends StatelessWidget {
  const StampBadge({
    super.key,
    required this.kind,
    required this.stampKey,
    required this.earned,
    this.size = 50,
    this.colors,
  });

  final String kind;
  final String stampKey;
  final bool earned;
  final double size;

  /// The palette to draw with when it is not the screen's own: the picture
  /// that gets shared is always on the dark one.
  final FlettraColors? colors;

  @override
  Widget build(BuildContext context) {
    final c = colors ?? context.c;
    final fill = earned ? c.highlight : c.surfaceSunken;
    final ink = earned ? c.onHighlight : c.ink3;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _StampPainter(fill: fill, edge: ink, size: size),
        child: Center(
          child: Icon(
            earned ? stampIcon(kind, stampKey) : Icons.lock_outline_rounded,
            size: size * (earned ? 0.46 : 0.38),
            color: ink,
          ),
        ),
      ),
    );
  }
}

/// The filled circle and its dashed ring, a little inside the edge.
class _StampPainter extends CustomPainter {
  const _StampPainter({
    required this.fill,
    required this.edge,
    required this.size,
  });

  final Color fill;
  final Color edge;
  final double size;

  @override
  void paint(Canvas canvas, Size box) {
    final centre = box.center(Offset.zero);
    final radius = box.shortestSide / 2;
    canvas.drawCircle(centre, radius, Paint()..color = fill);

    final stroke = math.max(1.2, size * 0.03);
    final ring = radius - math.max(2.5, size * 0.07);
    // An even number of dashes that comes out near 5 px each at any size.
    final dashes = math.max(12, (2 * math.pi * ring / 9).round());
    final sweep = 2 * math.pi / dashes;
    final paint = Paint()
      ..color = edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    final rect = Rect.fromCircle(center: centre, radius: ring);
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect, i * sweep, sweep * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(_StampPainter old) =>
      old.fill != fill || old.edge != edge || old.size != size;
}

/// Presses its child onto the page once: it comes down from large and a
/// little turned, lands, and settles.
///
/// For a stamp the rider has not seen before. [order] staggers several, and
/// [onLanded] runs as the first frame of the landing shows, which is where
/// the haptic belongs. With reduced motion the child is simply there.
class StampPress extends StatefulWidget {
  const StampPress({
    super.key,
    required this.child,
    this.order = 0,
    this.skip = false,
    this.onLanded,
  });

  final Widget child;
  final int order;

  /// Read once, as the stamp first appears: true shows it already pressed.
  /// A stamp that scrolls away and back should not be pressed twice.
  final bool skip;
  final VoidCallback? onLanded;

  /// The press itself, from the motion tokens.
  static const Duration press = Duration(milliseconds: 520);

  /// The wait before each next stamp starts.
  static const Duration stagger = Duration(milliseconds: 140);

  /// The wait before the first one, so the page has finished arriving.
  static const Duration lead = AppDuration.slow;

  @override
  State<StampPress> createState() => _StampPressState();
}

class _StampPressState extends State<StampPress>
    with SingleTickerProviderStateMixin {
  late final Duration _wait =
      StampPress.lead + StampPress.stagger * widget.order.clamp(0, 8);
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: _wait + StampPress.press,
  );
  late final double _from =
      _wait.inMilliseconds / (_wait + StampPress.press).inMilliseconds;
  bool _landed = false;
  bool _started = false;

  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(begin: 1.7, end: 0.9)
          .chain(CurveTween(curve: Curves.easeInCubic)),
      weight: 55,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 0.9, end: 1.0)
          .chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 45,
    ),
  ]).animate(CurvedAnimation(parent: _ctrl, curve: Interval(_from, 1)));

  late final Animation<double> _fade = CurvedAnimation(
    parent: _ctrl,
    curve: Interval(_from, _from + (1 - _from) * 0.3, curve: Curves.easeOut),
  );

  late final Animation<double> _turn = Tween(begin: -0.22, end: 0.0).animate(
    CurvedAnimation(
      parent: _ctrl,
      curve: Interval(_from, _from + (1 - _from) * 0.55,
          curve: Curves.easeOutCubic),
    ),
  );

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_watch);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.skip || prefersReducedMotion(context)) {
      _landed = true;
      _ctrl.value = 1;
    } else {
      _ctrl.forward();
    }
  }

  void _watch() {
    // The stamp meets the page a little over half way through the press.
    final landing = _from + (1 - _from) * 0.55;
    if (_landed || _ctrl.value < landing || _ctrl.value >= 1) return;
    _landed = true;
    widget.onLanded?.call();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (prefersReducedMotion(context)) return widget.child;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, child) => Opacity(
        opacity: _fade.value,
        child: Transform.rotate(
          angle: _turn.value,
          child: Transform.scale(scale: _scale.value, child: child),
        ),
      ),
      child: widget.child,
    );
  }
}

/// The small dark "New" mark on a stamp the rider has not seen before.
class StampNewMark extends StatelessWidget {
  const StampNewMark({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // It sits on the corner of a stamp of fixed size, so it grows with the
    // text only so far: at the largest sizes it would cover the stamp.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: c.ink,
          borderRadius: AppRadius.pillR,
          border: Border.all(color: c.surface, width: 1.5),
        ),
        child: Text(
          'New',
          style: AppTypography.caption
              .copyWith(color: c.onInk, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

/// A stamp in the grid: the badge, its name, and the quiet line under it.
class StampTile extends StatelessWidget {
  const StampTile({
    super.key,
    required this.stamp,
    this.isNew = false,
    this.skipPress = false,
    this.pressOrder = 0,
    this.onPressLanded,
    this.onTap,
  });

  final StampView stamp;

  /// Earned since the passport was last opened: pressed in, and marked.
  final bool isNew;

  /// The press has already played on this visit; only the mark is left.
  final bool skipPress;
  final int pressOrder;
  final VoidCallback? onPressLanded;
  final VoidCallback? onTap;

  static const double badgeSize = 50;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final earned = stamp.isEarned;
    Widget badge = StampBadge(
      kind: stamp.kind,
      stampKey: stamp.key,
      earned: earned,
      size: badgeSize,
    );
    if (isNew && earned) {
      badge = StampPress(
        order: pressOrder,
        skip: skipPress,
        onLanded: onPressLanded,
        child: badge,
      );
    }

    return Semantics(
      container: true,
      button: onTap != null,
      label: stampSemantics(stamp, isNew: isNew),
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        scale: 0.95,
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xxs, vertical: AppSpacing.xs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                // Room above the badge for the mark, so it never sits on
                // the row before.
                height: badgeSize + 6,
                width: badgeSize + 28,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.bottomCenter,
                  children: [
                    badge,
                    if (isNew && earned)
                      const Positioned(top: 0, right: 0, child: StampNewMark()),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xs - 2),
              Text(
                stamp.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AppTypography.footnote.copyWith(
                  color: earned ? c.ink : c.ink2,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                stampQuietLine(stamp),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AppTypography.caption
                    .copyWith(color: earned ? c.ink2 : c.ink3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lays [children] out in rows of [columns], each row as tall as its tallest
/// cell. A fixed-ratio grid would clip names at large text sizes.
class StampRow extends StatelessWidget {
  const StampRow({super.key, required this.children, required this.columns});

  final List<Widget> children;
  final int columns;

  /// Three across, or two once the text is large enough that three names
  /// would not fit side by side.
  static int columnsFor(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(10) >= 14 ? 2 : 3;

  /// Splits [cells] into the rows of a grid [columns] wide.
  static List<Widget> rowsOf(List<Widget> cells, int columns) => [
        for (var i = 0; i < cells.length; i += columns)
          StampRow(
            columns: columns,
            children: cells.sublist(i, math.min(i + columns, cells.length)),
          ),
      ];

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < columns; i++)
          Expanded(
            child: i < children.length ? children[i] : const SizedBox.shrink(),
          ),
      ],
    );
  }
}

/// A thin bar for how far along a milestone is.
class StampProgressBar extends StatelessWidget {
  const StampProgressBar({super.key, required this.fraction, this.track});

  final double fraction;

  /// The empty part. Left out, it is the sunken surface; on a box that is
  /// already sunken pass the rule colour, or the track vanishes into it.
  final Color? track;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ClipRRect(
      borderRadius: AppRadius.pillR,
      child: SizedBox(
        height: 4,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: track ?? c.surfaceSunken),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: fraction.clamp(0.0, 1.0).toDouble(),
              child: ColoredBox(color: c.brand),
            ),
          ],
        ),
      ),
    );
  }
}
