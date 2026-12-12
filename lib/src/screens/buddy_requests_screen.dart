import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../widgets/buddy_request_row.dart';
import '../widgets/motion.dart';
import 'rider_profile_screen.dart';

/// Every pending buddy request, on a screen of its own.
///
/// The Chats tab shows only the first few so that a pile of requests cannot
/// push the buddy list off the screen; "See all" lands here.
class BuddyRequestsScreen extends StatefulWidget {
  const BuddyRequestsScreen({super.key, required this.requests});

  /// What the Chats tab had already loaded — shown at once, no second fetch.
  final List<dynamic> requests;

  @override
  State<BuddyRequestsScreen> createState() => _BuddyRequestsScreenState();
}

class _BuddyRequestsScreenState extends State<BuddyRequestsScreen> {
  final ApiService _api = ApiService();
  late final List<dynamic> _requests = List<dynamic>.of(widget.requests);

  Future<void> _respond(dynamic request, {required bool accept}) async {
    final id = request['id'].toString();
    final index = _requests.indexOf(request);
    // Take the row away straight off; put it back if the server says no.
    setState(() => _requests.remove(request));
    try {
      if (accept) {
        await _api.acceptBuddyRequest(id);
        Haptic.success();
      } else {
        await _api.rejectBuddyRequest(id);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _requests.insert(index.clamp(0, _requests.length), request));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: c.ink, size: 18),
          onPressed: () => Navigator.pop(context),
        ),
        centerTitle: true,
        title: Text(
          _requests.isEmpty ? 'Requests' : 'Requests · ${_requests.length}',
          style: AppTypography.title.copyWith(color: c.ink),
        ),
      ),
      body: _requests.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xxxl),
                child: Text('No requests waiting.',
                    style: AppTypography.body.copyWith(color: c.ink3)),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xxs, AppSpacing.xs, AppSpacing.xxs, AppSpacing.xxxl),
              itemCount: _requests.length,
              separatorBuilder: (_, __) => Divider(
                  height: 1, indent: 68, endIndent: AppSpacing.sm, color: c.rule),
              itemBuilder: (context, i) {
                final request = _requests[i];
                final senderId = (request['sender'] ?? const {})['id']?.toString();
                return FadeSlideIn(
                  key: ValueKey(request['id']),
                  index: i.clamp(0, 8),
                  child: BuddyRequestRow(
                  request: request,
                  onAccept: () => _respond(request, accept: true),
                  onDecline: () => _respond(request, accept: false),
                  onOpenProfile: senderId == null
                      ? null
                      : () => Navigator.push(context,
                          fadeThroughRoute(RiderProfileScreen(userId: senderId))),
                  ),
                );
              },
            ),
    );
  }
}
