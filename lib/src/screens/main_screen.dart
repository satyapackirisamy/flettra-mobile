import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/push_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../widgets/common_fab.dart';
import 'community_screen.dart';
import 'profile_screen.dart';
import 'ride_list_screen.dart';
import 'timeline_screen.dart';

/// Tab order is Rides → Feed → Community → You.
///
/// Circles and Chats were two tabs; they are one page now, split by tabs
/// across its top (see CommunityScreen).
///
/// This replaces Home → Feed → Rides → Groups → Profile. "Home" and "Rides"
/// were two entries into the same content, which cost a slot and made neither
/// obvious; the full ride list is now reached from "See all" on the Rides tab.
/// "Groups" and "Profile" are renamed to the words the product actually uses.
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 0;
  final GlobalKey<RideListScreenState> _rideListKey =
      GlobalKey<RideListScreenState>();
  final GlobalKey<TimelineScreenState> _timelineKey =
      GlobalKey<TimelineScreenState>();

  late final List<Widget> _pages;

  static const _tabs = <_Tab>[
    _Tab(Icons.directions_car_outlined, Icons.directions_car_rounded, 'Rides'),
    _Tab(Icons.article_outlined, Icons.article_rounded, 'Feed'),
    _Tab(Icons.forum_outlined, Icons.forum_rounded, 'Community'),
    _Tab(Icons.person_outline_rounded, Icons.person_rounded, 'You'),
  ];

  @override
  void initState() {
    super.initState();
    _pages = [
      RideListScreen(key: _rideListKey),
      TimelineScreen(key: _timelineKey),
      // Its Chats tab is still the buddy list: the backend has no
      // conversations endpoint yet — chat can only be fetched per
      // ride/buddy/group — and the buddy list is where a conversation is
      // started today. Swap it for a real conversation list once
      // GET /chat/conversations exists.
      const CommunityScreen(),
      const ProfileScreen(),
    ];
    // Reaching this screen means a rider is signed in, which is the moment to
    // ask for notification permission and register this phone for pushes.
    unawaited(PushService.instance.start());
  }

  void setTab(int index) {
    if (mounted) setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // Only Home is built to scroll underneath the dock. The other tabs keep
    // their full height above it, so nothing of theirs ends up hidden.
    final floating = _currentIndex == 0;

    return Scaffold(
      backgroundColor: c.surface,
      extendBody: floating,
      // Deliberately a plain IndexedStack. Wrapping it in an AnimatedSwitcher
      // to cross-fade tab changes requires giving the subtree a new key per
      // index, which throws away every tab's State — scroll position and
      // already-loaded data included — so each tab switch would re-fetch. The
      // motion lives in the tab bar and in each screen's own entrance instead.
      body: IndexedStack(index: _currentIndex, children: _pages),
      bottomNavigationBar: _buildDock(c, floating: floating),
    );
  }

  /// The tab bar as a floating pill, with the create button docked beside it.
  ///
  /// The button used to be a Scaffold FAB hovering over the bottom-right of
  /// every list, which meant it always covered something. Sitting in the same
  /// row as the tabs it covers nothing, and is still one thumb-reach away.
  Widget _buildDock(FlettraColors c,
      {required bool floating}) {
    return DecoratedBox(
      // Floating over Home, the list fades into the canvas beneath the dock so
      // half-covered rows do not show around its edges. On the other tabs it
      // is a solid band in their own background colour.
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: AppSpacing.xxs + 2),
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
                      for (var i = 0; i < _tabs.length; i++)
                        Expanded(child: _buildNavBtn(i, _tabs[i], c)),
                    ],
                  ),
                ),
              ),
              // On every tab, You included. Hiding it there made the tab bar
              // stretch to fill the gap, so the whole dock shifted on one tab.
              const SizedBox(width: AppSpacing.xs),
              CommonFab(
                onPostCreated: () {
                  setState(() => _currentIndex = 1);
                  _timelineKey.currentState?.refresh();
                },
                onRideCreated: () => _rideListKey.currentState?.refresh(),
              ),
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
  /// places instead of an instant repaint. The whole bar previously changed
  /// with no transition at all.
  Widget _buildNavBtn(int index, _Tab tab, FlettraColors c) {
    final selected = _currentIndex == index;

    return Semantics(
      selected: selected,
      button: true,
      label: tab.label,
      child: InkResponse(
        onTap: () {
          if (_currentIndex == index) return;
          HapticFeedback.selectionClick();
          setState(() => _currentIndex = index);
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

class _Tab {
  const _Tab(this.icon, this.activeIcon, this.label);
  final IconData icon;
  final IconData activeIcon;
  final String label;
}

extension MainScreenExtension on BuildContext {
  void switchToTab(int index) {
    findAncestorStateOfType<_MainScreenState>()?.setTab(index);
  }
}
