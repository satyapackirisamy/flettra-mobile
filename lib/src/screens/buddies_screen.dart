import 'package:flutter/material.dart';
import '../theme/app_typography.dart';
import 'package:dio/dio.dart';
import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/flettra_colors.dart';
import '../services/auth_service.dart';
import 'buddy_requests_screen.dart';
import 'chat_screen.dart';
import 'chats_screen.dart' show UnreadBadge;
import 'rider_profile_screen.dart';
import '../utils/api_errors.dart';
import '../utils/snackbar_helper.dart';
import '../utils/user_display.dart';
import '../widgets/avatar.dart';
import '../widgets/skeleton.dart';
import '../widgets/motion.dart';

/// Your buddies as a list: search, pending requests, and a message button
/// beside every name.
///
/// This is the Buddies tab of the You page, and also the page the new-chat
/// button opens. It used to be the Chats tab; that is now the list of
/// conversations (see ChatsScreen), and this is where people are found.
class BuddiesScreen extends StatefulWidget {
  const BuddiesScreen({super.key, this.embedded = false, this.pinnedInset = 0});

  /// True when shown as a tab of the You page, which scrolls it under its own
  /// header. Opened on its own it has an app bar and a back arrow.
  final bool embedded;

  /// How much of the top of this list the You page's pinned tab menu covers.
  /// The search bar pins just below it.
  final double pinnedInset;

  @override
  State<BuddiesScreen> createState() => _BuddiesScreenState();
}

