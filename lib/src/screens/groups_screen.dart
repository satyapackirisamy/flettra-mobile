import 'dart:async';

import 'package:flutter/material.dart';
// ignore: library_prefixes
import 'package:socket_io_client/socket_io_client.dart' as IO;
import '../theme/app_typography.dart';
import '../services/api_service.dart';
import '../services/live_socket.dart';
import '../theme/app_spacing.dart';
import '../theme/flettra_colors.dart';
import '../utils/chat_time.dart';
import '../utils/circle_row.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/group_chat_page.dart';
import 'group_details_screen.dart';
import 'notifications_screen.dart';
import '../widgets/skeleton.dart';
import '../widgets/motion.dart';
import '../widgets/unread_badge.dart';

class GroupsScreen extends StatefulWidget {
  const GroupsScreen({super.key, this.embedded = false, this.onUnreadCircles});

  /// True when shown as a tab of CommunityScreen, which supplies the title
  /// and the notification bell.
  final bool embedded;

  /// Reports how many messages are unread across the rider's circles, for
  /// the tab badge.
  final ValueChanged<int>? onUnreadCircles;

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen>
    with AutomaticKeepAliveClientMixin {
  // Keep the loaded list while the other tab is showing.
  @override
  bool get wantKeepAlive => widget.embedded;

  final ApiService _api = ApiService();
  List<dynamic> _myGroups = [];
  List<dynamic> _allGroups = [];
  bool _isLoading = true;
  String _search = '';
  int _unreadNotifications = 0;
  LiveSocket? _live;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _loadGroups();
    _listen();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _live?.close();
    super.dispose();
  }

