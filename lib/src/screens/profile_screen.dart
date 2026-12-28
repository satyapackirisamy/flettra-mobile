import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/feature_flags.dart';
import '../services/api_account.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/cloudinary_service.dart';
import '../services/my_gender.dart';
import '../services/rides_changed.dart';
import '../services/usage_data.dart';
import '../services/whats_new.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../theme/theme_controller.dart';
import '../utils/blocked_riders.dart';
import '../utils/post_format.dart';
import '../utils/rider_gender.dart';
import '../utils/rider_stats.dart';
import '../utils/share_sheet.dart';
import '../utils/social_handles.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/account/account_sheets.dart';
import '../widgets/avatar.dart';
import '../widgets/garage/garage_source.dart';
import '../widgets/garage/garage_tab.dart';
import '../widgets/garage/papers_source.dart';
import '../widgets/gender_question_sheet.dart';
import '../widgets/motion.dart';
import '../widgets/skeleton.dart';
import '../widgets/network_image_widget.dart';
import '../widgets/passport/passport_entry.dart';
import '../widgets/places_autocomplete_field.dart';
import '../widgets/post_card.dart';
import '../widgets/post_options.dart';
import '../widgets/profile/profile_link_fields.dart';
import '../widgets/profile/profile_links.dart';
import '../widgets/you_page_parts.dart';
import 'blocked_riders_screen.dart';
import 'change_password_screen.dart';
import 'usage_data_screen.dart';
import 'buddies_screen.dart';
import 'login_screen.dart';
import 'medical_card_screen.dart';
import 'plans_screen.dart';
import 'post_detail_screen.dart';
import 'ride_details_screen.dart';
import 'your_stats_screen.dart';

/// The address the Help and support row writes to.
const supportEmail = 'admin@flettra.com';

