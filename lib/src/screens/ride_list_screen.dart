import '../utils/ride_price.dart';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../services/api_service.dart';
import '../services/live_ride_session.dart';
import '../services/notification_service.dart';
import '../services/ride_locator.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/money.dart';
import '../utils/ride_filters.dart';
import '../utils/ride_status.dart';
import '../utils/user_display.dart';
import '../widgets/avatar.dart';
import '../widgets/motion.dart';
import '../widgets/network_image_widget.dart';
import '../widgets/on_road_pill.dart';
import '../widgets/place_nudge.dart';
import '../widgets/ride_cover.dart';
import '../widgets/ride_row.dart';
import '../widgets/skeleton.dart';
import 'all_rides_screen.dart';
import 'notifications_screen.dart';
import 'destination_detail_screen.dart';
import 'ride_details_screen.dart';
import 'ride_search_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Home — the Rides tab
// ─────────────────────────────────────────────────────────────────────────────

class RideListScreen extends StatefulWidget {
  const RideListScreen({super.key, this.previewRides, this.previewUser});

  /// Rides to show instead of asking the API. For widget tests and design
  /// previews only — when this is set the screen makes no network calls at all.
  final List<Map<String, dynamic>>? previewRides;

  /// The signed-in person to pretend to be alongside [previewRides].
  final Map<String, dynamic>? previewUser;

  @override
  State<RideListScreen> createState() => RideListScreenState();
}

class RideListScreenState extends State<RideListScreen> {
  void refresh() => _fetchRides();

  final ApiService _apiService = ApiService();

  List<dynamic> _rides        = [];
  List<dynamic> _destinations = [];
  String        _userName     = 'Explorer';
  String?       _userId;
  bool          _isLoading    = true;
  String        _filter       = 'All';
  int           _unreadCount  = 0;
  String?       _userPicture;

  /// Where "nearby" is measured from: the phone's location when the app may
  /// already read it, else the home city on the profile. Null when neither.
  RiderPlace? _place;

  /// Kilometres to where each ride starts, by ride id.
  Map<String, double> _distances = const {};
  bool _toldNearby = false;

  final ScrollController _scroll = ScrollController();

  /// True once the greeting has scrolled away and the compact bar should show.
  final ValueNotifier<bool> _collapsed = ValueNotifier(false);

  /// Each card takes most of the width so the next one is visibly waiting.
  final PageController _heroPages = PageController(viewportFraction: 0.86);
  final ValueNotifier<int> _heroPage = ValueNotifier(0);

  // Canvas comes from the theme now (surfaceSunken), not a white literal.

