import 'package:flutter/material.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';
import '../services/api_service.dart';
import 'group_live_map_screen.dart';
import 'ride_details_screen.dart';
import 'settle_up_screen.dart';
import 'buddies_screen.dart';
import 'group_details_screen.dart';
import 'post_detail_screen.dart';
import '../utils/chat_merge.dart';
import '../utils/html_entities.dart';
import '../utils/push_routing.dart' show restPushTypes;
import '../widgets/skeleton.dart';
import '../widgets/motion.dart';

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

  void _handleAction(Map<String, dynamic> n) {
    _markRead(n['id']);
    final type = n['type'] ?? '';
    final relatedId = n['relatedId'];
    final title = (n['title'] ?? '').toString().toLowerCase();
    final message = (n['message'] ?? '').toString().toLowerCase();

    // Nothing to open, as for a ride that was deleted.
    if (relatedId == null || '$relatedId'.trim().isEmpty) return;

    // Checked before the group guess below, which reads the words of the
    // notification: a comment that happens to mention a group is still a
    // comment, and its id is a post's, not a group's.
    if (type == 'post_comment') {
      Navigator.push(context, fadeThroughRoute(PostDetailScreen(postId: '$relatedId')));
      return;
    }

    // An SOS from someone on a ride: straight to the live map, where they
    // are.
    if (type == 'ride_sos') {
      Navigator.push(context, slideUpRoute(GroupLiveMapScreen(rideId: '$relatedId')));
      return;
    }

    // Settling up: that ride's settle-up screen, where Confirm lives.
    if (type == 'settlement') {
      Navigator.push(context, fadeThroughRoute(SettleUpScreen(rideId: '$relatedId')));
      return;
    }

    // Resting for the night, the day starting, "Riding today?" and "Finish
    // the ride?": the ride's page has the resting card and the host's
    // actions.
    if (restPushTypes.contains(type)) {
      Navigator.push(context, fadeThroughRoute(RideDetailsScreen(rideId: '$relatedId')));
      return;
    }

    // A message in a ride's chat: its id is the ride's, and the chat opens
    // on top of it. The title is the ride's name, so the guess below must
    // not get to read it.
    if (type == 'chat_message') {
      Navigator.push(context,
          fadeThroughRoute(RideDetailsScreen(rideId: '$relatedId', openChat: true)));
      return;
    }

    // Ride updates always refer to a ride, and their title carries the ride's
    // name, which may well contain "group". Only ride_request is shared with
    // circles, so it is left to the guess below. A deleted ride's
    // ride_cancelled has no related id and stopped at the check above.
    if (type == 'ride_joined' || type == 'ride_accepted' ||
        type == 'ride_cancelled' || type == 'ride_completed' || type == 'ride_started') {
      Navigator.push(context, fadeThroughRoute(RideDetailsScreen(rideId: '$relatedId')));
      return;
    }

    // Determine if this is a group notification by checking title/message
    final isGroupNotification = title.contains('group') || message.contains('group') ||
        title.contains('circle') ||
        title.contains('join') && !title.contains('ride');

    if (type == 'buddy_request' || type == 'buddy_accepted') {
      Navigator.push(context, fadeThroughRoute(const BuddiesScreen()));
    } else if (isGroupNotification) {
      Navigator.push(context, fadeThroughRoute(GroupDetailsScreen(groupId: relatedId)));
    } else if (type == 'ride_request' || type == 'ride_joined' || type == 'ride_accepted' ||
               type == 'ride_cancelled' || type == 'ride_completed' || type == 'ride_started') {
      Navigator.push(context, fadeThroughRoute(RideDetailsScreen(rideId: relatedId)));
    }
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
                      final iconInfo = _getIconForType(n);

                      return FadeSlideIn(
                        index: index.clamp(0, 8),
                        child: Pressable(
                        onTap: () => _handleAction(n),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: isUnread ? context.c.brandWash : context.c.surfaceSunken,
                            borderRadius: BorderRadius.circular(16),
                            border: isUnread ? Border.all(color: context.c.brandWash) : null,
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: iconInfo.bgColor,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(iconInfo.icon, color: iconInfo.iconColor, size: 20),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      n['title'] ?? '',
                                      style: AppTypography.dmSans(
                                        fontWeight: isUnread ? FontWeight.w800 : FontWeight.w600,
                                        fontSize: 14,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      n['type'] == 'chat_message'
                                          ? chatNotificationText(decodeHtmlEntities('${n['message'] ?? ''}'))
                                          : decodeHtmlEntities('${n['message'] ?? ''}'),
                                      style: AppTypography.dmSans(color: context.c.ink2, fontSize: 12, height: 1.3),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              if (isUnread)
                                Container(
                                  width: 8, height: 8,
                                  decoration: BoxDecoration(color: context.c.brand, shape: BoxShape.circle),
                                ),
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

  _NotifIcon _getIconForType(Map<String, dynamic> n) {
    final type = n['type'] ?? '';
    final title = (n['title'] ?? '').toString().toLowerCase();

    if (type == 'post_comment') {
      return _NotifIcon(Icons.mode_comment_rounded, context.c.brand, context.c.brandWash);
    }
    if (type == 'chat_message') {
      return _NotifIcon(Icons.chat_bubble_rounded, context.c.brand, context.c.brandWash);
    }

    // Group notifications. A ride update is never one, even when the ride's
    // name in its title says "group".
    final rideUpdate = type is String && type.startsWith('ride_') && type != 'ride_request';
    if (!rideUpdate &&
        (title.contains('group') || title.contains('join') && !title.contains('ride'))) {
      return _NotifIcon(Icons.groups_rounded, const Color(0xFF7C3AED), context.c.routeWash);
    }

    switch (type) {
      case 'ride_sos':
        return _NotifIcon(Icons.sos_rounded, context.c.bad, context.c.badWash);
      case 'settlement':
        return _NotifIcon(Icons.account_balance_wallet_outlined, context.c.brand, context.c.brandWash);
      case 'buddy_request':
        return _NotifIcon(Icons.person_add_rounded, const Color(0xFF2563EB), context.c.routeWash);
      case 'buddy_accepted':
        return _NotifIcon(Icons.people_rounded, context.c.ok, context.c.okWash);
      case 'ride_request':
        return _NotifIcon(Icons.front_hand_rounded, context.c.brand, context.c.warnWash);
      case 'ride_joined':
        return _NotifIcon(Icons.person_add_alt_1_rounded, context.c.ok, context.c.okWash);
      case 'ride_accepted':
        return _NotifIcon(Icons.check_circle_rounded, context.c.ok, context.c.okWash);
      case 'ride_cancelled':
        return _NotifIcon(Icons.cancel_rounded, context.c.bad, context.c.badWash);
      case 'ride_completed':
        return _NotifIcon(Icons.flag_rounded, context.c.brand, context.c.warnWash);
      case 'ride_started':
      case 'ride_day_start':
        return _NotifIcon(Icons.play_circle_rounded, context.c.ok, context.c.okWash);
      case 'ride_rest':
        return _NotifIcon(Icons.bedtime_rounded, context.c.warn, context.c.warnWash);
      case 'ride_rest_reminder':
        return _NotifIcon(Icons.notifications_rounded, context.c.brand, context.c.warnWash);
      case 'ride_finish_prompt':
        return _NotifIcon(Icons.flag_rounded, context.c.brand, context.c.warnWash);
      case 'rating_received':
        return _NotifIcon(Icons.star_rounded, const Color(0xFFFBBF24), context.c.warnWash);
      case 'payment':
        return _NotifIcon(Icons.payment_rounded, const Color(0xFF2563EB), context.c.routeWash);
      default:
        return _NotifIcon(Icons.notifications_rounded, context.c.ink3, context.c.surfaceSunken);
    }
  }
}

class _NotifIcon {
  final IconData icon;
  final Color iconColor;
  final Color bgColor;
  const _NotifIcon(this.icon, this.iconColor, this.bgColor);
}
