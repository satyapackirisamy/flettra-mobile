import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/my_gender.dart';
import '../services/ride_locator.dart';
import '../services/rides_changed.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/money.dart';
import '../utils/ride_filters.dart';
import '../utils/ride_status.dart';
import '../widgets/gender_ask_card.dart';
import '../widgets/main_dock.dart';
import '../widgets/motion.dart';
import '../widgets/place_nudge.dart';
import '../widgets/ride_row.dart';
import '../widgets/skeleton.dart';
import 'main_screen.dart';
import 'ride_details_screen.dart';
import 'ride_search_screen.dart';

/// Whose rides, and at what stage, the list is showing.
enum _Scope {
  all('All'),
  mine('My rides'),
  ongoing('Ongoing'),
  history('History');

  const _Scope(this.label);
  final String label;
}

/// Every ride, with the ways to narrow them down.
///
/// Reached from "See all" on Home and, as Trip history, from Settings. It
/// carries the app's menu bar: it used to be a page with no way to another
/// tab but backing out of it.
class AllRidesScreen extends StatefulWidget {
  const AllRidesScreen({super.key, this.history = false});

  /// Opened as "Trip History" from Settings: starts on the rider's own past
  /// rides instead of everyone's.
  final bool history;

  @override
  State<AllRidesScreen> createState() => _AllRidesScreenState();
}

class _AllRidesScreenState extends State<AllRidesScreen> {
  final ApiService _apiService = ApiService();
  final AuthService _authService = AuthService();

  List<dynamic> _allRides = [];
  List<dynamic> _myRides = [];
  List<Map<String, String>> _places = const [];
  bool _isLoading = true;
  String? _myUserId;
  String? _homeCity;

  late _Scope _scope = widget.history ? _Scope.history : _Scope.all;
  RideFilter _filter = const RideFilter();

  /// Where "nearby" is measured from, and how far each ride starts from it.
  RiderPlace? _place;
  Map<String, double> _distances = const {};

  @override
  void initState() {
    super.initState();
    ridesChanged.addListener(_onRidesChanged);
    _fetch();
  }

  @override
  void dispose() {
    ridesChanged.removeListener(_onRidesChanged);
    super.dispose();
  }

  /// A ride changed somewhere else: reload what is on screen, quietly.
  void _onRidesChanged() {
    if (mounted) _fetch(showSkeleton: false);
  }

  // ─── Data ───────────────────────────────────────────────────────────────────

  Future<void> _fetch({bool showSkeleton = true}) async {
    if (showSkeleton) setState(() => _isLoading = true);

    // Fetch each source independently so a failure in one (e.g. /rides/my-rides)
    // doesn't wipe out the others — previously a single throw left every list empty.
    final results = await Future.wait([
      _authService.getUser().then<dynamic>((u) => u).catchError((_) => null),
      _apiService.client.get('/rides').then<dynamic>((r) => r.data).catchError((_) => null),
      _apiService.getMyRides().then<dynamic>((r) => r.data).catchError((_) => null),
    ]);

    if (!mounted) return;
    final user = results[0];
    setState(() {
      if (user is Map) {
        _myUserId = user['id']?.toString();
        _homeCity = user['location']?.toString();
        noteMyProfile(user);
      }
      // Rides to go on: finished and called-off ones are left out. Your own
      // past rides are under My rides and History.
      if (results[1] != null) {
        _allRides = _parseList(results[1]).where((r) => !rideIsOver(r)).toList();
      }
      if (results[2] != null) _myRides = _parseList(results[2]);
      _isLoading = false;
    });

    unawaited(_locate());
    unawaited(_loadPlaces());
  }

  /// Finds the rider's place and how far away each ride starts. The list is
  /// already on screen; this only re-orders it when the answer arrives.
  Future<void> _locate() async {
    final place = await RideLocator.instance.place(homeCity: _homeCity);
    if (!mounted) return;
    setState(() => _place = place);
    if (place == null) return;

    final distances =
        await RideLocator.instance.distances([..._allRides, ..._myRides], place);
    if (mounted) setState(() => _distances = distances);
  }

  /// Places for the search page. A search works without them.
  Future<void> _loadPlaces() async {
    try {
      final res = await _apiService.getDestinations();
      final places = _parseList(res.data)
          .whereType<Map>()
          .map((d) => {
                'id': d['id']?.toString() ?? '',
                'name': d['name']?.toString() ?? '',
                'tag': '${d['location'] ?? d['kind'] ?? ''}'.trim(),
                'image': ApiService.getFullImageUrl(d['imageUrl'] ?? d['coverImage'] ?? ''),
              })
          .where((p) => p['name']!.isNotEmpty)
          .toList();
      if (mounted) setState(() => _places = places);
    } catch (_) {}
  }