/// The signed-in rider's own page: who you are, your numbers, and your posts,
/// rides and buddies.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with SingleTickerProviderStateMixin {
  final AuthService _authService = AuthService();
  final ApiService _apiService = ApiService();
  Map<String, dynamic>? _user;
  Map<String, dynamic>? _stats;
  List<dynamic> _myPosts = [];
  List<dynamic> _myRides = [];
  bool _isLoading = true;
  bool _loadFailed = false;
  bool _isUploading = false;
  int _avatarVersion = 0;
  late final TabController _tabController;

  static const _tabs = ['Posts', 'Rides', 'Buddies', 'Garage'];

  final _garage = GlobalKey<GarageTabState>();
  late final GarageSource _garageSource = GarageSource.mine(_apiService);
  // Your own page, so your own papers, as on the Garage page.
  late final PapersSource _papersSource = PapersSource.mine(_apiService);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabs.length, vsync: this);
    // Nuke image cache every time the profile screen opens so the avatar always
    // fetches fresh from the server — never from a stale in-memory entry.
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    ridesChanged.addListener(_onRidesChanged);
    _fetch();
  }

  /// A ride changed somewhere else: reload the Rides tab and the counts,
  /// keeping the rest of the page as it is.
  void _onRidesChanged() {
    if (!mounted) return;
    _loadStats();
    _apiService.getMyRides().then((res) {
      if (mounted) setState(() => _myRides = _parseList(res.data));
    }).catchError((_) {});
  }

  @override
  void dispose() {
    ridesChanged.removeListener(_onRidesChanged);
    _tabController.dispose();
    super.dispose();
  }

  /// Loads everything on the page. [quiet] keeps what is on screen while it
  /// reloads (pull to refresh, after saving an edit) instead of swapping the
  /// page for a spinner.
  Future<void> _fetch({bool quiet = false}) async {
    setState(() {
      _isLoading = !quiet || _user == null;
      _loadFailed = false;
    });
    try {
      final u = await _authService.getUser();
      noteMyProfile(u);
      if (mounted) {
        setState(() {
          _user = u;
          _isLoading = false;
        });
      }
    } catch (_) {
      // This used to be unguarded, so a failed request left the spinner — and
      // with it the only Sign Out button in the app — out of reach for good.
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadFailed = _user == null;
        });
      }
      return;
    }

    // Load stats, posts, and rides in parallel
    await Future.wait([
      _loadStats(),

      // Your own posts. This used to take the newest six posts from everyone
      // and print your name on them.
      _loadMyPosts(),

      if (quiet) _garage.currentState?.reload() ?? Future<void>.value(),

      _apiService.getMyRides().then((res) {
        if (mounted) {
          setState(() => _myRides = _parseList(res.data));
        }
      }).catchError((_) {}),
    ]);
  }

  /// The numbers behind the stats strip.
  Future<void> _loadStats() async {
    try {
      final res = await _apiService.getMyAnalytics();
      if (!mounted) return;
      final data = res.data;
      if (data is Map) {
        setState(() => _stats = Map<String, dynamic>.from(data));
      }
    } catch (_) {
      // Numbers already on screen stay; the stats page retries on its own.
    }
  }

  void _openStats() {
    Navigator.push(
      context,
      fadeThroughRoute(YourStatsScreen(
        initial: _stats,
        myId: _user?['id']?.toString(),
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
      if (cloudUrl == null) {
        if (mounted) setState(() => _isUploading = false);
        return;
      }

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
        showSuccess(context, 'Profile photo updated');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isUploading = false);
        showError(context, "Couldn't upload the photo. Try again.");
      }
    }
  }

  /// Shown when the profile could not be fetched at all. Sign-out stays
  /// reachable here: it must never depend on a request succeeding.
  Widget _buildLoadFailed() {
    final c = context.c;
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xxxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(color: c.surfaceSunken, shape: BoxShape.circle),
                child: Icon(Icons.cloud_off_rounded, size: 48, color: c.ink3),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text("Couldn't load your profile",
                  style: AppTypography.title.copyWith(color: c.ink), textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.xs),
              Text('Check your connection and try again.',
                  style: AppTypography.callout.copyWith(color: c.ink3), textAlign: TextAlign.center),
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
      fadeThroughRoute(const LoginScreen(launch: true)),
      (route) => false,
    );
  }

  // ─── Build ────────────────────────────────────────────────────────────────────

  String get _fullName {
    final first = (_user?['firstName'] ?? '').toString().trim();
    final last = (_user?['lastName'] ?? '').toString().trim();
    return (first.isNotEmpty || last.isNotEmpty) ? '$first $last'.trim() : 'Flettra Traveler';
  }

  String get _avatarUrl {
    // Try multiple field names in case the backend serialises differently
    final picField = _user?['profilePicture'] ?? _user?['profile_picture'] ?? _user?['avatar'];
    final picPath = picField?.toString().trim() ?? '';
    if (picPath.isEmpty) return '';
    // Only external URLs get the cache bust.
    final cacheBust = '${_avatarVersion}_${DateTime.now().millisecondsSinceEpoch ~/ 60000}';
    final raw = Avatar.resolveUrl(picPath) ?? '';
    if (raw.isEmpty) return '';
    return raw.contains('?') ? '$raw&v=$cacheBust' : '$raw?v=$cacheBust';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (_isLoading) {
      return ColoredBox(
        color: c.surface,
        child: const SafeArea(bottom: false, child: ProfileSkeleton()),
      );
    }
    if (_loadFailed) return _buildLoadFailed();

    return Scaffold(
      backgroundColor: c.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildTopRow(),
            Expanded(
              child: RouteRefresh(
                onRefresh: () => _fetch(quiet: true),
                color: c.brand,
                backgroundColor: c.surfaceRaised,
                // A pull reaches the top as the list inside a tab overscrolling
                // (NestedScrollView hands overscroll to the inner list), which is
                // two scroll views down: the tab pager, then the page.
                notificationPredicate: (n) => n.depth == 2,
                child: NestedScrollView(
                  physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                  headerSliverBuilder: (context, innerBoxIsScrolled) => [
                    SliverToBoxAdapter(child: _buildHeader()),
                    // Absorbed so each tab's list can keep its first row clear
                    // of the pinned control (see SliverOverlapInjector below).
                    SliverOverlapAbsorber(
                      handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
                      sliver: SliverPersistentHeader(
                        pinned: true,
                        delegate: YouSegmentsDelegate(
                          YouSegments(controller: _tabController, labels: _tabs),
                        ),
                      ),
                    ),
                  ],
                  body: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildPostsTab(),
                      _buildRidesTab(),
                      // Search, requests and a message button beside every
                      // name. Its search bar pins under the control.
                      const BuddiesScreen(embedded: true, pinnedInset: YouSegments.height),
                      GarageTab(
                          key: _garage,
                          source: _garageSource,
                          papers: _papersSource),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "You", with share and settings on the right. It stays put; the page
  /// scrolls under it.
  Widget _buildTopRow() {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xxs, AppSpacing.xs, 0),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text('You', style: AppTypography.title.copyWith(color: c.ink)),
            ),
          ),
          Builder(
            builder: (button) => _RoundIconButton(
              icon: Icons.ios_share_rounded,
              label: 'Share your profile',
              onTap: () => shareProfile(
                context,
                name: _fullName,
                userId: (_user?['id'] ?? '').toString(),
                origin: shareOriginOf(button),
              ),
            ),
          ),
          _RoundIconButton(
            icon: Icons.settings_outlined,
            label: 'Settings',
            onTap: _showSettings,
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    final c = context.c;
    final meta = youMetaLine(_user);
    final bio = (_user?['bio'] ?? '').toString().trim();
    final plan = (_user?['subscriptionPlan'] ?? 'free').toString().toLowerCase();
    final stats = RiderStats.from(_stats);
    final links = ProfileLinks.fromUser(_user);

    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xxs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _buildAvatar(),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_fullName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.display.copyWith(color: c.ink)),
                    if (meta.isNotEmpty)
                      Text(meta, style: AppTypography.callout.copyWith(color: c.ink2)),
                    const SizedBox(height: AppSpacing.xs - 2),
                    _LevelChip(name: memberLevelName(plan)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (bio.isNotEmpty)
            Text(bio, style: AppTypography.body.copyWith(color: c.ink2))
          else
            Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                button: true,
                label: 'Add a short bio',
                excludeSemantics: true,
                onTap: _showEditProfile,
                child: Pressable(
                  onTap: _showEditProfile,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: AppTouch.min),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_rounded, size: 18, color: c.brand),
                        const SizedBox(width: AppSpacing.xxs),
                        Text('Add a short bio',
                            style: AppTypography.callout.copyWith(color: c.brand, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (!links.isEmpty) ...[
            const SizedBox(height: AppSpacing.xxs),
            ProfileLinkPills(links: links),
          ],
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton(
            onPressed: _showEditProfile,
            style: OutlinedButton.styleFrom(
              shape: const StadiumBorder(),
              side: BorderSide(color: c.rule),
            ),
            child: const Text('Edit profile'),
          ),
          const SizedBox(height: AppSpacing.sm),
          YouStatsStrip(
            rides: stats.totalRides,
            km: stats.distanceKm,
            points: stats.points,
            onTap: _openStats,
          ),
          const SizedBox(height: AppSpacing.xs),
          PassportCard(firstName: passportFirstName(_user)),
        ],
      ),
    );
  }

  /// The round photo with a camera badge. Tapping it changes the photo.
  Widget _buildAvatar() {
    final c = context.c;
    const size = 68.0;
    final initials = Avatar.initialsOf(_fullName == 'Flettra Traveler' ? '' : _fullName);
    final fallback = Container(
      width: size,
      height: size,
      color: c.brandWash,
      alignment: Alignment.center,
      child: initials == null
          ? Icon(Icons.person_rounded, size: size * 0.55, color: c.brand)
          : Text(initials,
              style: AppTypography.display.copyWith(color: c.brand)),
    );
    final url = _avatarUrl;

    return Semantics(
      button: true,
      label: 'Change profile photo',
      excludeSemantics: true,
      onTap: _isUploading ? null : _pickAndUploadAvatar,
      child: Pressable(
        onTap: _isUploading ? null : _pickAndUploadAvatar,
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              ClipOval(
                child: _isUploading
                    ? Container(
                        width: size,
                        height: size,
                        color: c.surfaceSunken,
                        alignment: Alignment.center,
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2, color: c.brand),
                        ),
                      )
                    : url.isEmpty
                        ? fallback
                        // SafeNetworkImage rather than Image.network: it caches
                        // to disk, so the avatar does not re-download on every
                        // rebuild.
                        : SafeNetworkImage(url: url, width: size, height: size, errorWidget: fallback),
              ),
              Positioned(
                right: -2,
                bottom: -2,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: c.ink,
                    shape: BoxShape.circle,
                    border: Border.all(color: c.surface, width: 2),
                  ),
                  child: Icon(Icons.photo_camera_rounded, size: 12, color: c.onInk),
                ),
              ),
            ],
          ),
        ),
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
    EdgeInsets padding = const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xxs, AppSpacing.md, AppSpacing.xl),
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

  /// An empty tab, still scrolling with the page so a pull refreshes it.
  Widget _emptyTab(String storageKey, IconData icon, String title, String line) {
    final c = context.c;
    return _tabList(
      storageKey: storageKey,
      itemCount: 1,
      padding: const EdgeInsets.fromLTRB(AppSpacing.xxxl, AppSpacing.xxl, AppSpacing.xxxl, AppSpacing.xl),
      itemBuilder: (context, _) => Column(
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(color: c.surfaceSunken, shape: BoxShape.circle),
            child: Icon(icon, size: 36, color: c.ink3),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(title, style: AppTypography.heading.copyWith(color: c.ink), textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.xxs),
          Text(line, style: AppTypography.callout.copyWith(color: c.ink3), textAlign: TextAlign.center),
        ],
      ),
    );
  }

  // ─── Posts tab ────────────────────────────────────────────────────────────────

  Widget _buildPostsTab() {
    if (_myPosts.isEmpty) {
      return _emptyTab('posts', Icons.photo_library_outlined, 'No posts yet', 'Share your travel moments');
    }
    return _tabList(
      storageKey: 'posts',
      // Post rows carry their own side margins and run edge to edge.
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      itemCount: _myPosts.length,
      itemBuilder: (context, i) => _buildPost(_myPosts[i]),
    );
  }

  /// The same row the feed draws, so a post looks the same here as there.
  Widget _buildPost(dynamic raw) {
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

  // ─── Rides tab ────────────────────────────────────────────────────────────────

  Widget _buildRidesTab() {
    if (_myRides.isEmpty) {
      return _emptyTab('rides', Icons.two_wheeler_rounded, 'No rides yet', 'Your ride history will appear here');
    }
    return _tabList(
      storageKey: 'rides',
      itemCount: _myRides.length,
      itemBuilder: (context, i) {
        final raw = _myRides[i];
        if (raw is! Map) return const SizedBox.shrink();
        final ride = Map<String, dynamic>.from(raw);
        final id = '${ride['id'] ?? ''}';
        final tag = rideCoverHeroTag(id, 'you-rides');
        return FadeSlideIn(
          index: i.clamp(0, 8),
          child: Builder(
            builder: (card) => YouRideRow(
              ride: ride,
              first: i == 0,
              heroTag: id.isEmpty ? null : tag,
              onTap: id.isEmpty
                  ? null
                  : () => Navigator.push(
                      context,
                      openCardRoute(
                        RideDetailsScreen(rideId: id, heroTag: tag, preview: ride),
                        from: card,
                      )),
            ),
          ),
        );
      },
    );
  }

  // ─── Settings sheet ───────────────────────────────────────────────────────────

  void _showSettings() => showYouSettings(context);

  // ─── Edit profile sheet ───────────────────────────────────────────────────────

  void _showEditProfile() {
    final firstCtrl = TextEditingController(text: _user?['firstName'] ?? '');
    final lastCtrl = TextEditingController(text: _user?['lastName'] ?? '');
    final bioCtrl = TextEditingController(text: _user?['bio'] ?? '');
    final locCtrl = TextEditingController(text: _user?['location'] ?? '');
    final saved = ProfileLinks.fromUser(_user);
    final igCtrl = TextEditingController(text: saved.instagram ?? '');
    final ytCtrl = TextEditingController(text: saved.youtube ?? '');
    String? igError;
    String? ytError;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final c = ctx.c;
          // Scrolls, so the Links fields stay reachable above the keyboard.
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                AppSpacing.xl, 0, AppSpacing.xl, MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.xxl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Edit profile', style: AppTypography.title.copyWith(color: c.ink)),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Expanded(child: _field(firstCtrl, 'First name', Icons.person_outline_rounded)),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: _field(lastCtrl, 'Last name', Icons.person_outline_rounded)),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                // The city sits above the bio so its dropdown opens over the
                // fields below it, not under the keyboard.
                PlacesAutocompleteField(
                  controller: locCtrl,
                  hint: 'City',
                  icon: Icons.location_on_outlined,
                  textStyle: AppTypography.body.copyWith(color: c.ink),
                  decorationBuilder: _fieldDecoration,
                  dropdownMaxHeight: 176,
                ),
                const SizedBox(height: AppSpacing.sm),
                _field(bioCtrl, 'Bio', Icons.info_outline_rounded, maxLines: 3),
                const SizedBox(height: AppSpacing.sm),
                // Saved by its own sheet, at once: it is not part of "Save
                // changes", and no other request carries it.
                _genderRow(ctx, onSaved: () => setSheet(() {})),
                const SizedBox(height: AppSpacing.lg),
                ProfileLinkFields(
                  instagram: igCtrl,
                  youtube: ytCtrl,
                  instagramError: igError,
                  youtubeError: ytError,
                ),
                const SizedBox(height: AppSpacing.lg),
                ElevatedButton(
                  onPressed: () async {
                    final links = checkLinkEdits(
                      instagram: igCtrl.text,
                      youtube: ytCtrl.text,
                      savedInstagram: saved.instagram,
                      savedYoutube: saved.youtube,
                    );
                    setSheet(() {
                      igError = links.instagramError;
                      ytError = links.youtubeError;
                    });
                    if (!links.ok) return;
                    try {
                      await _apiService.client.patch('/users/profile', data: {
                        'firstName': firstCtrl.text.trim(),
                        'lastName': lastCtrl.text.trim(),
                        'bio': bioCtrl.text.trim(),
                        'location': locCtrl.text.trim(),
                        // Only links that changed, so a save that leaves them
                        // alone still works against an older server.
                        ...links.changes,
                      });
                      if (ctx.mounted) Navigator.pop(ctx);
                      await _fetch(quiet: true);
                    } catch (_) {
                      if (ctx.mounted) showError(ctx, 'Save failed. Try again.');
                    }
                  },
                  child: const Text('Save changes'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// The rider's own answer for women-only and men-only rides: the one place
  /// in the app it is shown. Opens the question sheet, which saves it.
  Widget _genderRow(BuildContext sheet, {required VoidCallback onSaved}) {
    final c = sheet.c;
    // The answer may have been given elsewhere (a ride page, the rides list)
    // since this page read the profile, so what the app holds comes first.
    final held = myGender.value;
    final gender = held.known ? held.gender : RiderGender.fromApi(_user?['gender']);
    final value = riderGenderLabel(gender);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: 'Gender',
          value: value,
          excludeSemantics: true,
          child: Pressable(
            onTap: () async {
              final saved = await showGenderQuestionSheet(
                sheet,
                title: GenderQuestionText.profileTitle,
                body: null,
                current: gender,
              );
              if (saved == null || !mounted) return;
              setState(() => _user = {...?_user, 'gender': saved.apiValue});
              if (sheet.mounted) onSaved();
            },
            scale: 0.99,
            child: Container(
              key: const Key('profile-gender-row'),
              constraints: const BoxConstraints(minHeight: AppTouch.min),
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              decoration: BoxDecoration(color: c.surfaceSunken, borderRadius: AppRadius.cardR),
              child: Row(
                children: [
                  // Where a text field's own icon sits, so the rows line up.
                  SizedBox(
                    width: AppTouch.min,
                    child: Icon(Icons.lock_outline_rounded, color: c.ink3, size: 18),
                  ),
                  Expanded(
                    child: Text('Gender', style: AppTypography.body.copyWith(color: c.ink)),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(value, style: AppTypography.body.copyWith(color: gender == null ? c.ink3 : c.ink2)),
                  Icon(Icons.chevron_right_rounded, color: c.ink3, size: 20),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.xxs, AppSpacing.xxs + 2, AppSpacing.xxs, 0),
          child: Text(GenderQuestionText.profileHelper, style: AppTypography.footnote.copyWith(color: c.ink3)),
        ),
      ],
    );
  }

  Widget _field(TextEditingController ctrl, String hint, IconData icon, {int maxLines = 1}) {
    return TextField(
      controller: ctrl,
      maxLines: maxLines,
      style: AppTypography.body.copyWith(color: context.c.ink),
      decoration: _fieldDecoration(hint, icon),
    );
  }

  InputDecoration _fieldDecoration(String hint, IconData icon) {
    final c = context.c;
    return InputDecoration(
      hintText: hint,
      hintStyle: AppTypography.body.copyWith(color: c.ink3),
      prefixIcon: Icon(icon, color: c.ink3, size: 18),
      filled: true,
      fillColor: c.surfaceSunken,
      border: const OutlineInputBorder(borderRadius: AppRadius.cardR, borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm + 2),
    );
  }
}

/// Opens the Settings sheet: the You page's gear and the side menu's
/// Settings row both call this, so the two can never differ.
void showYouSettings(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => YouSettingsSheet(
      onHelp: () {
        Navigator.pop(sheet);
        contactSupport(context);
      },
      onPlans: () {
        Navigator.pop(sheet);
        Navigator.push(context, fadeThroughRoute(const PlansScreen()));
      },
      onSignOut: () {
        Navigator.pop(sheet);
        signOutFrom(context);
      },
      onAccount: () {
        Navigator.pop(sheet);
        Navigator.push(
          context,
          fadeThroughRoute(const AccountScreen(onDeleteAccount: _confirmDeleteAccount)),
        );
      },
      onAppearance: () {
        Navigator.pop(sheet);
        WhatsNew.openAppearance(context);
      },
      onMedicalCard: () {
        Navigator.pop(sheet);
        Navigator.push(context, fadeThroughRoute(const MedicalCardScreen()));
      },
      onWhatsNew: () {
        Navigator.pop(sheet);
        WhatsNew.open(context);
      },
      onUsageData: () {
        Navigator.pop(sheet);
        Navigator.push(context, fadeThroughRoute(const UsageDataScreen()));
      },
    ),
  );
}

/// Signs out and leaves for the welcome screen, nothing of the app kept
/// underneath.
Future<void> signOutFrom(BuildContext context) async {
  final root = Navigator.of(context, rootNavigator: true);
  await AuthService().logout();
  if (!root.mounted) return;
  root.pushAndRemoveUntil(
    fadeThroughRoute(const LoginScreen(launch: true)),
    (route) => false,
  );
}

/// Opens the mail app to [supportEmail]. With no mail app to open, copies
/// the address instead. The Help and support row in Settings and in the side
/// menu.
Future<void> contactSupport(BuildContext context) async {
  var opened = false;
  try {
    opened = await launchUrl(Uri(scheme: 'mailto', path: supportEmail));
  } catch (_) {}
  if (opened) return;
  await Clipboard.setData(const ClipboardData(text: supportEmail));
  if (context.mounted) showSuccess(context, 'Email address copied');
}

/// The app's version ("1.0.13"), or null when the platform does not say.
/// The Settings sheet's footer and the side menu's both read it here.
Future<String?> appVersion() async {
  try {
    return (await PackageInfo.fromPlatform()).version;
  } catch (_) {
    return null;
  }
}

// ─── Delete account confirmation ──────────────────────────────────────────────

void _confirmDeleteAccount(BuildContext context) {
    final confirmController = TextEditingController();
    bool deleting = false;
    // Where the welcome screen goes once the account is gone: the dialog's
    // own context is closed by then.
    final root = Navigator.of(context, rootNavigator: true);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final c = ctx.c;
          return AlertDialog(
            title: Row(
              children: [
                Icon(Icons.warning_rounded, color: c.bad, size: 22),
                const SizedBox(width: AppSpacing.xs),
                Text('Delete account', style: AppTypography.title.copyWith(color: c.bad)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This action cannot be undone. Your account, rides, posts, and all personal data will be permanently deleted after 60 days.',
                  style: AppTypography.callout.copyWith(color: c.ink2),
                ),
                const SizedBox(height: AppSpacing.md),
                Text('Type DELETE to confirm:', style: AppTypography.callout.copyWith(fontWeight: FontWeight.w700, color: c.ink)),
                const SizedBox(height: AppSpacing.xs),
                TextField(
                  controller: confirmController,
                  onChanged: (_) => setDialogState(() {}),
                  style: AppTypography.bodyStrong.copyWith(color: c.ink),
                  decoration: InputDecoration(
                    hintText: 'DELETE',
                    hintStyle: AppTypography.body.copyWith(color: c.ink3),
                    filled: true,
                    fillColor: c.surfaceSunken,
                    contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs + 2),
                    border: const OutlineInputBorder(borderRadius: AppRadius.chipR, borderSide: BorderSide.none),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: deleting ? null : () => Navigator.pop(ctx),
                child: Text('Cancel', style: AppTypography.bodyStrong.copyWith(color: c.ink2)),
              ),
              ElevatedButton(
                onPressed: (confirmController.text.trim() == 'DELETE' && !deleting)
                    ? () async {
                        setDialogState(() => deleting = true);
                        try {
                          await ApiService().client.delete('/users/me');
                          await AuthService().logout();
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (root.mounted) {
                            root.pushAndRemoveUntil(
                              fadeThroughRoute(const LoginScreen(launch: true)),
                              (route) => false,
                            );
                          }
                        } catch (e) {
                          setDialogState(() => deleting = false);
                          if (ctx.mounted) {
                            showError(ctx, 'Failed to delete account. Please try again.');
                          }
                        }
                      }
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: c.bad,
                  foregroundColor: c.onBrand,
                  minimumSize: const Size(0, AppTouch.min),
                ),
                child: deleting
                    ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.onBrand))
                    : const Text('Delete my account'),
              ),
            ],
          );
        },
      ),
    );
}

