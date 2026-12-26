import 'package:flutter/material.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/group_chat_page.dart';
import '../widgets/network_image_widget.dart';
import 'create_ride_screen.dart';
import '../widgets/motion.dart';
import '../theme/app_spacing.dart';
import 'rider_profile_screen.dart';
import '../widgets/add_members_sheet.dart';

class GroupDetailsScreen extends StatefulWidget {
  final String groupId;

  /// True when opened from the circle's own chat header: the chat is right
  /// underneath, so the "Group Chat" card goes back to it.
  final bool chatBelow;

  const GroupDetailsScreen({super.key, required this.groupId, this.chatBelow = false});

  @override
  State<GroupDetailsScreen> createState() => _GroupDetailsScreenState();
}

class _GroupDetailsScreenState extends State<GroupDetailsScreen> {
  final ApiService _api = ApiService();
  final AuthService _auth = AuthService();

  Map<String, dynamic>? _group;
  Map<String, dynamic>? _currentUser;
  bool _isLoading = true;
  bool _joinRequestSent = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      _currentUser = await _auth.getUser();
    } catch (_) {}
    await _fetchDetails();
  }

  /// [showLoader] is for the first load. A refresh after an action keeps
  /// the page up, so the button that was tapped can finish its answer.
  Future<void> _fetchDetails({bool showLoader = true}) async {
    if (showLoader) setState(() => _isLoading = true);
    try {
      final res = await _api.getGroupDetails(widget.groupId);
      setState(() => _group = res.data);
    } catch (e) {
      debugPrint('Error: $e');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<bool> _joinGroup() async {
    try {
      await _api.joinGroup(widget.groupId);
      setState(() => _joinRequestSent = true);
      _fetchDetails(showLoader: false);
      if (mounted) {
        showSuccess(context, 'Join request sent!');
      }
      return true;
    } catch (e) {
      if (mounted) {
        showError(context, 'Failed to join');
      }
      return false;
    }
  }

  Future<void> _respondToRequest(String requestId, String status) async {
    try {
      await _api.respondToGroupRequest(widget.groupId, requestId, status);
      _fetchDetails(showLoader: false);
    } catch (_) {}
  }

  /// Opens the buddy picker. The admin's picks join at once; anyone else's
  /// wait for the admin, and the message says which happened.
  Future<void> _addMembers(Set<String> memberIds, Set<String> pendingIds, bool isAdmin) async {
    final result = await showAddMembersSheet(
      context,
      groupId: widget.groupId,
      memberIds: memberIds,
      pendingIds: pendingIds,
      isAdmin: isAdmin,
    );
    if (result == null || !mounted) return;

    String riders(int n) => n == 1 ? '1 rider' : '$n riders';
    if (result.added > 0) {
      showSuccess(context, '${riders(result.added)} added to the circle');
    } else if (result.requested > 0) {
      showSuccess(context, '${riders(result.requested)} sent to the admin to approve');
    }
    _fetchDetails(showLoader: false);
  }

  Future<void> _leaveCircle() async {
    final userId = _currentUser?['id']?.toString();
    if (userId == null) return;

    final leave = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Leave this circle?'),
        content: const Text('You will stop seeing its chat. You can ask to join again later.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Stay')),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            style: TextButton.styleFrom(foregroundColor: context.c.bad),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (leave != true || !mounted) return;

    try {
      await _api.leaveGroup(widget.groupId, userId);
      if (!mounted) return;
      Haptic.warning();
      showSuccess(context, 'You left the circle');
      Navigator.pop(context, true);
    } catch (_) {
      if (mounted) showError(context, "Couldn't leave the circle. Try again.");
    }
  }

  String _displayName(dynamic user) {
    if (user == null) return 'User';
    final name = user['name'] as String?;
    if (name != null && name.trim().isNotEmpty) return name;
    final first = user['firstName'] as String? ?? '';
    final last = user['lastName'] as String? ?? '';
    final full = '$first $last'.trim();
    if (full.isNotEmpty) return full;
    return user['email']?.toString().split('@')[0] ?? 'User';
  }

  /// What a tap on a member does: open their page. Null when the row carries
  /// no id to open.
  VoidCallback? _riderOpener(dynamic user) {
    final id = user is Map ? user['id']?.toString() ?? '' : '';
    if (id.isEmpty) return null;
    return () => Navigator.push(
          context,
          fadeThroughRoute(
              RiderProfileScreen(userId: id, knownName: _displayName(user))),
        );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return Scaffold(backgroundColor: context.c.surface, body: const Center(child: BikeLoader()));
    if (_group == null) return Scaffold(backgroundColor: context.c.surface, body: Center(child: Text('Group not found')));

    final members = (_group!['members'] as List?) ?? [];
    final admin = _group!['admin'];
    final isMember = members.any((m) => m['id'] == _currentUser?['id']);
    final isAdmin = admin?['id'] == _currentUser?['id'];
    final pendingRequests = (_group!['pendingRequests'] as List?) ?? [];

    return Scaffold(
      backgroundColor: context.c.surface,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          // Header
          SliverAppBar(
            expandedHeight: 240,
            pinned: true,
            backgroundColor: context.c.surface,
            elevation: 0,
            leading: Padding(
              padding: const EdgeInsets.all(8),
              child: CircleAvatar(
                backgroundColor: Colors.white.withOpacity(0.9),
                child: IconButton(icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 16, color: Colors.black87), onPressed: () => Navigator.pop(context)),
              ),
            ),
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  SafeNetworkImage(url: 'https://images.unsplash.com/photo-1506012787146-f92b2d7d6d96?q=80&w=800', fit: BoxFit.cover),
                  Container(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black.withOpacity(0.7)]))),
                  Positioned(
                    bottom: 20, left: 24, right: 24,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_group!['isPrivate'] == true)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            margin: const EdgeInsets.only(bottom: 8),
                            decoration: BoxDecoration(color: context.c.surfaceRaised.withOpacity(0.2), borderRadius: BorderRadius.circular(8)),
                            child: Text('PRIVATE', style: AppTypography.dmSans(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
                          ),
                        Text(_group!['name'] ?? 'Group', style: AppTypography.dmSans(fontSize: 26, fontWeight: FontWeight.w800, color: context.c.onPhotoChip)),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Icon(Icons.people_rounded, size: 14, color: Colors.white70),
                            const SizedBox(width: 6),
                            Text('${members.length} members', style: AppTypography.dmSans(color: Colors.white70, fontWeight: FontWeight.w600, fontSize: 13)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Content
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Description
                  if (_group!['description'] != null && _group!['description'].toString().isNotEmpty) ...[
                    Text(_group!['description'], style: AppTypography.dmSans(color: context.c.ink2, fontSize: 14, height: 1.5)),
                    const SizedBox(height: 24),
                  ],

                  // Join button for non-members
                  if (!isMember) ...[
                    // Stays in place when the request goes through, so its tick
                    // shows before it settles on "Request Sent".
                    AnswerButton(
                      label: 'Request to Join',
                      doneLabel: 'Request sent',
                      disabledLabel: 'Request Sent',
                      icon: _joinRequestSent ? Icons.check_rounded : Icons.group_add_rounded,
                      background: context.c.brand,
                      foreground: context.c.onBrand,
                      disabledBackground: context.c.ink3,
                      borderRadius: BorderRadius.circular(14),
                      height: 52,
                      textStyle: AppTypography.dmSans(fontWeight: FontWeight.w800, fontSize: 15),
                      onPressed: _joinRequestSent ? null : _joinGroup,
                    ),
                    const SizedBox(height: 24),
                  ],

                  // Admin info
                  if (admin != null) ...[
                    Text('Admin', style: AppTypography.dmSans(fontSize: 13, fontWeight: FontWeight.w700, color: context.c.ink2)),
                    const SizedBox(height: 8),
                    Pressable(
                      onTap: _riderOpener(admin),
                      scale: 0.985,
                      child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: context.c.surfaceSunken, borderRadius: BorderRadius.circular(14)),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundColor: context.c.brandWash,
                            child: Text(_displayName(admin)[0].toUpperCase(), style: AppTypography.dmSans(fontWeight: FontWeight.w800, color: context.c.brand)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: Text(_displayName(admin), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.dmSans(fontWeight: FontWeight.w800, fontSize: 15))),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(color: context.c.warnWash, borderRadius: BorderRadius.circular(8)),
                            child: Text('Admin', style: AppTypography.dmSans(fontSize: 11, fontWeight: FontWeight.w700, color: context.c.brand)),
                          ),
                        ],
                      ),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],

                  // Members
                  Text('Members (${members.length})', style: AppTypography.dmSans(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  if (isMember) ...[
                    Semantics(
                      button: true,
                      label: 'Add members',
                      excludeSemantics: true,
                      child: Pressable(
                        onTap: () => _addMembers(
                          members.map((m) => '${m['id']}').toSet(),
                          pendingRequests.map((r) => '${r['userId']}').toSet(),
                          isAdmin,
                        ),
                        scale: 0.985,
                        child: Container(
                          height: AppTouch.min,
                          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: context.c.brandWash,
                            borderRadius: AppRadius.cardR,
                            border: Border.all(color: context.c.brand),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.person_add_alt_1_rounded, size: 20, color: context.c.brand),
                              const SizedBox(width: AppSpacing.sm),
                              Text('Add members', style: AppTypography.bodyStrong.copyWith(color: context.c.brand)),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                  ],
                  ...members.indexed.map((entry) {
                    final (i, m) = entry;
                    final isGroupAdmin = m['id'] == admin?['id'];
                    // A member's row opens their page. The row is a full
                    // touch target tall; it used to be 36 and did nothing.
                    return FadeSlideIn(
                      index: i.clamp(0, 8),
                      child: Pressable(
                      onTap: _riderOpener(m),
                      scale: 0.985,
                      child: Container(
                      constraints: const BoxConstraints(minHeight: AppTouch.min),
                      color: Colors.transparent,
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 18,
                            backgroundColor: isGroupAdmin ? context.c.brandWash : context.c.surfaceSunken,
                            child: Text(_displayName(m)[0].toUpperCase(), style: AppTypography.dmSans(fontWeight: FontWeight.w800, fontSize: 13, color: isGroupAdmin ? context.c.brand : context.c.ink2)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: Text(_displayName(m), style: AppTypography.dmSans(fontWeight: FontWeight.w700, fontSize: 14))),
                          if (isGroupAdmin)
                            Text('Admin', style: AppTypography.dmSans(fontSize: 11, fontWeight: FontWeight.w700, color: context.c.brand)),
                        ],
                      ),
                      ),
                      ),
                    );
                  }),

                  // Pending requests (admin only)
                  if (isAdmin && pendingRequests.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Text('Pending Requests', style: AppTypography.dmSans(fontSize: 16, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 12),
                    ...pendingRequests.map((req) => Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(color: context.c.brandWash, borderRadius: BorderRadius.circular(14)),
                      child: Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _riderOpener(req['user']),
                              child: Text(_displayName(req['user']), style: AppTypography.dmSans(fontWeight: FontWeight.w700)),
                            ),
                          ),
                          IconButton(icon: const Icon(Icons.check_circle_rounded, color: Colors.green, size: 28), onPressed: () => _respondToRequest(req['id'], 'accepted')),
                          IconButton(icon: const Icon(Icons.cancel_rounded, color: Colors.red, size: 28), onPressed: () => _respondToRequest(req['id'], 'rejected')),
                        ],
                      ),
                    )),
                  ],

                  // Quick action cards
                  const SizedBox(height: 24),
                  if (isMember) ...[
                    _actionCard(Icons.chat_bubble_outline_rounded, 'Group Chat', 'Message everyone', () {
                      if (widget.chatBelow) {
                        Navigator.pop(context);
                        return;
                      }
                      Navigator.push(context, GroupChatPage.route(widget.groupId, name: _group?['name']?.toString()));
                    }),
                    const SizedBox(height: 8),
                    _actionCard(Icons.directions_car_rounded, 'Plan a Ride', 'Create a ride with this group', () {
                      Navigator.push(context, slideUpRoute(const CreateRideScreen()));
                    }),
                  ],

                  if (isMember && !isAdmin) ...[
                    const SizedBox(height: AppSpacing.md),
                    Center(
                      child: TextButton.icon(
                        onPressed: _leaveCircle,
                        style: TextButton.styleFrom(foregroundColor: context.c.bad),
                        icon: const Icon(Icons.logout_rounded, size: 18),
                        label: const Text('Leave circle'),
                      ),
                    ),
                  ],

                  const SizedBox(height: 100),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionCard(IconData icon, String title, String subtitle, VoidCallback onTap) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: context.c.surfaceSunken, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: context.c.warnWash, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, size: 20, color: context.c.brand),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppTypography.dmSans(fontWeight: FontWeight.w800, fontSize: 15)),
                  Text(subtitle, style: AppTypography.dmSans(fontSize: 12, color: context.c.ink2, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: context.c.ink3),
          ],
        ),
      ),
    );
  }
}
