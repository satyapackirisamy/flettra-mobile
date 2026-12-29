import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
// ignore: library_prefixes
import 'package:socket_io_client/socket_io_client.dart' as IO;

import '../services/api_service.dart';
import '../services/live_socket.dart';
import '../services/auth_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/mentions.dart';
import '../utils/post_format.dart';
import '../utils/share_sheet.dart';
import '../utils/snackbar_helper.dart';
import '../utils/user_display.dart';
import '../widgets/avatar.dart';
import '../widgets/chat_composer.dart';
import '../widgets/mention_text.dart';
import '../widgets/moderation_sheet.dart';
import '../widgets/motion.dart';
import '../widgets/post_card.dart';
import '../widgets/post_options.dart';
import '../widgets/skeleton.dart';
import 'photo_viewer_screen.dart';
import 'rider_profile_screen.dart';
import '../services/usage_data.dart';

/// One post, opened: all of its text, its photos, and its comments.
///
/// Reached by tapping a post or its comment icon in the feed, and from a
/// "commented on your post" notification, which only knows the post's id.
///
/// Comments stay current while the screen is open. The server announces
/// "this post's comments changed" over the same socket chat uses, and the list
/// is fetched again; the announcement itself carries no comment text.
class PostDetailScreen extends StatefulWidget {
  const PostDetailScreen({
    super.key,
    this.post,
    this.postId,
    this.focusComposer = false,
    this.onChanged,
    this.onDeleted,
  }) : assert(post != null || postId != null);

  /// The post as the feed already has it, so it shows without a wait.
  final Map<String, dynamic>? post;

  /// Used when only the id is known, such as from a notification.
  final String? postId;

  /// Opens with the keyboard up: the comment icon was tapped, not the post.
  final bool focusComposer;

  /// Likes or the comment count changed, so the feed row can match.
  final ValueChanged<Map<String, dynamic>>? onChanged;
  final VoidCallback? onDeleted;

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  static const int _maxComment = 500;

  final ApiService _api = ApiService();
  final MentionTextController _input = MentionTextController();
  late final MentionTypeahead _typeahead =
      MentionTypeahead(controller: _input, load: _loadPeople, maxLength: _maxComment);
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scroll = ScrollController();