// ─── Small parts ───────────────────────────────────────────────────────────────

/// A round icon button for the top row: a 36-pt sunken circle in a 48-pt
/// tap area.
class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        child: SizedBox(
          width: AppTouch.min,
          height: AppTouch.min,
          child: Center(
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: c.surfaceSunken, shape: BoxShape.circle),
              child: Icon(icon, size: 19, color: c.ink),
            ),
          ),
        ),
      ),
    );
  }
}

/// The member level, as a small chip under the name.
class _LevelChip extends StatelessWidget {
  const _LevelChip({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 3),
      decoration: BoxDecoration(color: c.brandWash, borderRadius: AppRadius.pillR),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, size: 13, color: c.brand),
          const SizedBox(width: AppSpacing.xxs),
          Flexible(
            child: Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.caption.copyWith(color: c.brand)),
          ),
        ],
      ),
    );
  }
}

/// The Settings sheet, opened from the gear on the You page.
class YouSettingsSheet extends StatelessWidget {
  const YouSettingsSheet({
    super.key,
    required this.onHelp,
    required this.onPlans,
    required this.onAccount,
    required this.onSignOut,
    this.onAppearance,
    this.onMedicalCard,
    this.onWhatsNew,
    this.onUsageData,
    this.plans = plansEnabled,
    this.version,
  });

