import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import 'common_fab.dart';
import 'motion.dart';

/// The app's menu bar: one floating pill with the tabs split two and two, and
/// the round create button raised in the middle of it.
///
/// It lives on the main shell, and on pages opened over the shell that are
/// part of a tab's own ground (the full ride list), so the way to the other
/// tabs does not disappear one tap in.
///
/// The raised button pokes above the pill, but that part is still inside this
/// widget's own box: the dock is [overhang] taller than the pill. The Scaffold
/// measures the dock by that box, so a list padding itself by the covered
/// height and a floating snackbar both clear the button too, without knowing
/// it is there.
class MainDock extends StatelessWidget {
  const MainDock({
    super.key,
    required this.currentIndex,
    required this.onTab,
    this.floating = false,
    this.onPostCreated,
    this.onRideCreated,
  });

  /// Tab order is Rides, Feed, Community, You. The first two sit left of the
  /// create button, the last two right of it.
  static const tabs = <DockTab>[
    DockTab(Icons.two_wheeler_outlined, Icons.two_wheeler_rounded, 'Rides'),
    DockTab(Icons.article_outlined, Icons.article_rounded, 'Feed'),
    DockTab(Icons.forum_outlined, Icons.forum_rounded, 'Community'),
    DockTab(Icons.person_outline_rounded, Icons.person_rounded, 'You'),
  ];

  /// Height of the pill itself.
  static const double pillHeight = 62;

  /// How far the create button rises above the pill's top edge.
  static const double overhang = 10;

  /// The create button's outer size, ring included.
  static const double createSize = CommonFab.size;

  /// Width kept clear in the middle of the pill for the create button.
  static const double createSlot = createSize + AppSpacing.xxs;

  /// The selected tab's soft pill, behind its icon. Also the narrowest a tab
  /// may be.
  static const double _iconPillWidth = 46;

  /// The selected tab's soft pill, which slides between tabs. Keyed for tests.
  static const Key selectionPillKey = ValueKey('main-dock-selection-pill');

  /// How long the pill takes to slide to a newly chosen tab.
  static const Duration pillSlide = Duration(milliseconds: 280);

  final int currentIndex;

  /// Called for every tab press, the current tab's included: a page over the
  /// shell uses that press to go back to it.
  final ValueChanged<int> onTab;

  /// True where the page scrolls underneath the dock. The list then fades
  /// into the canvas beneath it so half-covered rows do not show around its
  /// edges. Otherwise the dock is a solid band in the page's own colour.
  final bool floating;

