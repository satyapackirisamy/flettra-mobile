import 'dart:async';

import 'package:flutter/material.dart';

import '../services/live_ride_session.dart';
import '../services/presence_link.dart';
import '../services/push_service.dart';
import '../services/ride_talk.dart';
import '../services/ride_tracker.dart';
import '../theme/flettra_colors.dart';
import '../services/whats_new.dart';
import '../widgets/live/live_float_window.dart';
import '../widgets/main_dock.dart';
import '../widgets/motion.dart';
import 'community_screen.dart';
import 'group_live_map_screen.dart';
import 'profile_screen.dart';
import 'ride_list_screen.dart';
import 'timeline_screen.dart';
import '../services/usage_data.dart';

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
  const MainScreen({super.key, this.fromLaunch = false});

  /// True when the app opened straight here with a session it already had:
  /// a rider who had the app before, which is who the "What's new" guide is
  /// for. Someone who has just signed in gets it marked as seen instead.
  final bool fromLaunch;

  /// Shows a tab of the shell from a page opened on top of it, which has no
  /// way to reach the shell's own state. [refresh] reloads that tab's list,
  /// for when the page has just added something to it.
  static void showTab(int index, {bool refresh = false}) {
    final shell = _MainScreenState._live;
    if (shell == null) return;
    shell.setTab(index);
    if (!refresh) return;
    if (index == 0) shell._rideListKey.currentState?.refresh();
    if (index == 1) shell._timelineKey.currentState?.refresh();
  }

  /// The You tab's place in the dock.
  static const int youTab = 3;

  /// Shows the You tab, from the side menu's "View profile".
  static void showYou() => showTab(youTab);

  /// Reloads Home's rides without changing the tab, after a page over the
  /// shell has posted one.
  static void refreshRides() =>
      _MainScreenState._live?._rideListKey.currentState?.refresh();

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

  /// Shows this rider as online to their buddies while the app is open.
  final PresenceLink _presence = PresenceLink();

  /// The shell that is on screen, for [MainScreen.showTab].
  static _MainScreenState? _live;

  @override
  void initState() {
    super.initState();
    _countTab(_currentIndex);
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
    _presence.start();
    _live = this;
    // The live ride runs for as long as a rider is signed in and the app is
    // open: this screen is the signed-in app's root.
    unawaited(LiveRideSession.instance.start());
    // The lock-screen tracker follows the live ride (iOS only).
    unawaited(RideTracker.instance.start());
    _trackerTaps = RideTracker.instance.openRide.listen(_openFromTracker);
    // Ride talk comes back on for a ride the rider had it on for. It only
    // listens: the microphone waits for the talk button.
    unawaited(RideTalk.instance.start());
    if (widget.fromLaunch) {
      // After the first frame, so the guide rises over a drawn Home.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(WhatsNew.showIfDue(context));
      });
    } else {
      unawaited(WhatsNew.markSeen());
    }
  }

  /// Taps on the lock-screen tracker, which open that ride's live map.
  StreamSubscription<String>? _trackerTaps;

  @override
  void dispose() {
    if (_live == this) _live = null;
    _presence.stop();
    _trackerTaps?.cancel();
    RideTracker.instance.stop();
    RideTalk.instance.stop();
    // Signed out: no GPS, no socket, nothing of the last rider kept.
    LiveRideSession.instance.stop();
    super.dispose();
  }

  /// The rider tapped the tracker on the lock screen: the ride's live map,
  /// unless it is already the page in front.
  void _openFromTracker(String rideId) {
    if (!mounted || GroupLiveMapScreen.isOnTop(rideId)) return;
    final navigator = Navigator.maybeOf(context, rootNavigator: true);
    if (navigator == null) return;
    final session = LiveRideSession.instance;
    navigator.push(slideUpRoute(GroupLiveMapScreen(
      rideId: rideId,
      ride: session.rideId == rideId ? session.ride : null,
    )));
  }

  static void _openLiveMap(NavigatorState navigator, Map<String, dynamic> ride) {
    navigator.push(slideUpRoute(GroupLiveMapScreen(
      rideId: '${ride['id']}',
      ride: ride,
    )));
  }

  void setTab(int index) {
    if (!mounted) return;
    setState(() => _currentIndex = index);
    _countTab(index);
  }

  static const List<UsageScreen> _tabScreens = [
    UsageScreen.rides,
    UsageScreen.feed,
    UsageScreen.community,
    UsageScreen.you,
  ];

  void _countTab(int index) {
    if (index >= 0 && index < _tabScreens.length) {
      UsageData.instance.screen(_tabScreens[index]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // Only Home is built to scroll underneath the dock. The other tabs keep
    // their full height above it, so nothing of theirs ends up hidden.
    final floating = _currentIndex == 0;

    return LiveFloatHost(
      onOpen: _openLiveMap,
      child: Scaffold(
      backgroundColor: c.surface,
      extendBody: floating,
      // Deliberately a plain IndexedStack. Wrapping it in an AnimatedSwitcher
      // to cross-fade tab changes requires giving the subtree a new key per
      // index, which throws away every tab's State — scroll position and
      // already-loaded data included — so each tab switch would re-fetch. The
      // motion lives in the tab bar, in each screen's own entrance, and in
      // FadeIndexedStack's short fade, which wraps the IndexedStack rather
      // than replacing it, so every tab keeps its State.
      body: FadeIndexedStack(index: _currentIndex, children: _pages),
      bottomNavigationBar: MainDock(
        currentIndex: _currentIndex,
        floating: floating,
        onTab: (index) {
          if (index == _currentIndex) return;
          setState(() => _currentIndex = index);
          _countTab(index);
        },
        onPostCreated: () {
          setState(() => _currentIndex = 1);
          _countTab(1);
          _timelineKey.currentState?.refresh();
        },
        onRideCreated: () => _rideListKey.currentState?.refresh(),
      ),
      ),
    );
  }
}

extension MainScreenExtension on BuildContext {
  void switchToTab(int index) {
    findAncestorStateOfType<_MainScreenState>()?.setTab(index);
  }
}