  Future<void> _turnOnLocation() async {
    final allowed = await RideLocator.instance.askForLocation();
    if (allowed && mounted) await _locate();
  }

  List<dynamic> _parseList(dynamic raw) {
    if (raw is List) return raw;
    if (raw is Map) {
      for (final key in ['data', 'rides', 'items', 'results']) {
        if (raw[key] is List) return raw[key] as List<dynamic>;
      }
    }
    return [];
  }

  // ─── What the list shows ────────────────────────────────────────────────────

  double? _kmOf(dynamic ride) => _distances['${ride['id']}'];

  bool _isNear(dynamic ride) => rideIsNearby(ride, km: _kmOf(ride), city: _place?.city);

  /// A ride of mine that is finished, called off, or left before today
  /// without ever being started.
  bool _isPast(dynamic ride) =>
      rideIsOver(ride) || (!rideIsOnRoad(ride) && !rideIsUpcoming(ride));

  List<dynamic> _inScope(_Scope scope) => switch (scope) {
        _Scope.all => _allRides,
        _Scope.mine => _myRides,
        _Scope.ongoing => _allRides.where(rideIsOnRoad).toList(),
        _Scope.history => _myRides.where(_isPast).toList(),
      };

  int _latestFirst(dynamic a, dynamic b) {
    final leavesA = rideDeparture(a), leavesB = rideDeparture(b);
    if (leavesA == null || leavesB == null) return leavesA == null ? 1 : -1;
    return leavesB.compareTo(leavesA);
  }

  List<dynamic> _shown([RideFilter? filter]) {
    final using = filter ?? _filter;
    final list = _inScope(_scope)
        .where((r) => using.matches(r, km: _kmOf(r), city: _place?.city))
        .toList();

    switch (_scope) {
      case _Scope.history:
        return list..sort(_latestFirst);
      case _Scope.mine:
        // What is still to come leads, soonest first; then what is behind,
        // most recent first.
        final ahead = list.where((r) => !_isPast(r)).toList()..sort(compareSoonest);
        final behind = list.where(_isPast).toList()..sort(_latestFirst);
        return [...ahead, ...behind];
      case _Scope.all:
      case _Scope.ongoing:
        return nearbyThenSoonest(list, _isNear);
    }
  }

  /// Every vehicle the rides in view come by, for the filter sheet.
  List<String> get _modes {
    final seen = <String>{for (final r in _inScope(_scope)) rideMode(r)};
    const order = ['bike', 'car', 'bus', 'train'];
    return [
      ...order.where(seen.contains),
      ...seen.where((mode) => !order.contains(mode)),
    ];
  }

  // ─── Leaving the page ───────────────────────────────────────────────────────

  /// Opens a ride's page, grown out of its row ([from]) with the cover
  /// travelling along under [heroTag].
  void _openRide(dynamic ride, {required BuildContext from, String? heroTag}) =>
      Navigator.push(
        context,
        openCardRoute(
          RideDetailsScreen(
            rideId: '${ride['id']}',
            heroTag: heroTag,
            preview: ride is Map ? ride : null,
          ),
          from: from,
          radius: AppRadius.sheet,
        ),
      );

  void _openSearch() {
    final seen = <String>{};
    final rides = [
      for (final ride in [..._allRides, ..._myRides])
        if (ride is Map && seen.add('${ride['id']}')) ride,
    ];
    Navigator.push(
      context,
      fadeThroughRoute(RideSearchScreen(
        rides: rides,
        places: _places,
        distances: _distances,
        city: _place?.city,
        myId: _myUserId,
      )),
    );
  }

