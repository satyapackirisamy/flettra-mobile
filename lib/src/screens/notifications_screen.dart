import 'package:flutter/material.dart';
import '../theme/app_spacing.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';
import '../services/api_service.dart';
import 'group_live_map_screen.dart';
import 'ride_details_screen.dart';
import 'settle_up_screen.dart';
import 'buddies_screen.dart';
import 'garage_screen.dart';
import 'group_details_screen.dart';
import 'passport_screen.dart';
import 'post_detail_screen.dart';
import '../utils/api_errors.dart';
import '../utils/notification_groups.dart';
import '../widgets/group_chat_page.dart';
import '../utils/notification_target.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/skeleton.dart';
import '../widgets/motion.dart';
import '../widgets/notification_detail_sheet.dart';
import '../widgets/notification_row.dart';
import '../widgets/ride_reminder_card.dart';
import '../services/usage_data.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final ApiService _apiService = ApiService();
  List<Map<dynamic, dynamic>> _notifications = [];
  bool _isLoading = true;

  /// The list could not be loaded and there is nothing to show in its place.
  bool _failed = false;
  NotificationFilter _filter = NotificationFilter.all;

  /// The answer being sent for each request row, by notification id.
  final Map<String, bool> _answering = {};

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.notifications);
    _fetchNotifications();
  }

  Future<void> _fetchNotifications() async {
    try {
      final response = await _apiService.client.get('/notifications');
      if (!mounted) return;
      setState(() {
        _notifications = ((response.data as List?) ?? [])
            .whereType<Map>()
            .map((n) => Map<dynamic, dynamic>.from(n))
            .toList();
        _isLoading = false;
        _failed = false;
      });
    } catch (e) {
      if (!mounted) return;
      final hadRows = _notifications.isNotEmpty;
      setState(() {
        _isLoading = false;
        _failed = !hadRows;
      });
      // With a list already on screen it stays; say the refresh did not work.
      if (hadRows) {
        showError(
          context,
          serverMessage(e,
              fallback: "Couldn't refresh notifications. Check your connection."),
        );
      }
    }
  }

  Future<void> _retry() async {
    setState(() {
      _isLoading = true;
      _failed = false;
    });
    await _fetchNotifications();
  }

  /// Marked read here at once and on the server behind it. A failure is left
  /// alone: the row is read again the next time it is opened.
  void _markRead(Map<dynamic, dynamic> n) {
    if (!isUnreadNotification(n)) return;
    setState(() => n['isRead'] = true);
    _apiService.client
        .post('/notifications/${n['id']}/read')
        .then((_) {}, onError: (_) {});
  }

  Future<void> _markAllRead() async {
    final unread = _notifications.where(isUnreadNotification).toList();
    if (unread.isEmpty) return;
    Haptic.light();
    setState(() {
      for (final n in unread) {
        n['isRead'] = true;
      }
    });
    try {
      await _apiService.client.post('/notifications/read-all');
    } catch (e) {
      if (!mounted) return;
      // Put the dots back: nothing was marked on the server.
      setState(() {
        for (final n in unread) {
          n['isRead'] = false;
        }
      });
      showError(
        context,
        serverMessage(e, fallback: "Couldn't mark them as read. Try again."),
      );
    }
  }

  /// Accepts or declines the request on row [n] without leaving the page.
  Future<void> _answer(
      Map<dynamic, dynamic> n, NotificationRequest request, bool accept) async {
    final key = '${n['id']}';
    if (_answering.containsKey(key)) return;
    setState(() => _answering[key] = accept);
    try {
      final client = _apiService.client;
      switch (request.kind) {
        case 'ride':
          await client.post('/rides/requests/${request.id}/respond',
              data: {'status': accept ? 'accepted' : 'rejected'});
        case 'circle':
          await client.put('/groups/requests/${request.id}',
              data: {'status': accept ? 'accepted' : 'rejected'});
        default:
          await client.post(
              '/users/buddies/requests/${request.id}/${accept ? 'accept' : 'reject'}');
      }
      if (!mounted) return;
      Haptic.success();
      setState(() {
        _answering.remove(key);
        n['request'] = {
          ...Map<dynamic, dynamic>.from(n['request'] as Map),
          'status': accept ? 'accepted' : 'rejected',
        };
      });
      _markRead(n);
    } catch (e) {
      if (!mounted) return;
      Haptic.warning();
      setState(() => _answering.remove(key));
      showError(
        context,
        serverMessage(e,
            fallback: accept
                ? "Couldn't accept the request. Try again."
                : "Couldn't decline the request. Try again."),
      );
      // Someone else may have answered it, or the ride may be full now.
      _fetchNotifications();
    }
  }

  /// Takes the rider to where notification [target] points. The only place
  /// the list, and the sheet's button, navigate from.
  void _go(NotificationTarget target) {
    final id = target.id;
    switch (target.destination) {
      case NotificationDestination.post:
        Navigator.push(context, fadeThroughRoute(PostDetailScreen(postId: id)));
      case NotificationDestination.liveMap:
        Navigator.push(context, slideUpRoute(GroupLiveMapScreen(rideId: id)));
      case NotificationDestination.settleUp:
        Navigator.push(context, fadeThroughRoute(SettleUpScreen(rideId: id)));
      case NotificationDestination.ride:
        Navigator.push(context, fadeThroughRoute(RideDetailsScreen(rideId: id)));
      case NotificationDestination.rideChat:
        Navigator.push(context,
            fadeThroughRoute(RideDetailsScreen(rideId: id, openChat: true)));
      case NotificationDestination.buddies:
        Navigator.push(context, fadeThroughRoute(const BuddiesScreen()));
      case NotificationDestination.circle:
        Navigator.push(context, fadeThroughRoute(GroupDetailsScreen(groupId: id)));
      case NotificationDestination.chatGroup:
        Navigator.push(
            context,
            GroupChatPage.route(id, circleBelow: false, chatGroup: true));
      case NotificationDestination.garage:
        Navigator.push(context, fadeThroughRoute(const GarageScreen()));
      case NotificationDestination.passport:
        Navigator.push(context, fadeThroughRoute(const PassportScreen()));
    }
  }

  /// A row tapped: marked read, then off to where it points, or, with
  /// nowhere to go (a message from Flettra, a payment note), open in full.
  void _handleAction(Map<dynamic, dynamic> n) {
    _markRead(n);
    final target = notificationTarget(n);
    if (target != null) {
      _go(target);
    } else {
      _showDetail(n, null);
    }
  }

  /// "Read more": marked read, and the whole notification in a sheet, with
  /// a button to where it points if it points anywhere.
  void _readMore(Map<dynamic, dynamic> n) {
    _markRead(n);
    _showDetail(n, notificationTarget(n));
  }

  void _showDetail(Map<dynamic, dynamic> n, NotificationTarget? target) {
    showNotificationDetailSheet(
      context,
      notification: n,
      target: target,
      onOpen: target == null
          ? null
          : () {
              if (mounted) _go(target);
            },
    );
  }

  void _setFilter(NotificationFilter filter) {
    if (filter == _filter) return;
    Haptic.selection();
    setState(() => _filter = filter);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final unreadCount = _notifications.where(isUnreadNotification).length;
    final showFilters = !_isLoading && !_failed && _notifications.isNotEmpty;

    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text('Notifications',
            style: AppTypography.dmSans(fontWeight: FontWeight.w800)),
      ),
      body: Column(
        children: [
          if (showFilters)
            _FilterBar(
              selected: _filter,
              unreadCount: unreadCount,
              onSelected: _setFilter,
            ),
          Expanded(
            child: StateSwitcher(
              child: _isLoading
                  ? const SingleChildScrollView(
                      key: ValueKey('loading'),
                      physics: NeverScrollableScrollPhysics(),
                      child: ListSkeleton(count: 7, avatarSize: 44),
                    )
                  : _failed
                      ? _Message(
                          key: const ValueKey('failed'),
                          icon: Icons.cloud_off_rounded,
                          title: "Couldn't load notifications",
                          body: 'Check your connection and try again.',
                          actionLabel: 'Try again',
                          onAction: _retry,
                        )
                      : RouteRefresh(
                          key: const ValueKey('list'),
                          onRefresh: _fetchNotifications,
                          color: c.brand,
                          child: _list(unreadCount),
                        ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(int unreadCount) {
    final c = context.c;
    // The reminder at the top is one of the rows; it is shown once.
    final reminder = _filter == NotificationFilter.all
        ? featuredReminder(_notifications)
        : null;
    final rows = _notifications
        .where((n) => matchesFilter(n, _filter))
        .where((n) => !identical(n, reminder?.notification))
        .toList();
    final sections = notificationSections(rows);

    final items = <Widget>[];
    if (reminder != null) {
      items.add(Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xs),
        child: FadeSlideIn(
          child: RideReminderCard(
            reminder: reminder,
            onTap: () => _handleAction(reminder.notification),
          ),
        ),
      ));
    }

    var index = 0;
    for (var s = 0; s < sections.length; s++) {
      final section = sections[s];
      items.add(_SectionHeader(
        title: section.title,
        // Offered once, at the top of the list, and only when it would do
        // something.
        onMarkAllRead: s == 0 && unreadCount > 0 ? _markAllRead : null,
      ));
      for (var r = 0; r < section.rows.length; r++) {
        final n = section.rows[r];
        final request = notificationRequest(n);
        items.add(FadeSlideIn(
          key: ValueKey('row-${n['id']}'),
          index: index.clamp(0, 8),
          child: NotificationRow(
            notification: n,
            onTap: () => _handleAction(n),
            onReadMore: () => _readMore(n),
            answering: _answering['${n['id']}'],
            onAnswer: request == null
                ? null
                : (accept) => _answer(n, request, accept),
          ),
        ));
        if (r < section.rows.length - 1) {
          // A hairline from where the words start, so the photos read as
          // one column.
          items.add(Container(
            height: 1,
            margin: const EdgeInsets.only(
                left: AppSpacing.md + NotificationLeading.size + AppSpacing.sm),
            color: c.ruleSoft,
          ));
        }
        index++;
      }
    }

    if (rows.isEmpty && reminder == null) {
      // Scrollable so pulling down still refreshes an empty page.
      return LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: _Message(
              icon: Icons.notifications_none_rounded,
              title: _filter.emptyTitle,
              body: _filter.emptyBody,
            ),
          ),
        ),
      );
    }

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      itemCount: items.length,
      itemBuilder: (context, i) => items[i],
    );
  }
}

