import 'package:flutter/foundation.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';
import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import 'package:intl/intl.dart';
import 'edit_post_screen.dart';
import '../widgets/network_image_widget.dart';
import '../widgets/moderation_sheet.dart';
import '../widgets/avatar.dart';
import '../widgets/motion.dart';
import '../widgets/skeleton.dart';

class TimelineScreen extends StatefulWidget {
  const TimelineScreen({super.key});

  @override
  State<TimelineScreen> createState() => TimelineScreenState();
}

// Public alias so GlobalKey<TimelineScreenState> works from main_screen
typedef TimelineScreenState = _TimelineScreenState;

class _TimelineScreenState extends State<TimelineScreen> {
  final ApiService _apiService = ApiService();
  final AuthService _authService = AuthService();
  List<dynamic> _posts = [];
  bool _isLoading = true;
  String _selectedScope = 'Friends';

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

  bool _likedByMe(dynamic post) {
    final likes = post['likes'];
    return _myId != null &&
        likes is List &&
        likes.any((l) => l is Map && l['userId'] == _myId);
  }

  /// Likes or unlikes a post where it sits.
  ///
  /// This used to reload the whole feed after every tap, which blanked the
  /// list to its loading skeleton and threw away the scroll position. Now the
  /// heart flips at once and only that post's likes are replaced with what the
  /// server says; a failed request puts the post back as it was.
  Future<void> _toggleLike(dynamic post) async {
    final id = post['id'];
    final index = _posts.indexWhere((p) => p['id'] == id);
    if (index == -1) return;

    final before = _posts[index];
    final likes = List<dynamic>.from((before['likes'] as List?) ?? const []);
    final myId = _myId;
    if (myId != null) {
      if (_likedByMe(before)) {
        likes.removeWhere((l) => l is Map && l['userId'] == myId);
      } else {
        likes.add({'postId': id, 'userId': myId});
      }
      setState(() => _posts[index] = {...before as Map, 'likes': likes});
    }

    try {
      final res = await _apiService.likePost(id.toString());
      final updated = res.data;
      if (!mounted || updated is! Map || updated['likes'] is! List) return;
      final at = _posts.indexWhere((p) => p['id'] == id);
      if (at != -1) {
        setState(() =>
            _posts[at] = {..._posts[at] as Map, 'likes': updated['likes']});
      }
    } catch (_) {
      if (!mounted) return;
      final at = _posts.indexWhere((p) => p['id'] == id);
      if (at != -1) setState(() => _posts[at] = before);
    }
  }

  /// Called externally (e.g. from MainScreen after a new post is created).
  void refresh() => _loadData();

