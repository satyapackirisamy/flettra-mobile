import 'package:flutter/material.dart';
import '../theme/app_spacing.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';
import '../screens/create_post_screen.dart';
import '../screens/create_ride_screen.dart';
import '../screens/buddies_screen.dart';
import '../services/api_service.dart';
import '../utils/snackbar_helper.dart';
import 'motion.dart';

/// The create button: a round lime button in the middle of the menu bar,
/// opening the "Create" sheet (a post, a ride, a buddy, a group).
class CommonFab extends StatefulWidget {
  final VoidCallback? onPostCreated;
  final VoidCallback? onRideCreated;

  const CommonFab({
    super.key,
    this.onPostCreated,
    this.onRideCreated,
  });

  /// Outer size, ring included. Well over the 48-pt touch minimum.
  static const double size = 64;

  /// Width of the ring around the lime circle, border included.
  static const double _ring = 4;

  @override
  State<CommonFab> createState() => _CommonFabState();
}

class _CommonFabState extends State<CommonFab> {
  /// True while the Create sheet is up: the plus turns into a cross.
  bool _open = false;

  void _showCreateOptions(BuildContext context) {
    final onPostCreated = widget.onPostCreated;
    final onRideCreated = widget.onRideCreated;
    setState(() => _open = true);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        final c = context.c;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Create', style: AppTypography.title.copyWith(color: c.ink)),
                const SizedBox(height: AppSpacing.md),
                _buildOptionTile(
                  context,
                  'Post',
                  'Share an update',
                  Icons.edit_note_rounded,
                  c.brand,
                  c.brandWash,
                  () {
                    Navigator.pop(context);
                    Navigator.push(context, slideUpRoute(const CreatePostScreen()))
                        .then((_) => onPostCreated?.call());
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
                _buildOptionTile(
                  context,
                  'Ride',
                  'Create a new ride',
                  Icons.two_wheeler_rounded,
                  c.route,
                  c.routeWash,
                  () {
                    Navigator.pop(context);
                    Navigator.push(context, slideUpRoute(const CreateRideScreen()))
                        .then((_) => onRideCreated?.call());
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
                _buildOptionTile(
                  context,
                  'Buddy',
                  'Find travel buddies',
                  Icons.person_add_rounded,
                  c.ok,
                  c.okWash,
                  () {
                    Navigator.pop(context);
                    Navigator.push(context, fadeThroughRoute(const BuddiesScreen()));
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
                _buildOptionTile(
                  context,
                  'Club',
                  'Start a new club',
                  Icons.groups_rounded,
                  c.warn,
                  c.warnWash,
                  () {
                    Navigator.pop(context);
                    _showCreateGroup(context);
                  },
                ),
              ],
            ),
          ),
        );
      },
    ).whenComplete(() {
      if (mounted) setState(() => _open = false);
    });
  }

  void _showCreateGroup(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) {
        final nameController = TextEditingController();
        final descController = TextEditingController();
        bool isPrivate = false;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: const Text('Create club'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  style: AppTypography.body.copyWith(color: ctx.c.ink),
                  decoration: const InputDecoration(hintText: 'Club name', border: OutlineInputBorder()),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: descController,
                  style: AppTypography.body.copyWith(color: ctx.c.ink),
                  decoration: const InputDecoration(hintText: 'Description (optional)', border: OutlineInputBorder()),
                  maxLines: 2,
                ),
                const SizedBox(height: AppSpacing.sm),
                SwitchListTile(
                  title: Text('Private club', style: AppTypography.bodyStrong.copyWith(color: ctx.c.ink)),
                  value: isPrivate,
                  onChanged: (v) => setDialogState(() => isPrivate = v),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () async {
                  if (nameController.text.trim().isEmpty) return;
                  try {
                    await ApiService().createGroup({
                      'name': nameController.text.trim(),
                      'description': descController.text.trim(),
                      'isPrivate': isPrivate,
                    });
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      showSuccess(context, 'Club created');
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      showError(ctx, "Couldn't create the club. Try again.");
                    }
                  }
                },
                child: const Text('Create'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildOptionTile(BuildContext context, String title, String subtitle, IconData icon, Color color, Color bgColor, VoidCallback onTap) {
    final c = context.c;
    return Semantics(
      button: true,
      label: '$title, $subtitle',
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        child: Container(
          padding: AppSpacing.card,
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            borderRadius: AppRadius.cardR,
            border: Border.all(color: c.rule),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: bgColor, shape: BoxShape.circle),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: AppTypography.footnote.copyWith(color: c.ink2)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.ink3),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'Create',
      onTap: () => _showCreateOptions(context),
      excludeSemantics: true,
      child: Pressable(
        onTap: () => _showCreateOptions(context),
        scale: 0.92,
        // The ring, in the page's own colour, is what makes the button read
        // as sitting on the menu bar rather than floating over it.
        child: Container(
          width: CommonFab.size,
          height: CommonFab.size,
          padding: const EdgeInsets.all(CommonFab._ring),
          decoration: BoxDecoration(
            color: c.surface,
            shape: BoxShape.circle,
            border: Border.all(color: c.rule),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              // The lime as a fill, with near-black on it: the same pairing as
              // the logo, legible on both the light and the dark canvas.
              color: c.highlight,
              shape: BoxShape.circle,
            ),
            child: AnimatedRotation(
              turns: _open ? 0.125 : 0,
              duration: prefersReducedMotion(context)
                  ? Duration.zero
                  : AppDuration.base,
              curve: Curves.easeOutCubic,
              child: Icon(Icons.add_rounded, color: c.onHighlight, size: 28),
            ),
          ),
        ),
      ),
    );
  }
}