  // ─── Lifecycle ──────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      _collapsed.value = _scroll.hasClients && _scroll.offset > 104;
    });
    _heroPages.addListener(() {
      final page = _heroPages.page;
      if (page != null) _heroPage.value = page.round();
    });
    _fetchRides();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _collapsed.dispose();
    _heroPages.dispose();
    _heroPage.dispose();
    super.dispose();
  }

  // ─── Data ───────────────────────────────────────────────────────────────────

  /// Loads the home screen.
  ///
  /// Previously this awaited a single `Future.wait` over four things — rides,
  /// destinations, the profile, *and* a GPS fix followed by a call to a
  /// third-party reverse-geocode API. Nothing painted until the slowest of
  /// those finished, and on a cold start with location enabled that is seconds.
  /// It is the single biggest contributor to "the app is not responsive".
  ///
  /// Now the rides request alone gates the first paint. Everything else lands
  /// when it lands, and location — by far the slowest — never blocks anything.
  Future<void> _fetchRides({bool showSkeleton = true}) async {
    final preview = widget.previewRides;
    if (preview != null) {
      final user = widget.previewUser;
      setState(() {
        _rides = preview;
        _isLoading = false;
        if (user != null) {
          _userName = _getName(user).split(' ').first;
          _userId = user['id']?.toString();
          _userPicture = userPicture(user);
          // A preview looks nothing up: the home city is matched by name.
          final home = cityOf('${user['location'] ?? ''}');
          if (home.isNotEmpty) _place = RiderPlace(city: home, fromGps: false);
        }
      });
      return;
    }

    // A pull-to-refresh passes showSkeleton: false. Flipping _isLoading on
    // every refresh tore the whole list down and rebuilt it from a skeleton,
    // which is why a refresh of already-visible content "took time to load" —
    // the content was being thrown away and re-fetched from scratch. The
    // pull's own route loader is the feedback a refresh needs.
    if (showSkeleton) setState(() => _isLoading = true);

    // Kick all of these off together; await them separately.
    final ridesFuture = _apiService.client.get('/rides').catchError(
        (_) => Response(requestOptions: RequestOptions(path: ''), data: []));
    final destinationsFuture = _apiService.getDestinations().catchError(
        (_) => Response(requestOptions: RequestOptions(path: ''), data: []));
    final profileFuture = _apiService.getProfile().catchError(
        (_) => Response(requestOptions: RequestOptions(path: ''), data: {}));

    // ── First paint: rides only ──────────────────────────────────────────
    try {
      final ridesRes = await ridesFuture;
      if (!mounted) return;
      setState(() {
        _rides = _parseList(ridesRes.data);
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }

    // ── Everything below refines a screen that is already on-screen ──────
    unawaited(destinationsFuture.then((res) {
      if (mounted) setState(() => _destinations = _parseList(res.data));
    }).catchError((_) {}));

    // The profile carries the home city, which is where "nearby" is measured
    // from when location is off, so the place is worked out once it lands.
    unawaited(profileFuture.then((res) {
      if (!mounted) return;
      final profile = res.data is Map ? res.data as Map : <String, dynamic>{};
      setState(() {
        _userName = _getName(profile).split(' ').first;
        _userId = profile['id']?.toString();
        _userPicture = userPicture(profile);
      });
      unawaited(_locate(homeCity: profile['location']?.toString()));
    }).catchError((_) {
      unawaited(_locate());
    }));

    unawaited(_fetchUnreadCount());
    unawaited(_wakeResting());
  }

  /// A ride I am on is resting for the night: if I have set off this
  /// morning, the server starts the day and the list is read again. Reads
  /// no location unless it is already allowed (see
  /// [LiveRideSession.wakeIfMoved]).
  Future<void> _wakeResting() async {
    final started = await LiveRideSession.instance.wakeIfMoved();
    if (started && mounted) await _fetchRides(showSkeleton: false);
  }

  String? _homeCity;

  /// Works out the rider's place and how far away each ride starts, so the
  /// nearby ones can lead.
  ///
  /// Deliberately fire-and-forget: it can cost a GPS fix and a map lookup for
  /// every start, and a list that re-orders a moment after it appears is far
  /// better than a blank screen while we wait. It never asks for location:
  /// with location off it goes by the home city on the profile.
  Future<void> _locate({String? homeCity}) async {
    if (widget.previewRides != null) return;
    if (homeCity != null) _homeCity = homeCity;
    final place = await RideLocator.instance.place(homeCity: _homeCity);
    if (!mounted) return;
    setState(() => _place = place);
    if (place == null) return;

    if (place.city.isNotEmpty) NotificationService().startNearbyRideCheck(place.city);

    final distances = await RideLocator.instance.distances(_rides, place);
    if (!mounted) return;
    setState(() => _distances = distances);

    // Said once, not on every refresh.
    final nearby = _rides.where((r) => _isUpcoming(r) && _isNear(r)).length;
    if (nearby > 0 && !_toldNearby && place.city.isNotEmpty) {
      _toldNearby = true;
      NotificationService.showInAppNotification(
        context,
        'Rides near you!',
        '$nearby ride${nearby > 1 ? 's' : ''} leaving from ${place.city}',
      );
    }
  }

  /// The rider pressed "Turn on location": the one place Home asks for it.
  Future<void> _turnOnLocation() async {
    final allowed = await RideLocator.instance.askForLocation();
    if (allowed && mounted) await _locate();
  }

  double? _kmOf(dynamic r) => _distances['${r['id']}'];

  bool _isNear(dynamic r) => rideIsNearby(r, km: _kmOf(r), city: _place?.city);

  /// "In Chennai" or "12 km away" for a card; "Nearby" or "12 km" for a row.
  String? _whereOf(dynamic r, {bool short = false}) =>
      rideWhere(r, km: _kmOf(r), city: _place?.city, short: short);

  Future<void> _fetchUnreadCount() async {
    try {
      final res    = await _apiService.client.get('/notifications');
      final notifs = (res.data is List) ? res.data as List : <dynamic>[];
      final unread = notifs.where((n) => n['isRead'] != true).length;
      if (mounted) setState(() => _unreadCount = unread);
    } catch (_) {}
  }

  List<dynamic> _parseList(dynamic raw) {
    if (raw is List) return raw;
    if (raw is Map) {
      for (final k in ['data', 'rides', 'items', 'results']) {
        if (raw[k] is List) return raw[k] as List;
      }
    }
    return [];
  }

  String _getName(dynamic u) {
    if (u == null) return 'Traveler';
    final n = '${u['name'] ?? u['fullName'] ?? ''}'.trim();
    if (n.isNotEmpty && n != 'null') return n;
    final first = u['firstName']?.toString() ?? '';
    final last  = u['lastName']?.toString()  ?? '';
    if (first.isNotEmpty) return '$first $last'.trim();
    return u['email']?.toString().split('@').first ?? 'Traveler';
  }

  List<dynamic> get _filteredRides {
    switch (_filter) {
      case 'My Rides':
        // Hosting or riding — the same test the "Your next ride" ticket uses,
        // so the two can never disagree about what is yours.
        return _rides.where(_isMine).toList();
      case 'Ongoing':
        return _rides.where(_isOngoing).toList();
      // A list of rides to go on: one that is finished or called off is not
      // in it. Your own past rides stay under "My rides".
      default: return _rides.where((r) => !rideIsOver(r)).toList();
    }
  }

  // ─── Derived lists ──────────────────────────────────────────────────────────

  /// Whether the "Leaving soon" cards are only the nearby rides. They are
  /// whenever there is a nearby ride to show; with none, or with no place to
  /// measure from, the cards are every ride leaving soon.
  bool get _soonIsNearby => _leavingSoonAnywhere.any(_isNear);

  /// The "Leaving soon" cards: nearby rides when there are any, else all of
  /// them. Rides already on the road lead, then the soonest to leave.
  List<dynamic> get _leavingSoon {
    final all = _leavingSoonAnywhere;
    final near = all.where(_isNear).toList();
    return (near.isNotEmpty ? near : all).take(6).toList();
  }

  List<dynamic> get _leavingSoonAnywhere {
    final list = _filteredRides
        .where((r) => _isUpcoming(r) || (_isOngoing(r) && !_isRejected(r)))
        .toList()
      ..sort((a, b) {
        final ra = _isOngoing(a), rb = _isOngoing(b);
        if (ra != rb) return ra ? -1 : 1;
        final da = _departureOf(a), db = _departureOf(b);
        if (da == null || db == null) {
          return da == null ? (db == null ? 0 : 1) : -1;
        }
        return da.compareTo(db);
      });
    return list;
  }

  /// When nothing is upcoming the carousel still deserves content, so it falls
  /// back to the latest rides under an honest heading rather than vanishing.
  List<dynamic> get _recentRides {
    final list = _filteredRides.where((r) => !_isRejected(r)).toList()
      ..sort((a, b) {
        final da = _departureOf(a), db = _departureOf(b);
        if (da == null || db == null) return da == null ? 1 : -1;
        return db.compareTo(da);
      });
    return list.take(6).toList();
  }

  bool _isMine(dynamic r) {
    final id = _userId;
    if (id == null) return false;
    if (r['driverId']?.toString() == id) return true;
    final driver = _driverOf(r);
    if (driver is Map && driver['id']?.toString() == id) return true;
    final passengers = r['passengers'];
    return passengers is List &&
        passengers.any((p) => p is Map && p['id']?.toString() == id);
  }

  /// The soonest ride this person is on, as host or rider.
  dynamic get _nextRide {
    final mine = _rides.where((r) => _isMine(r) && _isUpcoming(r)).toList()
      ..sort((a, b) => _departureOf(a)!.compareTo(_departureOf(b)!));
    return mine.isEmpty ? null : mine.first;
  }

  /// Opens a ride's page. From a card ([from] is its context) the page grows
  /// out of the card and the cover travels along under [heroTag].
  void _openRide(dynamic r,
      {BuildContext? from, String? heroTag, double radius = AppRadius.card}) {
    final page = RideDetailsScreen(
      rideId: r['id'].toString(),
      heroTag: heroTag,
      preview: r is Map ? r : null,
    );
    Navigator.push(
        context,
        from == null
            ? fadeThroughRoute(page)
            : openCardRoute(page, from: from, radius: radius));
  }

  void _openAllRides() =>
      Navigator.push(context, fadeThroughRoute(const AllRidesScreen()));

  void _openSearch() => Navigator.push(
        context,
        fadeThroughRoute(RideSearchScreen(
          rides: _rides,
          places: _places,
          distances: _distances,
          city: _place?.city,
          myId: _userId,
        )),
      );

  Future<void> _openNotifications() async {
    await Navigator.push(
        context, fadeThroughRoute(const NotificationsScreen()));
    _fetchUnreadCount();
  }

  // ─── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Material(
      color: c.surfaceSunken,
      child: SafeArea(
        // The tab bar floats on this screen, so the list runs underneath it and
        // pads itself by whatever the shell reports as covered.
        bottom: false,
        child: Stack(
          children: [
            RouteRefresh(
              onRefresh: () => _fetchRides(showSkeleton: false),
              color: c.brand,
              backgroundColor: c.surfaceRaised,
              child: ListView(
                controller: _scroll,
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: EdgeInsets.only(
                    bottom:
                        MediaQuery.paddingOf(context).bottom + AppSpacing.xl),
                children: [
                  _buildGreeting(),
                  _buildHeadline(),
                  _buildSearchBar(),
                  _buildFilterPills(),
                  if (_isLoading)
                    _buildLoading()
                  else ...[
                    PlaceNudge(place: _place, onTurnOn: _turnOnLocation),
                    // Sections fade up in sequence so the screen assembles
                    // rather than appearing all at once.
                    FadeSlideIn(index: 0, child: _buildFeaturedSection()),
                    FadeSlideIn(index: 1, child: _buildNextRideSection()),
                    FadeSlideIn(index: 2, child: _buildNearbyRidesSection()),
                    FadeSlideIn(index: 3, child: _buildFeaturedPlacesSection()),
                  ],
                ],
              ),
            ),
            _buildCompactBar(),
          ],
        ),
      ),
    );
  }

  // ─── Greeting ───────────────────────────────────────────────────────────────

  bool get _hasRealName =>
      _userName.isNotEmpty && _userName != 'Explorer' && _userName != 'Traveler';

  Widget _buildGreeting() {
    final c = context.c;
    final now = DateTime.now();
    final hello = now.hour < 12
        ? 'Good morning'
        : now.hour < 17
            ? 'Good afternoon'
            : 'Good evening';

    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.xs, AppSpacing.md, 0),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: 'Menu',
            child: Avatar(
              size: AppTouch.iosMin,
              name: _hasRealName ? _userName : null,
              imageUrl: _userPicture,
              onTap: _showQuickMenu,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(DateFormat('EEEE, d MMMM').format(now),
                    style: AppTypography.footnote.copyWith(color: c.ink3)),
                Text(hello,
                    style: AppTypography.bodyStrong.copyWith(color: c.ink)),
              ],
            ),
          ),
          _roundBtn(
            Icons.notifications_none_rounded,
            _openNotifications,
            tooltip: 'Notifications',
            dot: _unreadCount > 0,
          ),
        ],
      ),
    );
  }

  /// "Where to next?" — the one loud line on the screen.
  ///
  /// The lime sits under a single word as a highlighter stroke rather than
  /// colouring the text, because lime text on a light ground cannot be read.
  Widget _buildHeadline() {
    final c = context.c;
    final style = AppTypography.hero.copyWith(color: c.ink);
    // A long name would push the question off the line; drop it instead.
    final showName = _hasRealName && _userName.length <= 12;
    final tail = showName ? ', $_userName?' : '?';

    return Semantics(
      header: true,
      label: 'Where to next$tail',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Where to', style: style),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: -AppSpacing.xxs,
                      right: -AppSpacing.xxs,
                      bottom: AppSpacing.xxs,
                      height: AppSpacing.sm + 2,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.highlight,
                          borderRadius: const BorderRadius.all(
                              Radius.circular(AppSpacing.xxs)),
                        ),
                      ),
                    ),
                    Text('next', style: style),
                  ],
                ),
                Flexible(
                  child: Text(tail,
                      style: style,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// The slim bar that takes over once the greeting has scrolled away, so the
  /// screen still says where you are and search stays one tap off.
  Widget _buildCompactBar() {
    final c = context.c;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: ValueListenableBuilder<bool>(
        valueListenable: _collapsed,
        builder: (context, collapsed, child) => IgnorePointer(
          ignoring: !collapsed,
          child: AnimatedOpacity(
            opacity: collapsed ? 1 : 0,
            duration: AppDuration.base,
            child: child,
          ),
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.xxs, AppSpacing.md, AppSpacing.xs),
          decoration: BoxDecoration(
            // Opaque: at anything less, the lime ticket stub shows through.
            color: c.surfaceSunken,
            border: Border(bottom: BorderSide(color: c.rule, width: 0.5)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text('Rides',
                    style: AppTypography.display.copyWith(color: c.ink)),
              ),
              _roundBtn(Icons.search_rounded, _openSearch, tooltip: 'Search'),
              const SizedBox(width: AppSpacing.xs),
              _roundBtn(
                Icons.notifications_none_rounded,
                _openNotifications,
                tooltip: 'Notifications',
                dot: _unreadCount > 0,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A 44 pt circular button on a raised disc.
  Widget _roundBtn(IconData icon, VoidCallback onTap,
      {required String tooltip, bool dot = false}) {
    final c = context.c;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: c.surfaceRaised,
          shape: CircleBorder(side: BorderSide(color: c.rule)),
          clipBehavior: Clip.antiAlias,
          child: IconButton(
            onPressed: onTap,
            tooltip: tooltip,
            iconSize: 22,
            color: c.ink,
            constraints: const BoxConstraints(
              minWidth: AppTouch.iosMin,
              minHeight: AppTouch.iosMin,
            ),
            icon: Icon(icon),
          ),
        ),
        if (dot)
          Positioned(
            right: AppSpacing.xs + 2,
            top: AppSpacing.xs + 2,
            child: IgnorePointer(
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: c.bad,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.surfaceRaised, width: 2),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ─── Search ─────────────────────────────────────────────────────────────────

  /// A visible field. The previous one was filled with the canvas colour, so it
  /// had no edge at all, and at 38 pt it was under the minimum touch height.
  Widget _buildSearchBar() {
    final c = context.c;
    final open = _rides.where(_isUpcoming).length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
      child: Semantics(
        button: true,
        label: 'Search rides',
        child: Pressable(
          onTap: _openSearch,
          scale: 0.985,
          child: Container(
            height: 54,
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, 0, AppSpacing.sm, 0),
            decoration: BoxDecoration(
              color: c.surfaceRaised,
              borderRadius: AppRadius.panelR,
              border: Border.all(color: c.rule),
            ),
            child: Row(
              children: [
                Icon(Icons.search_rounded, color: c.ink, size: 22),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Where are you headed?',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.bodyStrong
                              .copyWith(color: c.ink)),
                      Text('Try Spiti, Goa or Coorg',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              AppTypography.footnote.copyWith(color: c.ink3)),
                    ],
                  ),
                ),
                if (!_isLoading && open > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm - 2,
                        vertical: AppSpacing.xxs + 2),
                    decoration: BoxDecoration(
                      color: c.brandWash,
                      borderRadius: AppRadius.pillR,
                    ),
                    child: Text('$open open',
                        style: AppTypography.footnote.copyWith(
                            color: c.brand, fontWeight: FontWeight.w600)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ─── Filter chips ────────────────────────────────────────────────────────────

  /// Chips show the active state and the result count inline, so you can see
  /// what a filter did without opening anything.
  Widget _buildFilterPills() {
    final c = context.c;
    final counts = <String, int>{
      'All': _rides.length,
      'My Rides': _countFor('My Rides'),
      'Ongoing': _countFor('Ongoing'),
    };

    return SizedBox(
      height: AppTouch.iosMin + AppSpacing.xs,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.xs, AppSpacing.md, 0),
        physics: const BouncingScrollPhysics(),
        children: [
          for (final entry in counts.entries) ...[
            _filterChip(entry.key, entry.value, c),
            const SizedBox(width: AppSpacing.xs),
          ],
        ],
      ),
    );
  }

  int _countFor(String filter) {
    final previous = _filter;
    _filter = filter;
    final n = _filteredRides.length;
    _filter = previous;
    return n;
  }

  Widget _filterChip(String label, int count, FlettraColors c) {
    final selected = _filter == label;
    final live = label == 'Ongoing' && count > 0;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _filter = label);
        },
        // 36 pt of chip inside a 44 pt tap target.
        child: Center(
          child: AnimatedContainer(
            duration: AppDuration.base,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md - 2),
            decoration: BoxDecoration(
              color: selected ? c.ink : c.surfaceRaised,
              borderRadius: AppRadius.pillR,
              border: Border.all(color: selected ? c.ink : c.rule),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (live) ...[
                  Container(
                    width: 7,
                    height: 7,
                    decoration:
                        BoxDecoration(color: c.ok, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: AppSpacing.xxs + 2),
                ],
                Text(label == 'My Rides' ? 'My rides' : label,
                    style: AppTypography.callout.copyWith(
                      color: selected ? c.onInk : c.ink2,
                      fontWeight: FontWeight.w600,
                    )),
                if (count > 0) ...[
                  const SizedBox(width: AppSpacing.xxs + 2),
                  Text('$count',
                      style: AppTypography.callout.copyWith(
                        color: (selected ? c.onInk : c.ink3)
                            .withValues(alpha: selected ? 0.65 : 1),
                      )),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ─── Loading and empty ───────────────────────────────────────────────────────

  /// Skeletons in the shape of what is coming, so the layout is already right
  /// when the data lands.
  Widget _buildLoading() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Leaving soon'),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: SkeletonGroup(
            child: SkeletonBox(
                height: _HeroRideCard.height, radius: AppRadius.feature),
          ),
        ),
        _buildSectionHeader('More rides'),
        const RideRowListSkeleton(count: 3),
      ],
    );
  }

  Widget _buildEmpty() {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.xxl),
      child: Center(
        child: Column(
          children: [
            Container(
              width: 72,
              height: 72,
              decoration:
                  BoxDecoration(color: c.brandWash, shape: BoxShape.circle),
              child: Icon(Icons.two_wheeler_rounded, color: c.brand, size: 32),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text('No rides here yet',
                style: AppTypography.heading.copyWith(color: c.ink)),
            const SizedBox(height: AppSpacing.xxs),
            Text('Try another filter, or post the first one with +',
                textAlign: TextAlign.center,
                style: AppTypography.callout.copyWith(color: c.ink3)),
          ],
        ),
      ),
    );
  }

  // ─── Leaving soon ────────────────────────────────────────────────────────────

  Widget _buildFeaturedSection() {
    final upcoming = _leavingSoon;
    final rides = upcoming.isNotEmpty ? upcoming : _recentRides;
    if (rides.isEmpty) return const SizedBox.shrink();
    final city = _place?.city ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          upcoming.isNotEmpty ? 'Leaving soon' : 'Recent rides',
          note: upcoming.isNotEmpty && _soonIsNearby
              ? (city.isEmpty ? 'near you' : 'near $city')
              : null,
          onSeeAll: _openAllRides,
        ),
        if (rides.length == 1)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: SizedBox(
              height: _HeroRideCard.height,
              child: _heroCard(rides.first),
            ),
          )
        else ...[
          SizedBox(
            height: _HeroRideCard.height,
            child: PageView.builder(
              controller: _heroPages,
              padEnds: false,
              itemCount: rides.length,
              itemBuilder: (context, i) => Padding(
                padding: EdgeInsets.only(
                  left: AppSpacing.md,
                  right: i == rides.length - 1 ? AppSpacing.md : 0,
                ),
                child: _heroCard(rides[i]),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          ValueListenableBuilder<int>(
            valueListenable: _heroPage,
            builder: (context, page, _) {
              final c = context.c;
              return Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < rides.length; i++)
                    AnimatedContainer(
                      duration: AppDuration.base,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == page ? 18 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: i == page ? c.ink : c.rule,
                        borderRadius: AppRadius.pillR,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  /// A "Leaving soon" card that grows into the ride's page, its cover
  /// travelling along.
  Widget _heroCard(dynamic ride) {
    final tag = rideCoverHeroTag(ride['id'], 'home-soon');
    return Builder(
      builder: (card) => _HeroRideCard(
        ride: ride,
        distance: _whereOf(ride),
        heroTag: tag,
        onTap: () => _openRide(ride,
            from: card, heroTag: tag, radius: AppRadius.feature),
      ),
    );
  }

  // ─── Your next ride ──────────────────────────────────────────────────────────

  Widget _buildNextRideSection() {
    final ride = _nextRide;
    if (ride == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Your next ride'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Builder(
            builder: (card) => _NextRideTicket(
                ride: ride,
                onTap: () =>
                    _openRide(ride, from: card, radius: AppRadius.feature)),
          ),
        ),
      ],
    );
  }

  // ─── The rest of the rides ───────────────────────────────────────────────────

  /// Everything the cards above did not show, nearby first and then the
  /// soonest to leave. When the cards are the nearby rides, what is left is
  /// further away, and says so.
  Widget _buildNearbyRidesSection() {
    const maxShown = 4;
    final inCards = {
      for (final r in (_leavingSoon.isNotEmpty ? _leavingSoon : _recentRides)) '${r['id']}',
    };
    final all = _filteredRides;
    final rides = nearbyThenSoonest(
        all.where((r) => !inCards.contains('${r['id']}')), _isNear);
    final shown = rides.take(maxShown).toList();

    // Nothing at all under this filter: say so. Nothing left over: the cards
    // already show every ride, so there is no second list to draw.
    if (all.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [_buildSectionHeader('Rides'), _buildEmpty()],
      );
    }
    if (rides.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          // "Further away" only when every ride left really is: a nearby
          // ride that is not leaving soon is listed here too.
          _soonIsNearby && !rides.any(_isNear) ? 'Further away' : 'More rides',
          count: rides.length,
          onSeeAll: _openAllRides,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Column(
            children: [
              for (var i = 0; i < shown.length; i++) ...[
                if (i > 0) const SizedBox(height: AppSpacing.xs),
                FadeSlideIn(
                  index: i,
                  child: Builder(builder: (card) {
                    final tag = rideCoverHeroTag(shown[i]['id'], 'home-row');
                    return RideRow(
                      ride: shown[i] as Map,
                      distance: _whereOf(shown[i], short: true),
                      heroTag: tag,
                      onTap: () => _openRide(shown[i],
                          from: card, heroTag: tag, radius: AppRadius.sheet),
                    );
                  }),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ─── Places ──────────────────────────────────────────────────────────────────

  static const List<Map<String, String>> _featuredPlaces = [
    {'name': 'Spiti Valley',   'tag': 'Himachal Pradesh', 'image': 'https://images.unsplash.com/photo-1581793745862-99fde7fa73d2?q=80&w=800&auto=format&fit=crop'},
    {'name': 'Ladakh',         'tag': 'Jammu & Kashmir',  'image': 'https://images.unsplash.com/photo-1583141138031-6ec630489cf2?q=80&w=800&auto=format&fit=crop'},
    {'name': 'Goa',            'tag': 'Coastal Paradise', 'image': 'https://images.unsplash.com/photo-1512343879784-a960bf40e7f2?q=80&w=800&auto=format&fit=crop'},
    {'name': 'Kerala',         'tag': 'God\'s Own Country','image': 'https://images.unsplash.com/photo-1602216056096-3b40cc0c9944?q=80&w=800&auto=format&fit=crop'},
    {'name': 'Rajasthan',      'tag': 'Land of Kings',    'image': 'https://images.unsplash.com/photo-1590050752117-238cb0fb12b1?q=80&w=800&auto=format&fit=crop'},
    {'name': 'Manali',         'tag': 'Himachal Pradesh', 'image': 'https://images.unsplash.com/photo-1626621341517-bbf3d9990a23?q=80&w=800&auto=format&fit=crop'},
    {'name': 'Coorg',          'tag': 'Karnataka',        'image': 'https://images.unsplash.com/photo-1596178060810-72f53ce9a65c?q=80&w=800&auto=format&fit=crop'},
  ];

  /// The places shown on Home and searched by name: the admin's list, or the
  /// built-in one until that has loaded.
  List<Map<String, String>> get _places {
    final apiPlaces = _destinations.whereType<Map>().map((d) => {
      'id':    d['id']?.toString() ?? '',
      'name':  d['name']?.toString() ?? '',
      // The state when it was written ("Kerala"), else the kind of place.
      'tag':   _firstWritten([d['location'], d['kind']]) ?? 'India',
      'image': ApiService.getFullImageUrl(d['imageUrl'] ?? d['coverImage'] ?? ''),
    }).where((p) => p['name']!.isNotEmpty).toList();

    return apiPlaces.isNotEmpty ? apiPlaces : _featuredPlaces;
  }

  Widget _buildFeaturedPlacesSection() {
    final places = _places;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Places riders love'),
        SizedBox(
          height: _PlaceTile.height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            itemCount: places.length,
            separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.sm),
            itemBuilder: (context, i) => _PlaceTile(
              place: places[i],
              onTap: () => _openPlace(places[i]),
            ),
          ),
        ),
      ],
    );
  }

  static String? _firstWritten(List<Object?> values) {
    for (final value in values) {
      final text = value?.toString().trim() ?? '';
      if (text.isNotEmpty) return text;
    }
    return null;
  }

  /// Opens a place's page. One the admin has listed is opened by its id; one
  /// from the built-in list by its name, which still shows its rides and photos.
  void _openPlace(Map<String, String> place) {
    final id = place['id'] ?? '';
    Navigator.push(
      context,
      fadeThroughRoute(DestinationDetailScreen(
        destinationId: id.isEmpty ? null : id,
        name: place['name'] ?? '',
        imageUrl: place['image'] ?? '',
      )),
    );
  }

  // ─── Section header ──────────────────────────────────────────────────────────

  /// [note] is a quieter phrase after the title, such as "near Chennai". It
  /// gives way first when the line is short of room.
  Widget _buildSectionHeader(String title,
      {int? count, String? note, VoidCallback? onSeeAll}) {
    final c = context.c;
    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.lg,
          onSeeAll != null ? AppSpacing.xxs : AppSpacing.md, AppSpacing.sm),
      child: SizedBox(
        // Same height with or without the button, so headings line up.
        height: 36,
        child: Row(
          children: [
            Text(title, style: AppTypography.title.copyWith(color: c.ink)),
            if (count != null && count > 0) ...[
              const SizedBox(width: AppSpacing.xs - 2),
              Text('$count',
                  style: AppTypography.title.copyWith(color: c.ink3)),
            ],
            // The note takes the room that is left, so "See all" stays at the
            // edge whether there is a note or not.
            const SizedBox(width: AppSpacing.xs - 2),
            Expanded(
              child: Text(note ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.title.copyWith(color: c.ink3)),
            ),
            if (onSeeAll != null)
              TextButton(
                onPressed: onSeeAll,
                style: TextButton.styleFrom(
                  foregroundColor: c.brand,
                  padding:
                      const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                  textStyle: AppTypography.callout
                      .copyWith(fontWeight: FontWeight.w600),
                ),
                child: const Text('See all'),
              ),
          ],
        ),
      ),
    );
  }

  // ─── Quick menu ──────────────────────────────────────────────────────────────

  void _showQuickMenu() {
    HapticFeedback.mediumImpact();
    showModalBottomSheet(
      showDragHandle: false,
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        margin: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: context.c.surfaceRaised, borderRadius: BorderRadius.circular(28)),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(width: 38, height: 4, decoration: BoxDecoration(color: context.c.ink3, borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(children: [
                  Container(
                    width: 44, height: 44,
                    decoration: BoxDecoration(
                      color: context.c.brand,
                      shape: BoxShape.circle,
                    ),
                    child: Center(child: Text(
                      _userName.isNotEmpty ? _userName[0].toUpperCase() : 'T',
                      style: AppTypography.dmSans(color: context.c.onBrand, fontWeight: FontWeight.w700, fontSize: 18),
                    )),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_userName, style: AppTypography.dmSans(fontSize: 16, fontWeight: FontWeight.w800, color: context.c.ink), maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text('Flettra Explorer', style: AppTypography.dmSans(fontSize: 12, color: context.c.ink3)),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              const Divider(height: 1),
              ...[
                _menuItem(Icons.home_rounded,           'Home',          () => Navigator.pop(context)),
                _menuItem(Icons.directions_car_rounded, 'My Rides',      () => Navigator.pop(context)),
                _menuItem(Icons.groups_rounded,         'Groups',        () => Navigator.pop(context)),
                _menuItem(Icons.notifications_rounded,  'Notifications', () {
                  Navigator.pop(context);
                  Navigator.push(context, fadeThroughRoute(const NotificationsScreen()));
                }),
              ],
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menuItem(IconData icon, String label, VoidCallback onTap) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
      leading: Container(
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(color: context.c.brand.withOpacity(0.08), borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, color: context.c.brand, size: 18),
      ),
      title: Text(label, style: AppTypography.dmSans(fontSize: 14, fontWeight: FontWeight.w700, color: context.c.ink)),
      trailing: Icon(Icons.arrow_forward_ios_rounded, size: 12, color: context.c.ink3),
      onTap: onTap,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Reading a ride
//
// Pure functions over the ride map the API returns, shared by every card on
// this screen so that two cards can never disagree about the same ride.
// ─────────────────────────────────────────────────────────────────────────────

dynamic _driverOf(dynamic r) {
  return (r['driver'] is Map ? r['driver'] : null) ??
      (r['creator'] is Map ? r['creator'] : null) ??
      (r['user'] is Map ? r['user'] : null) ??
      (r['organizer'] is Map ? r['organizer'] : null);
}

/// Host first, then everyone who has joined.
List<Map<String, dynamic>> _peopleOf(dynamic r) {
  final out = <Map<String, dynamic>>[];
  final driver = _driverOf(r);
  if (driver is Map) out.add(Map<String, dynamic>.from(driver));
  final passengers = r['passengers'];
  if (passengers is List) {
    for (final p in passengers) {
      if (p is Map) out.add(Map<String, dynamic>.from(p));
    }
  }
  return out;
}

DateTime? _departureOf(dynamic r) {
  final raw = r['departureDate'];
  if (raw == null) return null;
  return DateTime.tryParse(raw.toString())?.toLocal();
}

bool _isRejected(dynamic r) =>
    (r['adminStatus']?.toString() ?? 'active') == 'rejected';

bool _isOngoing(dynamic r) => rideIsOnRoad(r);

/// Not finished, not removed, and leaving today or later.
bool _isUpcoming(dynamic r) {
  if (_isRejected(r)) return false;
  final s = (r['status'] ?? '').toString().toLowerCase();
  if (s == 'completed' || s == 'cancelled' || s == 'canceled') return false;
  final date = _departureOf(r);
  if (date == null) return false;
  return !DateUtils.dateOnly(date).isBefore(DateUtils.dateOnly(DateTime.now()));
}

bool _hasPrice(dynamic r) =>
    (double.tryParse(r['pricePerSeat']?.toString() ?? '') ?? 0) > 0;

String _rideTitle(dynamic r) {
  final name = (r['name'] ?? r['title'])?.toString().trim() ?? '';
  if (name.isNotEmpty) return name;
  final origin = r['origin']?.toString().trim() ?? '';
  final dest = r['destination']?.toString().trim() ?? '';
  if (origin.isNotEmpty && dest.isNotEmpty) return '$origin to $dest';
  return dest.isNotEmpty ? dest : (origin.isNotEmpty ? origin : 'Ride');
}

String _routeText(dynamic r) {
  final origin = r['origin']?.toString().trim() ?? '';
  final dest = r['destination']?.toString().trim() ?? '';
  if (origin.isNotEmpty && dest.isNotEmpty) return '$origin to $dest';
  return origin.isNotEmpty ? origin : dest;
}

String _modeOf(dynamic r) =>
    (r['transportMode'] ?? 'car').toString().trim().toLowerCase();

IconData _modeIcon(dynamic r) => switch (_modeOf(r)) {
      'bike' || 'motorcycle' || 'motorbike' => Icons.two_wheeler_rounded,
      'bus' => Icons.directions_bus_rounded,
      'train' => Icons.train_rounded,
      _ => Icons.directions_car_rounded,
    };

String _modeLabel(dynamic r) {
  final mode = _modeOf(r);
  if (mode.isEmpty) return 'Car';
  return mode[0].toUpperCase() + mode.substring(1);
}

String _firstName(Map<String, dynamic>? person) {
  if (person == null) return '';
  final name = userName(person, fallback: '');
  return name.isEmpty ? '' : name.split(RegExp(r'\s+')).first;
}

// ─────────────────────────────────────────────────────────────────────────────
// Leaving soon — the photo card
// ─────────────────────────────────────────────────────────────────────────────

class _HeroRideCard extends StatelessWidget {
  const _HeroRideCard(
      {required this.ride, required this.onTap, this.distance, this.heroTag});

  final dynamic ride;
  final VoidCallback onTap;

  /// The cover's `Hero` tag, shared with the ride page it opens.
  final String? heroTag;

  /// Where the ride starts from the rider: "In Chennai" or "12 km away".
  /// Null when not known.
  final String? distance;

  static const double height = 316;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final date = _departureOf(ride);
    final people = _peopleOf(ride);
    final seats = int.tryParse('${ride['seatsAvailable'] ?? ''}') ?? 0;

    return Semantics(
      button: true,
      label: [
        _rideTitle(ride),
        _routeText(ride),
        if (distance != null) distance,
      ].join(', '),
      child: Pressable(
        onTap: onTap,
        scale: 0.98,
        child: ClipRRect(
          borderRadius: AppRadius.featureR,
          child: Stack(
            fit: StackFit.expand,
            children: [
              LayoutBuilder(builder: (context, box) {
                final cover = RideCover(
                    ride: ride, width: box.maxWidth, height: box.maxHeight);
                return heroTag == null
                    ? cover
                    : cardCoverHero(tag: heroTag!, child: cover);
              }),
              if (distance != null)
                Positioned(
                  top: AppSpacing.sm,
                  left: AppSpacing.sm,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs + 2, vertical: AppSpacing.xxs + 1),
                    decoration: BoxDecoration(
                      color: c.surfaceRaised.withValues(alpha: 0.95),
                      borderRadius: AppRadius.pillR,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.near_me_rounded, size: 14, color: c.brand),
                        const SizedBox(width: AppSpacing.xxs),
                        Text(distance!,
                            style: AppTypography.footnote.copyWith(
                                color: c.ink, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              if (date != null)
                Positioned(
                  top: AppSpacing.sm,
                  right: AppSpacing.sm,
                  child: _DateTile(date: date),
                ),
              Positioned(
                left: AppSpacing.xs + 2,
                right: AppSpacing.xs + 2,
                bottom: AppSpacing.xs + 2,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Who is going and how much room is left sit on the photo,
                    // which leaves the route a full line of its own below.
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (people.isNotEmpty)
                          Flexible(child: _RidersPill(people: people))
                        else
                          const SizedBox.shrink(),
                        const SizedBox(width: AppSpacing.xs),
                        // A ride on the road has no seats to offer.
                        _isOngoing(ride)
                            ? OnRoadPill(text: rideOnRoadLabel(ride))
                            : _SeatsPill(seats: seats),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Container(
                      padding: const EdgeInsets.fromLTRB(AppSpacing.md - 2,
                          AppSpacing.sm, AppSpacing.md - 2, AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: c.surfaceRaised.withValues(alpha: 0.95),
                        borderRadius: AppRadius.panelR,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // The title and the amount share a line when they
                          // fit. When they do not, the amount drops below and
                          // the title gets the full width, up to two lines.
                          SizedBox(
                            width: double.infinity,
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.end,
                              spacing: AppSpacing.sm,
                              runSpacing: 2,
                              children: [
                                Text(_rideTitle(ride),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.title
                                        .copyWith(color: c.ink)),
                                _PriceInline(ride: ride),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          _RouteRow(ride: ride),
                          if (_isOngoing(ride)) ...[
                            const SizedBox(height: AppSpacing.xxs),
                            Text(
                                '${rideStartedLabel(ride)} · ${rideRidingLabel(ride)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.footnote
                                    .copyWith(color: c.ink2)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DateTile extends StatelessWidget {
  const _DateTile({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: 48,
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs - 1),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.cardR,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${date.day}',
              style: AppTypography.title
                  .copyWith(color: c.ink, fontWeight: FontWeight.w800, height: 1.05)),
          Text(DateFormat('MMM').format(date).toUpperCase(),
              style: AppTypography.caption
                  .copyWith(color: c.ink3, letterSpacing: 1)),
        ],
      ),
    );
  }
}

/// Up to three faces, then a count. The label always carries the full number,
/// so a ride with fourteen people reads "14 riding" next to three faces and
/// "+11" — nothing is hidden behind the stack.
class _RiderFaces extends StatelessWidget {
  const _RiderFaces({required this.people});

  final List<Map<String, dynamic>> people;

  static const double size = 22;
  static const int max = 3;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final shown = people.take(max).toList();
    final extra = people.length - shown.length;
    final step = size - 7;

    return SizedBox(
      height: size + 4,
      width: shown.length * step + 11 + (extra > 0 ? step + 8 : 0),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: i * step,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                    color: c.surfaceRaised, shape: BoxShape.circle),
                // First name only, so the fallback is a single initial — two
                // letters do not fit a 22 pt disc.
                child: Avatar(
                  size: size,
                  name: _firstName(shown[i]),
                  imageUrl: userPicture(shown[i]),
                ),
              ),
            ),
          if (extra > 0)
            Positioned(
              left: shown.length * step,
              child: Container(
                height: size + 4,
                constraints: BoxConstraints(minWidth: size + 4),
                padding: const EdgeInsets.symmetric(horizontal: 5),
                decoration: BoxDecoration(
                  color: c.ink,
                  borderRadius: AppRadius.pillR,
                  border: Border.all(color: c.surfaceRaised, width: 2),
                ),
                alignment: Alignment.center,
                child: Text('+$extra',
                    style: AppTypography.caption
                        .copyWith(color: c.onInk, letterSpacing: 0)),
              ),
            ),
        ],
      ),
    );
  }
}

class _RidersPill extends StatelessWidget {
  const _RidersPill({required this.people});

  final List<Map<String, dynamic>> people;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final host = _firstName(people.first);
    final label = people.length == 1
        ? (host.isEmpty ? 'Just the host' : '$host hosts')
        : '${people.length} riding';

    return Container(
      padding: const EdgeInsets.fromLTRB(3, 3, AppSpacing.sm - 1, 3),
      decoration: BoxDecoration(
        color: c.surfaceRaised.withValues(alpha: 0.93),
        borderRadius: AppRadius.pillR,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _RiderFaces(people: people),
          const SizedBox(width: AppSpacing.xxs),
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.footnote
                    .copyWith(color: c.ink, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

class _SeatsPill extends StatelessWidget {
  const _SeatsPill({required this.seats});

  final int seats;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final full = seats <= 0;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm - 1, vertical: AppSpacing.xs - 1),
      decoration: BoxDecoration(
        color: full ? c.ink : c.surfaceRaised.withValues(alpha: 0.93),
        borderRadius: AppRadius.pillR,
      ),
      child: Text(
        full ? 'Full' : (seats == 1 ? '1 seat left' : '$seats seats left'),
        style: AppTypography.footnote.copyWith(
            color: full ? c.onInk : c.ink, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// "₹6,500 budget" for an estimate, "₹21,000 cost" for a package price.
class _PriceInline extends StatelessWidget {
  const _PriceInline({required this.ride});

  final dynamic ride;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final type = ridePriceType(ride);
    if (!_hasPrice(ride)) {
      return Text('${type.label} TBD',
          style: AppTypography.footnote.copyWith(color: c.ink3));
    }
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
              text: '₹${formatRupees(ride['pricePerSeat'])}',
              style: AppTypography.title
                  .copyWith(color: c.ink, fontWeight: FontWeight.w800)),
          TextSpan(
              text: '  ${type.tag}',
              style: AppTypography.footnote.copyWith(color: c.ink3)),
        ],
      ),
      maxLines: 1,
    );
  }
}

/// Origin, a dashed line, destination — with the vehicle in front.
///
/// Each place name may take up to half of what is left after the line's
/// minimum length, so "Kanniyakumari" and "Uttarakhand" both fit in full and
/// only something like "Thiruvananthapuram" is shortened.
class _RouteRow extends StatelessWidget {
  const _RouteRow({required this.ride});

  final dynamic ride;

  static const double _minLine = 22;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final origin = ride['origin']?.toString().trim() ?? '';
    final dest = ride['destination']?.toString().trim() ?? '';
    final style =
        AppTypography.callout.copyWith(color: c.ink, fontWeight: FontWeight.w600);
    final icon = Icon(_modeIcon(ride), size: 17, color: c.ink2);

    if (origin.isEmpty || dest.isEmpty) {
      return Row(
        children: [
          icon,
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(origin.isEmpty ? dest : origin,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final cap =
            ((box.maxWidth - 17 - AppSpacing.xs * 3 - _minLine) / 2)
                .clamp(40.0, double.infinity);
        return Row(
          children: [
            icon,
            const SizedBox(width: AppSpacing.xs),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: cap),
              child: Text(origin,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: SizedBox(
                height: 10,
                child: CustomPaint(
                  painter: _RouteLinePainter(
                      line: c.ink3, dot: c.ink, hole: c.surfaceRaised),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: cap),
              child: Text(dest,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
            ),
          ],
        );
      },
    );
  }
}

/// An open ring where the ride starts, a dashed line, a solid dot where it ends.
class _RouteLinePainter extends CustomPainter {
  const _RouteLinePainter(
      {required this.line, required this.dot, required this.hole});

  final Color line;
  final Color dot;
  final Color hole;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    const r = 3.5;
    final dash = Paint()
      ..color = line
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    for (var x = r * 2 + 3; x < size.width - r * 2 - 3; x += 6) {
      final end = (x + 2.5).clamp(0.0, size.width - r * 2 - 2);
      canvas.drawLine(Offset(x, y), Offset(end, y), dash);
    }
    canvas.drawCircle(Offset(r, y), r, Paint()..color = hole);
    canvas.drawCircle(
        Offset(r, y),
        r - 0.75,
        Paint()
          ..color = dot
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
    canvas.drawCircle(Offset(size.width - r, y), r, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(_RouteLinePainter old) =>
      old.line != line || old.dot != dot || old.hole != hole;
}

// ─────────────────────────────────────────────────────────────────────────────
// Your next ride — the ticket
// ─────────────────────────────────────────────────────────────────────────────

class _NextRideTicket extends StatelessWidget {
  const _NextRideTicket({required this.ride, required this.onTap});

  final dynamic ride;
  final VoidCallback onTap;

  static const double _stub = 84;
  static const double _notch = 16;

  String _when(DateTime date) {
    if (_isOngoing(ride)) {
      final label = rideOnRoadLabel(ride);
      return label == OnRoadPill.label ? 'On the road now' : label;
    }
    final days = DateUtils.dateOnly(date)
        .difference(DateUtils.dateOnly(DateTime.now()))
        .inDays;
    if (days <= 0) return 'Leaves today';
    if (days == 1) return 'Leaves tomorrow';
    return 'Leaves in $days days';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final date = _departureOf(ride) ?? DateTime.now();
    final people = _peopleOf(ride);
    final others = people.length - 1;
    final title = _rideTitle(ride);
    final route = _routeText(ride);
    final showRoute =
        route.isNotEmpty && title.toLowerCase() != route.toLowerCase();

    return Semantics(
      button: true,
      label: 'Your next ride, ${_rideTitle(ride)}, ${_when(date)}',
      child: Pressable(
        onTap: onTap,
        scale: 0.98,
        child: SizedBox(
          // Grows with the person's text size so the lines never collide.
          height: 118 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: AppRadius.featureR,
                  child: ColoredBox(
                    color: c.surfaceRaised,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // The stub: the one place the lime is used as a fill.
                        Container(
                          width: _stub,
                          color: c.highlight,
                          alignment: Alignment.center,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(DateFormat('EEE').format(date).toUpperCase(),
                                  style: AppTypography.caption.copyWith(
                                      color: c.onHighlight, letterSpacing: 1.3)),
                              Text('${date.day}',
                                  style: AppTypography.hero.copyWith(
                                      color: c.onHighlight, height: 1.08)),
                              Text(DateFormat('MMM').format(date).toUpperCase(),
                                  style: AppTypography.caption.copyWith(
                                      color: c.onHighlight, letterSpacing: 1.3)),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(AppSpacing.md,
                                AppSpacing.sm, AppSpacing.xs, AppSpacing.sm),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_when(date).toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.caption.copyWith(
                                        color: c.brand, letterSpacing: 0.9)),
                                const SizedBox(height: 2),
                                Text(title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.heading
                                        .copyWith(color: c.ink)),
                                Text(
                                    showRoute
                                        ? '$route · ${_modeLabel(ride)}'
                                        : _modeLabel(ride),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.callout
                                        .copyWith(color: c.ink2)),
                                const Spacer(),
                                Row(
                                  children: [
                                    if (people.isNotEmpty) ...[
                                      _RiderFaces(people: people),
                                      const SizedBox(width: AppSpacing.xxs),
                                    ],
                                    Expanded(
                                      child: Text(
                                          others <= 0
                                              ? 'Just you so far'
                                              : 'You + $others riding',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.footnote
                                              .copyWith(color: c.ink2)),
                                    ),
                                    Icon(Icons.chevron_right_rounded,
                                        size: 22, color: c.ink3),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // The tear line: two notches bitten out of the card, with a
              // dashed seam between them, all in the canvas colour.
              Positioned(
                left: _stub - 1,
                top: _notch / 2 + 4,
                bottom: _notch / 2 + 4,
                width: 2,
                child: CustomPaint(painter: _SeamPainter(color: c.surfaceSunken)),
              ),
              for (final top in const [true, false])
                Positioned(
                  left: _stub - _notch / 2,
                  top: top ? -_notch / 2 : null,
                  bottom: top ? null : -_notch / 2,
                  child: Container(
                    width: _notch,
                    height: _notch,
                    decoration: BoxDecoration(
                        color: c.surfaceSunken, shape: BoxShape.circle),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeamPainter extends CustomPainter {
  const _SeamPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final x = size.width / 2;
    for (var y = 2.0; y < size.height; y += 8) {
      canvas.drawLine(
          Offset(x, y), Offset(x, (y + 3).clamp(0.0, size.height)), paint);
    }
  }

  @override
  bool shouldRepaint(_SeamPainter old) => old.color != color;
}

// ─────────────────────────────────────────────────────────────────────────────
// Places riders love
// ─────────────────────────────────────────────────────────────────────────────

class _PlaceTile extends StatelessWidget {
  const _PlaceTile({required this.place, required this.onTap});

  final Map<String, String> place;
  final VoidCallback onTap;

  static const double width = 132;
  static const double height = 164;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: [place['name'], place['tag']]
          .where((part) => (part ?? '').isNotEmpty)
          .join(', '),
      child: Pressable(
        onTap: onTap,
        borderRadius: AppRadius.panelR,
        child: ExcludeSemantics(child: _tile(c)),
      ),
    );
  }

  Widget _tile(FlettraColors c) {
    return ClipRRect(
      borderRadius: AppRadius.panelR,
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            SafeNetworkImage(
              url: place['image'] ?? '',
              width: width,
              height: height,
              errorWidget: ColoredBox(
                color: c.brandWash,
                child: Align(
                  alignment: const Alignment(0, -0.4),
                  child: Icon(Icons.landscape_rounded,
                      size: 40, color: c.brand.withValues(alpha: 0.4)),
                ),
              ),
            ),
            Positioned(
              left: AppSpacing.xxs + 2,
              right: AppSpacing.xxs + 2,
              bottom: AppSpacing.xxs + 2,
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm - 2, vertical: AppSpacing.xs - 1),
                decoration: BoxDecoration(
                  color: c.surfaceRaised.withValues(alpha: 0.95),
                  borderRadius: AppRadius.cardR,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(place['name'] ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.callout.copyWith(
                            color: c.ink, fontWeight: FontWeight.w600)),
                    Text(place['tag'] ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.footnote.copyWith(color: c.ink3)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
