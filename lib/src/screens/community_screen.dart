import 'dart:async';

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/live_socket.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/circle_row.dart';
import '../widgets/motion.dart';
import '../widgets/unread_badge.dart';
import 'buddies_screen.dart';
import 'chats_screen.dart';
import 'groups_screen.dart';
import 'notifications_screen.dart';

/// Chats and Circles on one page, switched with tabs across the top.
///
/// They used to be two entries in the bottom bar. Both are "the people you
/// travel with" — one by one, or as a group — so they share a slot now and the
/// bottom bar drops from five tabs to four.
///
/// This page owns the title, the new-chat and notification buttons, and the
/// tab bar. Chats is the list of conversations; finding buddies and answering
/// requests lives under You → Buddies, which the new-chat button also opens.
class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key});

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen>
    with SingleTickerProviderStateMixin {
  final ApiService _api = ApiService();
  late final TabController _tabs = TabController(length: 2, vsync: this);

  final GlobalKey<ChatsScreenState> _chatsKey = GlobalKey<ChatsScreenState>();

  int _unreadNotifications = 0;
  int _unreadChats = 0;
  int _unreadCircles = 0;

  /// Set once the Circles list has been built and reports its own total.
  /// Until then, which is until the tab is first opened, this page keeps the
  /// tab's count itself.
  bool _circlesReporting = false;
  LiveSocket? _circlesLive;
  Timer? _circlesDebounce;

  @override
  void initState() {
    super.initState();
    _fetchUnreadCount();
    _fetchCirclesTotal();
    _listenForCircles();
  }

  @override
  void dispose() {
    _circlesDebounce?.cancel();
    _circlesLive?.close();
    _tabs.dispose();
    super.dispose();
  }

  void _setUnreadCircles(int count) {
    if (mounted && count != _unreadCircles) {
      setState(() => _unreadCircles = count);
    }
  }

  /// The Circles tab's count before its list exists: the tab bar only builds
  /// the tab that is showing, so the list cannot report it yet.
  Future<void> _fetchCirclesTotal() async {
    try {
      final res = await _api.getMyGroups();
      final list = res.data is List ? res.data as List : const [];
      if (!_circlesReporting) _setUnreadCircles(circlesUnreadTotal(list));
    } catch (_) {}
  }

  /// Keeps that count live (`circleUpdated`) until the list takes over.
  Future<void> _listenForCircles() async {
    final live = await LiveSocket.open();
    if (live == null) return;
    if (!mounted || _circlesReporting) {
      live.close();
      return;
    }
    live.socket.on('circleUpdated', (_) {
      _circlesDebounce?.cancel();
      _circlesDebounce = Timer(const Duration(milliseconds: 400), () {
        if (mounted && !_circlesReporting) _fetchCirclesTotal();
      });
    });
    live.start();
    _circlesLive = live;
  }

  void _onCirclesReport(int count) {
    if (!_circlesReporting) {
      _circlesReporting = true;
      // The list has a socket of its own now.
      _circlesDebounce?.cancel();
      _circlesLive?.close();
      _circlesLive = null;
    }
    _setUnreadCircles(count);
  }

  Future<void> _fetchUnreadCount() async {
    try {
      final res = await _api.client.get('/notifications');
      final notifs = (res.data as List?) ?? [];
      if (mounted) {
        setState(() => _unreadNotifications =
            notifs.where((n) => n['isRead'] != true).length);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildHeader(c),
            _buildTabBar(c),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  ChatsScreen(
                    key: _chatsKey,
                    onUnreadChats: (count) {
                      if (mounted && count != _unreadChats) {
                        setState(() => _unreadChats = count);
                      }
                    },
                  ),
                  GroupsScreen(
                    embedded: true,
                    onUnreadCircles: _onCirclesReport,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(FlettraColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.xs, AppSpacing.xs, 0),
      child: Row(
        children: [
          Expanded(
            child: Text('Community',
                style: AppTypography.display.copyWith(color: c.ink)),
          ),
          IconButton(
            onPressed: () async {
              // Pick a buddy to message; whatever is sent there belongs at the
              // top of the list on the way back.
              await Navigator.push(
                  context, fadeThroughRoute(const BuddiesScreen()));
              _chatsKey.currentState?.refresh();
            },
            tooltip: 'New chat',
            iconSize: 22,
            color: c.ink,
            constraints: const BoxConstraints(
                minWidth: AppTouch.iosMin, minHeight: AppTouch.iosMin),
            icon: const Icon(Icons.edit_square),
          ),
          IconButton(
            onPressed: () async {
              await Navigator.push(
                  context, fadeThroughRoute(const NotificationsScreen()));
              _fetchUnreadCount();
            },
            tooltip: 'Notifications',
            iconSize: 22,
            color: c.ink,
            constraints: const BoxConstraints(
                minWidth: AppTouch.iosMin, minHeight: AppTouch.iosMin),
            icon: Stack(
              alignment: Alignment.topRight,
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.notifications_none_rounded),
                if (_unreadNotifications > 0)
                  Positioned(
                    right: -1,
                    top: -1,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: c.brand,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.surface, width: 2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Two equal tabs with a hairline under them and a short brand-coloured bar
  /// under the active one. Swiping the page moves between them as well.
  Widget _buildTabBar(FlettraColors c) {
    return TabBar(
      controller: _tabs,
      labelStyle: AppTypography.bodyStrong,
      unselectedLabelStyle: AppTypography.bodyStrong,
      labelColor: c.ink,
      unselectedLabelColor: c.ink3,
      indicatorSize: TabBarIndicatorSize.label,
      indicator: UnderlineTabIndicator(
        borderSide: BorderSide(color: c.brand, width: 3),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        insets: const EdgeInsets.symmetric(horizontal: -AppSpacing.xs),
      ),
      dividerColor: c.rule,
      dividerHeight: 1,
      splashFactory: NoSplash.splashFactory,
      overlayColor: WidgetStatePropertyAll(c.surface.withValues(alpha: 0)),
      tabs: [
        Tab(
          height: AppTouch.iosMin,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Chats'),
              // How many conversations have something unread, so it is not
              // missed while the Circles tab is showing.
              if (_unreadChats > 0) ...[
                const SizedBox(width: AppSpacing.xs - 2),
                UnreadBadge(count: _unreadChats),
              ],
            ],
          ),
        ),
        Tab(
          height: AppTouch.iosMin,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Circles'),
              // Every unread message across the rider's circles.
              if (_unreadCircles > 0) ...[
                const SizedBox(width: AppSpacing.xs - 2),
                UnreadBadge(count: _unreadCircles),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
