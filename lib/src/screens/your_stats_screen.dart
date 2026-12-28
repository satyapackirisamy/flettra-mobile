import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/rider_stats.dart';
import '../widgets/motion.dart';
import '../widgets/stats_panel.dart';
import 'leaderboard_screen.dart';
import '../services/usage_data.dart';

/// Your full numbers: points and rank, rides, badges and top routes.
///
/// Opened from the stats strip on the You page. It was a tab of that page;
/// the strip now carries the three figures people look for, and this keeps
/// the rest one tap away.
class YourStatsScreen extends StatefulWidget {
  const YourStatsScreen({super.key, this.initial, this.myId});

  /// The numbers the You page already has, shown at once. Null loads them.
  final Map<String, dynamic>? initial;
  final String? myId;

  @override
  State<YourStatsScreen> createState() => _YourStatsScreenState();
}

class _YourStatsScreenState extends State<YourStatsScreen> {
  final ApiService _api = ApiService();
  Map<String, dynamic>? _stats;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.yourStats);
    _stats = widget.initial;
    if (_stats == null) _load();
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final res = await _api.getMyAnalytics();
      final data = res.data;
      if (!mounted) return;
      setState(() {
        if (data is Map) _stats = Map<String, dynamic>.from(data);
        _failed = _stats == null;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = _stats == null);
    }
  }

  void _openLeaderboard() {
    final stats = RiderStats.from(_stats);
    Navigator.push(
      context,
      fadeThroughRoute(LeaderboardScreen(
        myId: widget.myId,
        myRank: stats.rank,
        myPoints: stats.points,
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        title: Text('Your stats',
            style: AppTypography.title.copyWith(color: c.ink)),
      ),
      body: RouteRefresh(
        onRefresh: _load,
        color: c.brand,
        backgroundColor: c.surfaceRaised,
        child: ListView(
          physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics()),
          padding: EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs,
              AppSpacing.md, MediaQuery.paddingOf(context).bottom + AppSpacing.xl),
          children: [
            StatsPanel(
              stats: _stats == null ? null : RiderStats.from(_stats),
              failed: _failed,
              onRetry: _load,
              onOpenLeaderboard: _openLeaderboard,
            ),
          ],
        ),
      ),
    );
  }
}
