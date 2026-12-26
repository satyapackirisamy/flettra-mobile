import 'package:flutter/material.dart';

import '../../screens/buddies_screen.dart';
import '../../screens/garage_screen.dart';
import '../../screens/main_screen.dart';
import '../../screens/my_rides_screen.dart';
import '../../screens/profile_screen.dart';
import '../../services/api_service.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../theme/theme_controller.dart';
import '../../utils/ride_filters.dart';
import '../../utils/ride_status.dart';
import '../../utils/user_display.dart';
import '../avatar.dart';
import '../motion.dart';
import '../sliding_segments.dart';
import 'side_menu_route.dart';

export 'side_menu_route.dart';

/// Opens the side menu from Home's menu button.
///
/// [user] is the signed-in rider's profile when the caller already has it;
/// without it the menu reads it. [onViewProfile] is what tapping the header
/// does after the menu closes; null shows the shell's You tab.
Future<void> showSideMenu(
  BuildContext context, {
  Map<String, dynamic>? user,
  VoidCallback? onViewProfile,
}) {
  Haptic.light();
  return Navigator.of(context, rootNavigator: true).push(SideMenuRoute<void>(
    scrim: context.c.scrim,
    builder: (_) => SideMenu(user: user, onViewProfile: onViewProfile),
  ));
}

/// One of the menu's main rows: an icon, a label, an optional count pill and
/// the page it opens.
class SideMenuEntry {
  const SideMenuEntry({
    required this.icon,
    required this.label,
    required this.page,
    this.badge,
  });

  final IconData icon;
  final String label;

  /// A short count ("2 on", "3 new"), or null for none.
  final String? badge;

  /// Builds the page the row opens.
  final Widget Function() page;
}

/// What the side menu shows: who you are, your rides, buddies and garage, and
/// quieter rows for settings and help at the bottom.
class SideMenu extends StatefulWidget {
  const SideMenu({super.key, this.user, this.onViewProfile});

  final Map<String, dynamic>? user;
  final VoidCallback? onViewProfile;

  @override
  State<SideMenu> createState() => _SideMenuState();
}

class _SideMenuState extends State<SideMenu> {
  final ApiService _api = ApiService();

  Map<String, dynamic>? _user;

  /// How many of the rider's rides are on the road now.
  int _onRoad = 0;

  /// Buddy requests waiting for an answer.
  int _requests = 0;

  late final Future<String?> _version = appVersion();

  @override
  void initState() {
    super.initState();
    _user = widget.user;
    // Read once as the menu opens; nothing here polls.
    if (_user == null) _loadUser();
    _loadOnRoad();
    _loadRequests();
  }

  Future<void> _loadUser() async {
    try {
      final res = await _api.getProfile();
      final data = res.data;
      if (mounted && data is Map) {
        setState(() => _user = Map<String, dynamic>.from(data));
      }
    } catch (_) {}
  }

  Future<void> _loadOnRoad() async {
    try {
      final res = await _api.getMyRides();
      // A ride the rider left is not one they are on the road with.
      final n = _listOf(res.data)
          .where((r) => rideIsOnRoad(r) && !rideYouLeft(r))
          .length;
      if (mounted) setState(() => _onRoad = n);
    } catch (_) {}
  }

  Future<void> _loadRequests() async {
    try {
      final res = await _api.getBuddyRequests();
      final n = _listOf(res.data).length;
      if (mounted) setState(() => _requests = n);
    } catch (_) {}
  }

  static List<dynamic> _listOf(dynamic raw) {
    if (raw is List) return raw;
    if (raw is Map) {
      for (final k in ['data', 'rides', 'requests', 'items', 'results']) {
        if (raw[k] is List) return raw[k] as List;
      }
    }
    return const [];
  }

  /// The main rows, top to bottom. A new row is one more line here.
  List<SideMenuEntry> get _entries => [
        SideMenuEntry(
          icon: Icons.two_wheeler_rounded,
          label: 'My rides',
          badge: _onRoad > 0 ? '$_onRoad on' : null,
          page: () => const MyRidesScreen(),
        ),
        SideMenuEntry(
          icon: Icons.people_alt_rounded,
          label: 'Buddies',
          badge: _requests > 0 ? '$_requests new' : null,
          page: () => const BuddiesScreen(),
        ),
        SideMenuEntry(
          icon: Icons.garage_rounded,
          label: 'Garage',
          page: () => const GarageScreen(),
        ),
      ];

  /// Closes the menu, then runs [then] with the navigator the menu sat on.
  void _closeThen(void Function(NavigatorState nav) then) {
    final nav = Navigator.of(context);
    nav.pop();
    then(nav);
  }

  void _open(SideMenuEntry entry) =>
      _closeThen((nav) => nav.push(fadeThroughRoute(entry.page())));

  void _viewProfile() =>
      _closeThen((_) => (widget.onViewProfile ?? MainScreen.showYou)());

