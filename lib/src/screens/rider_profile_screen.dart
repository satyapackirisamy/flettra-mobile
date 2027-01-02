import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/api_service.dart';
import '../services/rides_changed.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../utils/post_format.dart';
import '../utils/rider_stats.dart';
import '../utils/share_sheet.dart';
import '../utils/snackbar_helper.dart';
import '../utils/social_handles.dart';
import '../utils/user_display.dart';
import '../widgets/avatar.dart';
import '../widgets/garage/garage_source.dart';
import '../widgets/garage/garage_tab.dart';
import '../widgets/moderation_sheet.dart';
import '../widgets/motion.dart';
import '../widgets/test_ride_mark.dart';
import '../widgets/passport/passport_entry.dart';
import '../widgets/post_card.dart';
import '../widgets/post_options.dart';
import '../widgets/profile/profile_links.dart';
import '../widgets/skeleton.dart';
import 'chat_screen.dart';
import 'leaderboard_screen.dart';
import 'post_detail_screen.dart';
import 'ride_details_screen.dart';
import '../services/usage_data.dart';

/// Another rider's page: who they are, what they post, the rides they host and
/// their numbers.
///
/// Everything on it comes from the server. The page it replaces showed a 4.8
/// rating to every rider, a made-up bio where none was written, a "Plan" that
/// is nobody else's business, and a ride list from an endpoint that ignored
/// whose rides were asked for.
class RiderProfileScreen extends StatefulWidget {
  const RiderProfileScreen({
    super.key,
    required this.userId,
    this.knownName,
    this.fromChat = false,
  });

  final String userId;

  /// The name the caller already had, shown until the page loads.
  final String? knownName;

  /// Opened from the chat with this rider, so "Message" goes back to that chat
  /// instead of stacking a second copy of it.
  final bool fromChat;

  @override
  State<RiderProfileScreen> createState() => _RiderProfileScreenState();
}

/// How the viewer and this rider stand.
enum _Tie { none, requested, incoming, buddies }

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