  final VoidCallback onHelp;
  final VoidCallback onPlans;

  /// Opens the Account screen, where Delete account lives.
  final VoidCallback onAccount;
  final VoidCallback onSignOut;

  /// Opens the theme picker. The row is left out when this is null.
  final VoidCallback? onAppearance;

  /// Opens the Medical card screen. The row is left out when this is null.
  final VoidCallback? onMedicalCard;

  /// Opens the "What's new" guide. The row is left out when this is null.
  final VoidCallback? onWhatsNew;

  /// Opens the Usage data page. Left out where the page has no place.
  final VoidCallback? onUsageData;

  /// Whether the Plans row shows. Fixed at compile time; tests pass it.
  final bool plans;

  /// The app version for the footer. Null asks the platform; a test passes it
  /// because there is no platform to ask.
  final Future<String?>? version;

  static Future<String?> _platformVersion() => appVersion();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.xs),
              child: Text('Settings', style: AppTypography.title.copyWith(color: c.ink)),
            ),
            SettingsRow(
              icon: Icons.support_agent_rounded,
              title: 'Help and support',
              subtitle: supportEmail,
              onTap: onHelp,
            ),
            if (onAppearance != null)
              // Says which theme is on, and follows a change made elsewhere.
              ValueListenableBuilder<ThemeMode>(
                valueListenable: themeController,
                builder: (context, mode, _) => SettingsRow(
                  icon: Icons.dark_mode_outlined,
                  title: 'Appearance',
                  subtitle: ThemeController.label(mode),
                  onTap: onAppearance!,
                ),
              ),
            if (onMedicalCard != null)
              SettingsRow(
                icon: Icons.medical_services_outlined,
                title: 'Medical card',
                subtitle: 'For the riders with you in an emergency',
                onTap: onMedicalCard!,
              ),
            if (onUsageData != null)
              // Says whether it is on, and follows the switch.
              ValueListenableBuilder<bool>(
                valueListenable: UsageData.instance.enabled,
                builder: (context, on, _) => SettingsRow(
                  icon: Icons.insights_outlined,
                  title: UsageDataScreen.title,
                  subtitle: UsageDataScreen.rowNote(on),
                  onTap: onUsageData!,
                ),
              ),
            ...plansSettingsRows(context, enabled: plans, onOpen: onPlans),
            SettingsRow(
              icon: Icons.manage_accounts_outlined,
              title: 'Account',
              onTap: onAccount,
            ),
            if (onWhatsNew != null)
              SettingsRow(
                icon: Icons.auto_awesome_outlined,
                title: "What's new",
                onTap: onWhatsNew!,
              ),
            const Divider(indent: AppSpacing.md, endIndent: AppSpacing.md),
            SettingsRow(
              icon: Icons.logout_rounded,
              title: 'Sign out',
              chevron: false,
              onTap: onSignOut,
            ),
            FutureBuilder<String?>(
              future: version ?? _platformVersion(),
              builder: (context, snap) {
                final v = snap.data;
                if (v == null || v.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text('Flettra $v',
                      textAlign: TextAlign.center,
                      style: AppTypography.footnote.copyWith(color: c.ink3)),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Settings > Account: the emergency contact an SOS texts, the riders this person has blocked, and Delete account,
/// last and one step away from the everyday rows so it is not tapped by accident.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, required this.onDeleteAccount, this.source, this.passwords});

  /// Asks for confirmation, over the context it is given, before deleting.
  final void Function(BuildContext context) onDeleteAccount;

  /// Where the emergency contact is read and saved. Null uses the
  /// server; a test passes its own.
  final AccountDetailsSource? source;

  /// What the Change password screen asks of the server. Null uses the
  /// server; a test passes its own.
  final PasswordSource? passwords;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  late final AccountDetailsSource _source = widget.source ?? AccountDetailsSource.api();
  AccountInfo _account = const AccountInfo();

  /// Until the server answers, the rows cannot say whether anything is set,
  /// so they say they are loading and their sheets stay shut.
  bool _loading = true;
  bool _failed = false;

  /// How many riders are blocked. Null until it is known, and when it could
  /// not be read: the row then says nothing rather than something wrong.
  int? _blocked;

  @override
  void initState() {
    super.initState();
    _load();
    _loadBlocked();
  }

  Future<void> _loadBlocked() async {
    final source = _source.blockedRiders;
    if (source == null) return;
    try {
      final riders = await source.load();
      if (mounted) setState(() => _blocked = riders.length);
    } catch (_) {
      if (mounted) setState(() => _blocked = null);
    }
  }

  /// The list may have changed on its screen: count again on the way back.
  Future<void> _openBlocked() async {
    await Navigator.push(context,
        fadeThroughRoute(BlockedRidersScreen(source: _source.blockedRiders)));
    if (mounted) _loadBlocked();
  }

  Future<void> _load() async {
    if (!_loading) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final account = await _source.load();
      if (!mounted) return;
      setState(() {
        _account = account;
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  /// What a row says while its value is not known yet, or null once it is.
  String? get _unknown => _loading ? 'Loading…' : (_failed ? "Couldn't load" : null);

  void _whenLoaded(VoidCallback open) {
    if (_loading) return;
    if (_failed) {
      _load();
      return;
    }
    open();
  }

  Future<void> _editContact() async {
    final saved = await showEmergencyContactSheet(context,
        current: _account.emergencyContact, save: _source.saveEmergencyContact);
    if (saved != null && mounted) setState(() => _account = saved);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final contact = _account.emergencyContact;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        title: Text('Account', style: AppTypography.title.copyWith(color: c.ink)),
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: AppSpacing.xs),
        children: [
          if (_failed)
            Padding(
              key: const Key('account-load-failed'),
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.xs, AppSpacing.xxs),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      "Couldn't load your emergency contact.",
                      style: AppTypography.callout.copyWith(color: c.ink2),
                    ),
                  ),
                  TextButton(
                    onPressed: _load,
                    style: TextButton.styleFrom(minimumSize: const Size(AppTouch.min, AppTouch.min)),
                    child: Text('Try again', style: AppTypography.callout.copyWith(color: c.brand, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
          SettingsRow(
            key: const Key('account-change-password'),
            icon: Icons.lock_outline_rounded,
            title: ChangePasswordScreen.title,
            subtitle: ChangePasswordScreen.rowNote,
            onTap: () => Navigator.push(
                context,
                fadeThroughRoute(
                    ChangePasswordScreen(source: widget.passwords))),
          ),
          SettingsRow(
            icon: Icons.health_and_safety_outlined,
            title: 'Emergency contact',
            subtitle: _unknown ??
                (contact == null ? 'Told by SMS when you send an SOS' : '${contact.name} · ${contact.phone}'),
            onTap: () => _whenLoaded(_editContact),
          ),
          SettingsRow(
            key: const Key('account-blocked-riders'),
            icon: Icons.block_outlined,
            title: 'Blocked riders',
            subtitle: _blocked == null ? null : blockedCountLabel(_blocked!),
            onTap: _openBlocked,
          ),
          const Divider(height: AppElevation.hairline, indent: AppSpacing.md, endIndent: AppSpacing.md),
          SettingsRow(
            icon: Icons.delete_outline_rounded,
            title: 'Delete account',
            subtitle: 'Removes your account and data for good',
            danger: true,
            chevron: false,
            onTap: () => widget.onDeleteAccount(context),
          ),
        ],
      ),
    );
  }
}

/// The Settings sheet's "Plans" row: one row when [enabled], none otherwise.
///
/// [enabled] defaults to the compile-time [plansEnabled], which release builds
/// never set, so the row does not exist there. Tests pass it explicitly to
/// cover both states; nothing at runtime can change it.
List<Widget> plansSettingsRows(
  BuildContext context, {
  required VoidCallback onOpen,
  bool enabled = plansEnabled,
}) {
  if (!enabled) return const [];
  return [
    SettingsRow(
      icon: Icons.workspace_premium_rounded,
      title: 'Plans',
      subtitle: 'Compare Free, Ride Pro and Ride Premium',
      onTap: onOpen,
    ),
  ];
}
