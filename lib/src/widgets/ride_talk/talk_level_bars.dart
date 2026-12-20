import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../motion.dart';

/// A row of bars that move with a voice.
///
/// [level] is read on every frame while [live]: how loud, 0 to 1. With no
/// [level] the bars roll gently by themselves, for someone who is talking
/// but cannot be heard yet. Not [live], they rest as a flat row of dots.
///
/// With reduced motion the bars stand still at a height that still says
/// which of the three it is.
class TalkLevelBars extends StatefulWidget {
  const TalkLevelBars({
    super.key,
    required this.color,
    required this.live,
    this.level,
    this.bars = 11,
    this.height = 32,
    this.barWidth = 4,
    this.gap = 4,
  });

  final Color color;
  final bool live;
  final double Function()? level;
  final int bars;
  final double height;
  final double barWidth;
  final double gap;

  @override
  State<TalkLevelBars> createState() => _TalkLevelBarsState();
}

class _TalkLevelBarsState extends State<TalkLevelBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _tick = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400));

  /// The level the bars are at, eased toward what was last read so they
  /// swell and fall instead of jumping.
  double _shown = 0;
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = prefersReducedMotion(context);
    _sync();
  }

  @override
  void didUpdateWidget(TalkLevelBars old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final run = widget.live && !_reduced;
    if (run && !_tick.isAnimating) {
      _tick.repeat();
    } else if (!run && _tick.isAnimating) {
      _tick.stop();
    }
    if (!widget.live) _shown = 0;
  }

  @override
  void dispose() {
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width =
        widget.bars * widget.barWidth + (widget.bars - 1) * widget.gap;
    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        height: widget.height,
        child: AnimatedBuilder(
          animation: _tick,
          builder: (context, _) {
            final read = widget.level;
            double? level;
            if (widget.live && read != null) {
              final now = read().clamp(0.0, 1.0);
              // Up fast, down slowly: how a voice looks.
              _shown += (now - _shown) * (now > _shown ? 0.55 : 0.18);
              level = _reduced ? now : _shown;
            }
            return CustomPaint(
              painter: _BarsPainter(
                color: widget.color,
                bars: widget.bars,
                barWidth: widget.barWidth,
                gap: widget.gap,
                live: widget.live,
                level: level,
                phase: _reduced ? 0.25 : _tick.value,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.color,
    required this.bars,
    required this.barWidth,
    required this.gap,
    required this.live,
    required this.level,
    required this.phase,
  });

  final Color color;
  final int bars;
  final double barWidth;
  final double gap;
  final bool live;
  final double? level;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = live ? color : color.withValues(alpha: 0.45);
    final mid = (bars - 1) / 2;
    for (var i = 0; i < bars; i++) {
      // Taller in the middle, like a voice print.
      final shape = 1 - ((i - mid).abs() / (mid + 1)) * 0.55;
      final wave = math.sin((phase * 2 * math.pi) + i * 0.9);
      double part;
      if (!live) {
        part = 0;
      } else if (level == null) {
        part = 0.28 + 0.22 * wave * shape;
      } else {
        part = level! * shape * (0.72 + 0.28 * wave);
      }
      final h = math.max(barWidth, size.height * part.clamp(0.0, 1.0));
      final x = i * (barWidth + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, (size.height - h) / 2, barWidth, h),
          Radius.circular(barWidth / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.phase != phase ||
      old.level != level ||
      old.live != live ||
      old.color != color;
}