class _RiderProfileScreenState extends State<RiderProfileScreen>
    with SingleTickerProviderStateMixin {
  final ApiService _api = ApiService();
  late final TabController _tabs;
  late final GarageSource _garageSource = GarageSource.rider(widget.userId, _api);

  Map<String, dynamic>? _user;
  bool _loading = true;
  bool _failed = false;

  /// The account is deleted, or was never there.
  bool _gone = false;

  Map<String, dynamic>? _statsRaw;
  bool _statsFailed = false;

  List<Map<String, dynamic>>? _posts;
  bool _postsFailed = false;

  String? _myId;
  _Tie _tie = _Tie.none;
  String? _incomingRequestId;
  bool _tieKnown = false;
  bool _tieBusy = false;

  /// Where the two stand after a request or an accept went through, held
  /// until the button has shown its tick; see [_settleTie].
  _Tie? _answeredTie;

  bool get _isSelf => _myId != null && _myId == widget.userId;

  String get _name =>
      userName(_user, fallback: (widget.knownName ?? '').trim().isEmpty
          ? 'Rider'
          : widget.knownName!.trim());

  RiderStats? get _stats =>
      _statsRaw == null ? null : RiderStats.from(_statsRaw);

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.riderProfile);
    // Made here, not on first use: a page that never shows its tabs (a rider
    // who is gone) must still have something to dispose.
    _tabs = TabController(length: 4, vsync: this);
    ridesChanged.addListener(_onRidesChanged);
    _load();
  }

  /// A ride changed somewhere else: reload the hosted and shared rides,
  /// quietly.
  void _onRidesChanged() {
    if (mounted) _loadStats();
  }

  @override
  void dispose() {
    ridesChanged.removeListener(_onRidesChanged);
    _tabs.dispose();
    super.dispose();
  }

  // ─── Loading ────────────────────────────────────────────────────────────────

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
      _gone = false;
    });
    await Future.wait([
      _loadUser(),
      _loadStats(),
      _loadPosts(),
      _loadTie(),
    ]);
  }

  Future<void> _loadUser() async {
    try {
      final res = await _api.getUserById(widget.userId);
      if (!mounted) return;
      final data = res.data;
      setState(() {
        _loading = false;
        if (data is Map) {
          _user = Map<String, dynamic>.from(data);
        } else {
          // The server answers with nothing for an account that is gone.
          _gone = true;
        }
      });
    } on DioException catch (e) {
      if (!mounted) return;
      final status = e.response?.statusCode;
      setState(() {
        _loading = false;
        _gone = status == 404 || status == 400;
        _failed = !_gone;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  /// Rides, points, rank, rating, hosted rides and rides shared with the viewer.
  Future<void> _loadStats() async {
    if (mounted && _statsFailed) setState(() => _statsFailed = false);
    try {
      final res = await _api.client.get('/analytics/rider/${widget.userId}');
      if (!mounted) return;
      final data = res.data;
      setState(() {
        _statsRaw = data is Map ? Map<String, dynamic>.from(data) : null;
        _statsFailed = data is! Map;
      });
    } catch (_) {
      if (mounted) setState(() => _statsFailed = _statsRaw == null);
    }
  }

  Future<void> _loadPosts() async {
    if (mounted && _postsFailed) setState(() => _postsFailed = false);
    try {
      final res = await _api.getUserPosts(widget.userId, limit: 30);
      if (!mounted) return;
      final data = res.data;
      final list = (data is Map ? data['posts'] : data) as List? ?? const [];
      setState(() => _posts = [
            for (final item in list)
              if (item is Map) Map<String, dynamic>.from(item),
          ]);
    } catch (_) {
      if (mounted) setState(() => _postsFailed = _posts == null);
    }
  }

  /// Who is looking, and whether the two are buddies or have a request open.
  Future<void> _loadTie() async {
    Future<dynamic> quiet(Future<Response> call) =>
        call.then<dynamic>((r) => r.data).catchError((_) => null);

    final answers = await Future.wait([
      quiet(_api.getProfile()),
      quiet(_api.getBuddies()),
      quiet(_api.getBuddyRequests()),
      _api.getSentBuddyRequests(),
    ]);
    if (!mounted) return;

    final me = answers[0];
    final buddies = _listOf(answers[1]);
    final requests = _listOf(answers[2]);

    String? incoming;
    for (final request in requests) {
      if (request is! Map) continue;
      final sender = request['sender'];
      final senderId =
          (sender is Map ? sender['id'] : request['senderId'])?.toString();
      if (senderId == widget.userId) incoming = request['id']?.toString();
    }
    final isBuddy = buddies.any(
        (b) => b is Map && (b['id'] ?? b['_id'])?.toString() == widget.userId);
    final sent = answers[3];
    final asked = sent is List && sent.contains(widget.userId);

    setState(() {
      _myId = me is Map ? me['id']?.toString() : null;
      _incomingRequestId = incoming;
      _tieKnown = true;
      if (isBuddy) {
        _tie = _Tie.buddies;
      } else if (incoming != null) {
        _tie = _Tie.incoming;
      } else if (asked) {
        _tie = _Tie.requested;
      } else if (_tie != _Tie.requested) {
        _tie = _Tie.none;
      }
    });
  }

  static List<dynamic> _listOf(dynamic raw) {
    if (raw is List) return raw;
    if (raw is Map) {
      for (final key in const ['data', 'buddies', 'requests', 'items']) {
        if (raw[key] is List) return raw[key] as List;
      }
    }
    return const [];
  }

  // ─── Actions ────────────────────────────────────────────────────────────────

  void _openChat() {
    if (_isSelf) return;
    if (widget.fromChat) {
      Navigator.pop(context);
      return;
    }
    final buddy = _user ??
        <String, dynamic>{'id': widget.userId, 'name': widget.knownName ?? ''};
    Navigator.push(context, fadeThroughRoute(ChatScreen(buddy: buddy)));
  }

  /// Sends a buddy request. True when it went through; the page moves on
  /// to what it led to once the button has shown its tick ([_settleTie]).
  Future<bool> _addBuddy() async {
    if (_tieBusy) return false;
    setState(() => _tieBusy = true);
    try {
      final res = await _api.sendBuddyRequest(widget.userId);
      if (!mounted) return false;
      final data = res.data;
      // Accepted: they had already asked first, so the two are buddies now.
      _answeredTie = data is Map && data['status'] == 'accepted'
          ? _Tie.buddies
          : _Tie.requested;
      return true;
    } catch (e) {
      if (mounted) {
        showError(context, serverMessage(e,
            fallback: "Couldn't send the request. Try again."));
      }
      return false;
    } finally {
      if (mounted) setState(() => _tieBusy = false);
    }
  }

  Future<bool> _acceptBuddy() async {
    final requestId = _incomingRequestId;
    if (_tieBusy || requestId == null) return false;
    setState(() => _tieBusy = true);
    try {
      await _api.acceptBuddyRequest(requestId);
      if (!mounted) return false;
      _answeredTie = _Tie.buddies;
      return true;
    } catch (_) {
      if (mounted) showError(context, "Couldn't accept the request. Try again.");
      return false;
    } finally {
      if (mounted) setState(() => _tieBusy = false);
    }
  }

  /// The button has shown its tick: now say where the two stand.
  void _settleTie() {
    final tie = _answeredTie;
    _answeredTie = null;
    if (tie == null || !mounted) return;
    if (tie == _Tie.buddies) {
      setState(() {
        _tie = _Tie.buddies;
        _incomingRequestId = null;
      });
      showSuccess(context, 'You are now buddies');
      // The count of buddies in common may have moved.
      _loadStats();
    } else {
      setState(() => _tie = _Tie.requested);
      showSuccess(context, 'Buddy request sent');
    }
  }

  void _openMore() {
    showModerationSheet(
      context,
      targetUserId: widget.userId,
      targetName: _name,
      onActionDone: () {
        if (mounted) Navigator.pop(context);
      },
    );
  }

  void _openLeaderboard() {
    Navigator.push(
      context,
      fadeThroughRoute(LeaderboardScreen(myId: _myId)),
    );
  }

  /// Opens a ride's page, grown out of its row ([from]).
  void _openRide(Map<String, dynamic> ride, {required BuildContext from}) {
    final rideId = ride['id']?.toString() ?? '';
    if (rideId.isEmpty) return;
    Navigator.push(
      context,
      openCardRoute(
        RideDetailsScreen(rideId: rideId, preview: ride),
        from: from,
        radius: 0,
      ),
    );
  }

  void _replacePost(Map<String, dynamic> post) {
    final posts = _posts;
    if (posts == null || !mounted) return;
    final at = posts.indexWhere((p) => p['id'] == post['id']);
    if (at == -1) return;
    setState(() => posts[at] = post);
  }

  void _removePost(Object? id) {
    if (!mounted) return;
    setState(() => _posts?.removeWhere((p) => p['id'] == id));
  }

  Future<void> _togglePostLike(Map<String, dynamic> post) async {
    final myId = _myId;
    if (myId == null) return;
    final flipped = postWithLikeToggled(post, myId);
    _replacePost(flipped);
    try {
      final res = await _api.likePost('${post['id']}');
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

  // ─── Words ──────────────────────────────────────────────────────────────────

  /// "Coimbatore · On Flettra since Aug 2026", with whichever half is known.
  String get _metaLine {
    final city = '${_user?['location'] ?? ''}'.trim();
    final joined = DateTime.tryParse('${_user?['createdAt'] ?? ''}')?.toLocal();
    return [
      if (city.isNotEmpty && !looksEncrypted(city)) city,
      if (joined != null)
        'On Flettra since ${_months[joined.month - 1]} ${joined.year}',
    ].join(' · ');
  }

  int get _mutualBuddies {
    final raw = _statsRaw?['mutualBuddies'];
    return raw is num ? raw.round() : 0;
  }

  // ─── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final Widget body;
    if (_loading) {
      body = const _Standby(
        key: ValueKey('loading'),
        fill: true,
        child: ProfileSkeleton(),
      );
    } else if (_gone) {
      body = const _Standby(
        key: ValueKey('gone'),
        child: _Notice(
          icon: Icons.person_off_outlined,
          title: 'This rider is no longer on Flettra',
          detail: 'Their account was closed, or the link is out of date.',
        ),
      );
    } else if (_failed || _user == null) {
      body = _Standby(
        key: const ValueKey('failed'),
        child: _Notice(
          icon: Icons.cloud_off_rounded,
          title: "Couldn't load this profile",
          detail: 'Check your connection and try again.',
          action: TextButton(onPressed: _load, child: const Text('Try again')),
        ),
      );
    } else {
      body = KeyedSubtree(key: const ValueKey('page'), child: _buildPage());
    }

    return Scaffold(
      backgroundColor: c.surface,
      body: StateSwitcher(child: SizedBox.expand(child: body)),
    );
  }

  Widget _buildPage() {
    final c = context.c;
    // The cover is the one dark block. Status bar icons take the opposite
    // tone of whatever colour it has in this theme.
    final coverIsDark =
        ThemeData.estimateBrightnessForColor(c.strong) == Brightness.dark;
    final topInset = MediaQuery.paddingOf(context).top;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value:
          coverIsDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Column(
        children: [
          // The page scrolls below the status bar, so the pinned tab bar
          // never sits behind the clock. This strip carries the cover up.
          Container(height: topInset, color: c.strong),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: NestedScrollView(
                physics: const BouncingScrollPhysics(),
                headerSliverBuilder: (context, _) => [
                  SliverToBoxAdapter(child: _buildHeader()),
                  SliverOverlapAbsorber(
                    handle: NestedScrollView.sliverOverlapAbsorberHandleFor(
                        context),
                    sliver: SliverPersistentHeader(
                      pinned: true,
                      delegate: _TabBarDelegate(
                        color: c.surface,
                        rule: c.rule,
                        tabBar: TabBar(
                          controller: _tabs,
                          labelStyle: AppTypography.bodyStrong,
                          unselectedLabelStyle: AppTypography.body,
                          labelColor: c.ink,
                          unselectedLabelColor: c.ink2,
                          indicatorColor: c.brand,
                          indicatorWeight: 3,
                          indicatorSize: TabBarIndicatorSize.label,
                          dividerColor: Colors.transparent,
                          // Four tabs share a 320-pt phone at large text: a
                          // long label shrinks a little rather than clipping.
                          labelPadding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xxs),
                          tabs: const [
                            Tab(child: _TabLabel('Posts')),
                            Tab(child: _TabLabel('Rides')),
                            Tab(child: _TabLabel('Stats')),
                            Tab(child: _TabLabel('Garage')),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                body: TabBarView(
                  controller: _tabs,
                  children: [
                    _buildPostsTab(),
                    _buildRidesTab(),
                    _buildStatsTab(),
                    GarageTab(source: _garageSource),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Header ─────────────────────────────────────────────────────────────────

  Widget _buildHeader() {
    final c = context.c;
    final name = _name;
    final meta = _metaLine;
    final bio = '${_user?['bio'] ?? ''}'.trim();
    final links = ProfileLinks.fromUser(_user);
    final verified = _user?['isVerified'] == true;
    final mutual = _mutualBuddies;
    final stats = _stats;
    final points = stats?.points ??
        (_user?['compassPoints'] is num
            ? (_user!['compassPoints'] as num).round()
            : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              height: 112,
              width: double.infinity,
              color: c.strong,
              alignment: Alignment.topCenter,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
              child: Row(
                children: [
                  _CoverButton(
                    icon: Icons.arrow_back_ios_new_rounded,
                    label: 'Back',
                    onTap: () => Navigator.pop(context),
                  ),
                  const Spacer(),
                  if (!_isSelf)
                    _CoverButton(
                      icon: Icons.more_horiz_rounded,
                      label: 'More options for $name',
                      onTap: _openMore,
                    ),
                ],
              ),
            ),
            Positioned(
              left: AppSpacing.md,
              bottom: -44,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration:
                    BoxDecoration(color: c.surface, shape: BoxShape.circle),
                child: Avatar(
                  size: 88,
                  imageUrl: userPicture(_user),
                  name: name,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 44 + AppSpacing.sm),
        Padding(
          padding: AppSpacing.screenH,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Semantics(
                      header: true,
                      child: Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.display.copyWith(color: c.ink),
                      ),
                    ),
                  ),
                  if (verified) ...[
                    const SizedBox(width: AppSpacing.xxs + 2),
                    Semantics(
                      label: 'Verified rider',
                      child: Icon(Icons.verified_rounded,
                          size: 20, color: c.brand),
                    ),
                  ],
                ],
              ),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(meta,
                    style: AppTypography.callout.copyWith(color: c.ink2)),
              ],
              if (bio.isNotEmpty && !looksEncrypted(bio)) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(bio, style: AppTypography.body.copyWith(color: c.ink)),
              ],
              if (!links.isEmpty) ...[
                const SizedBox(height: AppSpacing.xxs),
                ProfileLinkPills(links: links),
              ],
              if (mutual > 0 && !_isSelf) ...[
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Icon(Icons.people_alt_outlined, size: 16, color: c.ink2),
                    const SizedBox(width: AppSpacing.xxs + 2),
                    Expanded(
                      child: Text(
                        mutual == 1
                            ? '1 buddy in common'
                            : '$mutual buddies in common',
                        style: AppTypography.callout.copyWith(color: c.ink2),
                      ),
                    ),
                  ],
                ),
              ],
              if (!_isSelf) ...[
                const SizedBox(height: AppSpacing.md),
                _buildActions(name),
              ],
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                decoration: BoxDecoration(
                  color: c.surfaceRaised,
                  borderRadius: AppRadius.cardR,
                  border: Border.all(color: c.rule),
                ),
                child: Row(
                  children: [
                    _HeaderStat(
                      label: 'Points',
                      value: points == null ? '–' : formatCount(points),
                    ),
                    _HeaderStat(
                      label: 'Rides',
                      value: stats == null
                          ? '–'
                          : formatCount(stats.totalRides),
                      divided: true,
                    ),
                    _HeaderStat(
                      label: 'Rating',
                      value: stats?.ratingLabel ?? '–',
                      semanticValue: stats == null
                          ? null
                          : (stats.totalRatings > 0
                              ? '${stats.ratingLabel} ${stats.ratingCaption}'
                              : 'No ratings yet'),
                      divided: true,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
          ),
        ),
      ],
    );
  }

  /// Message for a buddy; otherwise the one step that gets the two there.
  /// Chat is only open between buddies, so a rider who is not one is not
  /// offered a Message button that the server would turn away.
  Widget _buildActions(String name) {
    final c = context.c;
    final first = name.split(RegExp(r'\s+')).first;

    final Widget main;
    switch (_tie) {
      case _Tie.buddies:
        main = _ActionButton(
          label: 'Message',
          icon: Icons.chat_bubble_outline_rounded,
          filled: true,
          onTap: _openChat,
        );
      case _Tie.incoming:
        main = _TieButton(
          label: 'Accept request',
          doneLabel: 'Accepted',
          onPressed: _acceptBuddy,
          onDone: _settleTie,
        );
      case _Tie.requested:
        main = const _StatePill(
          label: 'Request sent',
          icon: Icons.schedule_rounded,
          semantics: 'Buddy request sent, waiting for an answer',
        );
      case _Tie.none:
        main = _TieButton(
          label: 'Add buddy',
          doneLabel: 'Request sent',
          // Until the server has said how the two stand, a tap could send a
          // request to someone who is already a buddy.
          onPressed: _tieKnown ? _addBuddy : null,
          onDone: _settleTie,
        );
    }

    return Row(
      children: [
        Expanded(child: main),
        if (_tie == _Tie.buddies) ...[
          const SizedBox(width: AppSpacing.xs),
          _StatePill(
            label: 'Buddies',
            icon: Icons.check_rounded,
            semantics: 'You and $first are buddies',
          ),
        ],
        const SizedBox(width: AppSpacing.xs),
        Builder(
          builder: (button) => Semantics(
            button: true,
            label: "Share $first's profile",
            excludeSemantics: true,
            child: Pressable(
              onTap: () => shareProfile(
                context,
                name: name,
                userId: widget.userId,
                origin: shareOriginOf(button),
                own: false,
              ),
              child: Container(
                width: AppTouch.min,
                height: AppTouch.min,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.surfaceRaised,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.rule),
                ),
                child: Icon(Icons.ios_share_rounded, size: 20, color: c.ink),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ─── Tabs ───────────────────────────────────────────────────────────────────

  /// A tab's content, scrolling as one with the page (see the You page, where
  /// a list with a scroll of its own could never pull the header back down).
  Widget _tabList({
    required String storageKey,
    required int itemCount,
    required NullableIndexedWidgetBuilder itemBuilder,
    EdgeInsets padding = const EdgeInsets.fromLTRB(
        AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xxxl),
  }) {
    return Builder(
      builder: (context) => CustomScrollView(
        key: PageStorageKey(storageKey),
        slivers: [
          SliverOverlapInjector(
            handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
          ),
          SliverPadding(
            padding: padding.copyWith(
              bottom: padding.bottom + MediaQuery.paddingOf(context).bottom,
            ),
            sliver: SliverList.builder(
              itemCount: itemCount,
              itemBuilder: itemBuilder,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabNotice(String storageKey, Widget notice) => _tabList(
        storageKey: storageKey,
        itemCount: 1,
        itemBuilder: (_, __) => Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xl),
          child: notice,
        ),
      );

  Widget _buildPostsTab() {
    final posts = _posts;
    final first = _name.split(RegExp(r'\s+')).first;
    if (posts == null) {
      return _tabNotice(
        'posts',
        _postsFailed
            ? _Notice(
                icon: Icons.cloud_off_rounded,
                title: "Couldn't load posts",
                detail: 'Check your connection and try again.',
                action: TextButton(
                    onPressed: _loadPosts, child: const Text('Try again')),
              )
            : const _TabSkeleton(),
      );
    }
    if (posts.isEmpty) {
      return _tabNotice(
        'posts',
        _Notice(
          icon: Icons.photo_library_outlined,
          title: 'No posts yet',
          detail: _isSelf
              ? 'Photos and notes you share show up here.'
              : 'Photos and notes $first shares show up here.',
        ),
      );
    }
    return _tabList(
      storageKey: 'posts',
      // Post rows carry their own side margins and run edge to edge.
      padding: const EdgeInsets.only(bottom: AppSpacing.xxxl),
      itemCount: posts.length,
      itemBuilder: (context, i) {
        final post = posts[i];
        return FadeSlideIn(
          index: i.clamp(0, 8),
          child: Column(
            children: [
              PostCard(
                post: post,
                myId: _myId,
                onOpen: () => _openPost(post),
                onLike: () => _togglePostLike(post),
                onComment: () => _openPost(post, comment: true),
                onShare: (origin) => sharePost(context, post, origin),
                onMore: () => showPostOptions(
                  context,
                  post: post,
                  myId: _myId,
                  onEdited: _loadPosts,
                  onDeleted: () => _removePost(post['id']),
                  onModerated: () => _removePost(post['id']),
                ),
              ),
              Divider(height: 1, color: context.c.rule),
            ],
          ),
        );
      },
    );
  }

  List<Map<String, dynamic>> _rides(String key) => [
        if (_statsRaw?[key] is List)
          for (final ride in _statsRaw![key] as List)
            if (ride is Map) Map<String, dynamic>.from(ride),
      ];

  Widget _statsNotice(String storageKey, String what) => _tabNotice(
        storageKey,
        _statsFailed
            ? _Notice(
                icon: Icons.cloud_off_rounded,
                title: "Couldn't load $what",
                detail: 'Check your connection and try again.',
                action: TextButton(
                    onPressed: _loadStats, child: const Text('Try again')),
              )
            : const _TabSkeleton(),
      );

  Widget _buildRidesTab() {
    if (_statsRaw == null) return _statsNotice('rides', 'rides');
    final rides = _rides('hostedRides');
    final first = _name.split(RegExp(r'\s+')).first;
    if (rides.isEmpty) {
      return _tabNotice(
        'rides',
        _Notice(
          icon: Icons.route_outlined,
          title: 'No rides hosted yet',
          detail: _isSelf
              ? 'Rides you host show up here.'
              : 'Rides $first hosts show up here.',
        ),
      );
    }
    return _tabList(
      storageKey: 'rides',
      itemCount: rides.length,
      itemBuilder: (context, i) => FadeSlideIn(
        index: i.clamp(0, 8),
        child: Builder(
          builder: (row) => _RideRow(
            ride: rides[i],
            last: i == rides.length - 1,
            onTap: () => _openRide(rides[i], from: row),
          ),
        ),
      ),
    );
  }

  Widget _buildStatsTab() {
    final stats = _stats;
    if (stats == null) return _statsNotice('stats', 'stats');

    final c = context.c;
    final first = _name.split(RegExp(r'\s+')).first;
    final earned = stats.badges.where((badge) => badge.earned).toList();
    final together = _rides('ridesTogether');
    final togetherRaw = _statsRaw?['ridesTogetherCount'];
    final togetherCount =
        togetherRaw is num ? togetherRaw.round() : together.length;

    return _tabList(
      storageKey: 'stats',
      itemCount: 1,
      itemBuilder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PointsCard(stats: stats, onTap: _openLeaderboard),
          const SizedBox(height: AppSpacing.xs),
          _TileRow(
            left: _Tile(
              label: 'Rides',
              value: formatCount(stats.totalRides),
              caption: stats.completedCaption,
            ),
            right: _Tile(
              label: 'Distance',
              value: stats.distanceLabel,
              caption: 'on rides hosted',
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          _TileRow(
            left: _Tile(
              label: 'Hosted and joined',
              value:
                  '${formatCount(stats.hosted)} · ${formatCount(stats.joined)}',
              caption: 'hosted · joined',
              semanticValue:
                  '${stats.hosted} hosted, ${stats.joined} joined',
            ),
            right: _Tile(
              label: 'Rating',
              value: stats.ratingLabel,
              caption: stats.ratingCaption,
              semanticValue: stats.totalRatings > 0
                  ? '${stats.ratingLabel} ${stats.ratingCaption}'
                  : 'No ratings yet',
            ),
          ),
          if (earned.isNotEmpty) ...[
            _SectionHeader(
              title: 'Badges',
              trailing: '${earned.length} earned',
            ),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [for (final badge in earned) _BadgePill(badge: badge)],
            ),
          ],
          RiderPassportRow(userId: widget.userId),
          if (stats.topRoutes.isNotEmpty) ...[
            const _SectionHeader(title: 'Top routes'),
            for (var i = 0; i < stats.topRoutes.length; i++)
              _RouteRow(
                route: stats.topRoutes[i],
                last: i == stats.topRoutes.length - 1,
              ),
          ],
          if (!_isSelf) ...[
            _SectionHeader(
              title: 'Rides together',
              trailing: togetherCount > 0 ? '$togetherCount' : null,
            ),
            if (together.isEmpty)
              Text(
                'You and $first have not been on a ride together yet.',
                style: AppTypography.callout.copyWith(color: c.ink2),
              )
            else
              for (var i = 0; i < together.length; i++)
                Builder(
                  builder: (row) => _RideRow(
                    ride: together[i],
                    last: i == together.length - 1,
                    onTap: () => _openRide(together[i], from: row),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Pieces
// ─────────────────────────────────────────────────────────────────────────────

/// A tab's label that shrinks to fit rather than being cut off.
class _TabLabel extends StatelessWidget {
  const _TabLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1));
}

class _TabBarDelegate extends SliverPersistentHeaderDelegate {
  const _TabBarDelegate({
    required this.tabBar,
    required this.color,
    required this.rule,
  });

  final TabBar tabBar;
  final Color color;
  final Color rule;

  @override
  double get minExtent => tabBar.preferredSize.height + 1;
  @override
  double get maxExtent => tabBar.preferredSize.height + 1;

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        border: Border(bottom: BorderSide(color: rule)),
      ),
      child: tabBar,
    );
  }

  @override
  bool shouldRebuild(_TabBarDelegate oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.rule != rule ||
      oldDelegate.tabBar != tabBar;
}

/// The page before there is a profile to show: a way back, and one thing in
/// the middle.
class _Standby extends StatelessWidget {
  const _Standby({super.key, required this.child, this.fill = false});

  final Widget child;

  /// The child takes the whole page under the back button (a skeleton),
  /// rather than sitting centred (a notice).
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SafeArea(
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: AppSpacing.xxs),
              child: IconButton(
                tooltip: 'Back',
                onPressed: () => Navigator.maybePop(context),
                constraints: const BoxConstraints(
                    minWidth: AppTouch.min, minHeight: AppTouch.min),
                icon: Icon(Icons.arrow_back_ios_new_rounded,
                    size: 18, color: c.ink),
              ),
            ),
          ),
          Expanded(
            child: fill
                ? child
                : Center(
                    child: Padding(
                      padding:
                          const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                      child: child,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.title,
    required this.detail,
    this.action,
  });

  final IconData icon;
  final String title;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 40, color: c.ink3),
        const SizedBox(height: AppSpacing.sm),
        Text(
          title,
          textAlign: TextAlign.center,
          style: AppTypography.bodyStrong.copyWith(color: c.ink),
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: AppTypography.callout.copyWith(color: c.ink2),
        ),
        if (action != null) ...[
          const SizedBox(height: AppSpacing.xs),
          action!,
        ],
      ],
    );
  }
}

class _TabSkeleton extends StatelessWidget {
  const _TabSkeleton();

  /// A tab's rows before they have loaded: a square, two lines, three
  /// times, the shape of the ride and post rows.
  @override
  Widget build(BuildContext context) {
    return SkeletonGroup(
      child: Column(
        children: [
          for (var i = 0; i < 3; i++)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Row(
                children: [
                  SkeletonBox(width: 46, height: 46, radius: AppRadius.chip),
                  SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SkeletonLine(widthFactor: 0.6, height: 14),
                        SizedBox(height: AppSpacing.xs),
                        SkeletonLine(widthFactor: 0.4, height: 11),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A round button on the dark cover, with a full-size touch area.
class _CoverButton extends StatelessWidget {
  const _CoverButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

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
      child: Pressable(
        onTap: onTap,
        scale: 0.9,
        child: Container(
          width: AppTouch.min,
          height: AppTouch.min,
          alignment: Alignment.center,
          color: Colors.transparent,
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.onStrong.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 18, color: c.onStrong),
          ),
        ),
      ),
    );
  }
}

/// The filled pill that asks to become buddies, or accepts: it answers with
/// dots while the call runs and a tick when it went through.
class _TieButton extends StatelessWidget {
  const _TieButton({
    required this.label,
    required this.doneLabel,
    required this.onPressed,
    required this.onDone,
  });

  final String label;
  final String doneLabel;
  final Future<bool> Function()? onPressed;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AnswerButton(
      label: label,
      doneLabel: doneLabel,
      icon: Icons.person_add_alt_1_rounded,
      iconSize: 18,
      background: c.brand,
      foreground: c.onBrand,
      borderRadius: AppRadius.pillR,
      height: AppTouch.min,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      textStyle: AppTypography.bodyStrong,
      onPressed: onPressed,
      onDone: onDone,
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.filled = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fg = filled ? c.onBrand : c.ink;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          height: AppTouch.min,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          decoration: BoxDecoration(
            color: filled ? c.brand : c.surfaceRaised,
            borderRadius: AppRadius.pillR,
            border: Border.all(color: filled ? c.brand : c.rule),
          ),
          child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 18, color: fg),
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyStrong.copyWith(color: fg),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Where the two riders stand, said plainly. Not a button: it does nothing.
class _StatePill extends StatelessWidget {
  const _StatePill({
    required this.label,
    required this.icon,
    required this.semantics,
  });

  final String label;
  final IconData icon;
  final String semantics;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      label: semantics,
      excludeSemantics: true,
      child: Container(
        height: AppTouch.min,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        decoration: BoxDecoration(
          color: c.brandWash,
          borderRadius: AppRadius.pillR,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: c.brand),
            const SizedBox(width: AppSpacing.xxs + 2),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.bodyStrong.copyWith(color: c.brand),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderStat extends StatelessWidget {
  const _HeaderStat({
    required this.label,
    required this.value,
    this.semanticValue,
    this.divided = false,
  });

  final String label;
  final String value;
  final String? semanticValue;

  /// Draws a hairline on its left, between it and the stat before.
  final bool divided;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Expanded(
      child: Semantics(
        container: true,
        excludeSemantics: true,
        label: '$label: ${semanticValue ?? value}',
        child: Container(
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            border: divided
                ? Border(left: BorderSide(color: c.ruleSoft))
                : Border(left: BorderSide(color: c.surfaceRaised)),
          ),
          child: Column(
            children: [
              Text(value, style: AppTypography.title.copyWith(color: c.ink)),
              const SizedBox(height: 2),
              Text(label,
                  style: AppTypography.footnote.copyWith(color: c.ink2)),
            ],
          ),
        ),
      ),
    );
  }
}

/// One ride: its day, where it goes, and what kind of ride it is.
class _RideRow extends StatelessWidget {
  const _RideRow({required this.ride, required this.last, required this.onTap});

  final Map<String, dynamic> ride;
  final bool last;
  final VoidCallback onTap;

  static String _status(String raw) => switch (raw.toLowerCase()) {
        'completed' => 'Completed',
        'ongoing' || 'in_progress' => 'On the road',
        'cancelled' || 'canceled' => 'Cancelled',
        _ => 'Upcoming',
      };

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final origin = '${ride['origin'] ?? ''}'.trim();
    final destination = '${ride['destination'] ?? ''}'.trim();
    final route = [origin, destination].where((s) => s.isNotEmpty).join(' to ');
    final named = '${ride['name'] ?? ''}'.trim();
    final title = named.isNotEmpty ? named : (route.isEmpty ? 'Ride' : route);
    final day = DateTime.tryParse('${ride['departureDate'] ?? ''}');
    final mode = '${ride['transportMode'] ?? ''}'.trim().toLowerCase();
    final status = _status('${ride['status'] ?? ''}');
    final detail = [
      if (mode == 'bike') 'Bike' else if (mode == 'car') 'Car',
      if (named.isNotEmpty && route.isNotEmpty) route,
      status,
    ].join(' · ');
    final dayLabel =
        day == null ? '' : '${day.day} ${_months[day.month - 1]} ${day.year}';

    return Semantics(
      button: true,
      container: true,
      excludeSemantics: true,
      label: [
        title,
        if (rideIsTest(ride)) 'Test ride',
        detail,
        if (dayLabel.isNotEmpty) dayLabel,
      ].join(', '),
      child: Pressable(
        onTap: onTap,
        scale: 0.985,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppTouch.min + 16),
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          decoration: BoxDecoration(
            color: c.surface,
            border:
                last ? null : Border(bottom: BorderSide(color: c.ruleSoft)),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.brandWash,
                  borderRadius: AppRadius.chipR,
                ),
                child: day == null
                    ? Icon(Icons.route_rounded, size: 20, color: c.brand)
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${day.day}',
                              style: AppTypography.bodyStrong
                                  .copyWith(color: c.ink, height: 1.1)),
                          Text(_months[day.month - 1],
                              style: AppTypography.caption
                                  .copyWith(color: c.brand, height: 1.1)),
                        ],
                      ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    WithTestMark(
                      ride: ride,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyStrong.copyWith(color: c.ink),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.footnote.copyWith(color: c.ink2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Icon(Icons.chevron_right_rounded, size: 20, color: c.ink3),
            ],
          ),
        ),
      ),
    );
  }
}

/// Points and rank. Opens the leaderboard.
class _PointsCard extends StatelessWidget {
  const _PointsCard({required this.stats, required this.onTap});

  final RiderStats stats;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final rank = stats.rank;
    final soft = c.onStrong.withValues(alpha: 0.72);

    return Semantics(
      button: true,
      container: true,
      excludeSemantics: true,
      label: [
        '${stats.pointsLabel} compass points',
        if (rank != null) 'rank $rank',
        'Opens the leaderboard',
      ].join('. '),
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        scale: 0.985,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration:
              BoxDecoration(color: c.strong, borderRadius: AppRadius.cardR),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Compass points',
                      style: AppTypography.footnote.copyWith(color: soft),
                    ),
                  ),
                  // Lime is a fill here, with dark text on it.
                  Container(
                    padding: const EdgeInsets.only(
                        left: 10, right: 4, top: 3, bottom: 3),
                    decoration: BoxDecoration(
                      color: c.highlight,
                      borderRadius: AppRadius.pillR,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          rank == null ? 'Leaderboard' : 'Rank $rank',
                          style: AppTypography.footnote.copyWith(
                            color: c.onHighlight,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded,
                            size: 16, color: c.onHighlight),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xxs),
              AnimatedCount(
                value: stats.points.toDouble(),
                builder: (context, value) => Text(
                  formatCount(value.round()),
                  style: AppTypography.hero.copyWith(color: c.onStrong),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two tiles side by side, as tall as the taller of the two.
class _TileRow extends StatelessWidget {
  const _TileRow({required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: left),
          const SizedBox(width: AppSpacing.xs),
          Expanded(child: right),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.value,
    required this.caption,
    this.semanticValue,
  });

  final String label;
  final String value;
  final String caption;
  final String? semanticValue;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '$label: ${semanticValue ?? '$value, $caption'}',
      child: Container(
        padding: AppSpacing.card,
        decoration: BoxDecoration(
          color: c.surfaceSunken,
          borderRadius: AppRadius.cardR,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppTypography.footnote.copyWith(color: c.ink2)),
            const SizedBox(height: AppSpacing.xxs),
            Text(value, style: AppTypography.title.copyWith(color: c.ink)),
            const SizedBox(height: 2),
            Text(caption, style: AppTypography.caption.copyWith(color: c.ink2)),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: AppTypography.heading.copyWith(color: c.ink),
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: AppTypography.footnote.copyWith(color: c.ink2),
            ),
        ],
      ),
    );
  }
}

/// A badge this rider has earned. Unearned ones are not listed: what someone
/// else has yet to do is not for this page to point out.
class _BadgePill extends StatelessWidget {
  const _BadgePill({required this.badge});

  final RiderBadge badge;

  static const _icons = <String, IconData>{
    'first_ride': Icons.flag_rounded,
    'road_warrior': Icons.route_rounded,
    'km_100': Icons.straighten_rounded,
    'top_rated': Icons.star_rounded,
    'host': Icons.directions_car_filled_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '${badge.title} badge',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: c.brandWash,
          borderRadius: AppRadius.pillR,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_icons[badge.id] ?? Icons.verified_rounded,
                size: 15, color: c.brand),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                badge.title,
                style: AppTypography.footnote.copyWith(
                  color: c.brand,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteRow extends StatelessWidget {
  const _RouteRow({required this.route, required this.last});

  final TopRoute route;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: c.surface,
        border: last ? null : Border(bottom: BorderSide(color: c.ruleSoft)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              route.label,
              style: AppTypography.body.copyWith(color: c.ink),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            route.tripsLabel,
            style: AppTypography.footnote.copyWith(color: c.ink2),
          ),
        ],
      ),
    );
  }
}