  final VoidCallback? onPostCreated;
  final VoidCallback? onRideCreated;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final scaler = AppTypography.clampScaler(MediaQuery.textScalerOf(context));

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: floating
              ? [
                  c.surfaceSunken.withValues(alpha: 0),
                  c.surfaceSunken.withValues(alpha: 0.94),
                ]
              : [c.surface, c.surface],
          stops: const [0, 0.5],
        ),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: LayoutBuilder(builder: (context, box) {
          final fit = DockFit.solve(
            width: box.maxWidth,
            labelWidths: [
              for (final tab in tabs) _labelWidth(tab.label, scaler),
            ],
          );
          return Padding(
            padding: EdgeInsets.fromLTRB(
                fit.margin, AppSpacing.xxs, fit.margin, 0),
            child: SizedBox(
              height: pillHeight + overhang,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.topCenter,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: pillHeight,
                    child: _pill(context, c, fit, scaler),
                  ),
                  // Painted last, so it sits on the pill.
                  Positioned(
                    top: 0,
                    child: CommonFab(
                      onPostCreated: onPostCreated,
                      onRideCreated: onRideCreated,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _pill(
      BuildContext context, FlettraColors c, DockFit fit, TextScaler scaler) {
    final reduced = prefersReducedMotion(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: fit.inset),
      decoration: BoxDecoration(
        // Opaque, so rows passing underneath do not ghost through.
        color: c.surfaceRaised,
        borderRadius: AppRadius.pillR,
        border: Border.all(color: c.rule),
        // This one genuinely floats, so it gets the shadow that list rows are
        // not allowed.
        boxShadow: [
          BoxShadow(
              color: c.scrim.withValues(alpha: 0.14),
              blurRadius: 24,
              offset: const Offset(0, 10)),
        ],
      ),
      child: LayoutBuilder(builder: (context, inner) {
        final w = fit.widths;
        final lefts = [
          0.0,
          w[0],
          inner.maxWidth - w[2] - w[3],
          inner.maxWidth - w[3],
        ];
        final selected = currentIndex.clamp(0, tabs.length - 1);
        return Stack(
          fit: StackFit.expand,
          children: [
            // One pill for the selected tab, sliding to the tab that was
            // pressed rather than fading out in one place and in at another.
            if (currentIndex >= 0 && currentIndex < tabs.length)
              AnimatedPositioned(
                key: selectionPillKey,
                duration: reduced ? Duration.zero : pillSlide,
                curve: Curves.easeOutCubic,
                left: lefts[selected] + (w[selected] - _iconPillWidth) / 2,
                top: 0,
                bottom: 0,
                width: _iconPillWidth,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      height: _iconWellHeight,
                      decoration: BoxDecoration(
                        color: c.brandWash,
                        borderRadius: AppRadius.pillR,
                      ),
                    ),
                    // The label's room below the icon, so the pill sits
                    // exactly behind the icon as the buttons lay it out.
                    SizedBox(
                        height: _labelGap +
                            _labelHeight(tabs[selected].label, scaler,
                                w[selected])),
                  ],
                ),
              ),
            Row(
              children: [
                for (var i = 0; i < 2; i++)
                  SizedBox(width: w[i], child: _button(i, c)),
                const Spacer(),
                for (var i = 2; i < 4; i++)
                  SizedBox(width: w[i], child: _button(i, c)),
              ],
            ),
          ],
        );
      }),
    );
  }

  static const double _iconWellHeight = 28;
  static const double _labelGap = 2;

  static TextStyle get _labelStyle =>
      AppTypography.caption.copyWith(fontWeight: FontWeight.w600);

  /// The label's drawn height in a slot [slot] wide: its line height, scaled
  /// down with it when the slot is too narrow (see the label's FittedBox).
  static double _labelHeight(String label, TextScaler scaler, double slot) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: _labelStyle),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    final height = painter.height;
    painter.dispose();
    final scale = width <= slot || width == 0 ? 1.0 : slot / width;
    return height * scale;
  }

  static double _labelWidth(String label, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        // Measured at the selected weight, the wider of the two.
        style: _labelStyle,
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// A tab button.
  ///
  /// The colour and the pill behind the icon animate rather than cut, so a
  /// tab change reads as a movement between two places instead of an instant
  /// repaint.
  Widget _button(int index, FlettraColors c) {
    final tab = tabs[index];
    final selected = currentIndex == index;
    void press() {
      HapticFeedback.selectionClick();
      onTab(index);
    }

    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: tab.label,
      onTap: press,
      excludeSemantics: true,
      child: Pressable(
        onTap: press,
        haptic: false,
        scale: 0.94,
        child: SizedBox.expand(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // The soft pill behind the selected icon is drawn once, under
              // the row, and slides; the icon itself gives a small bounce.
              SizedBox(
                width: _iconPillWidth,
                height: _iconWellHeight,
                child: Center(
                  child: _DockIcon(
                    selected: selected,
                    icon: tab.icon,
                    activeIcon: tab.activeIcon,
                    color: selected ? c.brand : c.ink3,
                  ),
                ),
              ),
              const SizedBox(height: _labelGap),
              // Scales down only when even the tightest gaps leave too little
              // room; [DockFit] gives up space before it gives up type size.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedDefaultTextStyle(
                  duration: AppDuration.base,
                  curve: Curves.easeOut,
                  style: AppTypography.caption.copyWith(
                    color: selected ? c.ink : c.ink3,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                  child: Text(tab.label, maxLines: 1, softWrap: false),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tab's icon. When its tab becomes the selected one it swells a little and
/// settles, so the press is answered where the eye is. Still under reduced
/// motion; its controller runs only during that bounce.
class _DockIcon extends StatefulWidget {
  const _DockIcon({
    required this.selected,
    required this.icon,
    required this.activeIcon,
    required this.color,
  });

  final bool selected;
  final IconData icon;
  final IconData activeIcon;
  final Color color;

  @override
  State<_DockIcon> createState() => _DockIconState();
}

class _DockIconState extends State<_DockIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bounce = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 320));

  static final Animatable<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 1.18)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 40),
    TweenSequenceItem(
        tween: Tween(begin: 1.18, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 60),
  ]);

  @override
  void didUpdateWidget(covariant _DockIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected && !oldWidget.selected && !prefersReducedMotion(context)) {
      _bounce.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _bounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _bounce.drive(_scale),
      child: AnimatedSwitcher(
        duration: prefersReducedMotion(context) ? Duration.zero : AppDuration.fast,
        child: Icon(
          widget.selected ? widget.activeIcon : widget.icon,
          key: ValueKey<bool>(widget.selected),
          color: widget.color,
          size: 22,
        ),
      ),
    );
  }
}

