import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/post_format.dart';
import '../utils/share_sheet.dart';
import '../utils/user_display.dart';
import '../widgets/messages_button.dart';
import '../widgets/motion.dart';
import '../widgets/post_card.dart';
import '../widgets/post_options.dart';
import '../widgets/skeleton.dart';
import 'post_detail_screen.dart';
import 'rider_profile_screen.dart';

class TimelineScreen extends StatefulWidget {
  const TimelineScreen({super.key});

  @override
  State<TimelineScreen> createState() => TimelineScreenState();
}

// Public alias so GlobalKey<TimelineScreenState> works from main_screen
typedef TimelineScreenState = _TimelineScreenState;

/// The Feed tab: posts from your buddies, or from everyone under Discover.
///
/// Every post is drawn by [PostCard], one row after another with a hairline
/// between them. The feed used to choose between four card styles by a post's
/// position and length, which is why the same post could look like a magazine
/// cover one day and a sticky note the next.
///
/// It loads ten posts at a time and fetches the next ten as the end of the
/// list comes near. It used to stop at the first ten for good.
class _TimelineScreenState extends State<TimelineScreen> {
  static const int _pageSize = 10;
  static const List<String> _scopes = ['Friends', 'Discover'];

  final ApiService _apiService = ApiService();
  final AuthService _authService = AuthService();

  List<Map<String, dynamic>> _posts = [];
  bool _isLoading = true;
  bool _failed = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _page = 1;
  String _selectedScope = 'Friends';

  /// Counts loads, so an answer for a scope the reader has since left is
  /// dropped instead of replacing the list they are looking at.
  int _generation = 0;

  /// Who is signed in, so a post can show whether *you* have liked it.
  String? _myId;

  @override
  void initState() {
    super.initState();
    _loadData();
    _authService.getCurrentUserId().then((id) {
      if (mounted) setState(() => _myId = id);
    });
  }

  // ─── Loading ───────────────────────────────────────────────────────────────

  /// Called externally (e.g. from MainScreen after a new post is created).
  void refresh() => _loadData(showSkeleton: false);

