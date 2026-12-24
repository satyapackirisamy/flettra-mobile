import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/rides_changed.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/ride_filters.dart';
import '../utils/ride_status.dart';
import '../widgets/motion.dart';
import '../widgets/ride_row.dart';
import '../widgets/skeleton.dart';
import '../widgets/you_page_parts.dart';
import 'create_ride_screen.dart';
import 'main_screen.dart';
import 'ride_details_screen.dart';

/// Which of the My rides tabs a ride belongs in.
enum MyRidesTab { onRoad, upcoming, past }

/// Sorts one of the rider's rides by the rules Home uses: on the road is
/// [rideIsOnRoad]; upcoming is [rideIsUpcoming] (not finished, leaving today
/// or later) and not taken down by an admin; everything else is past. A ride
/// the rider left (kept in the list for its expenses) is past for them,
/// whatever the ride itself is doing.
MyRidesTab myRidesTabOf(Object? ride, {DateTime? now}) {
  if (rideYouLeft(ride)) return MyRidesTab.past;
  if (rideIsOnRoad(ride)) return MyRidesTab.onRoad;
  final rejected =
      ride is Map && '${ride['adminStatus'] ?? 'active'}' == 'rejected';
  if (!rejected && rideIsUpcoming(ride, now: now)) return MyRidesTab.upcoming;
  return MyRidesTab.past;
}

/// The rider's own rides, hosted or joined, in three tabs: on the road,
/// upcoming and past. Opened from the side menu.
///
/// Opens on "On the road" when a ride is out, else on "Upcoming".
class MyRidesScreen extends StatefulWidget {
  const MyRidesScreen({super.key, this.onCreateRide});

  /// What "Create ride" on the empty Upcoming tab does. Null opens the same
  /// create-ride flow as the + button.
  final VoidCallback? onCreateRide;

  static const labels = ['On the road', 'Upcoming', 'Past'];

  @override
  State<MyRidesScreen> createState() => _MyRidesScreenState();
}