/// All, Unread, Rides, Social.
class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.selected,
    required this.unreadCount,
    required this.onSelected,
  });

  final NotificationFilter selected;
  final int unreadCount;
  final ValueChanged<NotificationFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: Row(
        children: [
          for (final filter in NotificationFilter.values) ...[
            _FilterChip(
              filter: filter,
              selected: filter == selected,
              count: filter == NotificationFilter.unread ? unreadCount : 0,
              onTap: () => onSelected(filter),
            ),
            if (filter != NotificationFilter.values.last)
              const SizedBox(width: AppSpacing.xs),
          ],
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.filter,
    required this.selected,
    required this.count,
    required this.onTap,
  });

  final NotificationFilter filter;
  final bool selected;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final text = selected ? c.onBrand : c.ink2;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: count > 0 ? '${filter.label}, $count' : filter.label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        key: ValueKey('notification-filter-${filter.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // The pill is 36 tall; the padding around it makes the target 44.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: AnimatedContainer(
            duration: AppDuration.base,
            curve: Curves.easeOut,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: selected ? c.brand : c.surfaceSunken,
              borderRadius: AppRadius.pillR,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  filter.label,
                  style: AppTypography.footnote.copyWith(
                      color: text, fontSize: 13, fontWeight: FontWeight.w700),
                ),
                if (count > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    constraints: const BoxConstraints(minWidth: 18),
                    height: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected ? c.onBrand : c.brand,
                      borderRadius: AppRadius.pillR,
                    ),
                    child: Text(
                      count > 99 ? '99+' : '$count',
                      style: AppTypography.caption.copyWith(
                          color: selected ? c.brand : c.onBrand,
                          fontWeight: FontWeight.w800),
                    ),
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