  late final String _postId = widget.postId ?? '${widget.post!['id']}';
  Map<String, dynamic>? _post;
  String? _myId;
  List<dynamic> _comments = const [];
  bool _loadingComments = true;
  bool _commentsFailed = false;
  bool _gone = false;
  bool _sending = false;
  LiveSocket? _live;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.postDetail);
    _post = widget.post;
    _typeahead.addListener(_onSuggestions);
    AuthService().getCurrentUserId().then((id) {
      if (mounted) setState(() => _myId = id);
    });
    if (_post == null) _loadPost();
    _loadComments();
    _listen();
    if (widget.focusComposer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _inputFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _live?.socket.emit('leavePost', _postId);
    _live?.close();
    _typeahead
      ..removeListener(_onSuggestions)
      ..dispose();
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ─── Loading ───────────────────────────────────────────────────────────────

  Future<void> _loadPost() async {
    try {
      final res = await _api.getPost(_postId);
      if (!mounted || res.data is! Map) return;
      setState(() => _post = Map<String, dynamic>.from(res.data as Map));
    } on DioException catch (e) {
      // Deleted, hidden after a report, or from someone who has blocked you:
      // the server answers "not found" for all three.
      if (mounted && e.response?.statusCode == 404)
        setState(() => _gone = true);
    } catch (_) {}
  }

  Future<void> _loadComments() async {
    try {
      final res = await _api.getPostComments(_postId);
      if (!mounted) return;
      final list = res.data is List ? res.data as List : const [];
      setState(() {
        _comments = list;
        _loadingComments = false;
        _commentsFailed = false;
      });
      _setCommentCount(list.length);
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingComments = false;
        _commentsFailed = _comments.isEmpty;
        if (e.response?.statusCode == 404) _gone = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingComments = false);
    }
  }

  Future<void> _refresh() => Future.wait([_loadPost(), _loadComments()]);

  /// A socket of its own that follows just this post, the way the chat list
  /// follows the member's conversations.
  Future<void> _listen() async {
    final live = await LiveSocket.open();
    if (live == null) return;
    if (!mounted) {
      live.close();
      return;
    }
    final socket = live.socket;
    var connectedBefore = false;
    socket.onConnect((_) {
      socket.emit('joinPost', _postId);
      // Back after a drop: anything said in the gap was missed.
      if (connectedBefore && mounted) _loadComments();
      connectedBefore = true;
    });
    socket.on('postCommentsChanged', (_) {
      // Several comments in a burst should cost one reload, not one each.
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 300), () {
        if (mounted) _loadComments();
      });
    });
    live.start();
    _live = live;
  }

  // ─── Mentions ──────────────────────────────────────────────────────────────

  void _onSuggestions() {
    if (mounted) setState(() {});
  }

  /// Who a comment can mention: the post's author, whoever has commented,
  /// and the rider's buddies, once each and never the rider themself.
  Future<List<MentionCandidate>> _loadPeople() async {
    // Without knowing who is signed in, they could be offered themself; ask
    // again, and if still unknown, offer nobody this time.
    final myId = _myId ?? await AuthService().getCurrentUserId();
    if (myId == null || myId.isEmpty) throw StateError('signed-in rider unknown');
    _myId ??= myId;
    final people = <MentionCandidate>[];
    void add(dynamic user) {
      if (user is! Map) return;
      final id = user['id']?.toString() ?? '';
      if (id.isEmpty || id == myId || people.any((p) => p.id == id)) return;
      final name = userName(user, fallback: '');
      if (name.isEmpty) return;
      people.add(MentionCandidate(id: id, name: name, picture: userPicture(user)));
    }

    add(_post?['author']);
    for (final comment in _comments) {
      if (comment is Map) add(comment['author']);
    }
    try {
      final res = await _api.getBuddies();
      final buddies = res.data;
      if (buddies is List) buddies.forEach(add);
    } catch (_) {
      // The people already on the page are still worth offering.
    }
    return people;
  }

  // ─── Changes ───────────────────────────────────────────────────────────────

  void _setPost(Map<String, dynamic> post) {
    setState(() => _post = post);
    widget.onChanged?.call(post);
  }

  void _setCommentCount(int count) {
    final post = _post;
    if (post == null || postCommentCount(post) == count) return;
    _setPost({...post, 'commentsCount': count});
  }

  Future<void> _toggleLike() async {
    final before = _post;
    final myId = _myId;
    if (before == null || myId == null) return;
    _setPost(postWithLikeToggled(before, myId));
    try {
      final res = await _api.likePost(_postId);
      final updated = res.data;
      if (!mounted || updated is! Map || updated['likes'] is! List) return;
      _setPost({...?_post, 'likes': updated['likes']});
    } catch (_) {
      if (mounted) _setPost(before);
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final mentions = [for (final m in _input.mentions) m.toJson()];
      final res = await _api.addPostCommentWithMentions(_postId, text, mentions);
      if (!mounted) return;
      final comment = res.data;
      _input.reset();
      setState(() {
        _sending = false;
        // The live update may already have brought it in.
        if (comment is Map && !_comments.any((c) => c['id'] == comment['id'])) {
          _comments = [..._comments, comment];
        }
      });
      _setCommentCount(_comments.length);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: prefersReducedMotion(context)
              ? const Duration(milliseconds: 1)
              : AppDuration.slow,
          curve: Curves.easeOut,
        );
      });
    } catch (_) {
      if (!mounted) return;
      // The text stays in the field so it can be sent again.
      setState(() => _sending = false);
      showError(context, "Couldn't post your comment. Try again.");
    }
  }

  Future<void> _commentOptions(dynamic comment) async {
    final author = comment['author'];
    final authorId =
        '${comment['authorId'] ?? (author is Map ? author['id'] : '')}';
    final postAuthorId =
        '${_post?['authorId'] ?? _post?['author']?['id'] ?? ''}';
    final mine = _myId != null && authorId == _myId;
    final myPost = _myId != null && postAuthorId == _myId;

    if (!mine && !myPost) {
      await showModerationSheet(
        context,
        targetUserId: authorId,
        targetName: userName(author),
        onActionDone: _loadComments,
      );
      return;
    }

    final delete = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: context.c.surfaceRaised,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetR),
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.delete_outline_rounded, color: sheet.c.bad),
              title: Text('Delete comment',
                  style: AppTypography.bodyStrong.copyWith(color: sheet.c.bad)),
              onTap: () => Navigator.pop(sheet, true),
            ),
            if (!mine)
              ListTile(
                leading: Icon(Icons.shield_outlined, color: sheet.c.ink),
                title: Text('Mute or block ${userName(author)}',
                    style:
                        AppTypography.bodyStrong.copyWith(color: sheet.c.ink)),
                onTap: () => Navigator.pop(sheet, false),
              ),
            const SizedBox(height: AppSpacing.xs),
          ],
        ),
      ),
    );
    if (delete == null || !mounted) return;

    if (!delete) {
      await showModerationSheet(
        context,
        targetUserId: authorId,
        targetName: userName(author),
        onActionDone: _loadComments,
      );
      return;
    }

    final before = _comments;
    setState(() =>
        _comments = _comments.where((c) => c['id'] != comment['id']).toList());
    _setCommentCount(_comments.length);
    try {
      await _api.deletePostComment(_postId, '${comment['id']}');
    } catch (_) {
      if (!mounted) return;
      setState(() => _comments = before);
      _setCommentCount(before.length);
      showError(context, "Couldn't delete the comment. Try again.");
    }
  }

  void _openAuthor(dynamic user) {
    final id = user is Map ? user['id']?.toString() : null;
    if (id == null || id.isEmpty || id == _myId) return;
    Navigator.push(
      context,
      fadeThroughRoute(
          RiderProfileScreen(userId: id, knownName: userName(user))),
    );
  }

  void _openPhotos(int index) {
    final urls = postImagePaths(_post)
        .map(ApiService.getFullImageUrl)
        .where((u) => u.isNotEmpty)
        .toList();
    if (urls.isEmpty) return;
    final id = _post?['id'];
    Navigator.push(
        context,
        fadeThroughRoute(PhotoViewerScreen(
          urls: urls,
          initialIndex: index,
          heroTags: id == null
              ? null
              : [for (var i = 0; i < urls.length; i++) postPhotoHeroTag(id, i)],
        )));
  }

  // ─── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final post = _post;

    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        title:
            Text('Post', style: AppTypography.heading.copyWith(color: c.ink)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: c.rule),
        ),
      ),
      body: _gone
          ? _buildGone(c)
          : Center(
              // On a tablet or a phone on its side the post stays a readable
              // column instead of stretching edge to edge.
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Column(
                  children: [
                    Expanded(
                      child: RouteRefresh(
                        onRefresh: _refresh,
                        color: c.brand,
                        backgroundColor: c.surfaceRaised,
                        child: ListView(
                          controller: _scroll,
                          physics: const AlwaysScrollableScrollPhysics(),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.only(bottom: AppSpacing.md),
                          children: [
                            if (post == null)
                              const SkeletonGroup(child: PostSkeleton())
                            else
                              PostCard(
                                post: post,
                                myId: _myId,
                                expanded: true,
                                onLike: _toggleLike,
                                onComment: _inputFocus.requestFocus,
                                onShare: (origin) =>
                                    sharePost(context, post, origin),
                                // A club's posts stay inside the club.
                                showShare: post['groupId'] == null,
                                onAuthorTap: () => _openAuthor(post['author']),
                                onPhotoTap: _openPhotos,
                                onMore: () => showPostOptions(
                                  context,
                                  post: post,
                                  myId: _myId,
                                  onEdited: _loadPost,
                                  onDeleted: () {
                                    widget.onDeleted?.call();
                                    if (mounted) Navigator.pop(context);
                                  },
                                  onModerated: () {
                                    widget.onDeleted?.call();
                                    if (mounted) Navigator.pop(context);
                                  },
                                ),
                              ),
                            Divider(height: 1, color: c.rule),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(AppSpacing.md,
                                  AppSpacing.md, AppSpacing.md, AppSpacing.xxs),
                              child: Text('Comments',
                                  style: AppTypography.heading
                                      .copyWith(color: c.ink)),
                            ),
                            ..._buildComments(c),
                          ],
                        ),
                      ),
                    ),
                    if (post != null) _buildComposer(c),
                  ],
                ),
              ),
            ),
    );
  }

  List<Widget> _buildComments(FlettraColors c) {
    if (_loadingComments) return const [ListSkeleton(count: 3, avatarSize: 32)];
    if (_comments.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xl),
          child: Text(
            _commentsFailed
                ? "Couldn't load comments. Pull down to try again."
                : 'No comments yet. Say something about this ride.',
            style: AppTypography.body.copyWith(color: c.ink2),
          ),
        ),
      ];
    }
    return [
      for (var i = 0; i < _comments.length; i++)
        FadeSlideIn(
          key: ValueKey(_comments[i]['id']),
          index: i.clamp(0, 6),
          child: _buildComment(_comments[i], c),
        ),
    ];
  }

  Widget _buildComment(dynamic comment, FlettraColors c) {
    final author = comment['author'];
    final name = userName(author);
    final when = postTimeAgo(comment['createdAt']);
    return Padding(
      padding: const EdgeInsets.only(left: AppSpacing.md, top: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Avatar(
              imageUrl: userPicture(author),
              name: name,
              size: 32,
              onTap: () => _openAuthor(author),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.callout.copyWith(
                            color: c.ink, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (when.isNotEmpty)
                      Text(' · $when',
                          style:
                              AppTypography.footnote.copyWith(color: c.ink3)),
                  ],
                ),
                const SizedBox(height: 2),
                MentionText(
                  text: (comment['content'] ?? '').toString(),
                  mentions: mentionsFrom(comment['mentions']),
                  myId: _myId,
                  style: AppTypography.body.copyWith(color: c.ink, height: 1.4),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => _commentOptions(comment),
            tooltip: 'Comment options',
            icon: Icon(Icons.more_horiz_rounded, size: 18, color: c.ink3),
            constraints: const BoxConstraints(
                minWidth: AppTouch.min, minHeight: AppTouch.min),
          ),
        ],
      ),
    );
  }

  Widget _buildComposer(FlettraColors c) {
    final canSend = _input.text.trim().isNotEmpty && !_sending;
    final suggestions = _typeahead.suggestions;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (suggestions.isNotEmpty)
          MentionSuggestions(
            candidates: suggestions,
            onPick: _typeahead.pick,
            maxHeight: MentionSuggestions.maxHeightFor(MediaQuery.of(context)),
          ),
        Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.rule)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.xs, AppSpacing.xxs, AppSpacing.xs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  focusNode: _inputFocus,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: _maxComment,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() {}),
                  style: AppTypography.body.copyWith(color: c.ink),
                  decoration: InputDecoration(
                    hintText: 'Add a comment',
                    hintStyle: AppTypography.body.copyWith(color: c.ink3),
                    counterText: '',
                    isDense: true,
                    filled: true,
                    fillColor: c.surfaceSunken,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                    border: const OutlineInputBorder(
                        borderRadius: AppRadius.panelR,
                        borderSide: BorderSide.none),
                    enabledBorder: const OutlineInputBorder(
                        borderRadius: AppRadius.panelR,
                        borderSide: BorderSide.none),
                    focusedBorder: const OutlineInputBorder(
                        borderRadius: AppRadius.panelR,
                        borderSide: BorderSide.none),
                  ),
                ),
              ),
              IconButton(
                onPressed: canSend ? _send : null,
                tooltip: 'Post comment',
                icon: _sending
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: c.brand),
                      )
                    : Icon(Icons.send_rounded,
                        color: canSend ? c.brand : c.ink3),
                constraints: const BoxConstraints(
                    minWidth: AppTouch.min, minHeight: AppTouch.min),
              ),
            ],
          ),
        ),
      ),
        ),
      ],
    );
  }

  Widget _buildGone(FlettraColors c) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.article_outlined, size: 48, color: c.ink3),
            const SizedBox(height: AppSpacing.md),
            Text("This post isn't available",
                textAlign: TextAlign.center,
                style: AppTypography.title.copyWith(color: c.ink)),
            const SizedBox(height: AppSpacing.xs),
            Text('It may have been deleted by its author.',
                textAlign: TextAlign.center,
                style: AppTypography.body.copyWith(color: c.ink2)),
          ],
        ),
      ),
    );
  }
}