  /// A socket of its own, joined to no chat room. The server puts every
  /// connection in the rider's personal room, where it says which circle
  /// just had a message (`circleUpdated`, sent to every member, the sender
  /// too). The list then fetches the new order, last lines and counts.
  Future<void> _listen() async {
    final live = await LiveSocket.open();
    if (live == null) return;
    if (!mounted) {
      live.close();
      return;
    }
    final socket = live.socket;
    socket.on('circleUpdated', (_) {
      // A burst of messages should cost one reload, not one each.
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 400), () {
        if (mounted) _reloadMine();
      });
    });
    // Anything missed while disconnected shows up as soon as the link is back.
    var connectedBefore = false;
    socket.onConnect((_) {
      if (connectedBefore && mounted) _reloadMine();
      connectedBefore = true;
    });
    live.start();
    _live = live;
  }

  /// Fetches only the rider's own circles, quietly: a message moves a circle
  /// up the list but changes nothing about the suggestions.
  Future<void> _reloadMine() async {
    try {
      final res = await _api.getMyGroups();
      if (!mounted) return;
      setState(() => _myGroups = (res.data as List?) ?? []);
      _reportUnread();
    } catch (_) {}
  }

  void _reportUnread() =>
      widget.onUnreadCircles?.call(circlesUnreadTotal(_myGroups));

  Future<void> _loadGroups({bool showSkeleton = true}) async {
    if (showSkeleton) setState(() => _isLoading = true);
    try {
      final results = await Future.wait([_api.getMyGroups(), _api.getGroups()]);
      if (mounted) {
        setState(() {
          _myGroups = (results[0].data as List?) ?? [];
          final all = (results[1].data as List?) ?? [];
          final myIds = _myGroups.map((g) => g['id']).toSet();
          _allGroups = all.where((g) => !myIds.contains(g['id'])).toList();
          _isLoading = false;
        });
        _reportUnread();
        if (!widget.embedded) _fetchUnreadCount();
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchUnreadCount() async {
    try {
      final res = await _api.client.get('/notifications');
      final notifs = (res.data as List?) ?? [];
      if (mounted) setState(() => _unreadNotifications = notifs.where((n) => n['isRead'] != true).length);
    } catch (_) {}
  }

  List<dynamic> get _filteredMyGroups => _search.isEmpty
      ? _myGroups
      : _myGroups.where((g) => (g['name'] ?? '').toString().toLowerCase().contains(_search.toLowerCase())).toList();

  List<dynamic> get _filteredSuggested => _search.isEmpty
      ? _allGroups
      : _allGroups.where((g) => (g['name'] ?? '').toString().toLowerCase().contains(_search.toLowerCase())).toList();

  int _memberCount(dynamic g) => circleMemberCount(g);

  void _openGroup(dynamic g) {
    Navigator.push(context, fadeThroughRoute(GroupDetailsScreen(groupId: g['id'].toString())))
        .then((_) => _loadGroups());
  }

  /// A circle of the rider's own opens straight into its chat, as a group
  /// does in a messaging app; its page is one tap away in the chat's header.
  Future<void> _openChat(dynamic g) async {
    final id = g['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final left = await Navigator.push<bool>(
      context,
      GroupChatPage.route(id,
          name: g['name']?.toString(), circleBelow: false),
    );
    if (!mounted) return;
    if (left == true) {
      _loadGroups(showSkeleton: false);
      return;
    }
    // Opening the chat read it: the count goes at once, before the server
    // has answered. The marker is moved again here, and waited for, so the
    // reload cannot arrive ahead of it with the old count.
    if (g is Map && circleUnread(g) > 0) {
      setState(() => g['unreadCount'] = 0);
      _reportUnread();
    }
    try {
      await _api.markGroupChatRead(id);
    } catch (_) {}
    if (mounted) _reloadMine();
  }

  void _createGroup() {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    bool isPrivate = false;
    showModalBottomSheet(
      showDragHandle: false,
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          padding: EdgeInsets.fromLTRB(24, 16, 24, MediaQuery.of(ctx).viewInsets.bottom + 32),
          decoration: BoxDecoration(
            color: context.c.surfaceRaised,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: context.c.ink3, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 24),
              Row(
                children: [
                  Container(padding: EdgeInsets.all(10), decoration: BoxDecoration(color: context.c.brandWash, borderRadius: BorderRadius.circular(14)), child: Icon(Icons.group_add_rounded, color: context.c.brand, size: 22)),
                  const SizedBox(width: 14),
                  Text('New Group', style: AppTypography.dmSans(fontSize: 20, fontWeight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 20),
              _formField(nameCtrl, 'Group name', Icons.groups_rounded),
              const SizedBox(height: 12),
              _formField(descCtrl, 'Description (optional)', Icons.description_rounded, maxLines: 3),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                decoration: BoxDecoration(color: context.c.surfaceSunken, borderRadius: BorderRadius.circular(14)),
                child: Row(
                  children: [
                    Icon(Icons.lock_outline_rounded, size: 18, color: context.c.ink3),
                    const SizedBox(width: 12),
                    Expanded(child: Text('Private Group', style: AppTypography.dmSans(fontWeight: FontWeight.w700))),
                    Switch(value: isPrivate, onChanged: (v) => setSheetState(() => isPrivate = v), activeColor: context.c.brand),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    if (nameCtrl.text.trim().isEmpty) return;
                    try {
                      await _api.createGroup({'name': nameCtrl.text.trim(), 'description': descCtrl.text.trim(), 'isPrivate': isPrivate});
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) showSuccess(context, 'Group created!');
                      _loadGroups();
                    } catch (_) {
                      if (ctx.mounted) showError(ctx, 'Failed to create group');
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: context.c.brand,
                    foregroundColor: context.c.onBrand,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  child: Text('Create Group', style: AppTypography.dmSans(fontWeight: FontWeight.w800, fontSize: 15)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _formField(TextEditingController ctrl, String hint, IconData icon, {int maxLines = 1}) {
    return TextField(
      controller: ctrl,
      maxLines: maxLines,
      style: AppTypography.dmSans(fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: AppTypography.dmSans(color: context.c.ink3),
        prefixIcon: Icon(icon, color: context.c.ink3, size: 18),
        filled: true, fillColor: context.c.surfaceSunken,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Scaffold(
      backgroundColor: context.c.surface,
      body: SafeArea(
        child: StateSwitcher(
          child: _isLoading
            ? const ListSkeleton(count: 6)
            : RouteRefresh(
                onRefresh: () => _loadGroups(showSkeleton: false),
                color: context.c.brand,
                backgroundColor: context.c.surfaceRaised,
                child: CustomScrollView(
                  // Always scrollable, like the Chats list: a few rows do
                  // not fill the screen, and pull to refresh must still work.
                  physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics()),
                  slivers: [
                    if (!widget.embedded) _buildHeader(),
                    _buildSearchAndCreate(),
                    if (_filteredMyGroups.isNotEmpty) ...[
                      _sectionLabel('Your circles', '${_filteredMyGroups.length}'),
                      _buildMyGroupsList(),
                    ] else if (_search.isEmpty)
                      _buildEmptyMyGroups(),
                    if (_filteredSuggested.isNotEmpty) ...[
                      _sectionLabel('Suggested for You', ''),
                      _buildSuggestedGrid(),
                    ],
                    const SliverToBoxAdapter(child: SizedBox(height: 120)),
                  ],
                ),
              ),
        ),
      ),
    );
  }

  /// One word for one thing. This screen previously called the same object a
  /// "Club" in the title and button, a "Group" in the section header, and the
  /// tab bar said "Circles" — three names for one concept on one screen.
  /// The product calls them Circles, so they are Circles everywhere.
  Widget _buildHeader() {
    final c = context.c;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.xs, AppSpacing.xs, 0),
        child: Row(
          children: [
            Expanded(
              child: Text('Circles',
                  style: AppTypography.display.copyWith(color: c.ink)),
            ),
            IconButton(
              onPressed: () async {
                await Navigator.push(context,
                    fadeThroughRoute(const NotificationsScreen()));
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
      ),
    );
  }

  Widget _buildSearchAndCreate() {
    final c = context.c;
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(AppSpacing.md,
            widget.embedded ? AppSpacing.sm : AppSpacing.xs, AppSpacing.md, 0),
        child: TextField(
          onChanged: (v) => setState(() => _search = v),
          style: AppTypography.body.copyWith(color: c.ink),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search circles',
            hintStyle: AppTypography.body.copyWith(color: c.ink3),
            prefixIcon: Icon(Icons.search_rounded, color: c.ink3, size: 18),
            prefixIconConstraints:
                const BoxConstraints(minWidth: 38, minHeight: 38),
            filled: true,
            fillColor: c.surfaceSunken,
            border: OutlineInputBorder(
                borderRadius: AppRadius.chipR, borderSide: BorderSide.none),
            enabledBorder: OutlineInputBorder(
                borderRadius: AppRadius.chipR, borderSide: BorderSide.none),
            contentPadding:
                const EdgeInsets.symmetric(vertical: AppSpacing.xs + 2),
          ),
        ),
      ),
    );
  }

  /// The "Start a New Club" bar is gone. Creating a circle is the same kind of
  /// action as creating a ride or a post, and the FAB already offers all three
  /// — a full-width gradient button competing with it was the loudest thing on
  /// a screen whose job is to list what you are already in.
  Widget _sectionLabel(String title, String count) {
    final c = context.c;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xs - 1),
        child: Row(
          children: [
            Text(title, style: AppTypography.title.copyWith(color: c.ink)),
            if (count.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.xs - 2),
              Text(count, style: AppTypography.title.copyWith(color: c.ink3)),
            ],
          ],
        ),
      ),
    );
  }

  /// Every circle is a row like a conversation on the Chats tab: the last
  /// message and when, bold with a count while something is unread. The
  /// server sends them newest activity first, and that order is kept.
  Widget _buildMyGroupsList() {
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, i) {
          final g = _filteredMyGroups[i];
          return FadeSlideIn(
            index: i.clamp(0, 8),
            child: _buildCircleRow(g, context.c),
          );
        },
        childCount: _filteredMyGroups.length,
      ),
    );
  }

  Widget _buildCircleRow(dynamic g, FlettraColors c) {
    final row = CircleRow.fromMap(g is Map ? g : const {});
    final hasUnread = row.hasUnread;
    final sentAt = row.sentAt;
    final when = sentAt == null ? '' : chatListTime(sentAt);

    return Semantics(
      button: true,
      label: hasUnread
          ? '${row.name}, ${row.unread} unread. ${row.preview}. $when'
          : '${row.name}. ${row.preview}. $when',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _openChat(g),
        child: Container(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.ruleSoft)),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: c.brandWash,
                  borderRadius: AppRadius.cardR,
                ),
                alignment: Alignment.center,
                child: Text(
                  row.initial,
                  style: AppTypography.heading.copyWith(color: c.brand),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      row.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong.copyWith(
                        color: c.ink,
                        fontWeight:
                            hasUnread ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      row.preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.callout.copyWith(
                        color: row.muted
                            ? c.ink3
                            : hasUnread
                                ? c.ink
                                : c.ink2,
                        fontWeight:
                            hasUnread ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    when,
                    style: AppTypography.footnote.copyWith(
                      color: hasUnread ? c.brand : c.ink3,
                      fontWeight:
                          hasUnread ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  // Holds its height when there is nothing unread, so the
                  // time sits at the same level on every row.
                  SizedBox(
                    height: 20,
                    child: hasUnread ? UnreadBadge(count: row.unread) : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyMyGroups() {
    final c = context.c;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(
            vertical: AppSpacing.xxl, horizontal: AppSpacing.md),
        child: Column(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                  color: c.brandWash, borderRadius: AppRadius.cardR),
              child: Icon(Icons.groups_rounded, size: 26, color: c.brand),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text("You're not in a circle yet",
                style: AppTypography.heading.copyWith(color: c.ink)),
            const SizedBox(height: AppSpacing.xxs),
            Text('Join one below, or start your own from the + button.',
                textAlign: TextAlign.center,
                style: AppTypography.callout.copyWith(color: c.ink2)),
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestedGrid() {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.85,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, i) {
            final g = _filteredSuggested[i];
            final members = _memberCount(g);
            final colors = [
              [context.c.brand, context.c.brand],
              [const Color(0xFF1A5276), const Color(0xFF2E86C1)],
              [const Color(0xFF145A32), const Color(0xFF27AE60)],
              [const Color(0xFF4A235A), const Color(0xFF8E44AD)],
            ];
            final c = colors[i % colors.length];
            return FadeSlideIn(
              index: i.clamp(0, 8),
              child: Pressable(
              onTap: () => _openGroup(g),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: context.c.surfaceRaised,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFF0E8E6)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44, height: 44,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: c, begin: Alignment.topLeft, end: Alignment.bottomRight),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Center(
                        child: Text(
                          (g['name'] as String? ?? 'G').substring(0, 1).toUpperCase(),
                          style: AppTypography.dmSans(fontSize: 20, fontWeight: FontWeight.w700, color: context.c.onBrand),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(g['name'] ?? 'Group', style: AppTypography.dmSans(fontWeight: FontWeight.w800, fontSize: 14, color: context.c.ink), maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 4),
                    Text(g['description'] ?? '', style: AppTypography.dmSans(color: context.c.ink2, fontSize: 11), maxLines: 2, overflow: TextOverflow.ellipsis),
                    const Spacer(),
                    Row(
                      children: [
                        Icon(Icons.people_outline_rounded, size: 12, color: context.c.ink3),
                        const SizedBox(width: 3),
                        Text('$members', style: AppTypography.dmSans(color: context.c.ink2, fontSize: 11, fontWeight: FontWeight.w600)),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(color: context.c.brandWash, borderRadius: BorderRadius.circular(8)),
                          child: Text('Join', style: AppTypography.dmSans(fontWeight: FontWeight.w800, fontSize: 11, color: context.c.brand)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              ),
            );
          },
          childCount: _filteredSuggested.length,
        ),
      ),
    );
  }
}
