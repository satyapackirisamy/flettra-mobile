import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import 'common_fab.dart';

/// The app's menu bar: the four tabs as a floating pill, with the create
/// button docked beside it.
///
/// It lives on the main shell, and on pages opened over the shell that are
/// part of a tab's own ground (the full ride list), so the way to the other
/// tabs does not disappear one tap in.
///
/// The create button used to be a Scaffold FAB hovering over the bottom-right
/// of every list, which meant it always covered something. Sitting in the
/// same row as the tabs it covers nothing, and is still one thumb-reach away.
class MainDock extends StatelessWidget {
  const MainDock({
    super.key,
    required this.currentIndex,
    required this.onTab,
    this.floating = false,
    this.onPostCreated,
    this.onRideCreated,
  });

  /// Tab order is Rides, Feed, Community, You.
  static const tabs = <DockTab>[
    DockTab(Icons.directions_car_outlined, Icons.directions_car_rounded, 'Rides'),
    DockTab(Icons.article_outlined, Icons.article_rounded, 'Feed'),
    DockTab(Icons.forum_outlined, Icons.forum_rounded, 'Community'),
    DockTab(Icons.person_outline_rounded, Icons.person_rounded, 'You'),
  ];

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
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.sm + 2, AppSpacing.xs, AppSpacing.sm + 2, 0),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 62,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs + 2),
                  decoration: BoxDecoration(
                    // Opaque, so rows passing underneath do not ghost through.
                    color: c.surfaceRaised,
                    borderRadius: AppRadius.pillR,
                    border: Border.all(color: c.rule),
                    // This one genuinely floats, so it gets the shadow that
                    // list rows are not allowed.
                    boxShadow: [
                      BoxShadow(
                          color: c.scrim.withValues(alpha: 0.14),
                          blurRadius: 24,
                          offset: const Offset(0, 10)),
                    ],
                  ),
                  child: Row(
                    children: [
                      for (var i = 0; i < tabs.length; i++)
                        Expanded(child: _button(i, tabs[i], c)),
                    ],
                  ),
                ),
              ),
              // On every tab, You included. Hiding it there made the tab bar
              // stretch to fill the gap, so the whole dock shifted on one tab.
              const SizedBox(width: AppSpacing.xs),
              CommonFab(onPostCreated: onPostCreated, onRideCreated: onRideCreated),
            ],
          ),
        ),
      ),
    );
  }

  /// A tab button.
  ///
  /// The icon lifts and scales as it becomes active and the colour animates
  /// rather than cutting, so a tab change reads as a movement between two
  /// places instead of an instant repaint.
  Widget _button(int index, DockTab tab, FlettraColors c) {
    final selected = currentIndex == index;

    return Semantics(
      selected: selected,
      button: true,
      label: tab.label,
      child: InkResponse(
        onTap: () {
          HapticFeedback.selectionClick();
          onTab(index);
        },
        radius: 36,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // The active tab is marked by a soft pill behind its icon, which
            // grows in rather than cutting between two colours.
            AnimatedContainer(
              duration: AppDuration.base,
              curve: Curves.easeOut,
              width: 46,
              height: 28,
              decoration: BoxDecoration(
                color: c.brandWash.withValues(alpha: selected ? 1 : 0),
                borderRadius: AppRadius.pillR,
              ),
              child: Icon(selected ? tab.activeIcon : tab.icon,
                  color: selected ? c.brand : c.ink3, size: 22),
            ),
            const SizedBox(height: 2),
            AnimatedDefaultTextStyle(
              duration: AppDuration.base,
              curve: Curves.easeOut,
              style: AppTypography.caption.copyWith(
                color: selected ? c.ink : c.ink3,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
              child: Text(tab.label, maxLines: 1, softWrap: false),
            ),
          ],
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
