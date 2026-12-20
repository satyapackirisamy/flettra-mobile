import 'package:flutter/material.dart';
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
import '../utils/notification_target.dart';
import '../widgets/skeleton.dart';
import '../widgets/motion.dart';
import '../widgets/notification_detail_sheet.dart';
import '../widgets/notification_tile_text.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final ApiService _apiService = ApiService();
  List<dynamic> _notifications = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchNotifications();
  }

  Future<void> _fetchNotifications() async {
    try {
      final response = await _apiService.client.get('/notifications');
      if (!mounted) return;
      setState(() {
        _notifications = (response.data as List?) ?? [];
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _markRead(String id) async {
    try {
      await _apiService.client.post('/notifications/$id/read');
      _fetchNotifications();
    } catch (_) {}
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
      case NotificationDestination.garage:
        Navigator.push(context, fadeThroughRoute(const GarageScreen()));
      case NotificationDestination.passport:
        Navigator.push(context, fadeThroughRoute(const PassportScreen()));
    }
  }

  /// A row tapped: marked read, then off to where it points, or, with
  /// nowhere to go (a message from Flettra, a payment note), open in full.
  void _handleAction(Map<String, dynamic> n) {
    _markRead(n['id']);
    final target = notificationTarget(n);
    if (target != null) {
      _go(target);
    } else {
      _showDetail(n, null);
    }
  }

  /// "Read more": marked read, and the whole notification in a sheet, with
  /// a button to where it points if it points anywhere.
  void _readMore(Map<String, dynamic> n) {
    _markRead(n['id']);
    _showDetail(n, notificationTarget(n));
  }

  void _showDetail(Map<String, dynamic> n, NotificationTarget? target) {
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.c.surface,
      appBar: AppBar(
        backgroundColor: context.c.surface,
        elevation: 0,
        title: Text('Notifications', style: AppTypography.dmSans(fontWeight: FontWeight.w800)),
        actions: [
          TextButton(
            onPressed: () async {
              await _apiService.client.post('/notifications/read-all');
              _fetchNotifications();
            },
            child: Text('Mark all read', style: AppTypography.dmSans(color: context.c.brand, fontWeight: FontWeight.w700, fontSize: 13)),
          ),
        ],
      ),
      body: StateSwitcher(
        child: _isLoading
          ? const ListSkeleton(count: 6, avatarSize: 38)
          : _notifications.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.notifications_none_rounded, size: 56, color: context.c.ink3),
                      const SizedBox(height: 12),
                      Text('No notifications yet', style: AppTypography.dmSans(color: context.c.ink3, fontWeight: FontWeight.w600)),
                    ],
                  ),
                )
              : RouteRefresh(
                  onRefresh: _fetchNotifications,
                  color: context.c.brand,
                  child: ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    itemCount: _notifications.length,
                    itemBuilder: (context, index) {
                      final n = _notifications[index];
                      final isUnread = n['isRead'] != true;
                      final fill = isUnread ? context.c.brandWash : context.c.surfaceSunken;
                      final iconInfo = notificationIconStyle(context.c, n);

                      return FadeSlideIn(
                        index: index.clamp(0, 8),
                        child: Pressable(
                        onTap: () => _handleAction(n),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          // The text block carries the top, bottom and right
                          // padding itself, so "Read more" can reach into it
                          // for a full-size tap target.
                          padding: const EdgeInsets.only(left: 16),
                          decoration: BoxDecoration(
                            color: fill,
                            borderRadius: BorderRadius.circular(16),
                            border: isUnread ? Border.all(color: context.c.brandWash) : null,
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: iconInfo.bgOn(fill, context.c),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(iconInfo.icon, color: iconInfo.iconColor, size: 20),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: NotificationTileText(
                                  notification: n,
                                  isUnread: isUnread,
                                  onReadMore: () => _readMore(n),
                                ),
                              ),
                              if (isUnread)
                                Container(
                                  width: 8, height: 8,
                                  decoration: BoxDecoration(color: context.c.brand, shape: BoxShape.circle),
                                ),
                              const SizedBox(width: 16),
                            ],
                          ),
                        ),
                        ),
                      );
                    },
                  ),
                ),
      ),
    );
  }
}
