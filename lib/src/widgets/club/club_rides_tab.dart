import 'package:flutter/material.dart';

import '../../screens/create_ride_screen.dart';
import '../../screens/ride_details_screen.dart';
import '../../services/api_clubs.dart';
import '../../services/api_service.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/club.dart';
import '../motion.dart';
import '../ride_row.dart';
import '../settle/pill_button.dart';
import '../skeleton.dart';
import 'club_posts_tab.dart';

/// The "Rides" tab of a club's page: the rides planned for the club that are
/// still to go or on the road, soonest first. Members can plan one from here.
class ClubRidesTab extends StatefulWidget {
  const ClubRidesTab({super.key, required this.club, required this.myId});

  final Club club;
  final String? myId;

  static const Key planKey = ValueKey('club-plan-ride');

  @override
  State<ClubRidesTab> createState() => _ClubRidesTabState();
}

class _ClubRidesTabState extends State<ClubRidesTab>
    with AutomaticKeepAliveClientMixin {
  final ApiService _api = ApiService();
  List<Map> _rides = [];
  bool _loading = true;
  bool _failed = false;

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
  void didUpdateWidget(ClubRidesTab old) {
    super.didUpdateWidget(old);
    if (!old.club.openToRead && widget.club.openToRead) _load();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet && mounted) setState(() => _loading = true);
    try {
      final res = await _api.clubRides(widget.club.id);
      final data = res.data;
      final list = (data is Map ? data['rides'] : data) as List? ?? const [];
      if (!mounted) return;
      setState(() {
        _rides = [
          for (final r in list)
            if (r is Map) r,
        ];
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = _rides.isEmpty;
      });
    }
  }

  Future<void> _plan() async {
    await Navigator.push(
      context,
      slideUpRoute(CreateRideScreen(
        clubId: widget.club.id,
        clubName: widget.club.name,
      )),
    );
    if (mounted) _load(quiet: true);
  }

  void _open(Map ride) {
    Navigator.push(
      context,
      fadeThroughRoute(RideDetailsScreen(rideId: '${ride['id']}')),
    ).then((_) {
      if (mounted) _load(quiet: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.c;
    final club = widget.club;

    if (!club.openToRead) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Text(ClubPostsTab.membersOnly,
              textAlign: TextAlign.center,
              style: AppTypography.callout.copyWith(color: c.ink2)),
        ),
      );
    }
    if (_loading) {
      return const SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        child: ListSkeleton(count: 4, avatarSize: 58),
      );
    }

    return RouteRefresh(
      onRefresh: () => _load(quiet: true),
      color: c.brand,
      backgroundColor: c.surfaceRaised,
      child: ListView(
        physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.xs, AppSpacing.md, 120),
        children: [
          if (club.isMember) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: PillButton(
                key: ClubRidesTab.planKey,
                label: 'Plan a ride for the club',
                style: PillStyle.outline,
                onTap: _plan,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (_rides.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
              child: Text(
                _failed
                    ? "Couldn't load the club's rides. Pull down to try again."
                    : club.isMember
                        ? 'No rides planned for the club yet.'
                        : 'No rides you can join are planned for this club right now.',
                textAlign: TextAlign.center,
                style: AppTypography.callout.copyWith(color: c.ink2),
              ),
            )
          else
            for (final (i, ride) in _rides.indexed)
              FadeSlideIn(
                key: ValueKey(ride['id']),
                index: i.clamp(0, 6),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: RideRow(
                    ride: ride,
                    mine: '${ride['driverId'] ?? (ride['driver'] is Map ? ride['driver']['id'] : '')}' ==
                        (widget.myId ?? '-'),
                    onTap: () => _open(ride),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