/// "Today", "Yesterday" and so on, with "Mark all as read" on the first.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.onMarkAllRead});

  final String title;
  final VoidCallback? onMarkAllRead;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(left: AppSpacing.md, top: AppSpacing.xs),
      child: Row(
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: AppTypography.footnote.copyWith(
                  color: c.ink3, fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
          // Takes what is left, so a large text size shortens the link
          // rather than pushing it off the screen.
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: onMarkAllRead == null
                  // Keeps every heading as tall as the one with the link.
                  ? const SizedBox(height: AppTouch.iosMin)
                  : TextButton(
                      onPressed: onMarkAllRead,
                      style: TextButton.styleFrom(
                        foregroundColor: c.brand,
                        minimumSize:
                            const Size(AppTouch.iosMin, AppTouch.iosMin),
                        padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md),
                      ),
                      child: Text(
                        'Mark all as read',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.footnote.copyWith(
                            color: c.brand,
                            fontSize: 13,
                            fontWeight: FontWeight.w700),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The page with nothing to list: empty, or not loaded.
class _Message extends StatelessWidget {
  const _Message({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration:
                  BoxDecoration(color: c.surfaceSunken, shape: BoxShape.circle),
              child: Icon(icon, size: 32, color: c.ink3),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTypography.bodyStrong.copyWith(color: c.ink),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              body,
              textAlign: TextAlign.center,
              style: AppTypography.footnote.copyWith(color: c.ink3, fontSize: 13),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: AppSpacing.md),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