class DockTab {
  const DockTab(this.icon, this.activeIcon, this.label);
  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// How the dock's four tabs share the width a phone gives them.
///
/// Equal slots look best and are used whenever every label fits its half of a
/// side. "Community" at a large text size does not fit half a side on a
/// 360-wide phone, so then each tab on that side gets its label's width and
/// the room left over is split between the two. If that still does not fit,
/// the gaps around the pill shrink, and only after the tightest gaps does the
/// text itself scale down.
@immutable
class DockFit {
  const DockFit({
    required this.margin,
    required this.inset,
    required this.widths,
  });

  /// Space between the screen edge and the pill.
  final double margin;

  /// Space between the pill's edge and its outer tabs.
  final double inset;

  /// The four tab widths, in tab order.
  final List<double> widths;

  /// Gaps to try, roomiest first: (margin, inset).
  static const _gaps = <(double, double)>[
    (AppSpacing.sm, AppSpacing.xxs),
    (AppSpacing.xs, AppSpacing.xxs),
    (AppSpacing.xxs, 0),
  ];

  /// Padding either side of a label inside its slot.
  static const double _labelPad = AppSpacing.xxs;

  static DockFit solve({
    required double width,
    required List<double> labelWidths,
  }) {
    assert(labelWidths.length == 4);
    final natural = [
      for (final w in labelWidths)
        (w + 2 * _labelPad).clamp(MainDock._iconPillWidth + 2 * _labelPad,
            double.infinity),
    ];
    final need = [natural[0] + natural[1], natural[2] + natural[3]];
    final needSide = need[0] > need[1] ? need[0] : need[1];

    late double margin, inset, side;
    for (final (m, i) in _gaps) {
      margin = m;
      inset = i;
      // The pill's 1-pt border on each side counts too.
      side = (width - 2 * m - 2 * i - 2 - MainDock.createSlot) / 2;
      if (side >= needSide) break;
    }
    if (side < 0) side = 0;

    List<double> split(double a, double b) {
      final half = side / 2;
      if (a <= half && b <= half) return [half, half];
      if (a + b <= side) {
        final spare = (side - a - b) / 2;
        return [a + spare, b + spare];
      }
      // Too tight even now: share in proportion, and let the labels scale.
      final total = a + b;
      return [side * a / total, side * b / total];
    }

    return DockFit(
      margin: margin,
      inset: inset,
      widths: [
        ...split(natural[0], natural[1]),
        ...split(natural[2], natural[3]),
      ],
    );
  }
}