  /// A pull-to-refresh passes showSkeleton: false so the feed you are looking
  /// at stays on screen while the new one loads. Blanking it to a spinner is
  /// what made a refresh feel like a cold start.
  Future<void> _loadData({bool showSkeleton = true}) async {
    if (showSkeleton) setState(() => _isLoading = true);
    await _fetchPosts();
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _fetchPosts() async {
    try {
      final res = _selectedScope == 'Friends'
          ? await _apiService.getFriendsTimeline()
          : await _apiService.getGlobalTimeline();
      if (mounted) {
        final data = res.data;
        setState(() => _posts = (data is Map ? data['posts'] : data) as List? ?? []);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.c.surface,
      child: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => _loadData(showSkeleton: false),
                color: context.c.brand,
                backgroundColor: context.c.surfaceRaised,
                child: StateSwitcher(
                  child: _isLoading
                      ? const SingleChildScrollView(
                          physics: NeverScrollableScrollPhysics(),
                          child: FeedSkeleton(),
                        )
                      : _posts.isEmpty
                          ? _buildEmpty()
                          : ListView.builder(
                              physics: const BouncingScrollPhysics(),
                              padding: const EdgeInsets.only(bottom: 120),
                              itemCount: _posts.length,
                              itemBuilder: (context, i) => FadeSlideIn(
                                index: i.clamp(0, 6),
                                child: _buildCard(_posts[i], i),
                              ),
                            ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Header ──────────────────────────────────────────────────────────────────

  Widget _buildHeader() {
    return Container(
      color: context.c.surface,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
      child: Row(
        children: [
          Text(
            'Feed',
            style: AppTypography.dmSans(fontSize: 24, fontWeight: FontWeight.w800, color: context.c.ink, letterSpacing: -0.5),
          ),
          const Spacer(),
          // Scope toggle
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: context.c.surfaceSunken,
              borderRadius: BorderRadius.circular(30),
            ),
            child: Row(
              children: ['Friends', 'Discover'].map((s) {
                final active = _selectedScope == s;
                return GestureDetector(
                  onTap: () { setState(() => _selectedScope = s); _loadData(); },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: active ? context.c.brand : Colors.transparent,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(s, style: AppTypography.dmSans(fontSize: 12, fontWeight: FontWeight.w800, color: active ? context.c.onBrand : context.c.ink3)),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Card Router ─────────────────────────────────────────────────────────────

  Widget _buildCard(dynamic post, int index) {
    final hasImage = (post['imageUrl'] != null) || ((post['imageUrls'] as List?)?.isNotEmpty == true);
    final content = (post['content'] ?? '').toString();

    // First post with image → featured style
    if (index == 0 && hasImage) return _buildFeaturedCard(post);
    // Every 3rd post with no image & long text → quote card
    if (index % 3 == 2 && !hasImage && content.length > 60) return _buildQuoteCard(post);
    // Short text-only → private journal style
    if (!hasImage && content.length < 120) return _buildJournalCard(post);
    // Default: regular image post
    return _buildRegularCard(post);
  }

  // ─── Featured card ────────────────────────────────────────────────────────────

  Widget _buildFeaturedCard(dynamic post) {
    final imageUrl = _getImageUrl(post);
    final name = _authorName(post);
    final content = (post['content'] ?? '').toString();

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      decoration: BoxDecoration(
        color: context.c.surfaceRaised,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Hero image with overlay
          Stack(
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                child: imageUrl != null
                    ? SafeNetworkImage(url: imageUrl, height: 260, width: double.infinity, fit: BoxFit.cover)
                    : Container(height: 260, color: context.c.ink3),
              ),
              // Dark gradient
              Positioned(
                bottom: 0, left: 0, right: 0,
                child: Container(
                  height: 150,
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Colors.black.withOpacity(0.75), Colors.transparent],
                    ),
                  ),
                ),
              ),
              // Featured tag + title
              Positioned(
                bottom: 20, left: 20, right: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: context.c.brand, borderRadius: BorderRadius.circular(6)),
                      child: Text('FEATURED JOURNEY', style: AppTypography.dmSans(fontSize: 9, fontWeight: FontWeight.w700, color: context.c.onBrand, letterSpacing: 1.2)),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _postTitle(post),
                      style: AppTypography.dmSans(fontSize: 22, fontWeight: FontWeight.w700, color: context.c.onBrand, letterSpacing: -0.5, height: 1.15),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          // Quote + author
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '"$content"',
                  style: AppTypography.dmSans(fontSize: 13, color: context.c.ink2, height: 1.6, fontStyle: FontStyle.italic),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Avatar(imageUrl: post['author']?['profilePicture']?.toString(), name: name, size: 32),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, style: AppTypography.dmSans(fontWeight: FontWeight.w800, fontSize: 13, color: context.c.ink)),
                          Text(_timeAgo(post['createdAt']), style: AppTypography.dmSans(fontSize: 10, color: context.c.ink3)),
                        ],
                      ),
                    ),
                    _moreBtn(post),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── Regular image card ───────────────────────────────────────────────────────

  Widget _buildRegularCard(dynamic post) {
    final imageUrl = _getImageUrl(post);
    final name = _authorName(post);
    final content = (post['content'] ?? '').toString();
    final likes = (post['likes'] as List?)?.length ?? 0;
    final comments = (post['commentsCount'] ?? 0);

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      decoration: BoxDecoration(
        color: context.c.surfaceRaised,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Author row
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 12, 12),
            child: Row(
              children: [
                Avatar(imageUrl: post['author']?['profilePicture']?.toString(), name: name, size: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: AppTypography.dmSans(fontWeight: FontWeight.w800, fontSize: 14, color: context.c.ink)),
                      Text(_timeAgo(post['createdAt']), style: AppTypography.dmSans(fontSize: 10, color: context.c.ink3)),
                    ],
                  ),
                ),
                _moreBtn(post),
              ],
            ),
          ),
          // Image
          if (imageUrl != null) ...[
            Stack(
              children: [
                ClipRRect(
                  child: SafeNetworkImage(url: imageUrl, height: 220, width: double.infinity, fit: BoxFit.cover),
                ),
                // Category tag
                Positioned(
                  top: 12, right: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: context.c.surfaceRaised.withOpacity(0.9), borderRadius: BorderRadius.circular(12)),
                    child: Text(_categoryTag(post), style: AppTypography.dmSans(fontSize: 9, fontWeight: FontWeight.w700, color: context.c.ink, letterSpacing: 0.8)),
                  ),
                ),
              ],
            ),
          ],
          // Content
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              content,
              style: AppTypography.dmSans(fontSize: 13, color: context.c.ink2, height: 1.55),
            ),
          ),
          // Engagement
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
            child: Row(
              children: [
                IconButton(
                  icon: Icon(
                      _likedByMe(post)
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      size: 20),
                  color: const Color(0xFFE53935),
                  tooltip: _likedByMe(post) ? 'Unlike' : 'Like',
                  onPressed: () => _toggleLike(post),
                  padding: const EdgeInsets.all(8),
                  constraints: const BoxConstraints(),
                ),
                Text('$likes', style: AppTypography.dmSans(fontSize: 12, fontWeight: FontWeight.w700, color: context.c.ink2)),
                const SizedBox(width: 12),
                Icon(Icons.chat_bubble_outline_rounded, size: 18, color: context.c.ink3),
                const SizedBox(width: 4),
                Text('$comments', style: AppTypography.dmSans(fontSize: 12, fontWeight: FontWeight.w700, color: context.c.ink2)),
                const Spacer(),
                IconButton(
                  icon: Icon(Icons.near_me_outlined, size: 20, color: context.c.brand),
                  onPressed: () {},
                  padding: const EdgeInsets.all(8),
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── Quote card ───────────────────────────────────────────────────────────────

  Widget _buildQuoteCard(dynamic post) {
    final name = _authorName(post);
    final content = (post['content'] ?? '').toString();

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(color: context.c.brand, borderRadius: BorderRadius.circular(24)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('"', style: AppTypography.dmSans(fontSize: 72, fontWeight: FontWeight.w700, color: Colors.white.withOpacity(0.4), height: 0.6)),
          const SizedBox(height: 8),
          Text(
            content,
            style: AppTypography.dmSans(fontSize: 20, fontWeight: FontWeight.w800, color: context.c.onBrand, height: 1.35, letterSpacing: -0.3),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Container(
                width: 36, height: 36,
                decoration: BoxDecoration(color: context.c.surfaceRaised.withOpacity(0.2), shape: BoxShape.circle),
                child: Center(child: Text(name[0], style: AppTypography.dmSans(fontWeight: FontWeight.w700, color: context.c.onBrand, fontSize: 16))),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: AppTypography.dmSans(fontSize: 13, fontWeight: FontWeight.w800, color: context.c.onBrand)),
                    Text('THOUGHT LEADER', style: AppTypography.dmSans(fontSize: 9, fontWeight: FontWeight.w700, color: Colors.white70, letterSpacing: 1.0)),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () {},
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: context.c.surfaceRaised.withOpacity(0.2), borderRadius: BorderRadius.circular(10)),
                  child: const Icon(Icons.ios_share_rounded, size: 18, color: Colors.white),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Journal / text-only card ─────────────────────────────────────────────────

  Widget _buildJournalCard(dynamic post) {
    final name = _authorName(post);
    final content = (post['content'] ?? '').toString();
    final likes = (post['likes'] as List?)?.length ?? 0;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.c.surfaceRaised,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Avatar(imageUrl: post['author']?['profilePicture']?.toString(), name: name, size: 32),
              const SizedBox(width: 8),
              Text(name, style: AppTypography.dmSans(fontWeight: FontWeight.w700, fontSize: 13, color: context.c.ink)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: context.c.brand.withOpacity(0.10), borderRadius: BorderRadius.circular(8)),
                child: Text('PRIVATE JOURNAL', style: AppTypography.dmSans(fontSize: 8, fontWeight: FontWeight.w700, color: context.c.brand, letterSpacing: 0.8)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            _postTitle(post),
            style: AppTypography.dmSans(fontSize: 17, fontWeight: FontWeight.w700, color: context.c.ink, height: 1.2),
          ),
          const SizedBox(height: 8),
          Text(
            content,
            style: AppTypography.dmSans(fontSize: 13, color: context.c.ink2, height: 1.6),
          ),
          const SizedBox(height: 14),
          // This row used to lead with a "READ FULL STORY" link that liked the
          // post instead: the card already shows the whole text, so there was
          // no story to open, and the heart beside it could not be tapped.
          // The heart is now the like button, as on the photo cards.
          Row(
            children: [
              IconButton(
                icon: Icon(
                    _likedByMe(post)
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    size: 20),
                color: const Color(0xFFE53935),
                tooltip: _likedByMe(post) ? 'Unlike' : 'Like',
                onPressed: () => _toggleLike(post),
                padding: const EdgeInsets.all(8),
                constraints: const BoxConstraints(),
              ),
              Text('$likes', style: AppTypography.dmSans(fontSize: 12, color: context.c.ink2, fontWeight: FontWeight.w700)),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Helpers ──────────────────────────────────────────────────────────────────

  Widget _moreBtn(dynamic post) {
    return GestureDetector(
      onTap: () => _showPostOptions(post),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: Colors.grey[50], shape: BoxShape.circle),
        child: Icon(Icons.more_horiz_rounded, color: context.c.ink3, size: 18),
      ),
    );
  }

  String? _getImageUrl(dynamic post) {
    final single = post['imageUrl'];
    if (single != null && single.toString().isNotEmpty) return ApiService.getFullImageUrl(single.toString());
    final urls = post['imageUrls'] as List?;
    if (urls != null && urls.isNotEmpty) return ApiService.getFullImageUrl(urls[0].toString());
    return null;
  }

  String _authorName(dynamic post) {
    final a = post['author'];
    if (a == null) return 'Unknown';
    if (a['name'] != null && (a['name'] as String).isNotEmpty) return a['name'];
    final first = a['firstName'] ?? '';
    final last = a['lastName'] ?? '';
    return '$first $last'.trim().isNotEmpty ? '$first $last'.trim() : 'User';
  }

  String _postTitle(dynamic post) {
    final content = (post['content'] ?? '').toString();
    // Use first line (or first sentence) as title
    final firstLine = content.split('\n').first;
    return firstLine;
  }

  String _categoryTag(dynamic post) {
    final content = (post['content'] ?? '').toString().toLowerCase();
    if (content.contains('mountain') || content.contains('alpine') || content.contains('peak')) return 'ALPINE';
    if (content.contains('beach') || content.contains('ocean') || content.contains('sea')) return 'COASTAL';
    if (content.contains('city') || content.contains('urban')) return 'URBAN';
    if (content.contains('forest') || content.contains('jungle')) return 'FOREST';
    return 'JOURNEY';
  }

  String _timeAgo(dynamic raw) {
    if (raw == null) return '';
    try {
      var dt = DateTime.parse(raw.toString());
      // Server sends UTC timestamps; if no 'Z' suffix Dart treats as local — force UTC
      if (!raw.toString().endsWith('Z') && !raw.toString().contains('+')) {
        dt = DateTime.utc(dt.year, dt.month, dt.day, dt.hour, dt.minute, dt.second, dt.millisecond);
      }
      final diff = DateTime.now().difference(dt.toLocal());
      if (diff.isNegative) return 'just now';
      if (diff.inSeconds < 60) return 'just now';
      if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
      if (diff.inHours < 24) return '${diff.inHours}h ago';
      if (diff.inDays < 7) return '${diff.inDays}d ago';
      return DateFormat('MMM d').format(dt.toLocal());
    } catch (_) { return ''; }
  }

  Widget _buildEmpty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: context.c.brand.withOpacity(0.10), shape: BoxShape.circle),
              child: Icon(Icons.photo_library_outlined, size: 48, color: context.c.brand),
            ),
            const SizedBox(height: 20),
            Text('Your feed is empty', style: AppTypography.dmSans(fontSize: 18, fontWeight: FontWeight.w800, color: context.c.ink)),
            const SizedBox(height: 8),
            Text('Share your traveler moments to inspire others', style: AppTypography.dmSans(fontSize: 13, color: context.c.ink3), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Future<void> _showPostOptions(dynamic post) async {
    final myId = await _authService.getCurrentUserId();
    final authorId = post['author']?['id'] ?? post['authorId'];
    final isMyPost = myId != null && myId == authorId;

    if (!mounted) return;

    if (isMyPost) {
      // Own post: edit / delete
      showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (_) => Container(
          margin: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: context.c.surfaceRaised, borderRadius: BorderRadius.circular(24)),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 12),
                Container(width: 40, height: 4, decoration: BoxDecoration(color: context.c.ink3, borderRadius: BorderRadius.circular(2))),
                const SizedBox(height: 12),
                ListTile(
                  leading: Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: Colors.grey[50], borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.edit_rounded, size: 20)),
                  title: Text('Edit Post', style: AppTypography.dmSans(fontWeight: FontWeight.w700)),
                  onTap: () async {
                    Navigator.pop(context);
                    final result = await Navigator.push(context, fadeThroughRoute(EditPostScreen(post: post)));
                    if (result == true) _loadData();
                  },
                ),
                ListTile(
                  leading: Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: Colors.red.withOpacity(0.08), borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.delete_outline_rounded, color: Colors.red, size: 20)),
                  title: Text('Delete Post', style: AppTypography.dmSans(fontWeight: FontWeight.w700, color: Colors.red)),
                  onTap: () async {
                    Navigator.pop(context);
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (_) => AlertDialog(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                        title: Text('Delete Post?', style: AppTypography.dmSans(fontWeight: FontWeight.w800)),
                        content: Text('This action cannot be undone.', style: AppTypography.dmSans()),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context, false), child: Text('Cancel', style: AppTypography.dmSans(fontWeight: FontWeight.w700))),
                          TextButton(onPressed: () => Navigator.pop(context, true), child: Text('Delete', style: AppTypography.dmSans(color: Colors.red, fontWeight: FontWeight.w800))),
                        ],
                      ),
                    );
                    if (confirmed == true) {
                      try { await ApiService().deletePost(post['id']); _loadData(); } catch (_) {}
                    }
                  },
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      );
    } else {
      // Someone else's post: report / mute / block
      final authorName = _authorName(post);
      if (!mounted) return;
      await showModerationSheet(
        context,
        targetUserId: authorId ?? '',
        postId: post['id'],
        targetName: authorName,
        onActionDone: _loadData,
      );
    }
  }
}
