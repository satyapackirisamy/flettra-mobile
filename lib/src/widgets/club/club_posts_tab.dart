import 'package:flutter/material.dart';

import '../../screens/create_post_screen.dart';
import '../../screens/post_detail_screen.dart';
import '../../screens/rider_profile_screen.dart';
import '../../services/api_clubs.dart';
import '../../services/api_service.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/club.dart';
import '../../utils/post_format.dart';
import '../../utils/user_display.dart';
import '../avatar.dart';
import '../motion.dart';
import '../post_card.dart';
import '../skeleton.dart';
import 'club_post_options.dart';

/// The "Posts" tab of a club's page.
///
/// A club's posts are ordinary posts that live on the club's page and
/// nowhere else: pinned ones first, then newest first. Members write, like
/// and comment; an open club's posts can be read by anyone, a private club's
/// by its members only.
class ClubPostsTab extends StatefulWidget {
  const ClubPostsTab({
    super.key,
    required this.club,
    required this.myId,
    this.me,
  });

  final Club club;
  final String? myId;

  /// The signed-in rider, for the picture on the "Write to the club" row.
  final Map<String, dynamic>? me;

  /// What someone outside a private club reads in place of the posts.
  static const String membersOnly =
      "Only members see this club's posts and rides.";

  /// What a member reads where the composer would be, when only admins post.
  static const String adminsPost = 'Only admins post in this club.';

  static const Key composerKey = ValueKey('club-write');

  @override
  State<ClubPostsTab> createState() => _ClubPostsTabState();
}