  /// A press on the menu bar: back to the main page, on the tab pressed.
  void _goToTab(int index, {bool refresh = false}) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    MainScreen.showTab(index, refresh: refresh);
  }

  Future<void> _openFilters() async {
    final picked = await showModalBottomSheet<RideFilter>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _FilterSheet(
        filter: _filter,
        modes: _modes,
        countFor: (filter) => _shown(filter).length,
      ),
    );
    if (picked != null && mounted) setState(() => _filter = picked);
  }

  // ─── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surfaceSunken,
      // The list runs under the menu bar, as it does on Home.
      extendBody: true,
      bottomNavigationBar: MainDock(
        // The tab this page belongs to: Rides, or You for Trip history.
        currentIndex: widget.history ? 3 : 0,
        floating: true,
        onTab: _goToTab,
        onPostCreated: () => _goToTab(1, refresh: true),
        onRideCreated: () {
          MainScreen.refreshRides();
          _fetch(showSkeleton: false);
        },
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(c),
            _buildSearchBar(c),
            _buildScopes(c),
            _buildQuickFilters(c),
            Expanded(child: _buildList(c)),
          ],
        ),
      ),
    );
  }

  // ─── Header ─────────────────────────────────────────────────────────────────

  Widget _buildHeader(FlettraColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xxs, AppSpacing.xxs, AppSpacing.md, 0),
      child: Row(
        children: [
          if (Navigator.of(context).canPop())
            IconButton(
              tooltip: 'Back',
              icon: Icon(Icons.arrow_back_rounded, color: c.ink),
              onPressed: () => Navigator.of(context).maybePop(),
            )
          else
            const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              widget.history ? 'Trip history' : 'All rides',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.display.copyWith(color: c.ink),
            ),
          ),
        ],
      ),
    );
  }

  /// Looks like a field, opens the search page: search has its own page with
  /// room for grouped results, where a box above this list had none.
  Widget _buildSearchBar(FlettraColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, 0),
      child: Semantics(
        button: true,
        label: 'Search rides and places',
        child: Pressable(
          onTap: _openSearch,
          scale: 0.985,
          child: ExcludeSemantics(
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              decoration: BoxDecoration(
                color: c.surfaceRaised,
                borderRadius: AppRadius.panelR,
                border: Border.all(color: c.rule),
              ),
              child: Row(
                children: [
                  Icon(Icons.search_rounded, color: c.ink2, size: 22),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text('A city, a place or a ride',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.body.copyWith(color: c.ink3)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ─── Scopes ─────────────────────────────────────────────────────────────────

  Widget _buildScopes(FlettraColors c) {
    return SizedBox(
      height: AppTouch.iosMin + AppSpacing.xs,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, 0),
        children: [
          for (final scope in _Scope.values) ...[
            _scopeChip(c, scope),
            const SizedBox(width: AppSpacing.xs),
          ],
        ],
      ),
    );
  }

  Widget _scopeChip(FlettraColors c, _Scope scope) {
    final selected = _scope == scope;
    final count = _isLoading ? 0 : _inScope(scope).length;
    final live = scope == _Scope.ongoing && count > 0;
    return Semantics(
      button: true,
      selected: selected,
      label: count > 0 ? '${scope.label}, $count' : scope.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _scope = scope);
        },
        // 36 pt of chip inside a 44 pt tap target.
        child: Center(
          child: ExcludeSemantics(
            child: AnimatedContainer(
              duration: AppDuration.base,
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md - 2),
              decoration: BoxDecoration(
                color: selected ? c.solid : c.surfaceRaised,
                borderRadius: AppRadius.pillR,
                border: Border.all(color: selected ? c.solid : c.rule),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (live) ...[
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(color: c.ok, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: AppSpacing.xxs + 2),
                  ],
                  Text(scope.label,
                      style: AppTypography.callout.copyWith(
                          color: selected ? c.onSolid : c.ink2, fontWeight: FontWeight.w600)),
                  if (count > 0) ...[
                    const SizedBox(width: AppSpacing.xxs + 2),
                    Text('$count',
                        style: AppTypography.callout.copyWith(
                            color: (selected ? c.onSolid : c.ink3)
                                .withValues(alpha: selected ? 0.65 : 1))),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ─── Quick filters ──────────────────────────────────────────────────────────

  Widget _buildQuickFilters(FlettraColors c) {
    final more = _filter.sheetCount;
    return SizedBox(
      height: AppTouch.iosMin,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        children: [
          _FilterChip(
            label: more > 0 ? 'Filters · $more' : 'Filters',
            icon: Icons.tune_rounded,
            selected: more > 0,
            tick: false,
            onTap: _openFilters,
          ),
          const SizedBox(width: AppSpacing.xs),
          for (final chip in RideQuick.values) ...[
            _FilterChip(
              label: chip.label,
              selected: _filter.quick.contains(chip),
              onTap: () => setState(() => _filter = _filter.toggled(chip)),
            ),
            const SizedBox(width: AppSpacing.xs),
          ],
        ],
      ),
    );
  }

  // ─── List ───────────────────────────────────────────────────────────────────

  Widget _buildList(FlettraColors c) {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.only(top: AppSpacing.xs),
        child: RideRowListSkeleton(count: 6),
      );
    }

    final rides = _shown();
    final bottom = MediaQuery.paddingOf(context).bottom + AppSpacing.xl;
    // Distance only means something for rides still to be joined.
    final byPlace = _scope == _Scope.all || _scope == _Scope.ongoing;

    return RouteRefresh(
      onRefresh: () => _fetch(showSkeleton: false),
      color: c.brand,
      backgroundColor: c.surfaceRaised,
      child: ListView(
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        padding: EdgeInsets.only(bottom: bottom),
        children: [
          // For a rider who was never asked, over the rides to join: takes
          // no room otherwise.
          if (_scope == _Scope.all)
            GenderAskCard(onAnswered: () => _fetch(showSkeleton: false)),
          if (byPlace)
            PlaceNudge(
              place: _place,
              onTurnOn: _turnOnLocation,
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xxs, AppSpacing.xxs, 0),
            ),
          _buildCount(c, rides.length, byPlace),
          if (rides.isEmpty)
            _buildEmpty(c)
          else
            for (var i = 0; i < rides.length; i++)
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.xs),
                child: FadeSlideIn(
                  // Keyed by ride, so a filter change moves rows rather than
                  // replaying every entrance.
                  key: ValueKey('${rides[i]['id']}'),
                  index: i.clamp(0, 8),
                  child: Builder(builder: (card) {
                    final tag = rideCoverHeroTag(rides[i]['id'], 'all-rides');
                    return RideRow(
                      ride: rides[i] as Map,
                      distance: byPlace
                          ? rideWhere(rides[i],
                              km: _kmOf(rides[i]), city: _place?.city, short: true)
                          : null,
                      mine: rideIsHostedBy(rides[i], _myUserId),
                      heroTag: tag,
                      onTap: () => _openRide(rides[i], from: card, heroTag: tag),
                    );
                  }),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildCount(FlettraColors c, int count, bool byPlace) {
    final order = switch (_scope) {
      _Scope.history => 'latest first',
      _Scope.mine => 'coming up first',
      _ => _place != null ? 'nearest first, then soonest' : 'soonest first',
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(
          AppSpacing.md, byPlace ? 0 : AppSpacing.sm, AppSpacing.xxs, AppSpacing.xxs),
      child: SizedBox(
        height: AppTouch.iosMin,
        child: Row(
          children: [
            Expanded(
              child: Text(
                '$count ${count == 1 ? 'ride' : 'rides'} · $order',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.footnote.copyWith(color: c.ink3),
              ),
            ),
            if (!_filter.isEmpty)
              TextButton(
                onPressed: () => setState(() => _filter = const RideFilter()),
                style: TextButton.styleFrom(
                  foregroundColor: c.brand,
                  minimumSize: const Size(AppTouch.iosMin, AppTouch.iosMin),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                  textStyle: AppTypography.footnote.copyWith(fontWeight: FontWeight.w700),
                ),
                child: const Text('Clear filters'),
              )
            else
              const SizedBox(width: AppSpacing.sm),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty(FlettraColors c) {
    final filtered = !_filter.isEmpty;
    final wantsNearby = _filter.quick.contains(RideQuick.nearby);
    final (title, detail) = filtered
        ? wantsNearby && _place == null
            ? ('Nearby needs a place', 'Turn on location, or add your home city to your profile.')
            : ('No rides match these filters', 'Take one off to see more.')
        : switch (_scope) {
            _Scope.all => ('No rides yet', 'Post the first one with +'),
            _Scope.mine => ('No rides of yours yet', 'Rides you post or join show up here.'),
            _Scope.ongoing => ('Nobody is on the road', 'Rides appear here once they set off.'),
            _Scope.history => ('No past rides yet', 'Finished rides are kept here.'),
          };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl, vertical: AppSpacing.xxl),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: c.brandWash, shape: BoxShape.circle),
            child: Icon(
                filtered ? Icons.filter_alt_off_rounded : Icons.two_wheeler_rounded,
                color: c.brand,
                size: 32),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(title,
              textAlign: TextAlign.center, style: AppTypography.heading.copyWith(color: c.ink)),
          const SizedBox(height: AppSpacing.xxs),
          Text(detail,
              textAlign: TextAlign.center, style: AppTypography.callout.copyWith(color: c.ink3)),
        ],
      ),
    );
  }
}

/// A filter that is on or off. On is the brand wash with a tick, so the state
/// is told by shape as well as colour.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.tick = true,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  /// Whether being on adds a tick. The Filters button shows a count instead.
  final bool tick;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final lead = selected && tick ? Icons.check_rounded : icon;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        // 34 pt of chip inside a 44 pt tap target, and no wider than its
        // label: in the filter sheet these sit side by side and wrap.
        child: SizedBox(
          height: AppTouch.iosMin,
          child: Center(
          widthFactor: 1,
          child: ExcludeSemantics(
            child: AnimatedContainer(
              duration: AppDuration.base,
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              decoration: BoxDecoration(
                color: selected ? c.brandWash : c.surfaceSunken,
                borderRadius: AppRadius.pillR,
                border: Border.all(color: selected ? c.brand : c.rule, width: selected ? 1.5 : 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (lead != null) ...[
                    Icon(lead, size: 16, color: selected ? c.brand : c.ink2),
                    const SizedBox(width: AppSpacing.xxs),
                  ],
                  Text(label,
                      style: AppTypography.callout.copyWith(
                          color: selected ? c.brand : c.ink2, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
          ),
        ),
      ),
    );
  }
}

/// The choices behind the Filters button. Nothing changes on the page until
/// "Show rides" is pressed; the button counts what each choice would leave.
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.filter, required this.modes, required this.countFor});

  final RideFilter filter;
  final List<String> modes;
  final int Function(RideFilter filter) countFor;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  static const _budgets = [1000, 2500, 5000, 10000];

  late Set<TripLength> _lengths = {...widget.filter.lengths};
  late Set<String> _modes = {...widget.filter.modes};
  late int? _maxBudget = widget.filter.maxBudget;
  late bool _seatsOpen = widget.filter.seatsOpen;

  RideFilter get _picked => widget.filter.withSheet(
      lengths: _lengths, modes: _modes, maxBudget: _maxBudget, seatsOpen: _seatsOpen);

  void _toggle<T>(Set<T> set, T value) => setState(() {
        if (!set.remove(value)) set.add(value);
      });

  static String _modeName(String mode) => mode[0].toUpperCase() + mode.substring(1);

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final count = widget.countFor(_picked);

    Widget heading(String text) => Padding(
          padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.xs),
          child: Text(text, style: AppTypography.heading.copyWith(color: c.ink)),
        );

    Widget chips(List<Widget> children) => Wrap(spacing: AppSpacing.xs, children: children);

    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md,
          MediaQuery.viewInsetsOf(context).bottom + AppSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Filters', style: AppTypography.title.copyWith(color: c.ink)),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading('Trip length'),
                  chips([
                    for (final length in TripLength.values)
                      _FilterChip(
                        label: length.label,
                        selected: _lengths.contains(length),
                        onTap: () => _toggle(_lengths, length),
                      ),
                  ]),
                  heading('Budget for each rider'),
                  chips([
                    _FilterChip(
                      label: 'Any',
                      selected: _maxBudget == null,
                      onTap: () => setState(() => _maxBudget = null),
                    ),
                    for (final budget in _budgets)
                      _FilterChip(
                        label: 'Up to ₹${formatRupees(budget)}',
                        selected: _maxBudget == budget,
                        onTap: () => setState(() => _maxBudget = budget),
                      ),
                  ]),
                  if (widget.modes.length > 1) ...[
                    heading('Vehicle'),
                    chips([
                      for (final mode in widget.modes)
                        _FilterChip(
                          label: _modeName(mode),
                          icon: rideModeIcon({'transportMode': mode}),
                          selected: _modes.contains(mode),
                          onTap: () => _toggle(_modes, mode),
                        ),
                    ]),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _seatsOpen,
                    onChanged: (on) => setState(() => _seatsOpen = on),
                    title: Text('Seats open',
                        style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                    subtitle: Text('Leave out rides that are full or already on the road',
                        style: AppTypography.footnote.copyWith(color: c.ink2)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              TextButton(
                onPressed: _picked.sheetCount == 0
                    ? null
                    : () => setState(() {
                          _lengths = {};
                          _modes = {};
                          _maxBudget = null;
                          _seatsOpen = false;
                        }),
                child: const Text('Clear'),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(_picked),
                  child: Text(count == 0
                      ? 'No rides match'
                      : 'Show $count ${count == 1 ? 'ride' : 'rides'}'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