class _MyRidesScreenState extends State<MyRidesScreen>
    with SingleTickerProviderStateMixin {
  final ApiService _api = ApiService();

  late final TabController _tabs = TabController(
      length: MyRidesScreen.labels.length,
      vsync: this,
      initialIndex: MyRidesTab.upcoming.index);

  /// Null until the first answer.
  List<Map<String, dynamic>>? _rides;
  bool _failed = false;
  String? _myId;

  /// The opening tab is chosen once, when the first list lands.
  bool _placed = false;

  @override
  void initState() {
    super.initState();
    ridesChanged.addListener(_onRidesChanged);
    _load();
    _loadMyId();
  }

  /// A ride changed somewhere else: reload. What is on screen stays.
  void _onRidesChanged() {
    if (mounted) _load();
  }

  @override
  void dispose() {
    ridesChanged.removeListener(_onRidesChanged);
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _loadMyId() async {
    try {
      final id = await AuthService().getCurrentUserId();
      if (mounted) setState(() => _myId = id);
    } catch (_) {}
  }

  /// Reads the rider's rides. What is on screen stays while it reloads.
  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final res = await _api.getMyRides();
      if (!mounted) return;
      final rides = [
        for (final r in _listOf(res.data))
          if (r is Map) Map<String, dynamic>.from(r),
      ];
      setState(() => _rides = rides);
      if (!_placed) {
        _placed = true;
        if (rides.any((r) => myRidesTabOf(r) == MyRidesTab.onRoad)) {
          _tabs.index = MyRidesTab.onRoad.index;
        }
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  static List<dynamic> _listOf(dynamic raw) {
    if (raw is List) return raw;
    if (raw is Map) {
      for (final k in ['data', 'rides', 'items', 'results']) {
        if (raw[k] is List) return raw[k] as List;
      }
    }
    return const [];
  }

  /// The rides in [tab]: on the road and upcoming soonest first, past the
  /// latest first.
  List<Map<String, dynamic>> _ridesIn(MyRidesTab tab) {
    final list = (_rides ?? const [])
        .where((r) => myRidesTabOf(r) == tab)
        .toList();
    if (tab == MyRidesTab.past) {
      list.sort((a, b) {
        final da = rideDeparture(a), db = rideDeparture(b);
        if (da == null || db == null) {
          return da == null ? (db == null ? 0 : 1) : -1;
        }
        return db.compareTo(da);
      });
    } else {
      list.sort(compareSoonest);
    }
    return list;
  }

  void _openRide(Map<String, dynamic> ride, BuildContext card, String tag) {
    Navigator.push(
      context,
      openCardRoute(
        RideDetailsScreen(rideId: '${ride['id']}', heroTag: tag, preview: ride),
        from: card,
        radius: AppRadius.sheet,
      ),
    );
  }

  void _createRide() {
    final custom = widget.onCreateRide;
    if (custom != null) {
      custom();
      return;
    }
    Navigator.push(context, slideUpRoute(const CreateRideScreen())).then((_) {
      MainScreen.refreshRides();
      if (mounted) _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        title: Text('My rides',
            style: AppTypography.title.copyWith(color: c.ink)),
      ),
      body: Column(
        children: [
          YouSegments(controller: _tabs, labels: MyRidesScreen.labels),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                for (final tab in MyRidesTab.values) _tab(tab),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tab(MyRidesTab tab) {
    final c = context.c;
    final rides = _rides;
    final Widget body;
    if (rides == null && !_failed) {
      body = _list(const ValueKey('loading'), const [
        RideRowListSkeleton(count: 4),
      ]);
    } else if (rides == null) {
      body = _list(const ValueKey('failed'), [_problem()]);
    } else {
      final shown = _ridesIn(tab);
      body = _list(ValueKey('list-${tab.name}'), [
        if (shown.isEmpty)
          _empty(tab)
        else
          for (var i = 0; i < shown.length; i++)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, 0, AppSpacing.md, AppSpacing.xs),
              child: FadeSlideIn(
                key: ValueKey('${shown[i]['id']}'),
                index: i.clamp(0, 8),
                child: Builder(builder: (card) {
                  final tag = rideCoverHeroTag(shown[i]['id'], 'my-rides');
                  return RideRow(
                    ride: shown[i],
                    mine: rideIsHostedBy(shown[i], _myId),
                    heroTag: tag,
                    onTap: () => _openRide(shown[i], card, tag),
                  );
                }),
              ),
            ),
      ]);
    }
    return RouteRefresh(
      onRefresh: _load,
      color: c.brand,
      backgroundColor: c.surfaceRaised,
      child: StateSwitcher(child: body),
    );
  }

  Widget _list(Key key, List<Widget> children) => ListView(
        key: key,
        physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics()),
        padding: EdgeInsets.only(
            top: AppSpacing.xs,
            bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.xl),
        children: children,
      );

  /// What each tab says when it has nothing in it.
  Widget _empty(MyRidesTab tab) {
    final upcoming = _ridesIn(MyRidesTab.upcoming).isNotEmpty;
    return switch (tab) {
      MyRidesTab.onRoad => _Notice(
          icon: Icons.route_rounded,
          title: 'No ride on the road',
          line: 'When a ride you are on sets off, it shows here.',
          action: upcoming
              ? TextButton(
                  onPressed: () =>
                      _tabs.animateTo(MyRidesTab.upcoming.index),
                  child: const Text('See upcoming'),
                )
              : null,
        ),
      MyRidesTab.upcoming => _Notice(
          icon: Icons.two_wheeler_rounded,
          title: 'Plan your next ride',
          line: 'Post a ride and riders can ask to join you.',
          action: ElevatedButton(
              onPressed: _createRide, child: const Text('Create ride')),
        ),
      MyRidesTab.past => const _Notice(
          icon: Icons.history_rounded,
          title: 'No past rides yet',
          line: 'Rides you finish are kept here, with their story.',
        ),
    };
  }

  Widget _problem() => _Notice(
        icon: Icons.cloud_off_rounded,
        sunken: true,
        title: "Couldn't load your rides",
        line: 'Check your connection and try again.',
        action: ElevatedButton(onPressed: _load, child: const Text('Try again')),
      );
}

/// An empty or failed tab: a round icon, a heading, a line and an action.
class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.title,
    required this.line,
    this.action,
    this.sunken = false,
  });

  final IconData icon;
  final String title;
  final String line;
  final Widget? action;

  /// A problem sits on the quiet grey; an empty tab on the brand's wash.
  final bool sunken;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xl, vertical: AppSpacing.xxl),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
                color: sunken ? c.surfaceSunken : c.brandWash,
                shape: BoxShape.circle),
            child: Icon(icon, color: sunken ? c.ink3 : c.brand, size: 32),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(title,
              textAlign: TextAlign.center,
              style: AppTypography.heading.copyWith(color: c.ink)),
          const SizedBox(height: AppSpacing.xxs),
          Text(line,
              textAlign: TextAlign.center,
              style: AppTypography.callout.copyWith(color: c.ink3)),
          if (action != null) ...[
            const SizedBox(height: AppSpacing.lg),
            action!,
          ],
        ],
      ),
    );
  }
}