class _ClubPostsTabState extends State<ClubPostsTab>
    with AutomaticKeepAliveClientMixin {
  static const int _pageSize = 10;

  final ApiService _api = ApiService();
  List<Map<String, dynamic>> _posts = [];
  bool _loading = true;
  bool _failed = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _page = 1;
  int _generation = 0;

  // The list stays put while another tab shows.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    if (widget.club.openToRead) {
      _load();
    } else {
      _loading = false;
    }
  }

  @override
  void didUpdateWidget(ClubPostsTab old) {
    super.didUpdateWidget(old);
    // Just joined, or the club was opened up: the posts can now be read.
    if (!old.club.openToRead && widget.club.openToRead) _load();
  }

  Future<List<Map<String, dynamic>>> _fetch(int page) async {
    final res = await _api.clubPosts(widget.club.id, page: page, limit: _pageSize);
    final data = res.data;
    final list = (data is Map ? data['posts'] : data) as List? ?? const [];
    return [
      for (final item in list)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  Future<void> _load({bool quiet = false}) async {
    final generation = ++_generation;
    if (!quiet && mounted) setState(() => _loading = true);
    try {
      final posts = await _fetch(1);
      if (!mounted || generation != _generation) return;
      setState(() {
        _posts = posts;
        _page = 1;
        _hasMore = posts.length >= _pageSize;
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _failed = _posts.isEmpty;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _loading) return;
    final generation = _generation;
    setState(() => _loadingMore = true);
    try {
      final next = await _fetch(_page + 1);
      if (!mounted || generation != _generation) return;
      final known = _posts.map((p) => p['id']).toSet();
      setState(() {
        _posts = [..._posts, ...next.where((p) => !known.contains(p['id']))];
        _page += 1;
        _hasMore = next.length >= _pageSize;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _loadingMore = false);
      }
    }
  }

  void _replace(Map<String, dynamic> post) {
    final at = _posts.indexWhere((p) => p['id'] == post['id']);
    if (at == -1 || !mounted) return;
    setState(() => _posts[at] = post);
  }

  void _remove(Object? id) {
    if (!mounted) return;
    setState(() => _posts.removeWhere((p) => p['id'] == id));
  }

  Future<void> _toggleLike(Map<String, dynamic> post) async {
    final myId = widget.myId;
    // Liking is for the club's members; the server says the same.
    if (myId == null || !widget.club.isMember) return;
    final id = post['id'];
    _replace(postWithLikeToggled(post, myId));
    try {
      final res = await _api.likePost(id.toString());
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
        focusComposer: comment && widget.club.isMember,
        onChanged: _replace,
        onDeleted: () => _remove(post['id']),
      )),
    );
  }

  void _openAuthor(Map<String, dynamic> post) {
    final author = post['author'];
    final id = (author is Map ? author['id'] : post['authorId'])?.toString();
    if (id == null || id.isEmpty || id == widget.myId) return;
    Navigator.push(
      context,
      fadeThroughRoute(
          RiderProfileScreen(userId: id, knownName: userName(author))),
    );
  }

  Future<void> _write() async {
    final posted = await Navigator.push<dynamic>(
      context,
      slideUpRoute(CreatePostScreen(
        currentUser: widget.me,
        clubId: widget.club.id,
        clubName: widget.club.name,
      )),
    );
    if (posted == true) _load(quiet: true);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.c;
    final club = widget.club;

    if (!club.openToRead) {
      return _Note(icon: Icons.lock_outline_rounded, text: ClubPostsTab.membersOnly);
    }
    if (_loading) {
      return const SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        child: FeedSkeleton(),
      );
    }

    final top = <Widget>[
      if (club.canPost)
        _WriteRow(me: widget.me, onTap: _write)
      else if (club.isMember)
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
          child: Text(ClubPostsTab.adminsPost,
              style: AppTypography.footnote.copyWith(color: c.ink3)),
        ),
    ];

    return RouteRefresh(
      onRefresh: () => _load(quiet: true),
      color: c.brand,
      backgroundColor: c.surfaceRaised,
      child: NotificationListener<ScrollNotification>(
        onNotification: (scroll) {
          if (scroll.metrics.axis == Axis.vertical &&
              scroll.metrics.extentAfter < 600) {
            _loadMore();
          }
          return false;
        },
        child: ListView(
          physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics()),
          padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: 120),
          children: [
            ...top,
            if (_posts.isEmpty)
              _Note(
                icon: _failed ? Icons.cloud_off_rounded : Icons.forum_outlined,
                text: _failed
                    ? "Couldn't load the club's posts. Pull down to try again."
                    : club.canPost
                        ? 'No posts yet. Be the first to write to the club.'
                        : 'No posts yet.',
              )
            else
              for (final (i, post) in _posts.indexed)
                FadeSlideIn(
                  key: ValueKey(post['id']),
                  index: i.clamp(0, 6),
                  child: _card(c, post),
                ),
            if (_loadingMore)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: c.ink3),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// One post as a card of its own, as the club page draws them.
  Widget _card(FlettraColors c, Map<String, dynamic> post) {
    final club = widget.club;
    final author = post['author'];
    final authorId = author is Map ? author['id'] : post['authorId'];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Container(
          margin: const EdgeInsets.fromLTRB(
              AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            borderRadius: AppRadius.cardR,
            border: Border.all(color: c.rule),
          ),
          child: PostCard(
            post: post,
            myId: widget.myId,
            banner: post['pinnedAt'] != null ? 'Pinned by an admin' : null,
            authorBadge: clubBadgeFor(club, authorId),
            timeBelowName: true,
            showShare: false,
            onOpen: () => _open(post),
            onLike: () => _toggleLike(post),
            onComment: () => _open(post, comment: true),
            onAuthorTap: () => _openAuthor(post),
            onMore: () => showClubPostOptions(
              context,
              post: post,
              myId: widget.myId,
              canManage: club.canManage,
              onChanged: () => _load(quiet: true),
              onRemoved: () => _remove(post['id']),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Write to the club": the rider's picture, the words and a photo glyph, as
/// one row that opens the post composer.
class _WriteRow extends StatelessWidget {
  const _WriteRow({required this.me, required this.onTap});

  final Map<String, dynamic>? me;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
      child: Semantics(
        button: true,
        label: 'Write to the club',
        excludeSemantics: true,
        child: Pressable(
          key: ClubPostsTab.composerKey,
          onTap: onTap,
          scale: 0.985,
          child: Container(
            constraints: const BoxConstraints(minHeight: AppTouch.min + 8),
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
            decoration: BoxDecoration(
              color: c.surfaceRaised,
              borderRadius: AppRadius.cardR,
              border: Border.all(color: c.rule),
            ),
            child: Row(
              children: [
                Avatar(imageUrl: userPicture(me), name: me == null ? null : userName(me), size: 32),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text('Write to the club',
                      style: AppTypography.body.copyWith(color: c.ink3)),
                ),
                Icon(Icons.image_outlined, size: 20, color: c.ink2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl, AppSpacing.xxl, AppSpacing.xl, AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 28, color: c.ink3),
          const SizedBox(height: AppSpacing.sm),
          Text(text,
              textAlign: TextAlign.center,
              style: AppTypography.callout.copyWith(color: c.ink2)),
        ],
      ),
    );
  }
}