class _BuddiesScreenState extends State<BuddiesScreen>
    with AutomaticKeepAliveClientMixin {
  // Not kept alive inside the You page. That page moves every tab list it is
  // still holding together, so a list kept off-screen would be dragged along
  // while another tab scrolls and come back at the wrong place.
  @override
  bool get wantKeepAlive => false;

  final ApiService _apiService = ApiService();
  final AuthService _authService = AuthService();
  final TextEditingController _searchController = TextEditingController();

  List<dynamic> _buddies       = [];
  List<dynamic> _requests      = [];
  List<dynamic> _searchResults = [];
  List<dynamic> _suggested     = []; // non-buddy users

  /// Riders already asked to be buddies, waiting on their answer.
  Set<String> _sentIds         = {};

  bool _isLoading   = true;
  bool _isSearching = false;
  String _query     = '';
  String? _userId;


  @override
  void initState() {
    super.initState();
    _loadData();
    _fetchUser();
  }

  Future<void> _fetchUser() async {
    try {
      final user = await _authService.getUser();
      if (mounted) setState(() => _userId = user['id']);
    } catch (_) {}
  }

  Future<void> _loadData({bool showSkeleton = true}) async {
    if (showSkeleton) setState(() => _isLoading = true);
    // Never fails: an older server without the list counts as none sent.
    final sentFuture = _apiService.getSentBuddyRequests();
    try {
      final results = await Future.wait([
        _apiService.getBuddies(),
        _apiService.getBuddyRequests(),
        _apiService.searchUsers('').catchError((_) =>
            Response(requestOptions: RequestOptions(path: ''), data: [])),
      ]);
      final sentIds = await sentFuture;
      if (mounted) {
        final buddiesRaw  = results[0].data;
        final requestsRaw = results[1].data;
        final allUsersRaw = results[2].data;

        // Defensive parsing: backend may return a List directly, or wrap in a Map
        List<dynamic> parsedBuddies  = _parseList(buddiesRaw);
        List<dynamic> parsedRequests = _parseList(requestsRaw);
        List<dynamic> parsedAll      = _parseList(allUsersRaw);

        // Suggested = all users excluding existing buddies and self
        final buddyIdSet = parsedBuddies.map((b) => b['id']?.toString() ?? '').toSet();
        final suggested  = parsedAll
            .where((u) => u['id']?.toString() != _userId && !buddyIdSet.contains(u['id']?.toString()))
            .toList();

        setState(() {
          _buddies   = parsedBuddies;
          _requests  = parsedRequests;
          _suggested = suggested;
          _sentIds   = sentIds.toSet();
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Safely extract a List from whatever the backend returns.
  List<dynamic> _parseList(dynamic raw) {
    if (raw is List) return raw;
    if (raw is Map) {
      // Try common wrapper keys
      for (final key in ['data', 'buddies', 'users', 'requests', 'items', 'results']) {
        if (raw[key] is List) return raw[key] as List<dynamic>;
      }
    }
    return [];
  }

  /// Searches as you type. Buddies are matched by name on the phone, since
  /// they are already loaded; other riders come from the server, which looks
  /// them up by place.
  Future<void> _handleSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty) {
      setState(() { _isSearching = false; _query = ''; _searchResults = []; });
      return;
    }
    setState(() { _isSearching = true; _query = q; });
    try {
      final res = await _apiService.searchUsers(q);
      // Ignore an answer to something the field no longer says.
      if (mounted && _query == q) {
        setState(() => _searchResults = (res.data is List) ? res.data : []);
      }
    } catch (_) {}
  }

  Future<void> _sendRequest(String id) async {
    if (id.isEmpty || _sentIds.contains(id)) return;
    try {
      final res = await _apiService.sendBuddyRequest(id);
      if (!mounted) return;
      final data = res.data;
      if (data is Map && data['status'] == 'accepted') {
        // They had already asked first, so the two are buddies now.
        Haptic.success();
        showSuccess(context, 'You are now buddies');
        _loadData(showSkeleton: false);
        return;
      }
      setState(() => _sentIds = {..._sentIds, id});
      Haptic.success();
      showSuccess(context, 'Buddy request sent');
    } catch (e) {
      if (mounted) {
        showError(context, serverMessage(e,
            fallback: "Couldn't send the request. Try again."));
      }
    }
  }

  Future<void> _removeBuddy(String buddyId, String name) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text('Remove Buddy?', style: AppTypography.dmSans(fontWeight: FontWeight.w800)),
        content: Text('Remove $name from your circle?', style: AppTypography.dmSans()),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('CANCEL', style: AppTypography.dmSans(fontWeight: FontWeight.bold, color: context.c.ink3))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('REMOVE', style: AppTypography.dmSans(color: Colors.red, fontWeight: FontWeight.bold))),
        ],
      ),
    );
    if (confirm == true) {
      try {
        await _apiService.client.delete('/users/buddies/$buddyId');
        _loadData(showSkeleton: false);
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (widget.embedded) {
      return ColoredBox(color: context.c.surface, child: _buildList());
    }
    return Scaffold(
      backgroundColor: context.c.surface,
      appBar: AppBar(
        backgroundColor: context.c.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: context.c.ink, size: 18),
          tooltip: 'Back',
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('Buddies', style: AppTypography.dmSans(color: context.c.ink, fontWeight: FontWeight.w700, fontSize: 18)),
        centerTitle: true,
      ),
      body: RouteRefresh(
        onRefresh: () => _loadData(showSkeleton: false),
        color: context.c.brand,
        backgroundColor: context.c.surfaceRaised,
        child: _buildList(),
      ),
    );
  }

  /// Everything in one scrolling list, with the search bar pinned at its top.
  ///
  /// One list rather than a fixed field above a scrolling area: inside the You
  /// page this list drives that page's scroll, so dragging it first folds the
  /// profile header away and then scrolls the buddies. The search bar rides
  /// along and then stays put under the tab menu, so a rider far down the
  /// list can still search without scrolling back up.
  Widget _buildList() {
    final rows = <Widget>[
      if (_isLoading)
        const ListSkeleton(count: 6)
      else if (_isSearching)
        ..._buildSearchResults()
      else ...[
        if (_requests.isNotEmpty) _buildRequestsRow(),
        if (_buddies.isNotEmpty) ...[
          _sectionTitle('Your buddies', _buddies.length),
          for (var i = 0; i < _buddies.length; i++)
            FadeSlideIn(
              index: i.clamp(0, 8),
              child: _buildBuddyRow(_buddies[i], isConnected: true),
            ),
        ],
        ..._buildSuggested(),
      ],
    ];

    return CustomScrollView(
      key: const PageStorageKey('buddies'),
      physics: widget.embedded
          ? null
          : const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        // The You page pins its tab menu over the top of this list. The
        // pinned search bar is that much taller and keeps the covered part
        // empty, which does the job a SliverOverlapInjector did here and
        // leaves the field showing just below the menu.
        SliverPersistentHeader(
          pinned: true,
          delegate: _PinnedSearchBar(
            inset: widget.embedded ? widget.pinnedInset : 0,
            color: context.c.surface,
            rule: context.c.rule,
            child: _buildSearchField(),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.only(bottom: 120),
          sliver: SliverList(delegate: SliverChildListDelegate(rows)),
        ),
      ],
    );
  }

  Widget _buildSearchField() {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xs),
      child: TextField(
        controller: _searchController,
        onChanged: _handleSearch,
        textInputAction: TextInputAction.search,
        style: AppTypography.body.copyWith(color: c.ink),
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Search buddies or find riders',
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
    );
  }

  Widget _sectionTitle(String title, int? count) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xxs),
      child: Row(
        children: [
          Text(title, style: AppTypography.title.copyWith(color: c.ink)),
          if (count != null) ...[
            const SizedBox(width: AppSpacing.xs - 2),
            Text('$count', style: AppTypography.title.copyWith(color: c.ink3)),
          ],
        ],
      ),
    );
  }

  // ─── Pending requests ────────────────────────────────────────────────────────

  Future<void> _openAllRequests() async {
    await Navigator.push(
        context, fadeThroughRoute(BuddyRequestsScreen(requests: _requests)));
    // Whatever was accepted or declined there changes this list too.
    if (mounted) _loadData(showSkeleton: false);
  }

  /// One row that leads to the requests, however many there are.
  ///
  /// They used to be listed here in full, which pushed the buddies themselves
  /// down the page. The row says who is waiting and how many; answering them
  /// happens on its own page.
  Widget _buildRequestsRow() {
    final c = context.c;
    final count = _requests.length;
    final first = userName(_requests.first['sender'], fallback: 'Someone');
    final summary = count == 1
        ? '$first wants to connect'
        : '$first and ${count - 1} more want to connect';

    return InkWell(
      onTap: _openAllRequests,
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: AppSpacing.xs),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.ruleSoft)),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration:
                  BoxDecoration(color: c.surfaceSunken, shape: BoxShape.circle),
              child: Icon(Icons.person_add_alt_1_rounded,
                  size: 20, color: c.ink2),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Buddy requests',
                      style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                  Text(summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.footnote.copyWith(color: c.ink3)),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            UnreadBadge(count: count),
            // Sized like the message button on the rows below, so the badges
            // and icons down the right edge line up.
            SizedBox(
              width: AppTouch.iosMin,
              height: AppTouch.iosMin,
              child: Icon(Icons.chevron_right_rounded, size: 20, color: c.ink3),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Suggested riders ────────────────────────────────────────────────────────

  List<Widget> _buildSuggested() {
    if (_suggested.isEmpty && _buddies.isEmpty && _requests.isEmpty) {
      return [
        _buildNote(
          Icons.people_outline_rounded,
          'Build your travel circle',
          'Search for riders above and connect with them.',
        ),
      ];
    }
    if (_suggested.isEmpty) return const [];

    return [
      _sectionTitle('Suggested', null),
      for (var i = 0; i < _suggested.length; i++)
        FadeSlideIn(
          index: i.clamp(0, 8),
          child: _buildBuddyRow(_suggested[i]),
        ),
    ];
  }

  Widget _buildNote(IconData icon, String title, String body) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl, AppSpacing.xxl, AppSpacing.xl, AppSpacing.xl),
      child: Column(
        children: [
          Icon(icon, size: 48, color: c.ink3),
          const SizedBox(height: AppSpacing.sm),
          Text(title,
              textAlign: TextAlign.center,
              style: AppTypography.title.copyWith(color: c.ink)),
          const SizedBox(height: AppSpacing.xxs),
          Text(body,
              textAlign: TextAlign.center,
              style: AppTypography.body.copyWith(color: c.ink2)),
        ],
      ),
    );
  }

  /// One person: avatar, name, where they are, and the one thing you can do —
  /// message a buddy, or ask to connect with anyone else.
  Widget _buildBuddyRow(dynamic buddy, {bool isConnected = false}) {
    final c         = context.c;
    final name      = _getName(buddy);
    final location  = (buddy['location'] ?? '').toString().trim();
    final userId    = buddy['id']?.toString() ?? '';

    return InkWell(
      onTap: userId.isNotEmpty
          ? () => Navigator.push(
              context,
              fadeThroughRoute(RiderProfileScreen(userId: userId, knownName: name)))
          : null,
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: AppSpacing.xs),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.ruleSoft)),
        ),
        child: Row(
          children: [
            Avatar(imageUrl: buddy['profilePicture']?.toString(), name: name, size: 42),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                  if (location.isNotEmpty)
                    Text(location,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.footnote.copyWith(color: c.ink3)),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            if (isConnected)
              IconButton(
                onPressed: () => Navigator.push(context,
                    fadeThroughRoute(ChatScreen(buddy: buddy))),
                tooltip: 'Message $name',
                iconSize: 20,
                color: c.brand,
                constraints: const BoxConstraints(
                    minWidth: AppTouch.iosMin, minHeight: AppTouch.iosMin),
                icon: const Icon(Icons.chat_bubble_outline_rounded),
              )
            else if (_sentIds.contains(userId))
              TextButton(
                onPressed: null,
                style: TextButton.styleFrom(
                  disabledForegroundColor: c.ink2,
                  disabledBackgroundColor: c.surfaceSunken,
                  textStyle: AppTypography.bodyStrong,
                  minimumSize: const Size(0, AppTouch.min),
                  padding:
                      const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                ),
                child: const Text('Request sent'),
              )
            else
              TextButton(
                onPressed: () => _sendRequest(userId),
                style: TextButton.styleFrom(
                  foregroundColor: c.brand,
                  textStyle: AppTypography.bodyStrong,
                  minimumSize: const Size(0, AppTouch.min),
                  padding:
                      const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                ),
                child: const Text('Connect'),
              ),
          ],
        ),
      ),
    );
  }

  // ─── Search results ──────────────────────────────────────────────────────────

  /// Buddies whose name matches come first, then riders the server found.
  List<Widget> _buildSearchResults() {
    final q = _query.toLowerCase();
    final buddyIds = _buddies.map((b) => b['id']?.toString()).toSet();
    final myBuddies = _buddies
        .where((b) => _getName(b).toLowerCase().contains(q))
        .toList();
    final riders = _searchResults
        .where((u) =>
            u['id']?.toString() != _userId &&
            !buddyIds.contains(u['id']?.toString()))
        .toList();

    if (myBuddies.isEmpty && riders.isEmpty) {
      return [
        _buildNote(
          Icons.search_off_rounded,
          'No one found',
          'Try a name from your buddies, or a city to find riders there.',
        ),
      ];
    }

    return [
      if (myBuddies.isNotEmpty) ...[
        _sectionTitle('Your buddies', myBuddies.length),
        for (final b in myBuddies) _buildBuddyRow(b, isConnected: true),
      ],
      if (riders.isNotEmpty) ...[
        _sectionTitle('Riders', riders.length),
        for (final u in riders) _buildBuddyRow(u),
      ],
    ];
  }

  // ─── Helpers ─────────────────────────────────────────────────────────────────

  String _getName(dynamic user) {
    if (user == null) return 'Unknown';
    String? name = user['name'];
    if (name != null && name.isNotEmpty) return name;
    String first = user['firstName'] ?? '';
    String last  = user['lastName'] ?? '';
    String full  = '$first $last'.trim();
    return full.isNotEmpty ? full : 'User';
  }
}

/// The buddies search bar as a pinned header. [inset] is the height at its top
/// that sits under the You page's tab menu; the field is drawn below that.
class _PinnedSearchBar extends SliverPersistentHeaderDelegate {
  const _PinnedSearchBar({
    required this.inset,
    required this.color,
    required this.rule,
    required this.child,
  });

  static const double _barHeight = 60;

  final double inset;
  final Color color;
  final Color rule;
  final Widget child;

  @override
  double get minExtent => inset + _barHeight;

  @override
  double get maxExtent => inset + _barHeight;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      padding: EdgeInsets.only(top: inset),
      decoration: BoxDecoration(
        color: color,
        // A hairline once rows are passing underneath it.
        border: Border(bottom: BorderSide(color: overlapsContent ? rule : color)),
      ),
      alignment: Alignment.center,
      child: child,
    );
  }

  @override
  bool shouldRebuild(_PinnedSearchBar old) =>
      old.inset != inset || old.color != color || old.rule != rule || old.child != child;
}