  Future<List<Map<String, dynamic>>> _fetchPage(int page) async {
    final res = _selectedScope == 'Friends'
        ? await _apiService.getFriendsTimeline(page: page, limit: _pageSize)
        : await _apiService.getGlobalTimeline(page: page, limit: _pageSize);
    final data = res.data;
    final list = (data is Map ? data['posts'] : data) as List? ?? const [];
    return [
      for (final item in list)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  /// A pull-to-refresh passes showSkeleton: false so the feed you are looking
  /// at stays on screen while the new one loads. Blanking it to a spinner is
  /// what made a refresh feel like a cold start.
  Future<void> _loadData({bool showSkeleton = true}) async {
    final generation = ++_generation;
    if (showSkeleton && mounted) setState(() => _isLoading = true);
    try {
      final posts = await _fetchPage(1);
      if (!mounted || generation != _generation) return;
      setState(() {
        _posts = posts;
        _page = 1;
        _hasMore = posts.length >= _pageSize;
        _isLoading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _isLoading = false;
        // Only an empty screen needs to say so; a feed already showing stays.
        _failed = _posts.isEmpty;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _isLoading) return;
    final generation = _generation;
    setState(() => _loadingMore = true);
    try {
      final next = await _fetchPage(_page + 1);
      if (!mounted || generation != _generation) return;
      // A post written since the first page was loaded pushes everything down
      // by one, so the next page can start with a post already on screen.
      final known = _posts.map((p) => p['id']).toSet();
      setState(() {
        _posts = [..._posts, ...next.where((p) => !known.contains(p['id']))];
        _page += 1;
        _hasMore = next.length >= _pageSize;
        _loadingMore = false;
      });
    } catch (_) {
      // Left as it was: scrolling again retries.
      if (mounted && generation == _generation) {
        setState(() => _loadingMore = false);
      }
    }
  }

  void _selectScope(String scope) {
    if (scope == _selectedScope) return;
    setState(() {
      _selectedScope = scope;
      _posts = [];
    });
    _loadData();
  }

  // ─── Changes to one post ───────────────────────────────────────────────────

  void _replace(Map<String, dynamic> post) {
    final at = _posts.indexWhere((p) => p['id'] == post['id']);
    if (at == -1 || !mounted) return;
    setState(() => _posts[at] = post);
  }

  void _remove(Object? id) {
    if (!mounted) return;
    setState(() => _posts.removeWhere((p) => p['id'] == id));
  }

  /// Likes or unlikes a post where it sits.
  ///
  /// The heart flips at once and only that post's likes are replaced with what
  /// the server says; a failed request puts the post back as it was. Nothing
  /// else in the list reloads, so the scroll position is kept.
  Future<void> _toggleLike(Map<String, dynamic> post) async {
    final myId = _myId;
    if (myId == null) return;
    final id = post['id'];
    _replace(postWithLikeToggled(post, myId));
    try {
      final res = await _apiService.likePost(id.toString());
      final updated = res.data;
      if (!mounted || updated is! Map || updated['likes'] is! List) return;
      final at = _posts.indexWhere((p) => p['id'] == id);
      if (at != -1) _replace({..._posts[at], 'likes': updated['likes']});
    } catch (_) {
      _replace(post);
    }
  }

  void _open(Map<String, dynamic> post, {bool comment = false}) {
    Navigator.push(
      context,
      fadeThroughRoute(PostDetailScreen(
        post: post,
        focusComposer: comment,
        onChanged: _replace,
        onDeleted: () => _remove(post['id']),
      )),
    );
  }

  void _openAuthor(Map<String, dynamic> post) {
    final author = post['author'];
    final id = (author is Map ? author['id'] : post['authorId'])?.toString();
    if (id == null || id.isEmpty || id == _myId) return;
    Navigator.push(
      context,
      fadeThroughRoute(
          RiderProfileScreen(userId: id, knownName: userName(author))),
    );
  }

  // ─── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ColoredBox(
      color: c.surface,
      child: SafeArea(
        child: Column(
          children: [
            _buildHeader(c),
            Divider(height: 1, color: c.rule),
            Expanded(
              child: RouteRefresh(
                onRefresh: () => _loadData(showSkeleton: false),
                color: c.brand,
                backgroundColor: c.surfaceRaised,
                child: StateSwitcher(
                  child: _isLoading
                      ? const SingleChildScrollView(
                          key: ValueKey('loading'),
                          physics: NeverScrollableScrollPhysics(),
                          child: FeedSkeleton(),
                        )
                      : _posts.isEmpty
                          ? _buildEmpty(c)
                          : _buildList(c),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList(FlettraColors c) {
    // Listens to the list's own scrolling rather than holding a controller:
    // while two lists cross-fade, a shared controller would be attached twice.
    return NotificationListener<ScrollNotification>(
      key: ValueKey('posts-$_selectedScope'),
      onNotification: (scroll) {
        // Start early, so the next posts are there before the last is reached.
        if (scroll.metrics.axis == Axis.vertical &&
            scroll.metrics.extentAfter < 600) {
          _loadMore();
        }
        return false;
      },
      child: ListView.builder(
        physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics()),
        padding: const EdgeInsets.only(bottom: 120),
        itemCount: _posts.length + 1,
        itemBuilder: (context, i) {
          if (i == _posts.length) return _buildFooter(c);
          final post = _posts[i];
          return FadeSlideIn(
            key: ValueKey(post['id']),
            index: i.clamp(0, 6),
            // On a tablet, or a phone on its side, the feed stays one readable
            // column in the middle instead of stretching to both edges.
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Column(
                  children: [
                    PostCard(
                      post: post,
                      myId: _myId,
                      onOpen: () => _open(post),
                      onLike: () => _toggleLike(post),
                      onComment: () => _open(post, comment: true),
                      onShare: (origin) => sharePost(context, post, origin),
                      onAuthorTap: () => _openAuthor(post),
                      onMore: () => showPostOptions(
                        context,
                        post: post,
                        myId: _myId,
                        onEdited: () => _loadData(showSkeleton: false),
                        onDeleted: () => _remove(post['id']),
                        onModerated: () => _loadData(showSkeleton: false),
                      ),
                    ),
                    Divider(height: 1, color: c.rule),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFooter(FlettraColors c) {
    if (_loadingMore) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2, color: c.brand),
          ),
        ),
      );
    }
    if (_hasMore) return const SizedBox(height: AppSpacing.xl);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Text(
        "You're all caught up",
        textAlign: TextAlign.center,
        style: AppTypography.callout.copyWith(color: c.ink3),
      ),
    );
  }

  Widget _buildHeader(FlettraColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xs),
      child: Row(
        children: [
          Text('Feed', style: AppTypography.display.copyWith(color: c.ink)),
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
                color: c.surfaceSunken, borderRadius: AppRadius.pillR),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final scope in _scopes) _buildScope(scope, c),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xxs),
          const MessagesButton(),
        ],
      ),
    );
  }

  Widget _buildScope(String scope, FlettraColors c) {
    final active = _selectedScope == scope;
    return Semantics(
      button: true,
      selected: active,
      label: scope,
      excludeSemantics: true,
      child: Pressable(
        onTap: () => _selectScope(scope),
        child: AnimatedContainer(
          duration:
              prefersReducedMotion(context) ? Duration.zero : AppDuration.base,
          constraints: const BoxConstraints(minHeight: 38),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          decoration: BoxDecoration(
            color: active ? c.brand : c.surfaceSunken,
            borderRadius: AppRadius.pillR,
          ),
          child: Text(
            scope,
            style: AppTypography.footnote.copyWith(
              color: active ? c.onBrand : c.ink2,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty(FlettraColors c) {
    final friends = _selectedScope == 'Friends';
    final title = _failed
        ? "Couldn't load the feed"
        : friends
            ? 'Nothing from your buddies yet'
            : 'Be the first to post';
    final body = _failed
        ? 'Check your connection and pull down to try again.'
        : friends
            ? 'Posts from riders you add as buddies show up here. Discover has posts from everyone.'
            : 'Share a ride, a photo or a tip with the + button.';

    // Scrollable, so pull-to-refresh still works with nothing in the list.
    return ListView(
      key: ValueKey('empty-$_selectedScope-$_failed'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl, AppSpacing.xxxl, AppSpacing.xl, 120),
      children: [
        Icon(_failed ? Icons.cloud_off_rounded : Icons.photo_library_outlined,
            size: 48, color: c.ink3),
        const SizedBox(height: AppSpacing.md),
        Text(title,
            textAlign: TextAlign.center,
            style: AppTypography.title.copyWith(color: c.ink)),
        const SizedBox(height: AppSpacing.xs),
        Text(body,
            textAlign: TextAlign.center,
            style: AppTypography.body.copyWith(color: c.ink2)),
        if (!_failed && friends) ...[
          const SizedBox(height: AppSpacing.lg),
          Center(
            child: FilledButton(
              onPressed: () => _selectScope('Discover'),
              child: const Text('Open Discover'),
            ),
          ),
        ],
      ],
    );
  }
}
