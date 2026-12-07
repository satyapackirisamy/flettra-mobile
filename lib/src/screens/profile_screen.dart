import '../utils/post_format.dart';
import '../utils/share_sheet.dart';
import '../widgets/post_card.dart';
import '../widgets/post_options.dart';
import 'post_detail_screen.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';
import '../theme/app_spacing.dart';
import 'package:image_picker/image_picker.dart';
import '../services/cloudinary_service.dart';
import '../services/auth_service.dart';
import '../services/api_service.dart';
import '../widgets/network_image_widget.dart';
import '../widgets/ride_cover.dart';
import 'onboarding_screen.dart';
import 'leaderboard_screen.dart';
import '../utils/rider_stats.dart';
import '../widgets/stats_panel.dart';
import 'all_rides_screen.dart';
import 'buddies_screen.dart';
import '../widgets/avatar.dart';
import '../widgets/motion.dart';
import '../widgets/places_autocomplete_field.dart';

class _StickyTabBarDelegate extends SliverPersistentHeaderDelegate {
  const _StickyTabBarDelegate(this.tabBar);
  final TabBar tabBar;

  @override
  double get minExtent => tabBar.preferredSize.height;
  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      color: context.c.surfaceRaised,
      child: tabBar,
    );
  }

  @override
  bool shouldRebuild(_StickyTabBarDelegate oldDelegate) => false;
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> with SingleTickerProviderStateMixin {
  final AuthService _authService = AuthService();
  final ApiService _apiService = ApiService();
  Map<String, dynamic>? _user;
  Map<String, dynamic>? _stats;
  bool _statsFailed = false;
  List<dynamic> _myPosts   = [];
  List<dynamic> _myRides   = [];
  bool _isLoading   = true;
  bool _loadFailed  = false;
  bool _isUploading = false;
  int  _avatarVersion = 0;
  late TabController _tabController;


  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    // Nuke image cache every time the profile screen opens so the avatar always
    // fetches fresh from the server — never from a stale in-memory entry.
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    _fetch();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    setState(() { _isLoading = true; _loadFailed = false; });
    try {
      final u = await _authService.getUser();
      if (mounted) setState(() { _user = u; _isLoading = false; });
    } catch (_) {
      // This used to be unguarded, so a failed request left the spinner — and
      // with it the only Sign Out button in the app — out of reach for good.
      if (mounted) setState(() { _isLoading = false; _loadFailed = _user == null; });
      return;
    }

    // Load stats, posts, and rides in parallel
    await Future.wait([
      _loadStats(),

      // Your own posts. This used to take the newest six posts from everyone
      // and print your name on them.
      _loadMyPosts(),

      _apiService.getMyRides().then((res) {
        if (mounted) {
          setState(() => _myRides = _parseList(res.data));
        }
      }).catchError((_) {}),
    ]);
  }

  /// The numbers behind the header row and the Stats tab.
  Future<void> _loadStats() async {
    if (mounted && _statsFailed) setState(() => _statsFailed = false);
    try {
      final res = await _apiService.getMyAnalytics();
      if (!mounted) return;
      final data = res.data;
      setState(() {
        _stats = data is Map ? Map<String, dynamic>.from(data) : null;
        _statsFailed = data is! Map;
      });
    } catch (_) {
      // Numbers already on screen stay; only a first load shows the failure.
      if (mounted) setState(() => _statsFailed = _stats == null);
    }
  }

  void _openLeaderboard() {
    final stats = RiderStats.from(_stats);
    Navigator.push(
      context,
      fadeThroughRoute(LeaderboardScreen(
        myId: _user?['id']?.toString(),
        myRank: stats.rank,
        myPoints: stats.points,
      )),
    );
  }

  Future<void> _loadMyPosts() async {
    final myId = _user?['id']?.toString();
    if (myId == null || myId.isEmpty) return;
    try {
      final res = await _apiService.getUserPosts(myId, limit: 30);
      final data = res.data;
      final list = (data is Map ? data['posts'] : data) as List? ?? const [];
      if (!mounted) return;
      setState(() => _myPosts = [
            for (final item in list)
              if (item is Map) Map<String, dynamic>.from(item),
          ]);
    } catch (_) {}
  }

  void _replacePost(Map<String, dynamic> post) {
    final at = _myPosts.indexWhere((p) => p['id'] == post['id']);
    if (at == -1 || !mounted) return;
    setState(() => _myPosts[at] = post);
  }

  void _removePost(Object? id) {
    if (!mounted) return;
    setState(() => _myPosts.removeWhere((p) => p['id'] == id));
  }

  Future<void> _togglePostLike(Map<String, dynamic> post) async {
    final myId = _user?['id']?.toString();
    if (myId == null) return;
    final flipped = postWithLikeToggled(post, myId);
    _replacePost(flipped);
    try {
      final res = await _apiService.likePost('${post['id']}');
      final updated = res.data;
      if (updated is Map && updated['likes'] is List) {
        _replacePost({...flipped, 'likes': updated['likes']});
      }
    } catch (_) {
      _replacePost(post);
    }
  }

  void _openPost(Map<String, dynamic> post, {bool comment = false}) {
    Navigator.push(
      context,
      fadeThroughRoute(PostDetailScreen(
        post: post,
        focusComposer: comment,
        onChanged: _replacePost,
        onDeleted: () => _removePost(post['id']),
      )),
    );
  }

  List<dynamic> _parseList(dynamic raw) {
    if (raw is List) return raw;
    if (raw is Map) {
      for (final key in ['data', 'buddies', 'users', 'items', 'results', 'rides']) {
        if (raw[key] is List) return raw[key] as List<dynamic>;
      }
    }
    return [];
  }

  // ─── Avatar upload ────────────────────────────────────────────────────────────

  Future<void> _pickAndUploadAvatar() async {
    setState(() => _isUploading = true);
    try {
      // Upload to Cloudinary so the URL is publicly accessible on any device
      final cloudUrl = await CloudinaryService.pickAndUpload(context, imageQuality: 85, maxWidth: 400);
      if (cloudUrl == null) { setState(() => _isUploading = false); return; }

      await _apiService.client.patch('/users/profile', data: {'profilePicture': cloudUrl});

      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();

      final updatedUser = await _authService.getUser();

      if (mounted) {
        setState(() {
          _user = updatedUser;
          _avatarVersion++;
          _isUploading = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Profile picture updated!', style: AppTypography.dmSans(fontWeight: FontWeight.w600)),
          backgroundColor: context.c.brand, behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isUploading = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Upload failed: $e', style: AppTypography.dmSans(fontWeight: FontWeight.w600)),
          backgroundColor: Colors.red, behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
    }
  }

  /// Shown when the profile could not be fetched at all. Sign-out stays
  /// reachable here: it must never depend on a request succeeding.
  Widget _buildLoadFailed() {
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xxxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(color: context.c.surfaceSunken, shape: BoxShape.circle),
                child: Icon(Icons.cloud_off_rounded, size: 48, color: context.c.ink3),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text("Couldn't load your profile", style: AppTypography.dmSans(fontSize: 18, fontWeight: FontWeight.w800, color: context.c.ink), textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.xs),
              Text('Check your connection and try again.', style: AppTypography.dmSans(fontSize: 13, color: context.c.ink3), textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.xl),
              ElevatedButton(onPressed: _fetch, child: const Text('Try again')),
              const SizedBox(height: AppSpacing.xs),
              TextButton(onPressed: _signOut, child: const Text('Sign out')),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _signOut() async {
    await _authService.logout();
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      fadeThroughRoute(const OnboardingScreen()),
      (route) => false,
    );
  }

  // ─── Build ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return Center(child: CircularProgressIndicator(color: context.c.brand));
    if (_loadFailed) return _buildLoadFailed();

    // Safely extract name fields — the server may return empty strings instead of null
    final rawFirst  = (_user?['firstName'] ?? '').toString().trim();
    final rawLast   = (_user?['lastName']  ?? '').toString().trim();
    final firstName = rawFirst.isNotEmpty ? rawFirst : '';    // keep truly empty for avatar logic
    final fullName  = (rawFirst.isNotEmpty || rawLast.isNotEmpty)
        ? '$rawFirst $rawLast'.trim()
        : 'Flettra Traveler';
    final handle    = (rawFirst.isNotEmpty || rawLast.isNotEmpty)
        ? '@${rawFirst.toLowerCase()}${rawLast.toLowerCase()}'
        : '';
    final bio        = (_user?['bio'] ?? '').toString().trim().isNotEmpty
        ? _user!['bio'].toString().trim()
        : 'Nomad by choice, traveler by heart. Exploring the world one ride at a time.';
    final totalRides = _stats?['totalRides'] ?? 0;
    final distanceKm = _stats?['totalDistanceKm'] ?? 0;
    final compass    = _stats?['compassPoints'] ?? 0;
    final plan       = (_user?['subscriptionPlan'] ?? 'free').toString().toLowerCase();
    // Try multiple field names in case the backend serialises differently
    final picField   = _user?['profilePicture'] ?? _user?['profile_picture'] ?? _user?['avatar'];
    // Build avatar URL — only add cache bust to external URLs
    final picPath    = picField?.toString().trim() ?? '';
    final cacheBust  = '${_avatarVersion}_${DateTime.now().millisecondsSinceEpoch ~/ 60000}';
    // If there's an actual uploaded pic, build the full URL; else fall back to ''
    // so _buildAvatarImage immediately renders the initials fallback (avoids localhost calls)
    String avatarUrl = '';
    if (picPath.isNotEmpty) {
      final raw = Avatar.resolveUrl(picPath) ?? '';
      if (raw.isNotEmpty) {
        avatarUrl = raw.contains('?') ? '$raw&v=$cacheBust' : '$raw?v=$cacheBust';
      }
    }

    // The page scrolls below the status bar, not under it: once the header has
    // folded away the tab bar pins there, and pinned at the very top of the
    // screen its labels sat behind the clock and the camera cutout. The strip
    // above carries the cover's colour, so the cover still reads as reaching
    // the top of the screen.
    final topInset = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: context.c.surface,
      body: Column(
        children: [
          Container(height: topInset, color: context.c.brandWash),
          Expanded(
            child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: NestedScrollView(
            physics: const BouncingScrollPhysics(),
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverToBoxAdapter(
            child: Column(
              children: [
                // ── Cover + AppBar ───────────────────────────────────────
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Cover illustration
                    Container(
                      // With the strip above, the cover is as tall as before.
                      height: math.max(96.0, 180 - topInset),
                      width: double.infinity,
                      decoration: BoxDecoration(color: context.c.brandWash),
                      child: Stack(
                        children: [
                          // Geometric shapes for visual interest
                          Positioned(top: 20, right: 40, child: _geoShape(80, context.c.brand.withValues(alpha: 0.10), 20)),
                          Positioned(top: 60, right: 80, child: _geoShape(50, context.c.brand.withValues(alpha: 0.07), 14)),
                          Positioned(top: 10, right: 20, child: _geoShape(30, context.c.brand.withValues(alpha: 0.05), 8)),
                          // Settings icon top-left
                          SafeArea(
                            child: Padding(
                              // 6 + the button's own 6 keeps it 12 from the edge.
                              padding: const EdgeInsets.all(6),
                              child: Row(
                                children: [
                                  const Spacer(),
                                  // The one way into Settings. A gear on the
                                  // left used to open the same sheet.
                                  Semantics(
                                    button: true,
                                    label: 'Settings',
                                    excludeSemantics: true,
                                    child: Pressable(
                                      onTap: () => _showSettings(context, plan),
                                      child: Container(
                                        width: AppTouch.min,
                                        height: AppTouch.min,
                                        alignment: Alignment.center,
                                        color: Colors.transparent,
                                        child: Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(color: Colors.black.withOpacity(0.25), borderRadius: BorderRadius.circular(10)),
                                          child: const Icon(Icons.more_horiz_rounded, color: Colors.white, size: 20),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Avatar overlapping cover
                    Positioned(
                      bottom: -40,
                      left: 20,
                      child: GestureDetector(
                        onTap: _pickAndUploadAvatar,
                        child: Container(
                          decoration: BoxDecoration(
                            color: context.c.surfaceRaised,
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 16, offset: const Offset(0, 4))],
                          ),
                          padding: const EdgeInsets.all(3),
                          child: _isUploading
                              ? SizedBox(width: 84, height: 84, child: Center(child: CircularProgressIndicator(color: context.c.brand)))
                              : ClipRRect(
                                  borderRadius: BorderRadius.circular(17),
                                  child: _buildAvatarImage(avatarUrl, firstName, 84),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 52), // space for overlapping avatar

                // ── Name + handle + actions ──────────────────────────────
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(fullName, style: AppTypography.dmSans(fontSize: 22, fontWeight: FontWeight.w700, color: context.c.ink, letterSpacing: -0.3)),
                                Text(handle, style: AppTypography.dmSans(fontSize: 13, color: context.c.brand, fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Action buttons
                      Row(
                        children: [
                          GestureDetector(
                            onTap: _showEditProfile,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 11),
                              decoration: BoxDecoration(color: context.c.brand, borderRadius: BorderRadius.circular(24)),
                              child: Text('Edit Profile', style: AppTypography.dmSans(fontSize: 13, fontWeight: FontWeight.w800, color: context.c.onBrand)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          // This button was drawn with nothing behind it: a tap
                          // did nothing.
                          Builder(
                            builder: (button) => Semantics(
                              button: true,
                              label: 'Share your profile',
                              excludeSemantics: true,
                              child: Pressable(
                                onTap: () => shareProfile(
                                  context,
                                  name: fullName,
                                  userId: (_user?['id'] ?? '').toString(),
                                  origin: shareOriginOf(button),
                                ),
                                child: Container(
                                  constraints: const BoxConstraints(minWidth: AppTouch.min, minHeight: AppTouch.min),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: context.c.surfaceRaised, borderRadius: BorderRadius.circular(14), border: Border.all(color: context.c.ink3)),
                                  child: Icon(Icons.share_outlined, size: 18, color: context.c.ink),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      // Bio
                      if (bio.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(bio, style: AppTypography.dmSans(fontSize: 13, color: context.c.ink2, height: 1.55, fontStyle: FontStyle.italic)),
                      ],
                      const SizedBox(height: 20),

                      // ── Stats row ────────────────────────────────────────
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        decoration: BoxDecoration(
                          color: context.c.surfaceRaised,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          children: [
                            _statCol('$totalRides', 'RIDES'),
                            _statDivider(),
                            _statCol('${distanceKm}km', 'KILOMETERS'),
                            _statDivider(),
                            _statCol('$compass', 'POINTS'),
                          ],
                        ),
                      ),
                                      const SizedBox(height: 20),
                    ],
                  ),
                ),

                // ── Member level ─────────────────────────────────────────
                _buildMemberCard(plan, context),
                const SizedBox(height: 8),

              ],
            ),
          ),
          // Absorbed so each tab's list can keep its first row clear of the
          // pinned tab bar (see SliverOverlapInjector in the tabs).
          SliverOverlapAbsorber(
            handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
            sliver: SliverPersistentHeader(
            pinned: true,
            delegate: _StickyTabBarDelegate(
              TabBar(
                controller: _tabController,
                labelStyle: AppTypography.dmSans(fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: 0.8),
                unselectedLabelStyle: AppTypography.dmSans(fontWeight: FontWeight.w600, fontSize: 12, letterSpacing: 0.8),
                labelColor: context.c.brand,
                unselectedLabelColor: context.c.ink3,
                indicatorColor: context.c.brand,
                indicatorWeight: 3,
                dividerColor: Colors.grey[100],
                // Four labels share a narrow phone's width; the default side
                // padding would squeeze the longest one.
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                tabs: const [
                  Tab(text: 'TIMELINE'),
                  Tab(text: 'BUDDIES'),
                  Tab(text: 'JOURNAL'),
                  Tab(text: 'STATS'),
                ],
              ),
            ),
            ),
          ),
        ],
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildTimelineTab(),
            // Search, requests and a message button beside every name.
            // Its search bar pins under the tab menu, so it needs the
            // menu's height: 46 for a row of text tabs plus the indicator.
            const BuddiesScreen(embedded: true, pinnedInset: 46 + 3),
            _buildJournalTab(),
            _buildStatsTab(),
          ],
        ),
          ))),
        ],
      ),
    );
  }

  /// A tab's list, scrolling as one with the page.
  ///
  /// It uses the page's own scroll rather than a controller of its own.
  /// With its own controller a drag on the list never reached the header: the
  /// list scrolled inside the strip under it, and once the header had folded
  /// away there was no pulling it back down.
  Widget _tabList({
    required String storageKey,
    required int itemCount,
    required NullableIndexedWidgetBuilder itemBuilder,
    EdgeInsets padding = const EdgeInsets.fromLTRB(16, 16, 16, 120),
  }) {
    // A Builder, because the overlap handle is found from below the page's
    // scroll view and this State's own context is above it.
    return Builder(
      builder: (context) => CustomScrollView(
        key: PageStorageKey(storageKey),
        slivers: [
          SliverOverlapInjector(
            handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
          ),
          SliverPadding(
            padding: padding,
            sliver: SliverList.builder(
              itemCount: itemCount,
              itemBuilder: itemBuilder,
            ),
          ),
        ],
      ),
    );
  }

  // ─── Stats Tab ────────────────────────────────────────────────────────────────

  /// Points, rank, ride numbers, badges and top routes. These used to sit
  /// behind three separate Settings entries that all opened the same screen.
  Widget _buildStatsTab() {
    return _tabList(
      storageKey: 'stats',
      itemCount: 1,
      itemBuilder: (context, _) => StatsPanel(
        stats: _stats == null ? null : RiderStats.from(_stats),
        failed: _statsFailed,
        onRetry: _loadStats,
        onOpenLeaderboard: _openLeaderboard,
      ),
    );
  }

  // ─── Timeline Tab ─────────────────────────────────────────────────────────────

  Widget _buildTimelineTab() {
    if (_myPosts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.photo_library_outlined, size: 52, color: context.c.ink3),
              const SizedBox(height: 14),
              Text('No posts yet', style: AppTypography.dmSans(fontWeight: FontWeight.w700, color: context.c.ink3)),
              const SizedBox(height: 6),
              Text('Share your travel moments', style: AppTypography.dmSans(fontSize: 12, color: context.c.ink3)),
            ],
          ),
        ),
      );
    }

    return _tabList(
      storageKey: 'timeline',
      // Post rows carry their own side margins and run edge to edge.
      padding: const EdgeInsets.only(bottom: 120),
      itemCount: _myPosts.length,
      itemBuilder: (context, i) => _buildTimelinePost(_myPosts[i]),
    );
  }

  /// The same row the feed draws, so a post looks the same here as there.
  /// The old card printed "Somewhere beautiful" as the place on every post and
  /// read a photo field the server never sends, so photos were missing.
  Widget _buildTimelinePost(dynamic raw) {
    final post = Map<String, dynamic>.from(raw as Map);
    final myId = _user?['id']?.toString();
    return Column(
      children: [
        PostCard(
          post: post,
          myId: myId,
          onOpen: () => _openPost(post),
          onLike: () => _togglePostLike(post),
          onComment: () => _openPost(post, comment: true),
          onShare: (origin) => sharePost(context, post, origin),
          onMore: () => showPostOptions(
            context,
            post: post,
            myId: myId,
            onEdited: _loadMyPosts,
            onDeleted: () => _removePost(post['id']),
          ),
        ),
        Divider(height: 1, color: context.c.rule),
      ],
    );
  }

  Widget _buildJournalTab() {
    if (_myRides.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(padding: EdgeInsets.all(20), decoration: BoxDecoration(color: context.c.brand.withOpacity(0.10), shape: BoxShape.circle), child: Icon(Icons.luggage_rounded, size: 48, color: context.c.brand)),
              const SizedBox(height: 16),
              Text('No trips yet', style: AppTypography.dmSans(fontSize: 18, fontWeight: FontWeight.w800, color: context.c.ink)),
              const SizedBox(height: 8),
              Text('Your travel history will appear here', style: AppTypography.dmSans(fontSize: 13, color: context.c.ink3), textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }

    return _tabList(
      storageKey: 'journal',
      itemCount: _myRides.length,
      itemBuilder: (context, i) => _buildJournalRideCard(_myRides[i]),
    );
  }

  Widget _buildJournalRideCard(dynamic ride) {
    final isRejected = (ride['adminStatus']?.toString() ?? 'active') == 'rejected';
    final rejectionReason = ride['adminRejectionReason']?.toString() ?? '';
    final name   = ride['name'] ?? ride['title'] ?? 'Trip';
    final origin = ride['origin'] ?? '';
    final dest   = ride['destination'] ?? '';
    final status = isRejected ? 'rejected' : (ride['status'] ?? 'pending').toString().toLowerCase();
    final date   = ride['departureDate'] ?? ride['createdAt'] ?? '';
    String dateStr = '';
    try {
      final dt = DateTime.parse(date.toString()).toLocal();
      const m  = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
      dateStr  = '${dt.day} ${m[dt.month - 1]}, ${dt.year}';
    } catch (_) {}

    Color statusColor;
    switch (status) {
      case 'completed': statusColor = context.c.ok; break;
      case 'ongoing':
      case 'in_progress': statusColor = context.c.brand; break;
      case 'rejected': statusColor = const Color(0xFFE53935); break;
      default: statusColor = context.c.ink3;
    }

    return Opacity(
      opacity: isRejected ? 0.6 : 1.0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isRejected)
            Container(
              decoration: BoxDecoration(
                color: context.c.badWash,
                borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(children: [
                const Icon(Icons.block_rounded, size: 12, color: Color(0xFFE53935)),
                const SizedBox(width: 6),
                const Text('Removed by admin', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFE53935))),
                if (rejectionReason.isNotEmpty) ...[
                  const Text('  ·  ', style: TextStyle(color: Color(0xFFE57373))),
                  Expanded(child: Text(rejectionReason, style: const TextStyle(fontSize: 11, color: Color(0xFFE57373)), maxLines: 1, overflow: TextOverflow.ellipsis)),
                ],
              ]),
            ),
      Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: isRejected ? context.c.surfaceSunken : Colors.white,
        borderRadius: isRejected
            ? const BorderRadius.vertical(bottom: Radius.circular(20))
            : BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          // Thumbnail
          ClipRRect(
            borderRadius: const BorderRadius.horizontal(left: Radius.circular(20)),
            child: RideCover(ride: ride, width: 90, height: 90),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(name, style: AppTypography.dmSans(fontSize: 14, fontWeight: FontWeight.w800, color: context.c.ink), overflow: TextOverflow.ellipsis)),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: statusColor.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
                        child: Text(status.toUpperCase(), style: AppTypography.dmSans(fontSize: 9, fontWeight: FontWeight.w800, color: statusColor)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (origin.isNotEmpty)
                    Text('$origin → $dest', style: AppTypography.dmSans(fontSize: 11, color: context.c.ink2, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.calendar_today_rounded, size: 10, color: context.c.ink3),
                      const SizedBox(width: 4),
                      Text(dateStr, style: AppTypography.dmSans(fontSize: 10, color: context.c.ink3, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
    ),
        ],
      ),
    );
  }

  // ─── Avatar with initials fallback ───────────────────────────────────────────

  /// The rounded-square variant of [Avatar], for the profile header and the
  /// user's own post rows.
  ///
  /// [Avatar] is a circle, and this shape is deliberate here, so the two share
  /// [Avatar.initialsOf] rather than the widget. That matters: the old inline
  /// version took `nameOrInitial[0]`, which turns any non-name value into a
  /// single meaningless character.
  Widget _buildAvatarImage(String url, String nameOrInitial, double size) {
    final initials = Avatar.initialsOf(nameOrInitial);
    final radius   = BorderRadius.circular(size * 0.2);

    final fallback = Container(
      width: size,
      height: size,
      color: context.c.brandWash,
      alignment: Alignment.center,
      child: initials == null
          ? Icon(Icons.person_rounded,
              size: size * 0.55, color: context.c.brand.withValues(alpha: 0.75))
          : Text(
              initials,
              style: AppTypography.dmSans(
                fontSize: size * (initials.length > 1 ? 0.34 : 0.4),
                fontWeight: FontWeight.w700,
                color: context.c.brand,
              ),
            ),
    );

    if (url.isEmpty) return ClipRRect(borderRadius: radius, child: fallback);

    return ClipRRect(
      borderRadius: radius,
      // SafeNetworkImage rather than Image.network: it caches to disk, so the
      // header avatar does not re-download on every rebuild.
      child: SafeNetworkImage(
        url: url,
        width: size,
        height: size,
        errorWidget: fallback,
      ),
    );
  }

  // ─── Member Level Card ────────────────────────────────────────────────────────

  Widget _buildMemberCard(String plan, BuildContext ctx) {
    final levelInfo = _getMemberLevel(plan);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      decoration: BoxDecoration(
        color: context.c.surfaceRaised,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.c.rule),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('MEMBER LEVEL', style: AppTypography.dmSans(fontSize: 9, fontWeight: FontWeight.w700, color: context.c.brand, letterSpacing: 1.5)),
                const SizedBox(height: 4),
                Text(levelInfo['name'] as String, style: AppTypography.dmSans(fontSize: 22, fontWeight: FontWeight.w700, color: context.c.ink, fontStyle: FontStyle.italic)),
                Text(levelInfo['desc'] as String, style: AppTypography.dmSans(fontSize: 11, color: context.c.onBrand.withValues(alpha: 0.54), fontWeight: FontWeight.w500)),
              ],
            ),
          ),
          // Star badge
          Stack(
            alignment: Alignment.center,
            children: [
              Container(width: 52, height: 52, decoration: BoxDecoration(color: context.c.brand, shape: BoxShape.circle)),
              Icon(Icons.star_rounded, color: context.c.onBrand, size: 28),
            ],
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: context.c.brandWash, borderRadius: BorderRadius.circular(8)),
            child: Text('VIP', style: AppTypography.dmSans(fontSize: 11, fontWeight: FontWeight.w700, color: context.c.brand)),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic> _getMemberLevel(String plan) {
    switch (plan) {
      case 'premium':   return {'name': 'Sage Elite',       'desc': 'Unlock exclusive routes & priority access.', 'color': const Color(0xFF8B1A1A)};
      case 'basic':     return {'name': 'Road Ranger',      'desc': 'Exploring more, discovering more.',           'color': const Color(0xFF1A4A8B)};
      case 'enterprise':return {'name': 'Legend Status',    'desc': 'The pinnacle of Flettra travel.',             'color': const Color(0xFF5A1A8B)};
      default:          return {'name': 'Flettra Explorer', 'desc': 'Enjoy all features for your first year!',     'color': const Color(0xFF1A5A2A)};
    }
  }

  // ─── Settings Sheet ───────────────────────────────────────────────────────────

  void _showSettings(BuildContext context, String plan) {
    showModalBottomSheet(
      context: context,
      // This sheet draws its own handle; the theme's would float above it.
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => Container(
        margin: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: context.c.surfaceRaised, borderRadius: BorderRadius.circular(28)),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(width: 40, height: 4, decoration: BoxDecoration(color: context.c.ink3, borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Container(padding: EdgeInsets.all(10), decoration: BoxDecoration(color: context.c.surface, borderRadius: BorderRadius.circular(12)), child: Icon(Icons.settings_rounded, color: context.c.brand, size: 20)),
                    const SizedBox(width: 12),
                    Text('Settings', style: AppTypography.dmSans(fontSize: 18, fontWeight: FontWeight.w800, color: context.c.ink)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              _settingsTile(Icons.history_rounded, 'Trip History', 'View all your past trips', () {
                Navigator.pop(context);
                Navigator.push(context, fadeThroughRoute(const AllRidesScreen(history: true)));
              }),
              _settingsTile(Icons.settings_suggest_rounded, 'Preferences', 'Customize your experience', () {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Coming soon!', style: AppTypography.dmSans(fontWeight: FontWeight.w600)), backgroundColor: context.c.brand, behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))));
              }),
              _settingsTile(Icons.help_outline_rounded, 'Support', 'Get help & contact us', () {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Email: help@flettra.com', style: AppTypography.dmSans(fontWeight: FontWeight.w600)), backgroundColor: context.c.brand, behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))));
              }),
              const Divider(height: 1),
              // Delete Account
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                leading: Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: Colors.red.withOpacity(0.06), borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.delete_forever_rounded, color: Colors.red, size: 20)),
                title: Text('Delete Account', style: AppTypography.dmSans(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.red)),
                subtitle: Text('Permanently remove your account & data', style: AppTypography.dmSans(fontSize: 11, color: Colors.red.withOpacity(0.6))),
                onTap: () {
                  Navigator.pop(context); // close settings sheet
                  _confirmDeleteAccount(context);
                },
              ),
              // Logout
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                leading: Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: Colors.red.withOpacity(0.08), borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.logout_rounded, color: Colors.red, size: 20)),
                title: Text('Sign Out', style: AppTypography.dmSans(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.red)),
                onTap: () {
                  Navigator.pop(context);
                  _signOut();
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Delete Account Confirmation ──────────────────────────────────────────────

  void _confirmDeleteAccount(BuildContext context) {
    final confirmController = TextEditingController();
    bool deleting = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.warning_rounded, color: Colors.red, size: 22),
              const SizedBox(width: 8),
              Text('Delete Account', style: AppTypography.dmSans(fontWeight: FontWeight.w800, fontSize: 17, color: Colors.red)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'This action cannot be undone. Your account, rides, posts, and all personal data will be permanently deleted after 60 days.',
                style: AppTypography.dmSans(fontSize: 13, color: const Color(0xFF6B7280), height: 1.5),
              ),
              const SizedBox(height: 16),
              Text(
                'Type DELETE to confirm:',
                style: AppTypography.dmSans(fontSize: 13, fontWeight: FontWeight.w700, color: context.c.ink),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: confirmController,
                onChanged: (_) => setDialogState(() {}),
                style: AppTypography.dmSans(fontWeight: FontWeight.w700, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'DELETE',
                  hintStyle: AppTypography.dmSans(color: context.c.ink3),
                  filled: true,
                  fillColor: context.c.surfaceSunken,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: deleting ? null : () => Navigator.pop(ctx),
              child: Text('Cancel', style: AppTypography.dmSans(color: const Color(0xFF6B7280))),
            ),
            ElevatedButton(
              onPressed: (confirmController.text.trim() == 'DELETE' && !deleting)
                  ? () async {
                      setDialogState(() => deleting = true);
                      try {
                        await _apiService.client.delete('/users/me');
                        await _authService.logout();
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
                            fadeThroughRoute(const OnboardingScreen()),
                            (route) => false,
                          );
                        }
                      } catch (e) {
                        setDialogState(() => deleting = false);
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                              content: Text('Failed to delete account. Please try again.', style: AppTypography.dmSans()),
                              backgroundColor: Colors.red,
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      }
                    }
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: context.c.onBrand,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: deleting
                  ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: context.c.surfaceRaised))
                  : Text('Delete My Account', style: AppTypography.dmSans(fontWeight: FontWeight.w700, fontSize: 13)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _settingsTile(IconData icon, String title, String sub, VoidCallback onTap) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
      leading: Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: context.c.surface, borderRadius: BorderRadius.circular(12)), child: Icon(icon, color: context.c.brand, size: 20)),
      title: Text(title, style: AppTypography.dmSans(fontSize: 14, fontWeight: FontWeight.w700, color: context.c.ink)),
      subtitle: Text(sub, style: AppTypography.dmSans(fontSize: 11, color: context.c.ink3)),
      trailing: Icon(Icons.arrow_forward_ios_rounded, size: 13, color: context.c.ink3),
      onTap: onTap,
    );
  }

  // ─── Edit profile sheet ───────────────────────────────────────────────────────

  void _showEditProfile() {
    final firstCtrl = TextEditingController(text: _user?['firstName'] ?? '');
    final lastCtrl  = TextEditingController(text: _user?['lastName'] ?? '');
    final bioCtrl   = TextEditingController(text: _user?['bio'] ?? '');
    final locCtrl   = TextEditingController(text: _user?['location'] ?? '');

    showModalBottomSheet(
      context: context,
      // This sheet draws its own handle; the theme's would float above it.
      showDragHandle: false,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(
        builder: (ctx, _) => Container(
          padding: EdgeInsets.fromLTRB(24, 16, 24, MediaQuery.of(ctx).viewInsets.bottom + 32),
          decoration: BoxDecoration(color: context.c.surfaceRaised, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: context.c.ink3, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 20),
              Row(
                children: [
                  Container(padding: EdgeInsets.all(10), decoration: BoxDecoration(color: context.c.surface, borderRadius: BorderRadius.circular(14)), child: Icon(Icons.edit_rounded, color: context.c.brand, size: 20)),
                  const SizedBox(width: 14),
                  Text('Edit Profile', style: AppTypography.dmSans(fontSize: 20, fontWeight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(child: _field(firstCtrl, 'First name', Icons.person_outline_rounded)),
                  const SizedBox(width: 12),
                  Expanded(child: _field(lastCtrl, 'Last name', Icons.person_outline_rounded)),
                ],
              ),
              const SizedBox(height: 12),
              // The city sits above the bio so its dropdown opens over the
              // fields below it, not under the keyboard.
              PlacesAutocompleteField(
                controller: locCtrl,
                hint: 'City',
                icon: Icons.location_on_outlined,
                textStyle: AppTypography.dmSans(fontSize: 14, color: context.c.ink),
                decorationBuilder: _fieldDecoration,
                dropdownMaxHeight: 176,
              ),
              const SizedBox(height: 12),
              _field(bioCtrl, 'Bio', Icons.info_outline_rounded, maxLines: 3),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    try {
                      await _apiService.client.patch('/users/profile', data: {
                        'firstName': firstCtrl.text.trim(),
                        'lastName': lastCtrl.text.trim(),
                        'bio': bioCtrl.text.trim(),
                        'location': locCtrl.text.trim(),
                      });
                      if (ctx.mounted) Navigator.pop(ctx);
                      await _fetch();
                    } catch (_) {
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('Save failed. Try again.', style: AppTypography.dmSans(fontWeight: FontWeight.w600)), backgroundColor: Colors.red, behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))));
                      }
                    }
                  },
                  style: ElevatedButton.styleFrom(backgroundColor: context.c.brand, foregroundColor: context.c.onBrand, padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), elevation: 0),
                  child: Text('Save Changes', style: AppTypography.dmSans(fontWeight: FontWeight.w800, fontSize: 15)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(TextEditingController ctrl, String hint, IconData icon, {int maxLines = 1}) {
    return TextField(
      controller: ctrl,
      maxLines: maxLines,
      style: AppTypography.dmSans(fontSize: 14, color: context.c.ink),
      decoration: _fieldDecoration(hint, icon),
    );
  }

  InputDecoration _fieldDecoration(String hint, IconData icon) {
    return InputDecoration(
      hintText: hint,
      hintStyle: AppTypography.dmSans(color: context.c.ink3),
      prefixIcon: Icon(icon, color: context.c.ink3, size: 18),
      filled: true, fillColor: context.c.surfaceSunken,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    );
  }

  // ─── Widget helpers ───────────────────────────────────────────────────────────

  Widget _statCol(String value, String label) {
    return Expanded(
      child: Column(
        children: [
          Text(value, style: AppTypography.dmSans(fontSize: 18, fontWeight: FontWeight.w700, color: context.c.ink)),
          const SizedBox(height: 2),
          Text(label, style: AppTypography.dmSans(fontSize: 9, fontWeight: FontWeight.w700, color: context.c.ink3, letterSpacing: 0.8)),
        ],
      ),
    );
  }

  Widget _statDivider() => Container(height: 32, width: 1, color: context.c.ink3);

  Widget _geoShape(double size, Color color, double radius) {
    return Container(width: size, height: size, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius)));
  }
}
