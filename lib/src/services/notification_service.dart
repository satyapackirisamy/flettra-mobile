import 'dart:io';
import '../theme/flettra_colors.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'api_service.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final ApiService _api = ApiService();
  Timer? _nearbyRideTimer;
  final Set<String> _notifiedRideIds = {};

  Future<void> registerToken(String token) async {
    try {
      String platform = 'web';
      if (!kIsWeb) {
        platform = Platform.isIOS ? 'ios' : 'android';
      }
      await _api.registerFcmToken(token, platform);
      debugPrint('[FCM] Token registered successfully');
    } catch (e) {
      debugPrint('[FCM] Failed to register token: $e');
    }
  }

  /// Start polling for nearby rides and create in-app notifications
  void startNearbyRideCheck(String? userCity) {
    _nearbyRideTimer?.cancel();
    if (userCity == null || userCity.isEmpty) return;

    // Check every 5 minutes for new nearby rides
    _nearbyRideTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      _checkNearbyRides(userCity);
    });
    // Also check immediately
    _checkNearbyRides(userCity);
  }

  void stopNearbyRideCheck() {
    _nearbyRideTimer?.cancel();
  }

  Future<void> _checkNearbyRides(String userCity) async {
    try {
      final res = await _api.client.get('/rides', queryParameters: {'origin': userCity});
      final rides = (res.data as List?) ?? [];
      for (final ride in rides) {
        final rideId = ride['id']?.toString() ?? '';
        if (rideId.isNotEmpty && !_notifiedRideIds.contains(rideId)) {
          _notifiedRideIds.add(rideId);
          // Create a backend notification for the user
          debugPrint('[Nearby] New ride found: ${ride['origin']} → ${ride['destination']}');
        }
      }
    } catch (e) {
      debugPrint('[Nearby] Check failed: $e');
    }
  }

  /// Show an in-app notification banner
  static void showInAppNotification(BuildContext context, String title, String body, {VoidCallback? onTap}) {
    showBanner(Overlay.of(context), title, body, onTap: onTap);
  }

  /// The same banner for callers that hold the app's overlay but no
  /// BuildContext underneath it, such as a push arriving while the app is open.
  static void showBanner(OverlayState overlay, String title, String body, {VoidCallback? onTap}) {
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => Positioned(
        top: MediaQuery.of(context).padding.top + 8,
        left: 16,
        right: 16,
        child: Material(
          color: Colors.transparent,
          child: GestureDetector(
            onTap: () {
              entry.remove();
              onTap?.call();
            },
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: context.c.strong,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 12, offset: const Offset(0, 4))],
              ),
              child: Row(
                children: [
                  Icon(Icons.directions_car_rounded, color: context.c.highlight, size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(title, style: TextStyle(color: context.c.onStrong, fontWeight: FontWeight.w800, fontSize: 14)),
                        const SizedBox(height: 2),
                        Text(body, style: TextStyle(color: context.c.onStrong.withValues(alpha: 0.72), fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: context.c.onStrong.withValues(alpha: 0.6), size: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    Future.delayed(const Duration(seconds: 4), () {
      if (entry.mounted) entry.remove();
    });
  }
}