  /// Sign out is one tap away from Home, so it asks first. On yes it takes
  /// the app's one sign-out path, the same as Settings.
  static Future<void> _confirmSignOut(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final c = ctx.c;
        return AlertDialog(
          title: Text('Sign out of Flettra?',
              style: AppTypography.title.copyWith(color: c.ink)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: TextButton.styleFrom(foregroundColor: c.bad),
              child: const Text('Sign out'),
            ),
          ],
        );
      },
    );
    if (yes == true && context.mounted) await signOutFrom(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SafeArea(
      right: false,
      child: CustomScrollView(
        physics: const ClampingScrollPhysics(),
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(c),
                Divider(height: 1, thickness: 1, color: c.rule),
                const SizedBox(height: AppSpacing.xs),
                for (final entry in _entries)
                  SideMenuRow(
                    icon: entry.icon,
                    label: entry.label,
                    badge: entry.badge,
                    onTap: () => _open(entry),
                  ),
                const Spacer(),
                const SizedBox(height: AppSpacing.md),
                Divider(height: 1, thickness: 1, color: c.rule),
                const SizedBox(height: AppSpacing.xs),
                // A sun while the app is showing light, a moon while dark.
                SideMenuRow(
                  icon: Theme.of(context).brightness == Brightness.dark
                      ? Icons.dark_mode_outlined
                      : Icons.light_mode_outlined,
                  label: 'Theme',
                  quiet: true,
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(
                      AppSpacing.md, 0, AppSpacing.md, AppSpacing.xs),
                  child: SideMenuThemeSwitch(),
                ),
                SideMenuRow(
                  icon: Icons.settings_outlined,
                  label: 'Settings',
                  quiet: true,
                  onTap: () => _closeThen((nav) => showYouSettings(nav.context)),
                ),
                SideMenuRow(
                  icon: Icons.help_outline_rounded,
                  label: 'Help and support',
                  quiet: true,
                  onTap: () => _closeThen((nav) => contactSupport(nav.context)),
                ),
                SideMenuRow(
                  icon: Icons.logout_rounded,
                  label: 'Sign out',
                  quiet: true,
                  color: c.bad,
                  onTap: () => _closeThen((nav) => _confirmSignOut(nav.context)),
                ),
                FutureBuilder<String?>(
                  future: _version,
                  builder: (context, snap) {
                    final v = snap.data;
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(AppSpacing.md,
                          AppSpacing.xs, AppSpacing.md, AppSpacing.md),
                      child: Text(
                        v == null || v.isEmpty ? '' : 'Flettra $v',
                        style: AppTypography.footnote.copyWith(color: c.ink3),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(FlettraColors c) {
    final user = _user;
    final name = userName(user, fallback: '');
    final city = cityOf('${user?['location'] ?? ''}');
    return Semantics(
      button: true,
      label: 'View profile',
      excludeSemantics: true,
      child: Pressable(
        onTap: _viewProfile,
        scale: 0.98,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.lg, AppSpacing.md, AppSpacing.md),
          child: Row(
            children: [
              Avatar(
                size: 52,
                name: name.isEmpty ? null : name,
                imageUrl: userPicture(user),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (name.isNotEmpty)
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.heading.copyWith(color: c.ink)),
                    if (city.isNotEmpty)
                      Text(city,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.footnote.copyWith(color: c.ink2)),
                    const SizedBox(height: AppSpacing.xxs),
                    Text('View profile',
                        style: AppTypography.callout.copyWith(
                            color: c.brand, fontWeight: FontWeight.w600)),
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

/// Light, Dark or System, on one track under the menu's "Theme" row.
///
/// Reads and writes [themeController], the app's one appearance setting, so
/// the whole app changes on the tap with the menu still open, and the choice
/// is remembered. "System" is [ThemeMode.system]: it follows the phone.
class SideMenuThemeSwitch extends StatelessWidget {
  const SideMenuThemeSwitch({super.key});

  /// How tall the track is drawn. The touch target is taller.
  static const double trackHeight = 40;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeController,
      builder: (context, mode, _) => SlidingSegments<ThemeMode>(
        selected: mode,
        // The control gives the selection haptic itself.
        onChanged: themeController.set,
        height: trackHeight,
        trackColor: c.surfaceSunken,
        segments: const [
          SlidingSegment(
            value: ThemeMode.light,
            label: 'Light',
            icon: Icons.light_mode_rounded,
            spokenAs: 'Light theme',
          ),
          SlidingSegment(
            value: ThemeMode.dark,
            label: 'Dark',
            icon: Icons.dark_mode_rounded,
            spokenAs: 'Dark theme',
          ),
          SlidingSegment(
            value: ThemeMode.system,
            label: 'System',
            spokenAs: 'System theme, follows the phone',
          ),
        ],
      ),
    );
  }
}

/// A row of the side menu. A main row has its icon in a soft brand square and
/// a medium label; a [quiet] one, at the bottom, a plain grey icon and a
/// regular label. With no [onTap] it is a label for what sits under it, not a
/// button.
class SideMenuRow extends StatelessWidget {
  const SideMenuRow({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.badge,
    this.quiet = false,
    this.color,
  });

  final IconData icon;
  final String label;

  /// Null draws the row as a plain label that does nothing when tapped.
  final VoidCallback? onTap;
  final String? badge;
  final bool quiet;

  /// Draws the icon and label in this colour instead (Sign out uses `bad`).
  final Color? color;

  static const double _well = 36;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final badge = this.badge;
    return Semantics(
      button: onTap != null,
      label: badge == null ? label : '$label, $badge',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        haptic: false,
        scale: 0.98,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppTouch.min + 4),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.xxs),
            child: Row(
              children: [
                Container(
                  width: _well,
                  height: _well,
                  decoration: quiet
                      ? null
                      : BoxDecoration(
                          color: c.brandWash, borderRadius: AppRadius.chipR),
                  child: Icon(icon,
                      size: quiet ? 22 : 20,
                      color: color ?? (quiet ? c.ink2 : c.brand)),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body.copyWith(
                        color: color ?? c.ink,
                        fontWeight: quiet ? FontWeight.w400 : FontWeight.w500,
                      )),
                ),
                if (badge != null) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs + 2,
                        vertical: AppSpacing.xxs),
                    decoration: BoxDecoration(
                      color: c.brandWash,
                      borderRadius: AppRadius.pillR,
                    ),
                    child: Text(badge,
                        style: AppTypography.footnote.copyWith(
                            color: c.brand, fontWeight: FontWeight.w600)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
